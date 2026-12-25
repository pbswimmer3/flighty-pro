import { hmac, randomID, same, utf8 } from "./bytes.js";
import { DAY, KEEP_UNUSED } from "./config.js";
import { DeviceCheckError } from "./apple/devicecheck.js";
import { peek, verifyAppleJWS } from "./apple/jws.js";
import { Refusal } from "./http.js";
import { alone, HOLDS } from "./lock.js";
import { flightMonth, take, takeFromPerson } from "./usage.js";

// Who is asking. Not a name or an account: a random number for one copy of the
// app, handed out once Apple has vouched for the iPhone or for a purchase.

const PASS_LIFE = 7 * DAY;
const PASS_RENEWABLE = 400 * DAY;
/** Renewals can reach us a little late. */
const GRACE = DAY;

async function makePass(ctx, install) {
  const until = ctx.now() + PASS_LIFE;
  const text = `fd1.${install}.${until}`;
  return { token: `${text}.${await hmac(ctx.secrets.session, utf8(text))}`, until };
}

async function readPass(ctx, token, slack = 0) {
  const parts = String(token ?? "").split(".");
  if (parts.length !== 4 || parts[0] !== "fd1") return null;
  if (!same(await hmac(ctx.secrets.session, utf8(parts.slice(0, 3).join("."))), parts[3])) return null;
  return Number(parts[2]) + slack > ctx.now() ? parts[1] : null;
}

/**
 * POST /v1/session { device?, purchase?, pass? } -> a pass for the other requests.
 * `device` is a DeviceCheck token, `purchase` the subscription as Apple signed
 * it, `pass` the old one, so a copy of the app keeps its number.
 */
export async function startSession(ctx, { device, purchase, pass }) {
  const buyer = purchase ? await readPurchase(ctx, purchase) : null;
  let used = null;
  if (typeof device === "string" && device) {
    // Someone who has paid gets in without the count of free flights.
    try { used = await ctx.deviceCheck.used(device); }
    catch (error) { if (!buyer) throw deviceRefusal(error); }
  }
  if (!buyer && used === null) throw new Refusal(401, "no_proof");

  const old = await readPass(ctx, pass, PASS_RENEWABLE);
  const known = old && await ctx.db.prepare("SELECT id FROM installs WHERE id = ?").bind(old).first();
  const id = known ? old : randomID();
  await ctx.db.prepare(
    `INSERT INTO installs (id, seen_at, free_used, buyer) VALUES (?, ?, ?, ?)
     ON CONFLICT (id) DO UPDATE SET seen_at = excluded.seen_at, buyer = COALESCE(excluded.buyer, buyer),
       free_used = CASE WHEN ? THEN excluded.free_used ELSE free_used END`)
    .bind(id, ctx.now(), used ?? 0, buyer, used === null ? 0 : 1).run();
  const made = await makePass(ctx, id);
  return { pass: made.token, until: new Date(made.until).toISOString() };
}

function deviceRefusal(error) {
  if (!(error instanceof DeviceCheckError)) throw error;
  return error.message === "not_a_device" ? new Refusal(401, "no_proof") : new Refusal(503, "apple_down");
}

/** The person behind a request, or a refusal. Counts the request. */
export async function person(ctx, request) {
  const id = await readPass(ctx, (request.headers.get("authorization") ?? "").replace(/^Bearer /i, ""));
  // The latest payment decides: the ones before it are over, refunded or not.
  const install = id && await ctx.db.prepare(
    `SELECT i.*, c.expires_at, c.revoked_at FROM installs i LEFT JOIN charges c ON c.buyer = i.buyer WHERE i.id = ? ORDER BY c.expires_at DESC LIMIT 1`).bind(id).first();
  if (!install) throw new Refusal(401, "no_pass");
  const buyer = install.expires_at !== null && { id: install.buyer, expires_at: install.expires_at };
  const isBuyer = Boolean(buyer && !install.revoked_at && buyer.expires_at + GRACE > ctx.now());
  // Several iPhones on one subscription share its limits.
  const who = { id, install, buyer: buyer || null, isBuyer, key: isBuyer ? `b ${buyer.id}` : `i ${id}` };
  await takeFromPerson(ctx, who.key, "request", ctx.cfg.requestsPerPerson);
  return who;
}

