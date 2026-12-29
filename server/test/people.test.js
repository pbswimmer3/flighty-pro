import assert from "node:assert/strict";
import test, { before } from "node:test";
import { pretendFlight } from "../local/pretend.js";
import { deviceCheck } from "../src/apple/devicecheck.js";
import { applePush } from "../src/apple/push.js";
import { verifyAppleJWS } from "../src/apple/jws.js";
import { appleTokens } from "../src/apple/token.js";
import { localD1 } from "../local/d1.js";
import { tick } from "../src/timer.js";
import { DAY, HOUR, NOW, pretendApple, world } from "./helpers.js";

const PRODUCT = "com.personal.flightdeck.live.yearly";
const flight = (n = 0, departs = NOW + 5 * HOUR) => pretendFlight({ number: String(100 + n), departs, at: NOW });
const four = [0, 1, 2, 3].map((n) => flight(n));

// The certificates are made seconds before they are used, so an earlier
// message is one signed less far ahead, not one from before they existed.
const LATER = (seconds) => Date.now() + seconds * 1000;

let apple;
before(async () => { apple = await pretendApple(); });
const buy = (extra = {}) => apple.sign({
  bundleId: "com.personal.flightdeck", productId: PRODUCT, environment: "Production", originalTransactionId: "1000", transactionId: "1000",
  purchaseDate: NOW - DAY, expiresDate: NOW + 100 * DAY, signedDate: LATER(10), ...extra });
const signs = () => appleTokens({ db: localD1(), now: () => NOW, teamID: "TEAM", keyID: "KEY", key: apple.p8 });
const shop = (options = {}) => world({ flights: four, appleRoot: apple.root, ...options });

// MARK: Free flights

test("two free flights, and the third is refused", async () => {
  const w = shop();
  const who = await w.join("phone");
  const left = async () => (await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left;
  assert.equal(await left(), 2);
  assert.equal((await w.follow(who, four[0])).body.kind, "free");
  assert.equal(await left(), 1);
  assert.equal((await w.follow(who, four[0])).status, 200, "the same one again isn't another");
  assert.equal(await left(), 1);
  assert.equal((await w.follow(who, four[1])).status, 200);
  const refused = await w.follow(who, four[2]);
  assert.deepEqual([refused.status, refused.body.error.code], [402, "trial_used"]);
  assert.equal((await w.look(who, four[1])).body[0].live, true, "the two it has go on");
});

test("deleting the app doesn't bring free flights back", async () => {
  const w = shop();
  const who = await w.join("phone");
  await w.follow(who, four[0]);
  await w.follow(who, four[1]);
  const again = await w.join("phone");
  assert.notEqual(again.pass, who.pass);
  assert.equal((await w.call("GET", "/v1/status", { pass: again.pass })).body.free.left, 0);
  assert.equal((await w.follow(again, four[2])).status, 402);
  assert.equal((await w.follow(await w.join("another phone"), four[2])).status, 200);
});

test("two taps at once can't take one free flight twice", async () => {
  const w = shop();
  const who = await w.join("phone");
  await w.follow(who, four[0]);
  const both = await Promise.all([w.follow(who, four[1]), w.follow(who, four[2])]);
  assert.equal(both.filter((r) => r.status === 200).length, 1);
  assert.equal(w.device.bits.get("phone"), 2);
});

test("two taps on the same flight take one free flight, also when the first is slow", async () => {
  const w = shop();
  const who = await w.join("phone");
  const both = await Promise.all([w.follow(who, four[0]), w.follow(who, four[0]), w.follow(who, four[0])]);
  assert.deepEqual(both.map((r) => r.status), [200, 200, 200]);
  assert.equal(new Set(both.map((r) => r.body.id)).size, 1);
  assert.equal(w.device.bits.get("phone"), 1);
});

test("stopping a flight and following it again is still one free flight", async () => {
  const w = shop();
  const who = await w.join("phone");
  for (let i = 0; i < 3; i++) {
    const { body } = await w.follow(who, four[0]);
    await w.call("DELETE", `/v1/follows/${body.id}`, { pass: who.pass });
  }
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 1);
  assert.equal((await w.follow(who, four[1])).status, 200);
  assert.equal((await w.follow(who, four[0])).status, 200, "still the first one");
  assert.equal((await w.follow(who, four[2])).status, 402);
  assert.equal(w.source.follows.size, 2);
});

test("being refused doesn't use up the day's follows, and says why each time", async () => {
  const w = shop({ env: { FOLLOWS_PER_PERSON: "3" } });
  const who = await w.join("phone");
  await w.follow(who, four[0]);
  await w.follow(who, four[1]);
  for (let i = 0; i < 5; i++) assert.equal((await w.follow(who, four[2])).body.error.code, "trial_used");
});

