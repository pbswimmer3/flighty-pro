import { DAY, HOUR, MINUTE } from "./config.js";
import { Refusal } from "./http.js";
import { queueAlerts } from "./alerts.js";
import { changesBetween } from "./changes.js";
import { arrival, departure, endsAt, goodFor } from "./snapshot.js";
import { pause, takeLookup } from "./usage.js";

// The shared cache. Everyone asking about a leg gets the same copy, and only
// one of them causes a lookup.

const searchID = ({ code, number, day }) => `${code}${number}:${day}`;

const parse = (row) => (row?.data ? JSON.parse(row.data) : null);
export const legRow = (ctx, leg) => ctx.db.prepare("SELECT * FROM flights WHERE leg = ?").bind(leg).first();

/** Whether the source could have this day at all. Asking about others only costs. */
export function isInReach(day, now) {
  const days = (Date.parse(`${day}T12:00:00Z`) - now) / DAY;
  return days > -4 && days < 3.6;
}

/**
 * Every leg a number flies on a day. The schedule hardly moves, so this may be
 * hours old; `current` is for the people following a leg.
 * @param charge called just before a lookup is made on this person's behalf
 */
export async function search(ctx, asked, charge = async () => {}) {
  if (!isInReach(asked.day, ctx.now())) throw new Refusal(404, "out_of_reach");
  const id = searchID(asked);
  const known = await ctx.db.prepare("SELECT legs, good_until FROM searches WHERE id = ?").bind(id).first();
  if (known?.legs && known.good_until > ctx.now()) return legs(ctx, known.legs);

  await charge();
  return turn(ctx, id, async () => {
    const found = await ask(ctx, asked);
    // One number, several legs: the others are named but not described.
    for (const from of found.others.slice(0, 3)) found.legs.push(...(await ask(ctx, { ...asked, from })).legs);
    for (const snapshot of found.legs) await store(ctx, await improve(ctx, snapshot));
    const goodUntil = ctx.now() + (found.legs.length ? 6 * HOUR : 30 * MINUTE);
    const names = JSON.stringify(found.legs.map((leg) => leg.leg));
    await ctx.db.prepare("UPDATE searches SET legs = ?, good_until = ? WHERE id = ?").bind(names, goodUntil, id).run();
    return legs(ctx, names);
  }, async () => (known?.legs ? legs(ctx, known.legs) : null));
}

async function legs(ctx, names) {
  const found = [];
  for (const leg of JSON.parse(names)) {
    const snapshot = parse(await legRow(ctx, leg));
    if (snapshot) found.push(snapshot);
  }
  return found;
}

/** The latest about one leg someone follows, asking again only when it is due. */
export async function current(ctx, leg) {
  const row = await legRow(ctx, leg);
  const known = parse(row);
  if (!known) return null;
  const due = row.checked_at + goodFor(known, ctx.now(), row.upstream_state === "on") <= ctx.now();
  if (!due) return known;

  // The free board first: it may be all that is left when the budget is used.
  const better = await improve(ctx, known);
  try {
    return await turn(ctx, `leg ${leg}`, async () => {
      const found = await ask(ctx, { code: known.code, number: known.number, day: known.day, from: known.from.iata });
      const fresh = found.legs.find((other) => other.to.iata === known.to.iata) ?? found.legs[0];
      // It was there before. One empty answer is no reason to forget it.
      if (!fresh) { await ctx.db.prepare("UPDATE flights SET checked_at = ? WHERE leg = ?").bind(ctx.now(), leg).run(); return better; }
      const news = await improve(ctx, { ...fresh, leg });
      // It should have told us. Resuming a follow costs nothing and mends one
      // that stopped; the timer does that.
      if (row.upstream_state === "on" && changesBetween(known, news).length) {
        await ctx.db.prepare("UPDATE flights SET upstream_state = 'paused' WHERE leg = ? AND upstream_state = 'on'").bind(leg).run();
      }
      return store(ctx, news);
    }, async () => better);
  } catch (error) {
    if (!(error instanceof Refusal)) throw error;
    if (better !== known && JSON.stringify(better) !== row.data) await store(ctx, better);
    // Old news about a flight that is moving is worse than none: the phone
    // can follow the aircraft itself.
    if (ctx.now() - row.checked_at > staleAfter(known, ctx.now())) throw error;
    return better;
  }
}

