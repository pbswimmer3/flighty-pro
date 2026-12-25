import { DAY } from "./config.js";
import { Refusal } from "./http.js";

// Counting. Each step is one statement, so two requests arriving together
// can't both take the last one.

export function dayPeriod(now) {
  const start = Math.floor(now / DAY) * DAY;
  return { name: new Date(start).toISOString().slice(0, 10), until: start + DAY };
}

/** The data plan's month, which starts on the day the plan was bought. */
export function monthPeriod(now, startDay) {
  const date = new Date(now);
  const begin = (year, month) => Date.UTC(year, month, Math.min(startDay, new Date(Date.UTC(year, month + 1, 0)).getUTCDate()));
  let [year, month] = [date.getUTCFullYear(), date.getUTCMonth()];
  if (now < begin(year, month)) month -= 1;
  return { name: `from ${new Date(begin(year, month)).toISOString().slice(0, 10)}`, until: begin(year, month + 1) };
}

/** The month a flight leaves in, by the date on the ticket: "2027-01". */
export function flightMonth(day) {
  const [year, month] = day.split("-").map(Number);
  const until = Date.UTC(year, month, 1);
  return { name: day.slice(0, 7), until, next: new Date(until).toISOString().slice(0, 10) };
}

/** A limit that isn't a whole number allows nothing. To the database, a word is more than any number. */
const whole = (limit) => (Number.isSafeInteger(limit) && limit > 0 ? limit : 0);

/** @param perFlight this many more for each flight followed for everyone in the same period */
const adding = (db, who, period, kind, limit, perFlight = 0) => db.prepare(
  `INSERT INTO usage (who, period, kind, used, until) VALUES (?1, ?2, ?3, 1, ?4)
   ON CONFLICT (who, period, kind) DO UPDATE SET used = used + 1
   WHERE used < ?5 + ?6 * COALESCE((SELECT f.used FROM usage f WHERE f.who = 'all' AND f.period = ?2 AND f.kind = 'follow'), 0)`)
  .bind(who, period.name, kind, period.until, whole(limit), whole(perFlight));

/** Counts one more, unless that would go over. */
export async function take(db, who, period, kind, limit) {
  if (!whole(limit)) return false;
  return (await adding(db, who, period, kind, limit).run()).meta.changes > 0;
}

export const givingBack = (db, who, period, kind) =>
  db.prepare("UPDATE usage SET used = MAX(used - 1, 0) WHERE who = ? AND period = ? AND kind = ?").bind(who, period.name, kind);
export const giveBack = (...all) => givingBack(...all).run();

export async function used(db, who, period, kind) {
  const row = await db.prepare("SELECT used FROM usage WHERE who = ? AND period = ? AND kind = ?").bind(who, period.name, kind).first();
  return row?.used ?? 0;
}

/** One person's daily limit, or a refusal that says when it is over. */
export async function takeFromPerson(ctx, person, kind, limit) {
  const today = dayPeriod(ctx.now());
  if (await take(ctx.db, person, today, kind, limit)) return;
  throw new Refusal(429, "daily_limit", { retryAfter: Math.ceil((today.until - ctx.now()) / 1000) });
}

// MARK: Money

/** What may be spent. A row that is missing or damaged allows nothing. */
function readPlan(text) {
  let plan;
  try { plan = JSON.parse(text ?? "null"); } catch {}
  const { name = "none", follows, lookups, perFlight, perDay, startDay } = plan ?? {};
  return { name: String(name), follows: whole(follows), lookups: whole(lookups), perFlight: whole(perFlight), perDay: whole(perDay), startDay: whole(startDay) <= 31 ? whole(startDay) || 1 : 1 };
}

/**
 * What the owner allows and what is paused, as it is this moment. It is asked
 * each time, so `node deploy.js paid off` works at once, whatever version of
 * the server is running.
 */
export async function money(ctx) {
  const { results } = await ctx.db.prepare("SELECT name, value, until FROM switches").all();
  const row = Object.fromEntries(results.map((one) => [one.name, one]));
  const isPaused = (name) => row[name]?.until > ctx.now();
  const plan = readPlan(row.plan?.value);
  const isAllowed = row.paid?.value === "on";
  return {
    plan, isAllowed, month: monthPeriod(ctx.now(), plan.startDay),
    address: row.address?.value ?? "",
    isOn: isAllowed && Boolean(ctx.paid?.isReady) && !isPaused("pause"),
    isFull: isPaused("full"),
  };
}

/**
 * Stops something for a while: the source said no, and asking again is no use.
 * @param name "pause" for every paid call, "full" for new follows only
 */
export async function pause(ctx, name, forMS) {
  await ctx.db.prepare(
    `INSERT INTO switches (name, value, until) VALUES (?, 'yes', ?)
     ON CONFLICT (name) DO UPDATE SET until = MAX(COALESCE(until, 0), excluded.until)`).bind(name, ctx.now() + forMS).run();
}

/** Counts a lookup before it is made, in everybody's day and month. */
export async function takeLookup(ctx) {
  const { isOn, plan, month } = await money(ctx);
  if (!isOn) throw new Refusal(503, "paused");
  const today = dayPeriod(ctx.now());
  const limits = [[today, plan.perDay], [month, plan.lookups, plan.perFlight]];
  if (limits.some(([, limit]) => limit <= 0)) throw new Refusal(503, "budget_used");
  const taken = await ctx.db.batch(limits.map(([period, ...most]) => adding(ctx.db, "all", period, "lookup", ...most)));
  const got = limits.filter((_, i) => taken[i].meta.changes > 0);
  if (got.length === limits.length) return;
  if (got.length) await giveBack(ctx.db, "all", got[0][0], "lookup");
  throw new Refusal(503, "budget_used");
}

/** What the app's Settings line says: working, paused, or full for this month. */
export async function serviceState(ctx, now) {
  const { isOn, isFull, plan, month } = now ?? await money(ctx);
  if (!isOn) return "paused";
  if (isFull || (await used(ctx.db, "all", month, "follow")) >= plan.follows) return "full";
  return "working";
}