/** A count that Apple saved without anybody getting a flight for it is owed. */
const isOwed = (install, used) => install.free_unsure !== null && used >= install.free_unsure;
export const freeLeft = (ctx, install) =>
  Math.max(ctx.cfg.freeFlights - install.free_used + install.free_credit + (isOwed(install, install.free_used) ? 1 : 0), 0);

// MARK: - Purchases

/** Checks a purchase and remembers until when it runs. Returns the subscription's id here. */
export async function readPurchase(ctx, jws) {
  let transaction;
  try {
    const { payload } = peek(jws);
    const isXcode = payload.environment === "Xcode" || payload.environment === "LocalTesting";
    if (isXcode && !ctx.cfg.allowXcodePurchases) throw new Error("made in Xcode");
    transaction = await verifyAppleJWS(jws, { root: ctx.appleRoot, anyChain: isXcode });
    if (transaction.environment === "Sandbox" && !ctx.cfg.allowSandboxPurchases) throw new Error("a test purchase");
    if (transaction.bundleId !== ctx.cfg.bundleID || transaction.productId !== ctx.cfg.productID) throw new Error("something else");
  } catch {
    // Not a reason to turn someone away: they may still have a free flight.
    return null;
  }
  return keepPurchase(ctx, transaction);
}

async function keepPurchase(ctx, transaction) {
  const id = (name) => hmac(ctx.secrets.session, utf8(`${transaction.environment} ${name}`));
  const buyer = await id(transaction.originalTransactionId);
  const expires = Number(transaction.expiresDate) || 0;
  // Over so long ago that it was deleted here. It isn't written down again.
  if (expires < ctx.now() - KEEP_UNUSED) return null;
  // Only newer news about the same payment counts: an old message must not
  // undo a refund.
  await ctx.db.prepare(
    `INSERT INTO charges (id, buyer, expires_at, revoked_at, told_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT (id) DO UPDATE SET expires_at = excluded.expires_at, revoked_at = excluded.revoked_at, told_at = excluded.told_at
     WHERE excluded.told_at >= told_at`)
    .bind(await id(`payment ${transaction.transactionId ?? transaction.originalTransactionId}`), buyer, expires,
      Number(transaction.revocationDate) || null, Number(transaction.signedDate) || 0).run();
  return buyer;
}

/** App Store Server Notifications: renewals, expiries and refunds, as they happen. */
export async function readAppleNotice(ctx, { signedPayload }) {
  try {
    const { payload } = peek(signedPayload);
    const isSandbox = payload.data?.environment === "Sandbox";
    if (isSandbox && !ctx.cfg.allowSandboxPurchases) return null;
    const notice = await verifyAppleJWS(signedPayload, { root: ctx.appleRoot });
    if (notice.data?.bundleId !== ctx.cfg.bundleID || !notice.data.signedTransactionInfo) return null;
    const transaction = await verifyAppleJWS(notice.data.signedTransactionInfo, { root: ctx.appleRoot });
    if (transaction.productId !== ctx.cfg.productID) return null;
    return await keepPurchase(ctx, transaction);
  } catch {
    throw new Refusal(401, "not_apple");
  }
}

// MARK: - Counting flights

/**
 * Takes one free flight for this leg, on Apple's count, or refuses.
 *
 * Apple doesn't say which iPhone it is, and one iPhone can have any number of
 * passes. So reading the count, writing it, and noting it here are done by one
 * request at a time on the whole server, not one per person.
 */
