import { hmac, randomID, utf8 } from "./bytes.js";
import { DAY, HOUR, LIVE_LEAD, MINUTE, STUCK } from "./config.js";
import { backOff, current, isInReach, legRow, search, sourceFailed } from "./flights.js";
import { Refusal } from "./http.js";
import { alone } from "./lock.js";
import { freeLeft, givingBackTaken, takeFree, takeFromMonth } from "./people.js";
import { answer, legID } from "./snapshot.js";
import { SourceError } from "./sources/index.js";
import { dayPeriod, giveBack, givingBack, money, serviceState, take, takeFromPerson } from "./usage.js";

const UUID = /^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/i;
const AIRPORT = /^[A-Z]{3}$/;

export function parseNumber(text) {
  const [, code, number] = String(text ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "")
    .match(/^([A-Z]{3}(?=\d)|[A-Z][A-Z0-9]|[0-9][A-Z])0*([1-9]\d{0,3}[A-Z]?)$/) ?? [];
  if (!code) throw new Refusal(404, "not_found");
  return { code, number };
}

export function parseDay(text) {
  if (!/^\d{4}-\d\d-\d\d$/.test(text ?? "") || Number.isNaN(Date.parse(`${text}T00:00:00Z`))) throw new Refusal(404, "not_found");
  return text;
}

/**
 * POST /v1/follows: this person wants live updates for this leg.
 * `departure` and `arrival` are the times the app has, for a flight still too
 * far ahead for anyone to have a record of.
 */
export async function follow(ctx, who, body) {
  const { code, number } = parseNumber(body.number);
  const day = parseDay(body.day);
  const [from, to] = [body.from, body.to];
  if (!AIRPORT.test(from) || !AIRPORT.test(to) || !UUID.test(body.flight ?? "")) throw new Refusal(400, "bad_request");
  const leg = legID(code, number, day, from, to);
  return alone(ctx, who.key, () => followLeg(ctx, who, body, { code, number, day, from, to, leg }));
}

async function followLeg(ctx, who, body, { code, number, day, from, to, leg }) {
  const already = await ctx.db.prepare("SELECT * FROM follows WHERE install = ? AND leg = ?").bind(who.id, leg).first();
  if (already) {
    // Added again in the app: same leg, new id for it there.
    await ctx.db.prepare("UPDATE follows SET flight = ? WHERE id = ?").bind(body.flight, already.id).run();
    return describe(ctx, already);
  }
  // One the source already follows for someone costs nothing more.
  const now = await money(ctx);
  if ((await serviceState(ctx, now)) !== "working" && !["asked", "on", "paused"].includes((await legRow(ctx, leg))?.upstream_state)) {
    throw new Refusal(503, now.isOn ? "budget_used" : "paused");
  }
  // The same flight on two iPhones of one subscriber is one flight. One that was
  // stopped and is taken up again is counted already, as a free one from before
  // the subscription, or by a subscription that is over but was paid for. Then
  // it has to be one the source follows: a place that nobody has used yet goes
  // back when the subscription's other iPhones let go of it.
  const paidBy = who.buyer && !who.install.revoked_at ? `b ${who.buyer.id}` : who.key;
  const { open, has, taken } = await ctx.db.prepare(
    `SELECT COUNT(DISTINCT leg) AS open, MAX(leg = ?2) AS has,
       EXISTS (SELECT 1 FROM taken WHERE leg = ?2 AND (who IN (?1, ?3)
         OR who = ?4 AND EXISTS (SELECT 1 FROM flights WHERE leg = ?2 AND upstream_state != 'none'))) AS taken FROM follows WHERE who = ?1`)
    .bind(who.key, leg, `i ${who.id}`, paidBy).first();
  if (!has && open >= ctx.cfg.openFollows) throw new Refusal(429, "too_many");

  if (isInReach(day, ctx.now())) {
    const found = await search(ctx, { code, number, day, from }, () => chargeSearch(ctx, who));
    if (!found.some((s) => s.leg === leg)) throw new Refusal(404, "not_found");
  } else {
    const [departs, arrives] = [Date.parse(body.departure), Date.parse(body.arrival)];
    if (!(departs > ctx.now()) || !(arrives > departs) || departs > ctx.now() + 366 * DAY) throw new Refusal(404, "not_found");
    // Others may follow this leg too, so one phone's times have to be possible
    // ones: on that day, wherever the airport is, and no longer than any flight.
    if (Math.abs(departs - Date.parse(`${day}T12:00:00Z`)) > 1.1 * DAY || arrives - departs > DAY) throw new Refusal(404, "not_found");
    await ctx.db.prepare("INSERT OR IGNORE INTO flights (leg, designator, day, departs_at, ends_at) VALUES (?, ?, ?, ?, ?)")
      .bind(leg, `${code}${number}`, day, departs, arrives + 2 * HOUR).run();
  }

  if (!has) await takeFromPerson(ctx, who.key, "follow", ctx.cfg.followsPerPerson);
  const made = { id: randomID(), install: who.id, who: who.key, leg, kind: who.isBuyer ? "paid" : "free" };
  try {
    if (!taken) await (who.isBuyer ? takeFromMonth(ctx, who, leg, day) : takeFree(ctx, who, leg, body.device));
    await ctx.db.prepare("INSERT INTO follows (id, install, who, leg, flight, kind, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)")
      .bind(made.id, who.id, who.key, leg, body.flight, made.kind, ctx.now()).run();
    await start(ctx, leg);
  } catch (error) {
    // Nothing was delivered, so nothing is charged.
    await dropAll(ctx, [made]);
    if (!has) await giveBack(ctx.db, who.key, dayPeriod(ctx.now()), "follow");
    throw error;
  }
  return describe(ctx, made);
}