test("Apple being away in the middle takes nothing", async () => {
  const w = shop();
  const who = await w.join("phone");
  w.device.isDown = true;
  assert.equal((await w.follow(who, four[0])).body.error.code, "apple_down");
  w.device.isDown = false;
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 2);
  assert.equal((await w.follow(who, four[0])).status, 200);
  assert.equal(w.device.bits.get("phone"), 1);
});

test("a flight that couldn't be followed costs nothing", async () => {
  const w = shop();
  const who = await w.join("phone");
  await w.look(who, four[0]);
  w.source.refuse = 402;
  assert.equal((await w.follow(who, four[0])).status, 503);
  w.source.refuse = null;
  w.now += 7 * HOUR;
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 2);
});

test("a flight weeks ahead waits, starts two days before, and is given back if dropped first", async () => {
  const far = flight(9, NOW + 20 * DAY);
  const w = shop({ flights: [far] });
  const who = await w.join("phone");
  const times = { departure: new Date(NOW + 20 * DAY).toISOString(), arrival: new Date(NOW + 20 * DAY + 8 * HOUR).toISOString() };
  const waiting = await w.follow(who, far, times);
  assert.deepEqual([waiting.status, waiting.body.state, waiting.body.flight], [200, "waiting", null]);
  assert.equal(w.source.lookups, 0);
  assert.equal((await w.look(who, far)).body.error.code, "out_of_reach", "the app goes on with its own data");
  await tick(w.ctx);
  assert.equal(w.source.lookups + w.source.follows.size, 0);

  w.now = NOW + 18 * DAY + HOUR;
  await tick(w.ctx);
  assert.deepEqual([w.source.lookups, w.source.follows.size], [1, 1]);
  const pass = (await w.call("POST", "/v1/session", { body: { device: "phone", pass: who.pass } })).body.pass;
  assert.equal((await w.call("GET", "/v1/status", { pass })).body.follows[0].state, "live");

  const w2 = shop({ flights: [far] });
  const other = await w2.join("phone");
  const { body } = await w2.follow(other, far, times);
  await w2.call("DELETE", `/v1/follows/${body.id}`, { pass: other.pass });
  assert.equal((await w2.call("GET", "/v1/status", { pass: other.pass })).body.free.left, 2);
});

test("an old pass keeps the same person", async () => {
  const w = shop();
  const who = await w.join("phone");
  await w.follow(who, four[0]);
  w.now += 8 * DAY;
  assert.equal((await w.look(who, four[0])).status, 401);
  const { body } = await w.call("POST", "/v1/session", { body: { device: "phone", pass: who.pass } });
  assert.equal(body.pass.split(".")[1], who.pass.split(".")[1]);
});

// MARK: The subscription

test("a subscriber follows more than two, and no free flight is taken", async () => {
  const w = shop();
  const who = await w.join("phone", { purchase: await buy() });
  for (const f of four) assert.equal((await w.follow(who, f)).body.kind, "paid");
  assert.equal(w.device.bits.get("phone"), undefined);
  const { body } = await w.call("GET", "/v1/status", { pass: who.pass });
  assert.equal(body.subscription.active, true);
  assert.equal(body.free.left, 2);
});

test("a subscriber with two iPhones has one set of limits, and one flight on both counts once", async () => {
  const w = shop({ env: { OPEN_FOLLOWS: "2", FOLLOWS_PER_PERSON: "2" } });
  const purchase = await buy();
  const [a, b] = [await w.join("one", { purchase }), await w.join("two", { purchase })];
  for (const phone of [a, b]) for (const f of [four[0], four[1]]) assert.equal((await w.follow(phone, f)).status, 200);
  assert.equal((await w.follow(b, four[2])).body.error.code, "too_many");
  assert.equal(w.source.follows.size, 2);
});

test("someone who has paid gets in while Apple's count of free flights is away", async () => {
  const w = shop();
  w.device.isDown = true;
  const { status, body } = await w.call("POST", "/v1/session", { body: { device: "phone", purchase: await buy() } });
  assert.equal(status, 200);
  assert.equal((await w.follow({ pass: body.pass, device: "phone" }, four[0])).body.kind, "paid");
});

