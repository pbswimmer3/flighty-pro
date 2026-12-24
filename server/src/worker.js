import { APPLE_ROOT } from "./apple/jws.js";
import { deviceCheck } from "./apple/devicecheck.js";
import { applePush } from "./apple/push.js";
import { deliver } from "./alerts.js";
import { handle } from "./app.js";
import { config } from "./config.js";
import { logger } from "./log.js";
import { avinor } from "./sources/avinor.js";
import { flightByte } from "./sources/flightbyte.js";
import { tick } from "./timer.js";

// The Cloudflare Worker. local/serve.js runs the same thing on a Mac, passing
// its own database and stand-ins for everything outside.

export function context(env, { db = env.DB, fetch = globalThis.fetch.bind(globalThis), now = Date.now, later = () => {}, log = logger(), ...instead } = {}) {
  if (!env.SESSION_SECRET || env.SESSION_SECRET.length < 32) throw new Error("SESSION_SECRET is missing or too short");
  const cfg = config(env);
  const ctx = {
    cfg, db, fetch, now, log,
    secrets: { session: env.SESSION_SECRET },
    appleRoot: APPLE_ROOT,
    sleep: (ms) => new Promise((done) => setTimeout(done, ms)),
    later,
    paid: flightByte({ key: env.FLIGHTBYTE_KEY, webhookSecret: env.FLIGHTBYTE_WEBHOOK_SECRET, fetch }),
    free: [avinor],
    deviceCheck: deviceCheck({
      teamID: env.APPLE_TEAM_ID, keyID: env.DEVICECHECK_KEY_ID, key: env.DEVICECHECK_KEY, fetch, now,
      development: env.DEVICECHECK_DEVELOPMENT === "1" }),
    push: applePush({ teamID: env.APPLE_TEAM_ID, keyID: env.APNS_KEY_ID, key: env.APNS_KEY, topic: cfg.bundleID, fetch, now }),
    ...instead,
  };
  ctx.deliver = () => deliver(ctx);
  return ctx;
}

export default {
  fetch: (request, env, execution) => handle(request, context(env, { later: (work) => execution.waitUntil(work) })),
  scheduled: (event, env, execution) => execution.waitUntil(tick(context(env, { later: (work) => execution.waitUntil(work) }))),
};