const staleAfter = (s, now) => (departure(s) - now > DAY ? 12 * HOUR : departure(s) - now > 3 * HOUR ? 3 * HOUR : 20 * MINUTE);

/** One paid lookup, counted before it is made. */
async function ask(ctx, asked) {
  await takeLookup(ctx);
  try {
    return await ctx.paid.search(asked);
  } catch (error) {
    await sourceFailed(ctx, error);
  }
}

export async function sourceFailed(ctx, error) {
  ctx.log("source_failed", { source: ctx.paid?.name, reason: error.reason ?? "bug", status: error.status });
  if (error.pause) await pause(ctx, "paid", error.pause);
  if (error.full) await pause(ctx, "follows", error.full);
  throw new Refusal(503, error.full ? "budget_used" : error.pause ? "paused" : "source_down");
}

export async function improve(ctx, snapshot) {
  let better = snapshot;
  for (const source of ctx.free) better = await source.improve(better, ctx);
  return better;
}

/** Runs `work` for one caller at a time. The rest wait for its answer. */
async function turn(ctx, id, work, otherwise) {
  const now = ctx.now();
  const mine = await ctx.db.prepare(
    `INSERT INTO searches (id, busy_until) VALUES (?, ?)
     ON CONFLICT (id) DO UPDATE SET busy_until = excluded.busy_until WHERE busy_until <= ?`).bind(id, now + 25_000, now).run();
  if (mine.meta.changes) {
    try { return await work(); }
    finally { await ctx.db.prepare("UPDATE searches SET busy_until = 0 WHERE id = ?").bind(id).run(); }
  }
  for (let i = 0; i < 20; i++) {
    await ctx.sleep(300);
    const row = await ctx.db.prepare("SELECT legs, good_until, busy_until FROM searches WHERE id = ?").bind(id).first();
    if (row?.busy_until > ctx.now()) continue;
    if (row?.legs && row.good_until > ctx.now()) return legs(ctx, row.legs);
    if (id.startsWith("leg ")) { const fresh = parse(await legRow(ctx, id.slice(4))); if (fresh) return fresh; }
    break;
  }
  const fallback = await otherwise();
  if (fallback) return fallback;
  throw new Refusal(503, "source_down");
}

/**
 * Keeps what a source said and tells the people following it what changed.
 * @param eventID the webhook it came in, so a repeat changes nothing
 * @param upstream what became of the source's follow, if the message says so
 */
export async function store(ctx, snapshot, { eventID, upstream } = {}) {
  const now = ctx.now();
  const row = await legRow(ctx, snapshot.leg);
  const old = parse(row);
  // Webhooks can overtake each other.
  const isNews = !old || snapshot.toldAt >= old.toldAt;
  const kept = isNews ? snapshot : old;

  const statements = [];
  if (eventID) statements.push(ctx.db.prepare("INSERT INTO events (id, seen_at) VALUES (?, ?)").bind(eventID, now));
  statements.push(ctx.db.prepare(
    `INSERT INTO flights (leg, designator, day, data, told_at, checked_at, departs_at, ends_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT (leg) DO UPDATE SET data = excluded.data, told_at = excluded.told_at, checked_at = excluded.checked_at,
       departs_at = excluded.departs_at, ends_at = excluded.ends_at, upstream_state = COALESCE(?, upstream_state)`)
    .bind(kept.leg, `${kept.code}${kept.number}`, kept.day, JSON.stringify(kept), kept.toldAt, now, departure(kept), endsAt(kept), upstream ?? null));
  const alerts = old && isNews ? await queueAlerts(ctx, old, snapshot, eventID ?? `${snapshot.leg} ${now}`) : [];
  // All or nothing: an event is only "seen" once its alerts are written down.
  await ctx.db.batch([...statements, ...alerts]);
  if (alerts.length) ctx.later(ctx.deliver());
  return kept;
}

export { arrival, departure };
