import { appleToken } from "../bytes.js";
import { MINUTE } from "../config.js";

// Apple's push service turns away a server that shows it a new token more than
// once in 20 minutes, and no token may be older than an hour. Every request may
// run on another of Cloudflare's machines, so they share one in the database.

const KEEP = 40 * MINUTE;

export function appleTokens({ db, now, teamID, keyID, key }) {
  const name = `apple ${keyID}`;
  let mine;
  return {
    isReady: Boolean(teamID && keyID && key),
    async get() {
      if (mine?.until > now()) return mine.value;
      mine = await db.prepare("SELECT value, until FROM tokens WHERE name = ?").bind(name).first();
      if (mine?.until > now()) return mine.value;
      mine = { value: await appleToken({ teamID, keyID, key }, now()), until: now() + KEEP };
      await db.prepare("INSERT INTO tokens (name, value, until) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET value = excluded.value, until = excluded.until")
        .bind(name, mine.value, mine.until).run();
      return mine.value;
    },
    /** Apple doesn't take it any more. */
    async drop() {
      mine = undefined;
      await db.prepare("DELETE FROM tokens WHERE name = ?").bind(name).run();
    },
  };
}