test("purchases that aren't Apple's, aren't ours, or are only tests don't count", async () => {
  const w = shop();
  const good = await buy();
  const [head, , signature] = good.split(".");
  const forged = `${head}.${Buffer.from(JSON.stringify({ productId: PRODUCT, bundleId: "com.personal.flightdeck", environment: "Production", expiresDate: NOW + DAY })).toString("base64url")}.${signature}`;
  const someoneElse = await pretendApple();
  const cases = {
    forged, "another root": await someoneElse.sign({ bundleId: "com.personal.flightdeck", productId: PRODUCT, environment: "Production", originalTransactionId: "1", expiresDate: NOW + DAY, signedDate: Date.now() }),
    "swapped root": await apple.sign({ productId: PRODUCT }, [apple.chain[0], apple.chain[1], someoneElse.chain[2]]),
    "short chain": await apple.sign({ productId: PRODUCT }, [apple.chain[0]]),
    "another app": await buy({ bundleId: "com.example.other" }), "Plus": await buy({ productId: "com.personal.flightdeck.plus" }),
    "a sandbox purchase": await buy({ environment: "Sandbox" }), "an Xcode purchase": await buy({ environment: "Xcode" }), nonsense: "a.b.c",
  };
  for (const [name, purchase] of Object.entries(cases)) {
    const who = await w.join("phone", { purchase });
    assert.ok(who.pass, `${name}: still gets in as an ordinary person`);
    assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.subscription, null, name);
    assert.equal((await w.call("POST", "/v1/session", { body: { purchase } })).status, 401, name);
  }
});

test("test servers can accept TestFlight and Xcode purchases", async () => {
  const w = shop({ env: { ALLOW_SANDBOX_PURCHASES: "1", ALLOW_XCODE_PURCHASES: "1" } });
  for (const environment of ["Sandbox", "Xcode"]) {
    const purchase = environment === "Xcode" ? await apple.sign({ bundleId: "com.personal.flightdeck", productId: PRODUCT, environment,
      originalTransactionId: "0", expiresDate: NOW + DAY, signedDate: NOW }, [apple.chain[0]]) : await buy({ environment });
    const { body } = await w.call("POST", "/v1/session", { body: { purchase } });
    assert.equal((await w.call("GET", "/v1/status", { pass: body.pass })).body.subscription.active, true, environment);
  }
});

test("when it ends, flights leaving soon are seen through and later ones go back to the phone", async () => {
  const later = flight(8, NOW + 60 * DAY);
  const w = shop({ flights: [...four, later] });
  const who = await w.join("phone", { purchase: await buy({ expiresDate: NOW + HOUR }) });
  await w.follow(who, four[0]);
  const times = { departure: new Date(NOW + 60 * DAY).toISOString(), arrival: new Date(NOW + 60 * DAY + 8 * HOUR).toISOString() };
  await w.follow(who, later, times);
  w.now += DAY + 2 * HOUR;
  w.source.flights[0] = pretendFlight({ number: "100", departs: NOW + 5 * HOUR, phase: "arrived", belt: "4", at: w.now });
  await tick(w.ctx);
  const { body } = await w.call("GET", "/v1/status", { pass: who.pass });
  assert.equal(body.subscription.active, false);
  assert.equal(body.follows.length, 1, "the one already under way");
  assert.equal((await w.look(who, four[0])).body[0].live, true);
  assert.equal((await w.follow(who, four[1])).body.kind, "free", "a new one is no longer on the subscription");
});

test("after it ends, the free flights are still there, and then nothing is", async () => {
  const w = shop();
  const who = await w.join("phone", { purchase: await buy({ expiresDate: NOW - 2 * DAY }) });
  assert.equal((await w.follow(who, four[0])).body.kind, "free");
  await w.follow(who, four[1]);
  assert.equal((await w.follow(who, four[2])).body.error.code, "trial_used");
});

test("a refund ends it at once, and an older message can't undo that", async () => {
  const w = shop();
  const who = await w.join("phone", { purchase: await buy({ signedDate: LATER(10) }) });
  assert.equal((await w.follow(who, four[0])).body.kind, "paid");
  const notice = async (transaction, notificationType) => w.call("POST", "/v1/webhooks/apple", { body: { signedPayload: await apple.sign({
    notificationType, signedDate: LATER(20), data: { bundleId: "com.personal.flightdeck", environment: "Production", signedTransactionInfo: await buy(transaction) } }) } });
  assert.equal((await notice({ revocationDate: NOW, signedDate: LATER(20) }, "REFUND")).status, 200);
  await tick(w.ctx);
  await w.settle();
  assert.equal(w.source.running, 0);
  await notice({ signedDate: LATER(5) }, "DID_RENEW");
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.subscription.active, false);
  const { status } = await w.call("POST", "/v1/webhooks/apple", { body: { signedPayload: "a.b.c" } });
  assert.equal(status, 401);
});

test("a renewal keeps it going", async () => {
  const w = shop();
  const who = await w.join("phone", { purchase: await buy({ expiresDate: NOW + HOUR, signedDate: LATER(5) }) });
  w.now += 3 * DAY;
  const { body } = await w.call("POST", "/v1/session", { body: { device: "phone", pass: who.pass, purchase: await buy({ expiresDate: NOW + 365 * DAY }) } });
  assert.equal((await w.call("GET", "/v1/status", { pass: body.pass })).body.subscription.active, true);
});

// MARK: Apple's own services, as far as they can be tried without them

