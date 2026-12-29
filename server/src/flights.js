import { DAY, HOUR, MINUTE } from "./config.js";
import { Refusal } from "./http.js";
import { alertsFor } from "./alerts.js";
import { randomID } from "./bytes.js";
import { changesBetween } from "./changes.js";
import { arrival, departure, endsAt, goodFor, isAbout, isOver, under } from "./snapshot.js";
import { chargeSearch, giveBackAll, pause, takeLookup } from "./usage.js";

// The shared cache. Everyone asking about a leg gets the same copy, and only
// one of them causes a lookup.

const searchID = ({ code, number, day, from }) => `${code}${number}:${day}${from ? `@${from}` : ""}`;

const parse = (row) => (row?.data ? JSON.parse(row.data) : null);
export const legRow = (ctx, leg) => ctx.db.prepare("SELECT * FROM flights WHERE leg = ?").bind(leg).first();

/** Refusals that say "not now" about a person or a budget, not about the flight. */
const LIMITS = new Set(["daily_limit", "network_limit", "searches_used", "guests_full", "budget_used"]);

/** Whether the source could have this day at all. Asking about others only costs. */
export function isInReach(day, now) {
  const days = (Date.parse(`${day}T12:00:00Z`) - now) / DAY;
  return days > -4 && days < 3.6;
}

/** Twice as long after each failure in a row. */
export const backOff = (failures, first, most) => Math.min(first * 2 ** Math.min(failures, 20), most);

/**
 * Every leg a number flies on a day, or those from one airport. The schedule
 * hardly moves, so this may be hours old; `current` is for the people
 * following a leg.
 * @param who on whose behalf, if it isn't for a flight that is followed
 */
export async function search(ctx, asked, who) {
  if (!isInReach(asked.day, ctx.now())) throw new Refusal(404, "out_of_reach");
  const remembered = await recall(ctx, asked);
  if (remembered) return remembered;

  // Before the turn, so that a refusal keeps nobody waiting.
  const charged = who ? await chargeSearch(ctx, who) : [];
  const id = searchID(asked);
  return turn(ctx, id, async () => {
    // Someone else may have asked since this looked.
    const answered = await recall(ctx, asked);
    if (answered) return giveBackAll(ctx.db, charged).then(() => answered);
    const found = await ask(ctx, asked, who, charged);
    // One number, several legs: the others are named but not described. Each is
    // one more lookup. If that is one too many, what there is has to do for now.
    let isWhole = true;
    for (const from of asked.from ? [] : found.others.slice(0, 3)) {
      try {
        const one = who ? await chargeSearch(ctx, who) : [];
        found.legs.push(...(await ask(ctx, { ...asked, from }, who, one)).legs);
      } catch (error) {
        if (!LIMITS.has(error.code)) throw error;
        isWhole = false;
        break;
      }
    }
    for (const snapshot of found.legs) await store(ctx, await improve(ctx, snapshot));
    const goodUntil = ctx.now() + (found.legs.length && isWhole ? 6 * HOUR : 30 * MINUTE);
    await ctx.db.prepare("UPDATE searches SET legs = ?, good_until = ? WHERE id = ?").bind(JSON.stringify(found.legs.map((leg) => leg.leg)), goodUntil, id).run();
    return (await recall(ctx, asked)) ?? [];
  }, async () => {
    await giveBackAll(ctx.db, charged);
    // What someone else was told a moment ago, or an older answer.
    const known = (await recall(ctx, asked)) ?? await describeKnown(ctx, asked);
    return known.length ? known : null;
  });
}

/**
 * What an earlier question already answered: the legs, none, or `null` if it
 * has to be asked. An answer for the whole number is good for one airport too,
 * but one airport's says nothing about the others: it may have been a typo.
 */
async function recall(ctx, asked) {
  const { from, ...whole } = asked;
  const { results } = await ctx.db.prepare("SELECT id, legs FROM searches WHERE id IN (?, ?) AND legs IS NOT NULL AND good_until > ?")
    .bind(searchID(whole), searchID(asked), ctx.now()).all();
  if (!results.length) return null;
  const names = [...new Set(results.flatMap((row) => JSON.parse(row.legs)))];
  const found = names.length ? onlyFrom(from, await all(ctx, "leg IN (SELECT value FROM json_each(?))", JSON.stringify(names))) : [];
  if (found.length) return found;
  const isAnswered = results.some((row) => row.legs === "[]" || row.id === searchID(asked));
  return isAnswered ? describeKnown(ctx, asked) : null;
}

