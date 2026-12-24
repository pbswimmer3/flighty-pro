import { randomID } from "./bytes.js";
import { MINUTE } from "./config.js";
import { Refusal } from "./http.js";

/** Longer than everything inside can take, with every answer as late as we let it be. */
const LEASE = MINUTE;
/** Few, because each try is a question to the database. 12 seconds in all. */
const WAITS = [150, 300, 600, 1_200, 2_000, 2_500, 2_500, 2_500];

/** For a statement that may only count while the lock is still ours. */
export const HOLDS = "EXISTS (SELECT 1 FROM locks WHERE name = ? AND holder = ?)";

/**
 * Does one thing at a time under this name, on however many machines the
 * server runs. Whoever comes meanwhile waits, and is sent away in the end.
 */
export async function alone(ctx, name, work) {
  const holder = randomID();
  for (let i = 0; ; i++) {
    const now = ctx.now();
    const mine = await ctx.db.prepare(
      `INSERT INTO locks (name, holder, until) VALUES (?, ?, ?)
       ON CONFLICT (name) DO UPDATE SET holder = excluded.holder, until = excluded.until WHERE until <= ?`).bind(name, holder, now + LEASE, now).run();
    if (mine.meta.changes) break;
    if (i === WAITS.length) throw new Refusal(503, "busy", { retryAfter: 5 });
    await ctx.sleep(WAITS[i]);
  }
  try { return await work(holder); }
  finally { await ctx.db.prepare("DELETE FROM locks WHERE name = ? AND holder = ?").bind(name, holder).run(); }
}
