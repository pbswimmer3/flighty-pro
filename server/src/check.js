import { same } from "./bytes.js";
import { Refusal } from "./http.js";
import { money, serviceState, usedByAll } from "./usage.js";

/**
 * POST /v1/check, for `node deploy.js check`: does everything outside answer,
 * and do they take our keys? Costs nothing, names nobody, and shows no key.
 */
export async function check(ctx, request) {
  const secret = ctx.secrets.check;
  if (!secret || secret.length < 32 || !same((request.headers.get("authorization") ?? "").replace(/^Bearer /, ""), secret)) throw new Refusal(404, "no_such_route");
  const ran = await ctx.db.prepare("SELECT until FROM switches WHERE name = 'timer'").first();
  const now = await money(ctx);
  const used = await usedByAll(ctx, now.month);
  const [deviceCheck, pushLive, pushTest, flightByte] = await Promise.all([
    ctx.deviceCheck.check(), ctx.push.check("production"), ctx.push.check("development"), ctx.paid.check(),
  ]);
  return {
    publicURL: now.address, paidCalls: now.isAllowed, plan: now.plan.name, service: await serviceState(ctx, now),
    timerMinutesAgo: ran ? Math.round((ctx.now() - ran.until) / 60_000) : null,
    deviceCheck, pushLive, pushTest, flightByte,
    // Nothing on the real server may let the Simulator in.
    testDoors: [ctx.cfg.allowSimulator && "ALLOW_SIMULATOR", ctx.cfg.allowXcodePurchases && "ALLOW_XCODE_PURCHASES"].filter(Boolean),
    testPurchases: ctx.cfg.allowSandboxPurchases,
    month: { from: now.month.name.slice(5), follows: [used.follow, now.plan.follows], lookups: [used.lookup, now.plan.lookups + now.plan.perFlight * used.follow],
      searches: [used.search, now.plan.lookups + used.follow], guests: [used.guest, now.plan.guests + used.follow] },
    flightsPerBuyer: ctx.cfg.flightsPerBuyer,
  };
}
