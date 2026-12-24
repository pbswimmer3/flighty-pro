import { DAY, HOUR, KEEP_AFTER, KEEP_MONTH, KEEP_UNUSED, LIVE_LEAD, MINUTE, STUCK } from "./config.js";
import { backOff, current, improve, isInReach, legRow, search, store } from "./flights.js";
import { dropAll, start } from "./follows.js";
import { Refusal } from "./http.js";
import { oneRun } from "./run.js";
import { money } from "./usage.js";

// Runs by itself, a little at a time: a free Worker gets 10 ms of computing, 50
// requests to others and a limited number of database queries in one run. What
// doesn't fit waits for the next one, five minutes later.
//
// The two halves are two runs, each with its own allowance (wrangler.toml).
export const RUNS = {
  "*/5 * * * *": [endExpired, findWaiting, beginFollows],
  "2,7,12,17,22,27,32,37,42,47,52,57 * * * *": [checkQuiet, (ctx) => ctx.deliver(), forget],
};

/** Queries that one flight can take, and what the parts after it need. */
const ONE = 14, REST = 12;
const hasRoom = (ctx) => ctx.queriesLeft() >= ONE + REST;

/** @param cron which of the two; both when it isn't said, as on a Mac */
export async function tick(ctx, cron) {
  const run = oneRun(ctx);
  // The check after deploying reads this: is the timer running at all?
  await run.db.prepare("INSERT INTO switches (name, value, until) VALUES ('timer', 'ran', ?) ON CONFLICT (name) DO UPDATE SET until = excluded.until").bind(run.now()).run();
  for (const part of RUNS[cron] ?? Object.values(RUNS).flat()) {
    try { await part(run); }
    catch (error) { if (!(error instanceof Refusal)) run.log("timer_failed", { reason: part.name || "deliver" }); }
  }
}

const all = async (ctx, sql, ...values) => (await ctx.db.prepare(sql).bind(...values).all()).results;

/**
 * Does something for one flight after another. One that fails says so and
 * doesn't keep the others from their turn. When nothing can be bought at all,
 * the rest would fail too, so they wait.
 */
async function each(ctx, rows, work) {
  for (const row of rows) {
    if (!hasRoom(ctx)) return;
    try { await work(row); }
    catch (error) {
      if (!(error instanceof Refusal)) ctx.log("flight_failed", { reason: error.name });
      else if (error.code === "paused" || error.code === "budget_used") return;
    }
  }
}

/**
 * A subscription that ran out keeps the flights already being followed or
 * leaving within two days. A refunded one keeps none.
 */
async function endExpired(ctx) {
  const now = ctx.now();
  await dropAll(ctx, await all(ctx,
    `SELECT f.* FROM follows f JOIN installs i ON i.id = f.install JOIN flights d ON d.leg = f.leg
     LEFT JOIN (SELECT buyer, MAX(expires_at) AS expires_at, revoked_at FROM charges GROUP BY buyer) c ON c.buyer = i.buyer
     WHERE f.kind = 'paid' AND (c.buyer IS NULL OR c.revoked_at IS NOT NULL OR (c.expires_at < ? AND d.departs_at > ? AND d.upstream_state = 'none')) LIMIT 10`,
    now - DAY, now + LIVE_LEAD));
}

/** Flights followed weeks ahead, now close enough for someone to have a record. */
async function findWaiting(ctx) {
  const now = ctx.now();
  const waiting = await all(ctx,
    `SELECT DISTINCT d.* FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE d.data IS NULL AND d.departs_at < ? AND d.departs_at > ? AND d.look_at <= ? ORDER BY d.look_at, d.departs_at LIMIT 5`,
    now + LIVE_LEAD, now - 6 * HOUR, now);
  const postpone = (row, at, failures) => ctx.db.prepare("UPDATE flights SET look_at = ?, look_failures = ? WHERE leg = ? AND data IS NULL").bind(at, failures, row.leg).run();
  await each(ctx, waiting, async (row) => {
    // A day or a route with a mistake in it is never found, so it is asked for
    // less and less. Written down first, in case this run is cut off.
    await postpone(row, now + backOff(row.look_failures, 3 * HOUR, 12 * HOUR), row.look_failures + 1);
    const [, code, number] = row.designator.match(/^([A-Z]{3}(?=\d)|..)(.+)$/);
    if (!isInReach(row.day, now)) return;
    try { await search(ctx, { code, number, day: row.day, from: row.leg.split("@")[1].slice(0, 3) }); }
    catch (error) {
      // Nobody said that it isn't there.
      await postpone(row, now + backOff(row.look_failures, 15 * MINUTE, 3 * HOUR), row.look_failures + (error.code === "source_down" ? 1 : 0));
      throw error;
    }
  });
}