export async function takeFree(ctx, who, leg, device) {
  const taken = ctx.db.prepare("INSERT OR IGNORE INTO taken (who, leg) VALUES (?, ?)").bind(who.key, leg);
  const install = await ctx.db.prepare("SELECT free_credit, free_unsure FROM installs WHERE id = ?").bind(who.id).first();
  if (install.free_credit > 0) {
    await ctx.db.batch([ctx.db.prepare("UPDATE installs SET free_credit = free_credit - 1 WHERE id = ?").bind(who.id), taken]);
    return;
  }
  if (typeof device !== "string" || !device) throw new Refusal(401, "no_proof");
  const counted = (used) => ctx.db.prepare("UPDATE installs SET free_used = ?, free_unsure = NULL WHERE id = ?").bind(used, who.id);
  const read = async () => {
    const used = await ctx.deviceCheck.used(device).catch((error) => { throw deviceRefusal(error); });
    if (used < ctx.cfg.freeFlights || isOwed(install, used)) return used;
    await counted(used).run();
    throw new Refusal(402, "trial_used");
  };
  // Once before the lock: nobody without a free flight left can hold up the others.
  await read();
  await alone(ctx, "free flights", async (holder) => {
    try {
      const used = await read();
      if (isOwed(install, used)) return void await ctx.db.batch([counted(used), taken]);
      // Written down first: if the answer is lost, Apple may have saved it.
      const isStillOurs = await ctx.db.prepare(`UPDATE installs SET free_unsure = ? WHERE id = ? AND ${HOLDS}`).bind(used + 1, who.id, "free flights", holder).run();
      if (!isStillOurs.meta.changes) throw new Refusal(503, "busy", { retryAfter: 5 });
      await ctx.deviceCheck.setUsed(device, used + 1).catch(async (error) => {
        if (error.message !== "not_a_device" && (await ctx.deviceCheck.used(device)) > used) return;
        // Nothing was saved, so nothing is owed. If Apple can't say that
        // either, the note stays: then it may have been.
        await counted(used).run();
        throw error;
      });
      await ctx.db.batch([counted(used + 1), taken]);
    } catch (error) {
      throw error instanceof Refusal ? error : deviceRefusal(error);
    }
  });
}

/** Takes a place in the subscription's month for this leg, or says when there are more. */
export async function takeFromMonth(ctx, who, leg, day) {
  const month = flightMonth(day);
  if (!(await take(ctx.db, who.key, month, "flight", ctx.cfg.flightsPerBuyer))) {
    throw new Refusal(429, "month_limit", { limit: ctx.cfg.flightsPerBuyer, month: month.name, again: month.next });
  }
  await ctx.db.prepare("INSERT OR IGNORE INTO taken (who, leg) VALUES (?, ?)").bind(who.key, leg).run();
}

/**
 * After a follow is deleted: what was counted for it, if its live updates never
 * began and no other iPhone of the same subscription follows the flight.
 */
export function givingBackTaken(db, { install, who, leg }) {
  const which = `who = ?1 AND leg = ?2 AND NOT EXISTS (SELECT 1 FROM follows WHERE who = ?1 AND leg = ?2)
    AND NOT EXISTS (SELECT 1 FROM flights WHERE leg = ?2 AND upstream_state != 'none')`;
  const isTaken = `EXISTS (SELECT 1 FROM taken WHERE ${which})`;
  const [, day] = leg.match(/:(\d{4}-\d\d-\d\d)@/);
  return [
    who.startsWith("b ")
      ? db.prepare(`UPDATE usage SET used = MAX(used - 1, 0) WHERE who = ?1 AND period = ?3 AND kind = 'flight' AND ${isTaken}`).bind(who, leg, flightMonth(day).name)
      : db.prepare(`UPDATE installs SET free_credit = free_credit + 1 WHERE id = ?3 AND ${isTaken}`).bind(who, leg, install),
    db.prepare(`DELETE FROM taken WHERE ${which}`).bind(who, leg),
  ];
}
