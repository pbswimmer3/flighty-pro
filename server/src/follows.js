import { randomID } from "./bytes.js";
import { DAY, KEEP_AFTER, LIVE_LEAD } from "./config.js";
import { current, isInReach, legRow, search, sourceFailed } from "./flights.js";
import { Refusal } from "./http.js";
import { freeLeft, giveBackFree, takeFree } from "./people.js";
import { answer, legID } from "./snapshot.js";
import { giveBackFollow, paidIsOn, serviceState, takeFollow, takeFromPerson } from "./usage.js";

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

  const already = await ctx.db.prepare("SELECT * FROM follows WHERE install = ? AND leg = ?").bind(who.id, leg).first();
  if (already) {
    // Added again in the app: same leg, new id for it there.
    await ctx.db.prepare("UPDATE follows SET flight = ? WHERE id = ?").bind(body.flight, already.id).run();
    return describe(ctx, already);
  }
  if ((await serviceState(ctx)) !== "working" && (await legRow(ctx, leg))?.upstream_state !== "on") {
    throw new Refusal(503, (await paidIsOn(ctx)) ? "budget_used" : "paused");
  }
  const { open } = await ctx.db.prepare("SELECT COUNT(*) AS open FROM follows WHERE install = ?").bind(who.id).first();
  if (open >= ctx.cfg.openFollows) throw new Refusal(429, "too_many");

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

  await takeFromPerson(ctx, who.key, "follow", ctx.cfg.followsPerPerson);
  if (!who.isBuyer) await takeFree(ctx, who, body.device);
  const made = { id: randomID(), install: who.id, leg, kind: who.isBuyer ? "paid" : "free" };
  await ctx.db.prepare("INSERT INTO follows (id, install, leg, flight, kind, created_at) VALUES (?, ?, ?, ?, ?, ?)")
    .bind(made.id, who.id, leg, body.flight, made.kind, ctx.now()).run();
  try {
    await start(ctx, leg);
  } catch (error) {
    // Nothing was delivered, so nothing is charged.
    await drop(ctx, made);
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

/** Asks the source to tell us about this leg: once, however many people follow it. */
export async function start(ctx, leg) {
  const row = await legRow(ctx, leg);
  if (!row?.data || row.upstream_state !== "none" || row.departs_at > ctx.now() + LIVE_LEAD || row.ends_at < ctx.now()) return;
  // Without an address to be told at, looking now and then has to do.
  if (!ctx.cfg.publicURL) return;
  const mine = await ctx.db.prepare("UPDATE flights SET upstream_state = 'starting' WHERE leg = ? AND upstream_state = 'none'").bind(leg).run();
  if (!mine.meta.changes) return;
  const reset = () => ctx.db.prepare("UPDATE flights SET upstream_state = 'none' WHERE leg = ?").bind(leg).run();
  if (!(await paidIsOn(ctx))) { await reset(); throw new Refusal(503, "paused"); }
  if (!(await takeFollow(ctx))) { await reset(); throw new Refusal(503, "budget_used"); }
  try {
    const id = await ctx.paid.follow(JSON.parse(row.data), `${ctx.cfg.publicURL}/v1/webhooks/flights`);
    await ctx.db.prepare("UPDATE flights SET upstream_id = ?, upstream_state = 'on' WHERE leg = ?").bind(id, leg).run();
  } catch (error) {
    await giveBackFollow(ctx);
    await reset();
    await sourceFailed(ctx, error);
  }
}

export async function unfollow(ctx, who, id) {
  const made = await ctx.db.prepare("SELECT * FROM follows WHERE id = ? AND install = ?").bind(id, who.id).first();
  if (made) await drop(ctx, made);
}

/** Ends one person's follow, and the source's when nobody else is on it. */
export async function drop(ctx, made) {
  const gone = await ctx.db.prepare("DELETE FROM follows WHERE id = ?").bind(made.id).run();
  if (!gone.meta.changes) return;
  const row = await legRow(ctx, made.leg);
  if (made.kind === "free" && (!row || row.upstream_state === "none")) await giveBackFree(ctx, made.install);
  const others = await ctx.db.prepare("SELECT 1 FROM follows WHERE leg = ? LIMIT 1").bind(made.leg).first();
  if (others || row?.upstream_state !== "on") return;
  // The slot is spent either way; this stops messages nobody wants.
  await ctx.db.prepare("UPDATE flights SET upstream_state = 'done' WHERE leg = ?").bind(made.leg).run();
  if (await paidIsOn(ctx)) ctx.later(ctx.paid.unfollow(row.upstream_id).catch(() => {}));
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
