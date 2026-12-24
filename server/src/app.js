import { improve, store } from "./flights.js";
import { follow, lookup, parseDay, parseNumber, status, unfollow, drop } from "./follows.js";
import { json, readJSON, Refusal, refusal } from "./http.js";
import { alone, person, readAppleNotice, startSession } from "./people.js";
import { check } from "./check.js";

/** Everything the server does, given its database, sources and clock. */
export async function handle(request, ctx) {
  const started = ctx.now();
  const { pathname, searchParams } = new URL(request.url);
  const [route, response] = await answer(request, ctx, pathname, searchParams);
  // The route's name, never its address: that has a flight number in it.
  ctx.log("request", { kind: route, status: response.status, ms: ctx.now() - started });
  return response;
}

async function answer(request, ctx, path, query) {
  const method = request.method;
  let route = "unknown";
  const is = (wanted, name) => method === wanted && ((route = name), true);
  try {
    let match;
    if (path === "/v1/health" && is("GET", "health")) return [route, json(200, { ok: true })];

    if ((match = path.match(/^\/flights\/number\/([^/]{2,12})\/([^/]{1,12})$/)) && is("GET", "lookup")) {
      const who = await person(ctx, request);
      const asked = { ...parseNumber(decodeURIComponent(match[1])), day: parseDay(match[2]) };
      return [route, json(200, await lookup(ctx, who, asked, { from: query.get("from"), to: query.get("to") }))];
    }
    if (path === "/v1/session" && is("POST", "session")) return [route, json(200, await startSession(ctx, await readJSON(request)))];
    if (path === "/v1/status" && is("GET", "status")) return [route, json(200, await status(ctx, await person(ctx, request)))];
    if (path === "/v1/follows" && is("POST", "follow")) {
      const who = await person(ctx, request);
      return [route, json(200, await follow(ctx, who, await readJSON(request)))];
    }
    if ((match = path.match(/^\/v1\/follows\/([0-9a-f]{32})$/)) && is("DELETE", "unfollow")) {
      await unfollow(ctx, await person(ctx, request), match[1]);
      return [route, json(204, null)];
    }
    if (path === "/v1/push" && is("PUT", "push")) {
      return [route, json(200, { on: await setPush(ctx, await person(ctx, request), await readJSON(request)) })];
    }
    if (path === "/v1/me" && is("DELETE", "forget")) {
      const who = await person(ctx, request);
      await alone(ctx, who, () => forgetPerson(ctx, who));
      return [route, json(204, null)];
    }
    if (path === "/v1/check" && is("POST", "check")) return [route, json(200, await check(ctx, request))];

    if (path === "/v1/webhooks/flights" && is("POST", "flight_webhook")) return [route, await flightWebhook(ctx, request)];
    if (path === "/v1/webhooks/apple" && is("POST", "apple_webhook")) {
      await readAppleNotice(ctx, await readJSON(request, 65_536));
      return [route, json(200, { ok: true })];
    }
    return [route, json(404, { error: { code: "no_such_route" } })];
  } catch (error) {
    if (error instanceof Refusal) return [route, refusal(error)];
    ctx.log("bug", { kind: route, reason: error.name });
    return [route, json(500, { error: { code: "failed" } })];
  }
}

/**
 * Where to send alerts, and which. An empty token turns them off.
 * @returns whether alerts will come, so the app knows to keep quiet itself
 */
async function setPush(ctx, who, { token, env, off, is24h }) {
  const isToken = typeof token === "string" && (/^[0-9a-f]{32,200}$/i.test(token) || (ctx.cfg.allowSimulator && /^simulator-[\w-]+$/.test(token)));
  if (token && !isToken) throw new Refusal(400, "bad_request");
  const prefs = JSON.stringify({ off: (Array.isArray(off) ? off : []).filter((g) => /^\w{1,20}$/.test(g)).slice(0, 10), is24h: is24h === true });
  // A restored phone keeps its token and gets a new number here. Only the
  // newest may use it, or every alert would come twice.
  if (token) await ctx.db.prepare("UPDATE installs SET push_token = NULL WHERE push_token = ? AND id != ?").bind(token, who.id).run();
  await ctx.db.prepare("UPDATE installs SET push_token = ?, push_env = ?, push_prefs = ? WHERE id = ?")
    .bind(token || null, env === "development" ? "development" : "production", prefs, who.id).run();
  return Boolean(token) && ctx.push.isReady;
}

/** Deletes all there is about one copy of the app. Apple's two bits stay with Apple. */
async function forgetPerson(ctx, who) {
  const { results } = await ctx.db.prepare("SELECT * FROM follows WHERE install = ?").bind(who.id).all();
  for (const made of results) await drop(ctx, made);
  await ctx.db.batch([
    ctx.db.prepare("DELETE FROM outbox WHERE install = ?").bind(who.id),
    ctx.db.prepare("DELETE FROM usage WHERE who = ?").bind(`i ${who.id}`),
    ctx.db.prepare("DELETE FROM taken WHERE install = ?").bind(who.id),
    ctx.db.prepare("DELETE FROM installs WHERE id = ?").bind(who.id),
  ]);
}

async function flightWebhook(ctx, request) {
  const raw = new Uint8Array(await request.arrayBuffer());
  const news = ctx.paid?.isReady ? await ctx.paid.readWebhook(request.headers, raw, ctx.now()) : null;
  if (!news) return json(401, { error: { code: "bad_signature" } });
  const seen = await ctx.db.prepare("SELECT 1 FROM events WHERE id = ?").bind(news.eventID).first();
  const row = await ctx.db.prepare("SELECT leg FROM flights WHERE upstream_id = ?").bind(news.followID).first();
  // Neither is a fault, and an error would only bring it back again.
  if (seen || !row) return json(200, { ok: true });
  const upstream = news.isLast ? "done" : news.isStopped ? "paused" : null;
  if (news.snapshot) {
    // The leg keeps the name people followed it under, wherever it ends up.
    const snapshot = await improve(ctx, { ...news.snapshot, leg: row.leg });
    await store(ctx, snapshot, { eventID: news.eventID, upstream });
  } else if (upstream) {
    await ctx.db.prepare("UPDATE flights SET upstream_state = ? WHERE leg = ?").bind(upstream, row.leg).run();
  }
  return json(200, { ok: true });
}
