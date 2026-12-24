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
  const statements = [];
  for (const { install, flight, push_prefs: stored } of results) {
    const prefs = JSON.parse(stored || "{}");
    const wanted = changesBetween(old, now, { is24h: prefs.is24h === true }).filter((change) => !(prefs.off ?? []).includes(GROUP[change.kind]));
    wanted.forEach((change, i) => statements.push(ctx.db.prepare(
      "INSERT OR IGNORE INTO outbox (id, install, message, created_at) VALUES (?, ?, ?, ?)")
      .bind(`${id} ${install} ${i}`, install, JSON.stringify({ ...change, flight }), ctx.now())));
  }
  return statements;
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

/** Sends what is waiting. What fails is tried again by the timer, for half an hour. */
export async function deliver(ctx, limit = 20) {
  const now = ctx.now();
  const { results } = await ctx.db.prepare(
    `SELECT o.id, o.install, o.message, i.push_token, i.push_env FROM outbox o JOIN installs i ON i.id = o.install
     WHERE o.sent_at IS NULL AND o.tries < 5 AND o.created_at > ? AND i.push_token IS NOT NULL ORDER BY o.created_at LIMIT ?`)
    .bind(now - TOO_OLD, limit).all();
  for (const row of results) {
    // Claimed before it is sent: twice is worse than a rare miss.
    const mine = await ctx.db.prepare("UPDATE outbox SET sent_at = ?, tries = tries + 1 WHERE id = ? AND sent_at IS NULL").bind(now, row.id).run();
    if (!mine.meta.changes) continue;
    const message = JSON.parse(row.message);
    const result = await ctx.push.send({
      token: row.push_token, env: row.push_env, payload: payload(message),
      collapse: `${message.flight}.${message.kind}`.slice(0, 64), expires: now + TOO_OLD,
    }).catch(() => "failed");
    if (result === "failed") await ctx.db.prepare("UPDATE outbox SET sent_at = NULL WHERE id = ?").bind(row.id).run();
    if (result === "gone") await ctx.db.prepare("UPDATE installs SET push_token = NULL WHERE id = ?").bind(row.install).run();
    ctx.log("alert", { kind: message.kind, status: result });
  }
}