export async function chargeSearch(ctx, who) {
  await takeFromPerson(ctx, who.key, "search", who.isBuyer ? ctx.cfg.searchesPerBuyer : ctx.cfg.searchesPerPerson);
  // Apple doesn't say which iPhone it is, so one can have any number of passes,
  // each with its own searches. A purchase can't be made up.
  if (!who.isBuyer) await takeFromPerson(ctx, await home(ctx), "search", ctx.cfg.searchesPerAddress);
}

/**
 * Whoever shares an internet address today. The address itself isn't kept, and
 * tomorrow's name for it is another one. In IPv6 a home has more addresses than
 * it could ever use, all with the same first half.
 */
async function home(ctx) {
  const address = ctx.address.includes(":") ? firstHalf(ctx.address) : ctx.address;
  return `a ${await hmac(ctx.secrets.session, utf8(`address ${dayPeriod(ctx.now()).name} ${address}`))}`;
}

function firstHalf(address) {
  const [start, end = ""] = address.toLowerCase().split("::");
  const parts = (text) => text.split(":").filter(Boolean);
  const all = [...parts(start), ...Array(Math.max(0, 8 - parts(start).length - parts(end).length)).fill("0"), ...parts(end)];
  return all.slice(0, 4).map((part) => part.replace(/^0+(?=.)/, "")).join(":");
}

async function describe(ctx, made) {
  const row = await legRow(ctx, made.leg);
  return {
    id: made.id, kind: made.kind,
    // live: the source has it. waiting: more than two days ahead.
    state: row?.data ? "live" : "waiting",
    flight: row?.data ? answer(JSON.parse(row.data), { live: true }) : null,
  };
}

/** How often a follow is asked for while the answers get lost: once, and once more. */
const MOST_ASKS = 2;

/**
 * Asks the source to tell us about this leg: once, however many people follow
 * it. One that was paused, because everyone had left, goes on at no cost.
 *
 * It is counted, and that it was asked for is written down, before the request
 * goes out. Only a clear no takes the count back. If no answer comes, the
 * follow may exist: it stays counted, and next time the source's list is read.
 * If it isn't there it is asked for once more, and that is counted too, because
 * the list may be behind. After that only the list is read. The people
 * following the flight notice nothing, because the server looks for itself
 * until it knows.
 */
