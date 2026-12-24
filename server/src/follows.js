import { randomID } from "./bytes.js";
import { DAY, KEEP_AFTER, LIVE_LEAD, STUCK } from "./config.js";
import { current, isInReach, legRow, search, sourceFailed } from "./flights.js";
import { Refusal } from "./http.js";
import { alone, freeLeft, giveBackFree, takeFree } from "./people.js";
import { answer, legID } from "./snapshot.js";
import { dayPeriod, giveBack, giveBackFollow, paidIsOn, serviceState, takeFollow, takeFromPerson } from "./usage.js";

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
  return alone(ctx, who, () => followLeg(ctx, who, body, { code, number, day, from, to, leg }));
}

async function followLeg(ctx, who, body, { code, number, day, from, to, leg }) {
  const already = await ctx.db.prepare("SELECT * FROM follows WHERE install = ? AND leg = ?").bind(who.id, leg).first();
  if (already) {
    // Added again in the app: same leg, new id for it there.
    await ctx.db.prepare("UPDATE follows SET flight = ? WHERE id = ?").bind(body.flight, already.id).run();
    return describe(ctx, already);
  }
  // One the source already follows for someone costs nothing more.
  if ((await serviceState(ctx)) !== "working" && !["on", "paused"].includes((await legRow(ctx, leg))?.upstream_state)) {
    throw new Refusal(503, (await paidIsOn(ctx)) ? "budget_used" : "paused");
  }
  // The same flight on two iPhones of one subscriber is one flight.
  const mine = who.isBuyer ? ["IN (SELECT id FROM installs WHERE buyer = ?)", who.buyer.id] : ["= ?", who.id];
  const { open, has } = await ctx.db.prepare(`SELECT COUNT(DISTINCT leg) AS open, MAX(leg = ?) AS has FROM follows WHERE install ${mine[0]}`).bind(leg, mine[1]).first();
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
      .bind(leg, `${code}${number}`, day, departs, arrives + KEEP_AFTER).run();
  }

  if (!has) await takeFromPerson(ctx, who.key, "follow", ctx.cfg.followsPerPerson);
  const made = { id: randomID(), install: who.id, leg, kind: who.isBuyer ? "paid" : "free" };
  try {
    if (!who.isBuyer) await takeFree(ctx, who, leg, body.device);
    await ctx.db.prepare("INSERT INTO follows (id, install, leg, flight, kind, created_at) VALUES (?, ?, ?, ?, ?, ?)")
      .bind(made.id, who.id, leg, body.flight, made.kind, ctx.now()).run();
    await start(ctx, leg);
  } catch (error) {
    // Nothing was delivered, so nothing is charged.
    await drop(ctx, made);
    if (made.kind === "free") await giveBackIfNew(ctx, made);
    if (!has) await giveBack(ctx.db, who.key, dayPeriod(ctx.now()), "follow");
    throw error;
  }
  return describe(ctx, made);
}

export const chargeSearch = (ctx, who) =>
  takeFromPerson(ctx, who.key, "search", who.isBuyer ? ctx.cfg.searchesPerBuyer : ctx.cfg.searchesPerPerson);

async function describe(ctx, made) {
  const row = await legRow(ctx, made.leg);
  return {
    id: made.id, kind: made.kind,
    // live: the source has it. waiting: more than two days ahead.
    state: row?.data ? "live" : "waiting",
    flight: row?.data ? answer(JSON.parse(row.data), { live: true }) : null,
  };
}

/**
 * Asks the source to tell us about this leg: once, however many people follow
 * it. One that was paused, because everyone had left, goes on at no cost.
 */