/** A flight the source once described is real. An empty answer doesn't undo that. */
const describeKnown = async (ctx, { code, number, day, from }) => onlyFrom(from, await all(ctx, "designator = ? AND day = ?", `${code}${number}`, day));

const onlyFrom = (airport, legs) => (airport ? legs.filter((leg) => leg.from.iata === airport) : legs);
const all = async (ctx, which, ...values) => (await ctx.db.prepare(`SELECT data FROM flights WHERE ${which} AND data IS NOT NULL ORDER BY departs_at`).bind(...values).all()).results.map(parse);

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
    // It failed a moment ago. Asking every time would use up everyone's lookups.
    if (row.look_failures && row.look_at > ctx.now()) throw new Refusal(503, "source_down");
    return await turn(ctx, `leg ${leg}`, async () => {
      const latest = await legRow(ctx, leg);
      if (latest.checked_at > row.checked_at) return parse(latest);
      const found = await ask(ctx, { code: known.code, number: known.number, day: known.day, from: known.from.iata });
      const ours = found.legs.filter((other) => isAbout(leg, other, known));
      const fresh = ours.find((other) => other.to.iata === known.to.iata) ?? ours[0];
      // It was there before. One empty answer is no reason to forget it.
      if (!fresh) { await ctx.db.prepare("UPDATE flights SET checked_at = ? WHERE leg = ?").bind(ctx.now(), leg).run(); return better; }
      const news = await improve(ctx, under(leg, fresh));
      // It should have told us. Resuming a follow costs nothing and mends one
      // that stopped; the timer does that.
      if (row.upstream_state === "on" && changesBetween(known, news).length) {
        await ctx.db.prepare("UPDATE flights SET upstream_state = 'paused' WHERE leg = ? AND upstream_state = 'on'").bind(leg).run();
      }
      return store(ctx, news);
    }, async () => parse(await legRow(ctx, leg)) ?? better);
  } catch (error) {
    if (!(error instanceof Refusal)) throw error;
    if (better !== known && JSON.stringify(better) !== row.data) await store(ctx, better);
    if (error.code === "source_down" && !(row.look_failures && row.look_at > ctx.now())) {
      await ctx.db.prepare("UPDATE flights SET look_at = ?, look_failures = look_failures + 1 WHERE leg = ?").bind(ctx.now() + backOff(row.look_failures, 5 * MINUTE, HOUR), leg).run();
    }
    // Old news about a flight that is moving is worse than none: the phone
    // can follow the aircraft itself.
    if (ctx.now() - row.checked_at > staleAfter(known, ctx.now())) throw error;
    return better;
  }
}

const staleAfter = (s, now) => (departure(s) - now > DAY ? 12 * HOUR : departure(s) - now > 3 * HOUR ? 3 * HOUR : 20 * MINUTE);

/**
 * One paid lookup, counted before it is made.
 * @param charged what the person was charged for it
 */
async function ask(ctx, asked, who, charged = []) {
  try {
    await takeLookup(ctx, who);
  } catch (error) {
    await giveBackAll(ctx.db, charged);
    throw error;
  }
  try {
    return await ctx.paid.search(asked);
  } catch (error) {
    await sourceFailed(ctx, error);
  }
}

export async function sourceFailed(ctx, error) {
  ctx.log("source_failed", { source: ctx.paid?.name, reason: error.reason ?? "bug", status: error.status });
  if (error.pause) await pause(ctx, "pause", error.pause);
  if (error.full) await pause(ctx, "full", error.full);
  throw new Refusal(503, error.full ? "budget_used" : error.pause ? "paused" : "source_down");
}

export async function improve(ctx, snapshot) {
  let better = snapshot;
  for (const source of ctx.free) better = await source.improve(better, ctx);
  return better;
}

/** Growing, because each look is a question to the database. 12 seconds in all. */
const LOOKS = [200, 400, 800, 1_600, 2_000, 2_300, 2_300, 2_300];

