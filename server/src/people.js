import { hmac, randomID, same, utf8 } from "./bytes.js";
import { DAY } from "./config.js";
import { DeviceCheckError } from "./apple/devicecheck.js";
import { peek, verifyAppleJWS } from "./apple/jws.js";
import { Refusal } from "./http.js";
import { takeFromPerson } from "./usage.js";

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
  const install = id && await ctx.db.prepare("SELECT * FROM installs WHERE id = ?").bind(id).first();
  if (!install) throw new Refusal(401, "no_pass");
  const buyer = install.buyer && await ctx.db.prepare("SELECT * FROM buyers WHERE id = ?").bind(install.buyer).first();
  const isBuyer = Boolean(buyer && !buyer.revoked_at && buyer.expires_at + GRACE > ctx.now());
  // Several iPhones on one subscription share its limits.
  const who = { id, install, buyer: buyer || null, isBuyer, key: isBuyer ? `b ${buyer.id}` : `i ${id}` };
  await takeFromPerson(ctx, who.key, "request", ctx.cfg.requestsPerPerson);
  return who;
}

/**
 * Does one thing at a time for one copy of the app. Two taps on Follow, or a
 * second try while the first is still under way, must not count twice.
 */
export async function alone(ctx, who, work) {
  for (let i = 0; i < 20; i++) {
    const now = ctx.now(), until = now + 60_000;
    const mine = await ctx.db.prepare("UPDATE installs SET busy_until = ? WHERE id = ? AND busy_until <= ?").bind(until, who.id, now).run();
    if (mine.meta.changes) {
      try { return await work(); }
      finally { await ctx.db.prepare("UPDATE installs SET busy_until = 0 WHERE id = ? AND busy_until = ?").bind(who.id, until).run(); }
    }
    await ctx.sleep(500);
  }
  throw new Refusal(503, "busy", { retryAfter: 5 });
}

export const freeLeft = (ctx, install) => Math.max(ctx.cfg.freeFlights - install.free_used + install.free_credit, 0);

// MARK: - Purchases

/** Checks a purchase and remembers until when it runs. Returns its id here. */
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
  const id = await hmac(ctx.secrets.session, utf8(`${transaction.environment} ${transaction.originalTransactionId}`));
  // Only newer news counts: an old renewal must not undo a refund.
  await ctx.db.prepare(
    `INSERT INTO buyers (id, expires_at, revoked_at, told_at) VALUES (?, ?, ?, ?)
     ON CONFLICT (id) DO UPDATE SET expires_at = excluded.expires_at, revoked_at = excluded.revoked_at, told_at = excluded.told_at
     WHERE excluded.told_at >= told_at`)
    .bind(id, Number(transaction.expiresDate) || 0, Number(transaction.revocationDate) || null, Number(transaction.signedDate) || 0).run();
  return id;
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

// MARK: - Free flights

/**
 * Takes one free flight for this leg, on Apple's count, or refuses. Once per
 * leg: stopping and starting the same flight again is one flight. Only inside
 * `alone`, or two at once would both read the same count.
 */
export async function takeFree(ctx, who, leg, device) {
  if (await ctx.db.prepare("SELECT 1 FROM taken WHERE install = ? AND leg = ?").bind(who.id, leg).first()) return;
  const taken = ctx.db.prepare("INSERT INTO taken (install, leg) VALUES (?, ?)").bind(who.id, leg);
  const { free_credit: credit } = await ctx.db.prepare("SELECT free_credit FROM installs WHERE id = ?").bind(who.id).first();
  if (credit > 0) {
    await ctx.db.batch([ctx.db.prepare("UPDATE installs SET free_credit = free_credit - 1 WHERE id = ?").bind(who.id), taken]);
    return;
  }
  if (typeof device !== "string" || !device) throw new Refusal(401, "no_proof");
  const count = (used) => ctx.db.prepare("UPDATE installs SET free_used = ? WHERE id = ?").bind(used, who.id);
  try {
    const used = await ctx.deviceCheck.used(device);
    if (used >= ctx.cfg.freeFlights) {
      await count(used).run();
      throw new Refusal(402, "trial_used");
    }
    await ctx.deviceCheck.setUsed(device, used + 1);
    await ctx.db.batch([count(used + 1), taken]);
  } catch (error) {
    throw error instanceof Refusal ? error : deviceRefusal(error);
  }
}

/** A free flight that never got its live updates isn't used up. */
export async function giveBackFree(ctx, install, leg) {
  const gone = await ctx.db.prepare("DELETE FROM taken WHERE install = ? AND leg = ?").bind(install, leg).run();
  if (gone.meta.changes) await ctx.db.prepare("UPDATE installs SET free_credit = free_credit + 1 WHERE id = ?").bind(install).run();
}
