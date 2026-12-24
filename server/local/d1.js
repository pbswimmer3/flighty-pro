import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";

// Node's own SQLite behind the few D1 calls the server uses.

export function localD1(path = ":memory:") {
  const db = new DatabaseSync(path);
  const hasTables = db.prepare("SELECT 1 FROM sqlite_master WHERE name = 'installs'").get();
  if (!hasTables) db.exec(readFileSync(new URL("../migrations/0001_live.sql", import.meta.url), "utf8"));

  const prepare = (sql, values = []) => ({
    bind: (...bound) => prepare(sql, bound),
    first: async () => db.prepare(sql).get(...values) ?? null,
    all: async () => ({ results: db.prepare(sql).all(...values) }),
    run: async () => runNow(sql, values),
    sql, values,
  });
  const runNow = (sql, values) => ({ meta: { changes: Number(db.prepare(sql).run(...values).changes) } });
  return {
    prepare,
    /** For the stand-in of Cloudflare's own tool. */
    query: (sql) => db.prepare(sql).all(),
    /** D1 runs a batch as one transaction. */
    async batch(statements) {
      db.exec("BEGIN");
      try {
        const done = statements.map(({ sql, values }) => runNow(sql, values));
        db.exec("COMMIT");
        return done;
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    },
  };
}

/** What `node deploy.js paid on` and `off` write into the real database. */
export function allow(db, { plan, ...switches }) {
  for (const [name, value] of Object.entries({ ...switches, ...(plan && { plan: JSON.stringify(plan) }) })) {
    db.prepare("INSERT INTO switches (name, value) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET value = excluded.value").bind(name, value).run();
  }
}