/** Runs `work` for one caller at a time. The rest wait, and then read what it found. */
async function turn(ctx, id, work, afterwards) {
  const now = ctx.now();
  const mine = await ctx.db.prepare(
    `INSERT INTO searches (id, busy_until) VALUES (?, ?)
     ON CONFLICT (id) DO UPDATE SET busy_until = excluded.busy_until WHERE busy_until <= ?`).bind(id, now + 40_000, now).run();
  if (mine.meta.changes) {
    try { return await work(); }
    finally { await ctx.db.prepare("UPDATE searches SET busy_until = 0 WHERE id = ?").bind(id).run(); }
  }
  for (const wait of LOOKS) {
    await ctx.sleep(wait);
    const row = await ctx.db.prepare("SELECT busy_until FROM searches WHERE id = ?").bind(id).first();
    if (!(row?.busy_until > ctx.now())) break;
  }
  const found = await afterwards();
  if (found) return found;
  throw new Refusal(503, "source_down");
}

/**
 * Keeps what a source said and tells the people following it what changed.
 * @param eventID the webhook it came in, so a repeat changes nothing
 * @param upstream what became of the source's follow, if the message says so
 */
export async function store(ctx, snapshot, { eventID, upstream = null } = {}) {
  const { leg } = snapshot;
  // Two messages can arrive at the same moment. Whoever finds that the flight
  // has changed since it was read, reads it again: then the older one can't
  // stay, and nothing is announced twice.
  for (let i = 0; i < 6; i++) {
    const now = ctx.now();
    const row = await legRow(ctx, leg);
    const old = parse(row);
    if (old && snapshot.toldAt < old.toldAt) {
      await ctx.db.batch([
        ctx.db.prepare("UPDATE flights SET checked_at = ?, upstream_state = COALESCE(?, upstream_state) WHERE leg = ?").bind(now, upstream, leg),
        ...(eventID ? [ctx.db.prepare("INSERT OR IGNORE INTO events (id, seen_at) VALUES (?, ?)").bind(eventID, now)] : []),
      ]);
      return old;
    }
    const version = randomID();
    const alerts = old ? await alertsFor(ctx, old, snapshot, eventID ?? `${leg} ${now}`) : [];
    // All or nothing: an event is only "seen" once its alerts are written down,
    // and neither happens unless the first statement did.
    const isOurs = "EXISTS (SELECT 1 FROM flights WHERE leg = ? AND version = ?)";
    const [saved] = await ctx.db.batch([
      ctx.db.prepare(
        `INSERT INTO flights (leg, designator, day, data, version, told_at, checked_at, look_at, departs_at, ends_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (leg) DO UPDATE SET data = excluded.data, version = excluded.version, told_at = excluded.told_at, checked_at = excluded.checked_at,
           look_at = excluded.look_at, look_failures = 0, departs_at = excluded.departs_at, ends_at = excluded.ends_at,
           upstream_state = COALESCE(?, upstream_state) WHERE version = ?`)
        .bind(leg, `${snapshot.code}${snapshot.number}`, snapshot.day, JSON.stringify(snapshot), version, snapshot.toldAt, now,
          // Nothing more to look for, so it doesn't keep the timer from the others.
          isOver(snapshot) ? endsAt(snapshot) : 0, departure(snapshot), endsAt(snapshot), upstream, row?.version ?? ""),
      ...(eventID ? [ctx.db.prepare(`INSERT OR IGNORE INTO events (id, seen_at) SELECT ?, ? WHERE ${isOurs}`).bind(eventID, now, leg, version)] : []),
      ...(alerts.length ? [ctx.db.prepare(
        `INSERT OR IGNORE INTO outbox (id, install, message, created_at)
         SELECT json_extract(value, '$[0]'), json_extract(value, '$[1]'), json_extract(value, '$[2]'), ? FROM json_each(?) WHERE ${isOurs}`)
        .bind(now, JSON.stringify(alerts), leg, version)] : []),
    ]);
    if (!saved.meta.changes) continue;
    if (alerts.length) ctx.later(ctx.deliver());
    return snapshot;
  }
  throw new Error("changed too often");
}

export { arrival, departure };
