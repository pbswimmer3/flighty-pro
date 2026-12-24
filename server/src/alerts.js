import { changesBetween, GROUP, URGENT } from "./changes.js";
import { MINUTE } from "./config.js";
import { isOver, endsAt } from "./snapshot.js";

/** Writes down an alert for everyone who follows the leg and wants this kind. */
export async function queueAlerts(ctx, old, now, id) {
  if (ctx.now() > endsAt(now) || (isOver(old) && isOver(now) && old.status === now.status && old.arr.belt === now.arr.belt)) return [];
  if (!changesBetween(old, now).length) return [];
  const { results } = await ctx.db.prepare(
    `SELECT f.install, f.flight, i.push_prefs FROM follows f JOIN installs i ON i.id = f.install
     WHERE f.leg = ? AND i.push_token IS NOT NULL`).bind(now.leg).all();
  // Worded twice at most, and written in one go, however many follow it.
  const words = new Map();
  const wording = (is24h) => words.get(is24h) ?? words.set(is24h, changesBetween(old, now, { is24h })).get(is24h);
  const waiting = [];
  for (const { install, flight, push_prefs: stored } of results) {
    const prefs = JSON.parse(stored || "{}");
    const wanted = wording(prefs.is24h === true).filter((change) => !(prefs.off ?? []).includes(GROUP[change.kind]));
    wanted.forEach((change, i) => waiting.push([`${id} ${install} ${i}`, install, JSON.stringify({ ...change, flight })]));
  }
  if (!waiting.length) return [];
  return [ctx.db.prepare(
    `INSERT OR IGNORE INTO outbox (id, install, message, created_at)
     SELECT json_extract(value, '$[0]'), json_extract(value, '$[1]'), json_extract(value, '$[2]'), ? FROM json_each(?)`)
    .bind(ctx.now(), JSON.stringify(waiting))];
}

export function payload({ title, body, kind, flight }) {
  return {
    aps: {
      alert: { title, body },
      sound: "default",
      // One thread per flight, and how the app knows which one was tapped.
      "thread-id": flight,
      "interruption-level": URGENT.has(kind) ? "time-sensitive" : "active",
      // Wakes the app for a moment, so widgets and the Live Activity follow.
      "content-available": 1,
    },
  };
}

const TOO_OLD = 30 * MINUTE;
/** A Worker can wait for this many answers at a time. */
const AT_ONCE = 6;

/** Sends what is waiting. What fails is tried again by the timer, for half an hour. */
export async function deliver(ctx) {
  const now = ctx.now();
  const { results } = await ctx.db.prepare(
    `SELECT o.id, o.install, o.message, i.push_token, i.push_env FROM outbox o JOIN installs i ON i.id = o.install
     WHERE o.sent_at IS NULL AND o.tries < 5 AND o.created_at > ? AND i.push_token IS NOT NULL ORDER BY o.created_at LIMIT ?`)
    .bind(now - TOO_OLD, Math.max(Math.min(ctx.fetchesLeft(), 48), 0)).all();
  for (let i = 0; i < results.length; i += AT_ONCE) {
    const some = results.slice(i, i + AT_ONCE);
    // Claimed before they are sent: twice is worse than a rare miss.
    const { results: claimed } = await ctx.db.prepare(
      `UPDATE outbox SET sent_at = ?, tries = tries + 1 WHERE sent_at IS NULL AND id IN (SELECT value FROM json_each(?)) RETURNING id`)
      .bind(now, JSON.stringify(some.map((row) => row.id))).all();
    const mine = new Set(claimed.map((row) => row.id));
    const failed = [], gone = [];
    await Promise.all(some.filter((row) => mine.has(row.id)).map(async (row) => {
      const message = JSON.parse(row.message);
      const result = await ctx.push.send({
        token: row.push_token, env: row.push_env, payload: payload(message),
        collapse: `${message.flight}.${message.kind}`.slice(0, 64), expires: now + TOO_OLD,
      }).catch(() => "failed");
      if (result === "failed") failed.push(row.id);
      if (result === "gone") gone.push(row.push_token);
      ctx.log("alert", { kind: message.kind, status: result });
    }));
    if (failed.length) await ctx.db.prepare("UPDATE outbox SET sent_at = NULL WHERE id IN (SELECT value FROM json_each(?))").bind(JSON.stringify(failed)).run();
    if (gone.length) await ctx.db.prepare("UPDATE installs SET push_token = NULL WHERE push_token IN (SELECT value FROM json_each(?))").bind(JSON.stringify(gone)).run();
  }
}
