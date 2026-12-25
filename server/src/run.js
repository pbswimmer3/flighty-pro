import { deliver } from "./alerts.js";

// Cloudflare limits what one request, or one run of the timer, may ask of the
// database. Its page said 1,000 queries on the free plan on 2026-12-23
// (https://developers.cloudflare.com/d1/platform/limits/); it has said 50
// before. This stays under 50, so either is fine. A batch counts as one.
export const MOST_QUERIES = 50;
/** Apple's tokens are read outside this count. */
const SPARE = 4;

function counted(db) {
  let asked = 0;
  const count = () => { asked += 1; };
  const wrap = (statement) => ({
    statement,
    bind: (...values) => wrap(statement.bind(...values)),
    first: async () => (count(), statement.first()),
    all: async () => (count(), statement.all()),
    run: async () => (count(), statement.run()),
  });
  return {
    prepare: (sql) => wrap(db.prepare(sql)),
    batch: async (statements) => (count(), db.batch(statements.map((one) => one.statement))),
    get asked() { return asked; },
  };
}

/** The same server for one request or one run of the timer, which stops in time. */
export function oneRun(ctx) {
  const db = counted(ctx.db);
  // The tests look here at how close every run came.
  ctx.runs?.push(db);
  const run = { ...ctx, db, queriesLeft: () => MOST_QUERIES - SPARE - db.asked };
  run.deliver = () => deliver(run);
  return run;
}
