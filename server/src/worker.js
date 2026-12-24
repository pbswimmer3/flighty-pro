import { APPLE_ROOT } from "./apple/jws.js";
import { deviceCheck } from "./apple/devicecheck.js";
import { applePush } from "./apple/push.js";
import { appleTokens } from "./apple/token.js";
import { deliver } from "./alerts.js";
import { handle } from "./app.js";
import { config } from "./config.js";
import { logger } from "./log.js";
import { avinor } from "./sources/avinor.js";
import { flightByte } from "./sources/flightbyte.js";
import { tick } from "./timer.js";

// The Cloudflare Worker. local/serve.js runs the same thing on a Mac, passing
// its own database and stand-ins for everything outside.

export function context(env, { db = env.DB, fetch = globalThis.fetch.bind(globalThis), now = Date.now, later = () => {}, log = logger(),
  fetchesLeft = () => Infinity, ...instead } = {}) {
  if (!env.SESSION_SECRET || env.SESSION_SECRET.length < 32) throw new Error("SESSION_SECRET is missing or too short");
  const cfg = config(env);
  const shared = { db, now, teamID: env.APPLE_TEAM_ID };
  const ctx = {
    cfg, db, fetch, now, log, later, fetchesLeft,
    secrets: { session: env.SESSION_SECRET, check: env.CHECK_SECRET },
    appleRoot: APPLE_ROOT,
    sleep: (ms) => new Promise((done) => setTimeout(done, ms)),
    paid: flightByte({ key: env.FLIGHTBYTE_KEY, webhookSecret: env.FLIGHTBYTE_WEBHOOK_SECRET, fetch }),
    free: [avinor],
    deviceCheck: deviceCheck({
      token: appleTokens({ ...shared, keyID: env.DEVICECHECK_KEY_ID, key: env.DEVICECHECK_KEY }), fetch, now,
      development: env.DEVICECHECK_DEVELOPMENT === "1" }),
    push: applePush({ token: appleTokens({ ...shared, keyID: env.APNS_KEY_ID, key: env.APNS_KEY }), topic: cfg.bundleID, fetch }),
    ...instead,
  };
  ctx.deliver = () => deliver(ctx);
  return ctx;
}

/** For one request, or one run of the timer. */
function begin(env, execution) {
  // A free Worker may ask others 50 times in one go.
  let left = 48;
  return context(env, {
    later: (work) => execution.waitUntil(work), fetchesLeft: () => left,
    fetch: (request) => { left -= 1; return fetch(request); },
  });
}

export default {
  fetch(request, env, execution) {
    const work = handle(request, begin(env, execution));
    // A phone that hangs up must not stop a follow half-way, counted but not made.
    execution.waitUntil(work);
    return work;
  },
  scheduled: (event, env, execution) => execution.waitUntil(tick(begin(env, execution))),
};
