import { DAY, HOUR, KEEP_AFTER, LIVE_LEAD, MINUTE, STUCK } from "./config.js";
import { current, isInReach, legRow, search, store, improve } from "./flights.js";
import { drop, start } from "./follows.js";
import { Refusal } from "./http.js";
import { paidIsOn } from "./usage.js";

// Runs every five minutes. Each part does a little and leaves the rest for
// next time, because a free Worker gets 10 ms of computing and 50 requests to
// others per run.

export async function tick(ctx) {
  // The check after deploying reads this: is the timer running at all?
  await ctx.db.prepare("INSERT INTO switches (name, value, until) VALUES ('timer', 'ran', ?) ON CONFLICT (name) DO UPDATE SET until = excluded.until").bind(ctx.now()).run();
  for (const part of [endExpired, findWaiting, beginFollows, checkQuiet, () => ctx.deliver(), forget]) {
    try { await part(ctx); }
    catch (error) { if (!(error instanceof Refusal)) ctx.log("timer_failed", { reason: part.name || "deliver" }); }
  }
}

const all = async (ctx, sql, ...values) => (await ctx.db.prepare(sql).bind(...values).all()).results;

/**
 * A subscription that ran out keeps the flights already being followed or
 * leaving within two days. A refunded one keeps none.
 */
async function endExpired(ctx) {
  const now = ctx.now();
  const over = await all(ctx,
    `SELECT f.* FROM follows f JOIN installs i ON i.id = f.install LEFT JOIN buyers b ON b.id = i.buyer JOIN flights d ON d.leg = f.leg
     WHERE f.kind = 'paid' AND (b.id IS NULL OR b.revoked_at IS NOT NULL OR (b.expires_at < ? AND d.departs_at > ? AND d.upstream_state = 'none')) LIMIT 10`,
    now - DAY, now + LIVE_LEAD);
  for (const made of over) await drop(ctx, made);
}

/** Flights followed weeks ahead, now close enough for someone to have a record. */
async function findWaiting(ctx) {
  const now = ctx.now();
  const waiting = await all(ctx,
    `SELECT DISTINCT d.* FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE d.data IS NULL AND d.departs_at < ? AND d.departs_at > ? AND d.checked_at < ? ORDER BY d.departs_at LIMIT 3`,
    now + LIVE_LEAD, now - 6 * HOUR, now - 3 * HOUR);
  for (const row of waiting) {
    await ctx.db.prepare("UPDATE flights SET checked_at = ? WHERE leg = ?").bind(now, row.leg).run();
    const [, code, number] = row.designator.match(/^([A-Z]{3}(?=\d)|..)(.+)$/);
    if (isInReach(row.day, now)) await search(ctx, { code, number, day: row.day, from: row.leg.split("@")[1].slice(0, 3) });
  }
}

async function beginFollows(ctx) {
  if (!(await paidIsOn(ctx))) return;
  const now = ctx.now();
  // The ones already paid for first: they go on even in a month that is full.
  const due = await all(ctx,
    `SELECT DISTINCT d.leg, d.upstream_state FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE (d.upstream_state IN ('none', 'paused') OR (d.upstream_state = 'starting' AND d.upstream_at < ?))
       AND d.data IS NOT NULL AND d.departs_at < ? AND d.ends_at > ? ORDER BY d.upstream_state != 'paused', d.departs_at LIMIT 5`,
    now - STUCK, now + LIVE_LEAD, now);
  for (const { leg } of due) await start(ctx, leg);
}

/**
 * Followed flights nobody has told us about for a while: the source's messages
 * stopped, or its follow couldn't be made. Free boards first, as always.
 */
async function checkQuiet(ctx) {
  const now = ctx.now();
  const quiet = await all(ctx,
    `SELECT DISTINCT d.leg, d.upstream_state FROM flights d JOIN follows f ON f.leg = d.leg
     WHERE d.data IS NOT NULL AND d.departs_at < ? AND d.ends_at > ? AND d.checked_at < CASE d.upstream_state WHEN 'on' THEN ? ELSE ? END
     ORDER BY d.checked_at LIMIT 3`, now + 6 * HOUR, now, now - 60 * MINUTE, now - 15 * MINUTE);
  for (const { leg } of quiet) {
    if (await paidIsOn(ctx)) { await current(ctx, leg); continue; }
    const known = JSON.parse((await legRow(ctx, leg)).data);
    const better = await improve(ctx, known);
    if (JSON.stringify(better) !== JSON.stringify(known)) await store(ctx, better);
  }
}

/** Nothing about where anyone flew is kept for more than two days after landing. */
async function forget(ctx) {
  const now = ctx.now();
  // Once an hour. It reads whole tables, and a free database allows 5 million rows a day.
  if (now % HOUR >= 5 * MINUTE) return;
  const old = now - KEEP_AFTER;
  // A free flight that never showed up in anyone's records isn't used up.
  const never = await all(ctx,
    "SELECT f.* FROM follows f JOIN flights d ON d.leg = f.leg WHERE d.data IS NULL AND d.ends_at < ? LIMIT 10", now);
  for (const made of never) await drop(ctx, made);
  // A paused follow would wait at the source for good.
  const paused = await all(ctx, "SELECT upstream_id FROM flights WHERE upstream_state = 'paused' AND upstream_id IS NOT NULL AND ends_at < ? LIMIT 5", old);
  if (await paidIsOn(ctx)) for (const { upstream_id: id } of paused) ctx.later(ctx.paid.unfollow(id).catch(() => {}));
  await ctx.db.batch([
    ctx.db.prepare("DELETE FROM taken WHERE leg IN (SELECT leg FROM flights WHERE ends_at < ?)").bind(old),
    ctx.db.prepare("DELETE FROM follows WHERE leg IN (SELECT leg FROM flights WHERE ends_at < ?)").bind(old),
    ctx.db.prepare("DELETE FROM flights WHERE ends_at < ?").bind(old),
    ctx.db.prepare("DELETE FROM searches WHERE good_until < ? AND busy_until < ?").bind(old, old),
    ctx.db.prepare("DELETE FROM outbox WHERE created_at < ?").bind(now - DAY),
    ctx.db.prepare("DELETE FROM events WHERE seen_at < ?").bind(old),
    ctx.db.prepare("DELETE FROM usage WHERE until < ?").bind(now - DAY),
    ctx.db.prepare("DELETE FROM boards WHERE fetched_at < ?").bind(now - DAY),
    ctx.db.prepare("DELETE FROM tokens WHERE until < ?").bind(now),
    ctx.db.prepare("DELETE FROM installs WHERE seen_at < ? AND id NOT IN (SELECT install FROM follows)").bind(now - 400 * DAY),
    ctx.db.prepare("DELETE FROM buyers WHERE expires_at < ? AND id NOT IN (SELECT buyer FROM installs WHERE buyer IS NOT NULL)").bind(now - 400 * DAY),
  ]);
}