export async function start(ctx, leg) {
  const row = await legRow(ctx, leg);
  const now = ctx.now();
  if (!row?.data || row.departs_at > now + LIVE_LEAD || row.ends_at < now) return;
  const was = row.upstream_state;
  if (was !== "none" && was !== "paused" && !(was === "starting" && row.upstream_at < now - STUCK)) return;
  // Without an address to be told at, looking now and then has to do.
  if (!ctx.cfg.publicURL) return;
  const become = (state, id = row.upstream_id) =>
    ctx.db.prepare("UPDATE flights SET upstream_state = ?, upstream_id = ? WHERE leg = ?").bind(state, id, leg).run();
  const mine = await ctx.db.prepare("UPDATE flights SET upstream_state = 'starting', upstream_at = ? WHERE leg = ? AND upstream_state = ? AND upstream_at = ?")
    .bind(now, leg, was, row.upstream_at).run();
  if (!mine.meta.changes) return;

  if (was === "paused") return become(await resume(ctx, row.upstream_id));
  if (!(await paidIsOn(ctx))) { await become("none"); throw new Refusal(503, "paused"); }
  if (!(await takeFollow(ctx))) { await become("none"); throw new Refusal(503, "budget_used"); }
  try {
    await become("on", await ctx.paid.follow(JSON.parse(row.data), `${ctx.cfg.publicURL}/v1/webhooks/flights`));
  } catch (error) {
    await giveBackFollow(ctx);
    await become("none");
    await sourceFailed(ctx, error);
  }
}

/** Never a reason to turn anyone away: until it works, looking has to do. */
async function resume(ctx, id) {
  if (!(await paidIsOn(ctx))) return "paused";
  try {
    // One it has never heard of begins again from the start.
    return (await ctx.paid.resume(id)) === undefined ? "none" : "on";
  } catch (error) {
    // 400 or 409: it was never paused.
    return error.status === 400 || error.status === 409 ? "on" : "paused";
  }
}

export async function unfollow(ctx, who, id) {
  await alone(ctx, who, async () => {
    const made = await ctx.db.prepare("SELECT * FROM follows WHERE id = ? AND install = ?").bind(id, who.id).first();
    if (made) await drop(ctx, made);
  });
}

/** A free flight counted a moment ago, for a leg that never got going. */
async function giveBackIfNew(ctx, made) {
  if ((await legRow(ctx, made.leg))?.upstream_state === "none") await giveBackFree(ctx, made.install, made.leg);
}

/** Ends one person's follow, and pauses the source's when nobody else is on it. */
export async function drop(ctx, made) {
  const gone = await ctx.db.prepare("DELETE FROM follows WHERE id = ?").bind(made.id).run();
  if (!gone.meta.changes) return;
  const row = await legRow(ctx, made.leg);
  if (made.kind === "free" && (!row || row.upstream_state === "none")) await giveBackFree(ctx, made.install, made.leg);
  // Paid for already, so it's kept for whoever comes next, without messages
  // nobody wants meanwhile.
  const quiet = await ctx.db.prepare("UPDATE flights SET upstream_state = 'paused' WHERE leg = ? AND upstream_state = 'on' AND NOT EXISTS (SELECT 1 FROM follows f WHERE f.leg = flights.leg)").bind(made.leg).run();
  if (quiet.meta.changes && (await paidIsOn(ctx))) ctx.later(ctx.paid.pause(row.upstream_id).catch(() => {}));
}

/** GET /v1/status: everything the app's own screens say about this service. */
export async function status(ctx, who) {
  const { results } = await ctx.db.prepare(
    "SELECT f.id, f.flight, f.kind, d.data IS NOT NULL AS found FROM follows f LEFT JOIN flights d ON d.leg = f.leg WHERE f.install = ?").bind(who.id).all();
  return {
    service: await serviceState(ctx),
    free: { limit: ctx.cfg.freeFlights, left: freeLeft(ctx, who.install) },
    subscription: who.buyer ? { active: who.isBuyer, until: new Date(who.buyer.expires_at).toISOString() } : null,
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
  }
  const found = await search(ctx, asked, () => chargeSearch(ctx, who));
  if (!found.length) throw new Refusal(404, "not_found");
  return found.map((snapshot) => answer(snapshot, { live: false }));
}