async function beginFollows(ctx) {
  if (!(await money(ctx)).isOn) return;
  const now = ctx.now();
  // The ones already paid for first: they go on even in a month that is full.
  await each(ctx, await all(ctx,
    `SELECT DISTINCT d.leg, d.upstream_state, d.departs_at FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE (d.upstream_state IN ('none', 'paused') OR (d.upstream_state IN ('starting', 'asked') AND d.upstream_at < ?))
       AND d.start_at <= ? AND d.data IS NOT NULL AND d.departs_at < ? AND d.ends_at > ? ORDER BY d.upstream_state = 'none', d.departs_at LIMIT 5`,
    now - STUCK, now, now + LIVE_LEAD, now), ({ leg }) => start(ctx, leg));
}

/**
 * Followed flights nobody has told us about for a while: the source's messages
 * stopped, or its follow couldn't be made. Free boards first, as always.
 */
async function checkQuiet(ctx) {
  const now = ctx.now();
  const quiet = await all(ctx,
    `SELECT DISTINCT d.leg, d.checked_at FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE d.data IS NOT NULL AND d.departs_at < ? AND d.ends_at > ? AND d.look_at <= ? AND d.checked_at < CASE d.upstream_state WHEN 'on' THEN ? ELSE ? END
     ORDER BY d.checked_at LIMIT 5`, now + 6 * HOUR, now, now, now - 60 * MINUTE, now - 15 * MINUTE);
  if (!quiet.length) return;
  const { isOn } = await money(ctx);
  await each(ctx, quiet, async ({ leg }) => {
    if (isOn) return void await current(ctx, leg);
    const known = JSON.parse((await legRow(ctx, leg)).data);
    const better = await improve(ctx, known);
    if (JSON.stringify(better) !== JSON.stringify(known)) await store(ctx, better);
  });
}

/** Nothing is kept for longer than the privacy policy says. */
async function forget(ctx) {
  const now = ctx.now();
  // Once an hour. It reads whole tables, and a free database allows 5 million rows a day.
  if (now % HOUR >= 5 * MINUTE) return;
  const old = now - KEEP_AFTER, unused = now - KEEP_UNUSED;
  // A free flight that never showed up in anyone's records isn't used up.
  await dropAll(ctx, await all(ctx, "SELECT f.* FROM follows f JOIN flights d ON d.leg = f.leg WHERE d.data IS NULL AND d.ends_at < ? LIMIT 10", now));
  // A paused follow would wait at the source for good.
  const paused = await all(ctx, "SELECT upstream_id FROM flights WHERE upstream_state = 'paused' AND upstream_id IS NOT NULL AND ends_at < ? LIMIT 10", old);
  if (paused.length && (await money(ctx)).isOn) for (const { upstream_id: id } of paused) ctx.later(ctx.paid.unfollow(id).catch(() => {}));
  const run = (sql, ...values) => ctx.db.prepare(sql).bind(...values);
  await ctx.db.batch([
    run("DELETE FROM taken WHERE leg IN (SELECT leg FROM flights WHERE ends_at < ?)", old),
    run("DELETE FROM follows WHERE leg IN (SELECT leg FROM flights WHERE ends_at < ?)", old),
    run("DELETE FROM flights WHERE ends_at < ?", old),
    run("DELETE FROM searches WHERE good_until < ? AND busy_until < ?", now, now),
    run("DELETE FROM outbox WHERE created_at < ?", now - DAY),
    run("DELETE FROM events WHERE seen_at < ?", old),
    run("DELETE FROM usage WHERE until < CASE kind WHEN 'flight' THEN ? ELSE ? END", now - KEEP_MONTH, now - DAY),
    run("DELETE FROM boards WHERE fetched_at < ?", now - DAY),
    run("DELETE FROM tokens WHERE until < ?", now),
    run("DELETE FROM locks WHERE until < ?", now),
    run("DELETE FROM charges WHERE expires_at < ?", unused),
    run("UPDATE installs SET buyer = NULL WHERE buyer IS NOT NULL AND buyer NOT IN (SELECT buyer FROM charges)"),
    run("DELETE FROM installs WHERE seen_at < ?", unused),
    // No flight is followed more than a year ahead, so these are leftovers.
    run("DELETE FROM follows WHERE install NOT IN (SELECT id FROM installs)"),
    run("DELETE FROM taken WHERE who LIKE 'i %' AND substr(who, 3) NOT IN (SELECT id FROM installs)"),
  ]);
}
