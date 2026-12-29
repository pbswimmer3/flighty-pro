import { hmac, utf8 } from "./bytes.js";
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
   WHERE used < ?5 + ?6 * MAX(1, COALESCE((SELECT f.used FROM usage f WHERE f.who = 'all' AND f.period = ?2 AND f.kind = 'follow'), 0))`)
  .bind(who, period.name, kind, period.until, whole(limit), whole(perFlight));

/** Counts one more, unless that would go over. */
export async function take(db, who, period, kind, limit) {
  if (!whole(limit)) return false;
  return (await adding(db, who, period, kind, limit).run()).meta.changes > 0;
}

export const givingBack = (db, who, period, kind) =>
  db.prepare("UPDATE usage SET used = MAX(used - 1, 0) WHERE who = ? AND period = ? AND kind = ?").bind(who, period.name, kind);
export const giveBack = (...all) => givingBack(...all).run();

/**
 * Takes one of each of these counts, or none and refuses.
 * @param counts `{ who, period, kind, limit, perFlight, refusal }`
 */
async function takeAll(db, counts) {
  const none = counts.find(({ limit }) => !whole(limit));
  if (none) throw none.refusal;
  const taken = await db.batch(counts.map(({ who, period, kind, limit, perFlight }) => adding(db, who, period, kind, limit, perFlight)));
  const isTaken = (_, i) => taken[i].meta.changes > 0;
  if (counts.every(isTaken)) return counts;
  await giveBackAll(db, counts.filter(isTaken));
  throw counts.find((...one) => !isTaken(...one)).refusal;
}

/** What `takeAll` took, for something that wasn't done after all. */
export async function giveBackAll(db, counts) {
  if (counts.length) await db.batch(counts.map(({ who, period, kind }) => givingBack(db, who, period, kind)));
}

/** One person's or one network's day, and the refusal that says when it is over. */
function daily(ctx, who, kind, limit, code = "daily_limit") {
  const period = dayPeriod(ctx.now());
  return { who, period, kind, limit, refusal: new Refusal(429, code, { retryAfter: Math.ceil((period.until - ctx.now()) / 1000) }) };
}

export const takeFromPerson = (ctx, person, kind, limit) => takeAll(ctx.db, [daily(ctx, person, kind, limit)]);

/**
 * Before each lookup that is made for a person, and not for a flight that is
 * followed. Returns what was taken, because a lookup that isn't made is given
 * back: someone else had just asked, or everyone's are used up.
 */
export async function chargeSearch(ctx, who) {
  if (who.isBuyer) {
    const { isOn, plan, month } = await money(ctx);
    if (!isOn) throw new Refusal(503, "paused");
    const limit = plan.perSubscriber;
    const refusal = new Refusal(429, "searches_used", { limit, again: new Date(month.until).toISOString().slice(0, 10) });
    return takeAll(ctx.db, [{ who: who.key, period: month, kind: "search", limit, refusal }]);
  }
  // Apple doesn't say which iPhone it is, so one can have any number of passes,
  // each with its own searches. A purchase can't be made up.
  return takeAll(ctx.db, [daily(ctx, who.key, "search", ctx.cfg.searchesPerPerson), daily(ctx, await home(ctx), "search", ctx.cfg.searchesPerAddress, "network_limit")]);
}

/**
 * Whoever shares an internet address today. The address itself isn't kept, and
 * tomorrow's name for it is another one. In IPv6 each home, and each phone on
 * mobile data, has a network (/64) to itself, with more addresses than it could
 * ever use, so the first half counts.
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

// MARK: Money

/** What may be spent. A row that is missing or damaged allows nothing. */
function readPlan(text) {
  let plan;
  try { plan = JSON.parse(text ?? "null"); } catch {}
  const { name = "none", startDay, ...rest } = plan ?? {};
  const numbers = ["follows", "lookups", "perFlight", "guests", "perSubscriber", "perDay", "guestsPerDay"].map((key) => [key, whole(rest[key])]);
  return { name: String(name), ...Object.fromEntries(numbers), startDay: whole(startDay) <= 31 ? whole(startDay) || 1 : 1 };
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

/**
 * Counts a lookup before it is made, in everybody's day and month.
 *
 * The month has searches, some of them only for people with a subscription, and
 * lookups for each flight followed, which no search can use up. The first
 * flight's are there from the start of the month: it may have been followed
 * weeks ago, and needs a lookup before its follow is made and counted.
 * @param who on whose behalf, if it isn't for a flight that is followed
 */
export async function takeLookup(ctx, who) {
  const { isOn, plan, month } = await money(ctx);
  if (!isOn) throw new Refusal(503, "paused");
  const today = dayPeriod(ctx.now()), isGuest = who && !who.isBuyer;
  const all = (code, kind, period, limit, perFlight) => ({ who: "all", period, kind, limit, perFlight, refusal: new Refusal(503, code) });
  await takeAll(ctx.db, [
    all("budget_used", "lookup", today, plan.perDay),
    all("budget_used", "lookup", month, plan.lookups, plan.perFlight),
    ...(who ? [all("budget_used", "search", month, plan.lookups)] : []),
    ...(isGuest ? [all("guests_full", "guest", today, plan.guestsPerDay), all("guests_full", "guest", month, plan.guests)] : []),
  ]);
}

/**
 * After a search has led to a follow: its lookup is one of that flight's, not
 * one of everyone's searches. Otherwise the ones kept for people with a
 * subscription would run out before the month's flights do.
 */
export async function giveSearchBack(ctx, who) {
  const { month } = await money(ctx), one = (kind, period) => ({ who: "all", period, kind });
  await giveBackAll(ctx.db, [one("search", month), ...(who.isBuyer ? [] : [one("guest", month), one("guest", dayPeriod(ctx.now()))])]);
}

/** What everyone has used of a month, by kind. */
export async function usedByAll(ctx, month) {
  const { results } = await ctx.db.prepare("SELECT kind, used FROM usage WHERE who = 'all' AND period = ?").bind(month.name).all();
  return { follow: 0, lookup: 0, search: 0, guest: 0, ...Object.fromEntries(results.map((row) => [row.kind, row.used])) };
}

/**
 * Whether it takes on flights: "working", "paused", or "full" for this month.
 * It goes by what is there for people with a subscription, because it decides
 * whether that is sold.
 */
export async function serviceState(ctx, now) {
  const { isOn, isFull, plan, month } = now ?? await money(ctx);
  if (!isOn) return "paused";
  const all = await usedByAll(ctx, month);
  const isUsed = all.follow >= plan.follows || all.search >= plan.lookups || all.lookup >= plan.lookups + plan.perFlight * Math.max(1, all.follow);
  return isFull || isUsed ? "full" : "working";
}
