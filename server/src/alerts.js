import { changesBetween, GROUP, URGENT } from "./changes.js";
import { MINUTE } from "./config.js";
import { answer, isOver, endsAt } from "./snapshot.js";

/** An alert for everyone who follows the leg and wants this kind: [id, install, message]. */
export async function alertsFor(ctx, old, now, id) {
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
    wanted.forEach((change, i) => waiting.push([`${id} ${install} ${i}`, install, JSON.stringify({ ...change, flight, leg: now.leg })]));
  }
  return waiting;
}

/** Apple refuses more than 4096 bytes. A flight takes about 800 of them. */
const MOST = 3500;

/**
 * @param news the flight as the app would read it from us now. With it, the app's
 *   extension brings the widget and the planned alerts in line before the alert
 *   is shown. iOS runs that for every alert; the app itself it may start minutes
 *   later, or never.
 */
export function payload({ title, body, kind, flight }, news = null) {
  const message = {
    aps: {
      alert: { title, body },
      sound: "default",
      // One thread per flight, and how the app knows which one was tapped.
      "thread-id": flight,
      "interruption-level": URGENT.has(kind) ? "time-sensitive" : "active",
      // Asks iOS to start the app as well, for the Live Activity.
      "content-available": 1,
    },
  };
  if (!news) return message;
  const whole = { aps: { ...message.aps, "mutable-content": 1 }, news };
  // The alert matters more than what comes with it.
  return new TextEncoder().encode(JSON.stringify(whole)).length <= MOST ? whole : message;
}

/** The newest that is known, which can be newer than the alert. */
const newsIn = (data) => (data ? answer(JSON.parse(data), { live: true }) : null);

const TOO_OLD = 30 * MINUTE;
/** A Worker can wait for this many answers at a time. */
const AT_ONCE = 6;
/** Claimed together. If the server stops half-way, these are the ones that are missed. */
const CLAIM = 12;

/** Sends what is waiting. What fails is tried again by the timer, for half an hour. */
export async function deliver(ctx) {
  const begun = ctx.now();
  while (ctx.queriesLeft() >= 2 && ctx.fetchesLeft() > 0) {
    const now = ctx.now();
    // Claimed before they are sent: twice is worse than a rare miss. One that
    // fails in this run waits for the next.
    const { results } = await ctx.db.prepare(
      `UPDATE outbox SET sent_at = ?, tries = tries + 1 WHERE id IN (
         SELECT o.id FROM outbox o JOIN installs i ON i.id = o.install
         WHERE o.sent_at IS NULL AND o.tries < 5 AND o.created_at > ? AND o.tried_at < ? AND i.push_token IS NOT NULL ORDER BY o.created_at LIMIT ?)
       RETURNING id, message, (SELECT push_token FROM installs WHERE id = install) AS token, (SELECT push_env FROM installs WHERE id = install) AS env,
         (SELECT data FROM flights WHERE leg = json_extract(message, '$.leg')) AS data`)
      .bind(now, now - TOO_OLD, begun, Math.min(ctx.fetchesLeft(), CLAIM)).all();
    if (!results.length) return;
    const failed = [], gone = [];
    for (let i = 0; i < results.length; i += AT_ONCE) {
      await Promise.all(results.slice(i, i + AT_ONCE).map(async ({ id, message: text, token, env, data }) => {
        const message = JSON.parse(text);
        const result = await ctx.push.send({
          token, env, payload: payload(message, newsIn(data)), collapse: `${message.flight}.${message.kind}`.slice(0, 64), expires: now + TOO_OLD,
        }).catch(() => "failed");
        if (result === "failed") failed.push(id);
        if (result === "gone") gone.push(token);
        ctx.log("alert", { kind: message.kind, status: result });
      }));
    }
    if (failed.length || gone.length) await ctx.db.batch([
      ctx.db.prepare("UPDATE outbox SET sent_at = NULL, tried_at = ? WHERE id IN (SELECT value FROM json_each(?))").bind(now, JSON.stringify(failed)),
      ctx.db.prepare("UPDATE installs SET push_token = NULL WHERE push_token IN (SELECT value FROM json_each(?))").bind(JSON.stringify(gone)),
    ]);
  }
}
