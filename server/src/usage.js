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

/** Counts one more, unless that would go over. */
export async function take(db, who, period, kind, limit) {
  if (limit <= 0) return false;
  const result = await db.prepare(
    `INSERT INTO usage (who, period, kind, used, until) VALUES (?, ?, ?, 1, ?)
     ON CONFLICT (who, period, kind) DO UPDATE SET used = used + 1 WHERE used < ?`)
    .bind(who, period.name, kind, period.until, limit).run();
  return result.meta.changes > 0;
}

export async function giveBack(db, who, period, kind) {
  await db.prepare("UPDATE usage SET used = MAX(used - 1, 0) WHERE who = ? AND period = ? AND kind = ?").bind(who, period.name, kind).run();
}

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

/** Whether paid calls may be made at all right now. */
export async function paidIsOn(ctx) {
  if (!ctx.cfg.paidCalls || !ctx.paid?.isReady) return false;
  const row = await ctx.db.prepare("SELECT value, until FROM switches WHERE name = 'paid'").first();
  return !(row?.value === "off" && (row.until === null || row.until > ctx.now()));
}

/** Stops paid calls for a while: the source said no, and asking again is no use. */
export async function pausePaid(ctx, forMS) {
  await ctx.db.prepare(
    `INSERT INTO switches (name, value, until) VALUES ('paid', 'off', ?)
     ON CONFLICT (name) DO UPDATE SET value = 'off', until = MAX(until, excluded.until) WHERE until IS NOT NULL OR value != 'off'`)
    .bind(ctx.now() + forMS).run();
}

export async function takeLookup(ctx) {
  if (!(await paidIsOn(ctx))) throw new Refusal(503, "paused");
  const today = dayPeriod(ctx.now());
  const month = monthPeriod(ctx.now(), ctx.cfg.budgetDay);
  if (!(await take(ctx.db, "all", today, "lookup", ctx.cfg.lookupsPerDay))) throw new Refusal(503, "budget_used");
  if (await take(ctx.db, "all", month, "lookup", ctx.cfg.lookupsPerMonth)) return;
  await giveBack(ctx.db, "all", today, "lookup");
  throw new Refusal(503, "budget_used");
}

export const takeFollow = (ctx) => take(ctx.db, "all", monthPeriod(ctx.now(), ctx.cfg.budgetDay), "follow", ctx.cfg.followsPerMonth);
export const giveBackFollow = (ctx) => giveBack(ctx.db, "all", monthPeriod(ctx.now(), ctx.cfg.budgetDay), "follow");

/** What the app's Settings line says: working, paused, or full for this month. */
export async function serviceState(ctx) {
  if (!(await paidIsOn(ctx))) return "paused";
  const month = monthPeriod(ctx.now(), ctx.cfg.budgetDay);
  if ((await used(ctx.db, "all", month, "follow")) >= ctx.cfg.followsPerMonth) return "full";
  return "working";
}