test("the certificate check accepts the right chain", async () => {
  assert.equal((await verifyAppleJWS(await buy(), { root: apple.root })).productId, PRODUCT);
  await assert.rejects(async () => verifyAppleJWS(await buy(), {}), /wrong root/);
  await assert.rejects(async () => verifyAppleJWS(await buy({ signedDate: Date.UTC(2015, 1, 1) }), { root: apple.root }), /out of date/);
});

test("DeviceCheck: the requests, the two bits and an iPhone nobody has seen", async () => {
  const asked = [];
  let answer = "Failed to find bit state";
  const check = deviceCheck({ token: signs(), now: () => NOW, fetch: async (request) => {
    asked.push([request.url, await request.json(), request.headers.get("authorization")]);
    return new Response(answer);
  } });
  assert.equal(await check.used("token"), 0);
  answer = JSON.stringify({ bit0: false, bit1: true, last_update_time: "2027-01" });
  assert.equal(await check.used("token"), 2);
  await check.setUsed("token", 1);
  assert.equal(asked[0][0], "https://api.devicecheck.apple.com/v1/query_two_bits");
  assert.equal(asked[2][0], "https://api.devicecheck.apple.com/v1/update_two_bits");
  assert.deepEqual([asked[2][1].bit0, asked[2][1].bit1, asked[2][1].device_token, asked[2][1].timestamp], [true, false, "token", NOW]);
  const [head, body] = asked[0][2].split(" ")[1].split(".").map((p) => { try { return JSON.parse(Buffer.from(p, "base64url")); } catch { return null; } });
  assert.deepEqual([head, body], [{ alg: "ES256", kid: "KEY" }, { iss: "TEAM", iat: NOW / 1000 }]);
});

test("DeviceCheck: a build started from Xcode is counted at Apple's other address", async () => {
  const asked = [];
  let knows = "development";
  const check = () => deviceCheck({ token: signs(), now: () => NOW, fetch: async (request) => {
    asked.push(new URL(request.url).host + new URL(request.url).pathname);
    return request.url.includes(knows) ? new Response("{}") : new Response("Bad Device Token", { status: 400 });
  } });
  const one = check();
  assert.equal(await one.used("token"), 0);
  await one.setUsed("token", 1);
  assert.deepEqual(asked, ["api.devicecheck.apple.com/v1/query_two_bits", "api.development.devicecheck.apple.com/v1/query_two_bits",
    "api.development.devicecheck.apple.com/v1/update_two_bits"]);
  knows = "nobody";
  await assert.rejects(check().used("token"), /not_a_device/);
});

test("one token for Apple, shared by every request for 40 minutes", async () => {
  const db = localD1();
  let now = NOW;
  const server = () => appleTokens({ db, now: () => now, teamID: "TEAM", keyID: "KEY", key: apple.p8 });
  const first = await server().get();
  assert.equal(await server().get(), first, "another request, maybe on another machine");
  now += 41 * 60_000;
  const second = await server().get();
  assert.notEqual(second, first);
  await server().drop();
  assert.notEqual(await server().get(), second);
  assert.equal(appleTokens({ db }).isReady, false);
});

test("without a key for Apple, nothing is asked and nobody is let in free", async () => {
  const check = deviceCheck({ token: appleTokens({ db: localD1(), now: () => NOW }), now: () => NOW, fetch: () => assert.fail("asked") });
  await assert.rejects(check.used("token"), /not set up/);
  assert.equal(await check.check(), "not set");
});

test("push: headers, a dead address and a failure", async () => {
  let request, status = 200, reason;
  const push = applePush({ token: signs(), topic: "com.personal.flightdeck",
    fetch: async (r) => { request = r; return new Response(status === 200 ? null : JSON.stringify({ reason }), { status }); } });
  const send = (env) => push.send({ token: "ab", env, payload: { aps: {} }, collapse: "x", expires: NOW + 1000 });
  assert.equal(await send("production"), "sent");
  assert.equal(request.url, "https://api.push.apple.com/3/device/ab");
  assert.equal(request.headers.get("apns-topic"), "com.personal.flightdeck");
  assert.equal(request.headers.get("apns-push-type"), "alert");
  [status, reason] = [410, "Unregistered"];
  assert.equal(await send("development"), "gone");
  assert.equal(request.url, "https://api.sandbox.push.apple.com/3/device/ab");
  [status, reason] = [400, "BadDeviceToken"];
  assert.equal(await send("production"), "gone");
  assert.equal(await push.check("production"), "ok", "a made-up address, and Apple took the key");
  [status, reason] = [503, "ServiceUnavailable"];
  assert.equal(await send("production"), "failed");
  [status, reason] = [403, "InvalidProviderToken"];
  assert.equal(await push.check("production"), "key refused: InvalidProviderToken");
});