export async function start(ctx, leg) {
  const row = await legRow(ctx, leg);
  const now = ctx.now();
  if (!row?.data || row.departs_at > now + LIVE_LEAD || row.ends_at < now) return;
  const was = row.upstream_state;
  const isStuck = (was === "starting" || was === "asked") && row.upstream_at < now - STUCK;
  if (was !== "none" && was !== "paused" && !isStuck) return;
  const allowed = await money(ctx);
  // Without an address to be told at, looking now and then has to do.
  if (!allowed.address) return;
  const isMade = was === "paused" || (was === "starting" && row.upstream_id);
  if (!allowed.isOn) {
    if (isMade || was === "asked") return;
    throw new Refusal(503, "paused");
  }
  // Only for someone. Whoever stopped following a moment ago has their place
  // back already; from here on, stopping doesn't give it back.
  const mine = await ctx.db.prepare(
    `UPDATE flights SET upstream_state = ?, upstream_at = ? WHERE leg = ? AND upstream_state = ? AND upstream_at = ?
       AND EXISTS (SELECT 1 FROM follows f WHERE f.leg = flights.leg)`).bind(was === "asked" ? "asked" : "starting", now, leg, was, row.upstream_at).run();
  if (!mine.meta.changes) return;

  const later = [now + backOff(row.start_failures, 10 * MINUTE, 6 * HOUR), row.start_failures + 1];
  const become = (state, id, [startAt, failures] = [0, 0]) => ctx.db.prepare(
    "UPDATE flights SET upstream_state = ?, upstream_id = ?, asks = 0, start_at = ?, start_failures = ? WHERE leg = ?").bind(state, id, startAt, failures, leg);

  if (isMade) {
    const state = await resume(ctx, row.upstream_id);
    return void await become(state, state === "none" ? null : row.upstream_id, state === "paused" ? later : undefined).run();
  }
  // Unless a message about it arrived meanwhile, which says that it exists.
  const stayUnsure = (asks) => ctx.db.prepare("UPDATE flights SET asks = ?, start_at = ?, start_failures = ? WHERE leg = ? AND upstream_state = 'asked'").bind(asks, ...later, leg);
  const [snapshot, hook] = [JSON.parse(row.data), `${allowed.address}/v1/webhooks/flights`];
  const isAgain = was === "asked";
  if (isAgain) {
    let id;
    try { id = await ctx.paid.find(snapshot, hook); }
    catch (error) {
      if (!(error instanceof SourceError)) throw error;
      // A no to this question says nothing about the follow.
      await stayUnsure(row.asks).run();
      return void await sourceTrouble(ctx, error);
    }
    if (id) return void await become("on", id).run();
    if (row.asks >= MOST_ASKS) return void await stayUnsure(row.asks).run();
  }
  if (allowed.isFull || !(await take(ctx.db, "all", allowed.month, "follow", allowed.plan.follows))) {
    if (isAgain) return void await stayUnsure(row.asks).run();
    await become("none", null).run();
    throw new Refusal(503, "budget_used");
  }
  await ctx.db.prepare("UPDATE flights SET upstream_state = 'asked', asks = ? WHERE leg = ? AND upstream_state IN ('starting', 'asked')").bind(row.asks + 1, leg).run();
  try {
    await become("on", await ctx.paid.follow(snapshot, hook)).run();
  } catch (error) {
    if (!(error instanceof SourceError)) throw error;
    if (!error.isRefusal) {
      ctx.log("follow_unsure", { source: ctx.paid.name, reason: error.reason, status: error.status });
      return void await stayUnsure(row.asks + 1).run();
    }
    // This one wasn't made, so its count goes back. An earlier one's stays.
    await ctx.db.batch([isAgain ? stayUnsure(row.asks) : become("none", null, later), givingBack(ctx.db, "all", allowed.month, "follow")]);
    if (isAgain) return void await sourceTrouble(ctx, error);
    await sourceFailed(ctx, error);
  }
}

/** Notes what is wrong with the source, without turning anyone away for it. */
async function sourceTrouble(ctx, error) {
  try { await sourceFailed(ctx, error); }
  catch (refusal) { if (!(refusal instanceof Refusal)) throw refusal; }
}

/** Never a reason to turn anyone away: until it works, looking has to do. */
async function resume(ctx, id) {
  try {
    // One it has never heard of begins again from the start.
    return (await ctx.paid.resume(id)) === undefined ? "none" : "on";
  } catch (error) {
    // 400 or 409: it was never paused.
    return error.status === 400 || error.status === 409 ? "on" : "paused";
  }
}

export async function unfollow(ctx, who, id) {
  await alone(ctx, who.key, async () => {
    const made = await ctx.db.prepare("SELECT * FROM follows WHERE id = ? AND install = ?").bind(id, who.id).first();
    if (made) await dropAll(ctx, [made]);
  });
}

/**
 * Ends these follows, and pauses the source's where nobody else is on it. What
 * never got going is given back: the free flight, or the place in the month.
 */
export async function dropAll(ctx, follows) {
  if (!follows.length) return;
  const among = (rows) => JSON.stringify(rows.map((row) => row.leg));
  const ids = async (state, rows) => (await ctx.db.prepare("SELECT leg, upstream_id FROM flights WHERE upstream_state = ? AND leg IN (SELECT value FROM json_each(?))").bind(state, among(rows)).all()).results;
  const running = await ids("on", follows);
  await ctx.db.batch([
    ...follows.map((one) => ctx.db.prepare("DELETE FROM follows WHERE id = ?").bind(one.id)),
    ...follows.flatMap((one) => givingBackTaken(ctx.db, one)),
    // Paid for already, so it's kept for whoever comes next, without messages
    // nobody wants meanwhile.
    ctx.db.prepare(`UPDATE flights SET upstream_state = 'paused' WHERE upstream_state = 'on' AND leg IN (SELECT value FROM json_each(?))
      AND NOT EXISTS (SELECT 1 FROM follows f WHERE f.leg = flights.leg)`).bind(among(follows)),
  ]);
  const quiet = running.length ? await ids("paused", running) : [];
  if (quiet.length && (await money(ctx)).isOn) for (const { upstream_id: id } of quiet) ctx.later(ctx.paid.pause(id).catch(() => {}));
}

/** GET /v1/status: everything the app's own screens say about this service. */
export async function status(ctx, who) {
  const { results } = await ctx.db.prepare(
    "SELECT f.id, f.flight, f.kind, d.data IS NOT NULL AS found FROM follows f LEFT JOIN flights d ON d.leg = f.leg WHERE f.install = ?").bind(who.id).all();
  const { results: months } = await ctx.db.prepare("SELECT period, used FROM usage WHERE who = ? AND kind = 'flight'").bind(who.key).all();
  return {
    service: await serviceState(ctx),
    free: { limit: ctx.cfg.freeFlights, left: freeLeft(ctx, who.install) },
    // Shown before anyone buys it, too.
    plan: { flightsPerMonth: ctx.cfg.flightsPerBuyer },
    subscription: who.buyer ? {
      active: who.isBuyer, until: new Date(who.buyer.expires_at).toISOString(),
      // Live flights so far, by the month they leave in.
      months: Object.fromEntries(months.map((row) => [row.period, row.used])),
    } : null,
    follows: results.map((row) => ({ id: row.id, flight: row.flight, kind: row.kind, state: row.found ? "live" : "waiting" })),
  };
}

/** GET /flights/number/...: the answer format the app has always read. */
export async function lookup(ctx, who, asked, { from, to }) {
  if (AIRPORT.test(from ?? "") && AIRPORT.test(to ?? "")) {
    const leg = legID(asked.code, asked.number, asked.day, from, to);
    const mine = await ctx.db.prepare("SELECT 1 FROM follows WHERE install = ? AND leg = ?").bind(who.id, leg).first();
    const snapshot = mine && await current(ctx, leg);
    if (snapshot) return [answer(snapshot, { live: true })];
    asked = { ...asked, from };
  }
  const found = await search(ctx, asked, () => chargeSearch(ctx, who));
  if (!found.length) throw new Refusal(404, "not_found");
  return found.map((snapshot) => answer(snapshot, { live: false }));
}
