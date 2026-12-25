import assert from "node:assert/strict";
import test, { before } from "node:test";
import { PER_SUBSCRIBER, PLANS, guestsOf } from "../deploy.js";
import { pretendFlight } from "../local/pretend.js";
import { DeviceCheckError } from "../src/apple/devicecheck.js";
import { tick } from "../src/timer.js";
import { DAY, FLIGHT, HOUR, MIN, NOW, pretendApple, world } from "./helpers.js";

// Everything the two independent reviews found, each as it was found: these all
// failed on the server as it was then. The ones about switching paid calls on
// and off are in deploy.test.js.

const ba = (number = 117, extra = {}) => pretendFlight({ code: "BA", number: String(number), departs: NOW + 5 * HOUR, at: NOW, ...extra });
const some = (count, extra) => Array.from({ length: count }, (_, i) => ba(200 + i, extra));
const times = (departs, hours = 8) => ({ departure: new Date(departs).toISOString(), arrival: new Date(departs + hours * HOUR).toISOString() });
const ask = async (w, sql, ...values) => (await w.ctx.db.prepare(sql).bind(...values).all()).results;
const counted = async (w, kind) => (await ask(w, "SELECT COALESCE(SUM(used), 0) AS n FROM usage WHERE who = 'all' AND kind = ? AND period LIKE 'from%'", kind))[0].n;
const run = async (w) => { await tick(w.ctx); await w.settle(); };

let apple;
before(async () => { apple = await pretendApple(); });
const LATER = (seconds) => Date.now() + seconds * 1000;
const buy = (extra = {}) => apple.sign({ bundleId: "com.personal.flightdeck", productId: "com.personal.flightdeck.live.yearly", environment: "Production",
  originalTransactionId: "1000", transactionId: "1000", expiresDate: NOW + 300 * DAY, signedDate: LATER(10), ...extra });

// MARK: 1. A follow whose answer never came

test("follows whose answers are lost are counted, and stop at the month's limit", async () => {
  const flights = some(12);
  const w = world({ flights, env: { FOLLOWS_PER_MONTH: "2" } });
  w.source.losesAnswers = true;
  for (const flight of flights) await w.follow(await w.join(), flight);
  assert.ok(w.source.follows.size <= 2, `${w.source.follows.size} were bought`);
  assert.equal(await counted(w, "follow"), 2);
});

test("a follow whose answer was lost is looked up, never bought again, and the person has their live flight", async () => {
  const w = world({ flights: [ba()] });
  const who = await w.join();
  w.source.losesAnswers = true;
  // A source that forgets the key would sell it a second time.
  w.source.forgetsKeys = true;
  const { status, body } = await w.follow(who, ba());
  assert.deepEqual([status, body.state], [200, "live"]);
  w.source.losesAnswers = false;
  await w.follow(await w.join(), ba());
  for (let i = 0; i < 4; i++) { w.now += 6 * MIN; await run(w); }
  assert.deepEqual([w.source.follows.size, w.source.asked, await counted(w, "follow")], [1, 1, 1]);
  assert.equal((await ask(w, "SELECT upstream_id AS id FROM flights"))[0].id, "sub_1");
});

test("while the list of follows can't be read either, nothing is bought", async () => {
  const w = world({ flights: [ba()] });
  w.source.losesAnswers = true;
  await w.follow(await w.join(), ba());
  w.source.refuse = 500;
  for (let i = 0; i < 40; i++) { w.now += 5 * MIN; await run(w); }
  assert.equal(w.source.asked, 1);
  w.source.refuse = null;
  w.source.losesAnswers = false;
  for (let i = 0; i < 24; i++) { w.now += 5 * MIN; await run(w); }
  assert.deepEqual([w.source.asked, w.source.follows.size, await counted(w, "follow")], [1, 1, 1]);
});

test("one that was never made is asked for once more, and that counts as well", async () => {
  const w = world({ flights: [ba()] });
  w.source.refuse = null;
  w.source.refusesFollows = 502;
  assert.equal((await w.follow(await w.join(), ba())).status, 200);
  assert.deepEqual([w.source.follows.size, await counted(w, "follow")], [0, 1]);
  w.source.refusesFollows = null;
  for (let i = 0; i < 6; i++) { w.now += 5 * MIN; await run(w); }
  // Nobody can be sure that the first wasn't made after all.
  assert.deepEqual([w.source.follows.size, await counted(w, "follow")], [1, 2]);
});

/** The list of follows answers with `status`, or is empty. The rest works. */
function spoilList(w, status) {
  const { fetch } = w.source;
  w.source.fetch = async (request) => (request.method === "GET" && new URL(request.url).pathname === "/v1/subscriptions"
    ? new Response(JSON.stringify(status ? {} : { total: 0, data: [] }), { status: status ?? 200, headers: { "retry-after": "60" } }) : fetch(request));
  return () => { w.source.fetch = fetch; };
}

test("with every safeguard at the source broken, no more is bought than is counted, and no flight more than twice", async () => {
  const flights = some(3, { departs: NOW + 40 * HOUR });
  const w = world({ flights, env: { FOLLOWS_PER_MONTH: "5" } });
  // Answers get lost, the list leaves the follow out, and the key protects from nothing.
  w.source.losesAnswers = true;
  w.source.forgetsKeys = true;
  spoilList(w);
  for (const flight of flights) assert.equal((await w.follow(await w.join(), flight)).status, 200);
  for (let i = 0; i < 400; i++) { w.now += 5 * MIN; await run(w); }
  assert.deepEqual([w.source.follows.size, await counted(w, "follow")], [5, 5]);
});

test("a list that can't be read is never a reason to buy again, whatever the number", async () => {
  for (const status of [400, 401, 403, 404, 429, 500]) {
    const w = world({ flights: [ba(117, { departs: NOW + 40 * HOUR })] });
    w.source.losesAnswers = true;
    w.source.forgetsKeys = true;
    await w.follow(await w.join(), w.source.flights[0]);
    w.source.losesAnswers = false;
    const mend = spoilList(w, status);
    for (let i = 0; i < 6; i++) { w.now += 5 * MIN; await run(w); }
    mend();
    for (let i = 0; i < 100; i++) { w.now += 5 * MIN; await run(w); }
    assert.deepEqual([w.source.asked, w.source.follows.size, await counted(w, "follow")], [1, 1, 1], String(status));
    assert.equal((await ask(w, "SELECT upstream_state AS state FROM flights"))[0].state, "on", String(status));
  }
});

test("a clear no to the second try gives back that one only, and nobody's flight is dropped for it", async () => {
  const w = world({ flights: [ba(117, { departs: NOW + 40 * HOUR })] });
  const who = await w.join();
  w.source.refusesFollows = 502;
  await w.follow(who, w.source.flights[0]);
  w.source.refusesFollows = 422;
  w.now += 11 * MIN;
  // Someone new comes at just that moment.
  assert.equal((await w.follow(await w.join(), w.source.flights[0])).status, 200);
  assert.deepEqual([w.source.asked, w.source.follows.size, await counted(w, "follow")], [2, 0, 1]);
  assert.equal((await ask(w, "SELECT COUNT(*) AS n FROM follows"))[0].n, 2);
});

test("flights dropped while the timer starts others aren't bought for nobody", async () => {
  const flights = some(5, { departs: NOW + 50 * HOUR });
  const w = world({ flights, appleRoot: apple.root });
  const who = await w.join("phone", { purchase: await buy() }), ids = [];
  for (const flight of flights) ids.push((await w.follow(who, flight)).body.id);
  w.now += 3 * HOUR;
  const { fetch } = w.source;
  w.source.fetch = async (request) => {
    if (request.method === "POST") {
      w.source.fetch = fetch;
      for (const id of ids.slice(1)) await w.call("DELETE", `/v1/follows/${id}`, { pass: who.pass });
    }
    return fetch(request);
  };
  await run(w);
  const [{ used }] = await ask(w, "SELECT used FROM usage WHERE who LIKE 'b %' AND kind = 'flight'");
  assert.deepEqual([w.source.follows.size, used], [1, 1]);
});

test("whenever flights are dropped, none is bought without a place in the month", async () => {
  const wait = (most) => new Promise((done) => setTimeout(done, Math.random() * most));
  for (let round = 0; round < 12; round++) {
    const flights = some(5, { departs: NOW + 50 * HOUR });
    const w = world({ flights, appleRoot: apple.root });
    const who = await w.join("phone", { purchase: await buy() }), ids = [];
    for (const flight of flights) ids.push((await w.follow(who, flight)).body.id);
    w.now += 3 * HOUR;
    const { fetch } = w.source, { batch } = w.ctx.db;
    w.source.fetch = async (request) => { await wait(4); return fetch(request); };
    w.ctx.db.batch = async (all) => { await wait(2); return batch(all); };
    await Promise.all([run(w), ...ids.map(async (id) => { await wait(25); await w.call("DELETE", `/v1/follows/${id}`, { pass: who.pass }); })]);
    const [row] = await ask(w, "SELECT used FROM usage WHERE who LIKE 'b %' AND kind = 'flight'");
    assert.ok(w.source.follows.size <= row.used, `${w.source.follows.size} bought, ${row.used} counted`);
  }
});

test("a clear no is not counted, whatever the number", async () => {
  for (const status of [400, 401, 402, 403, 404, 422, 429]) {
    const w = world({ flights: [ba()] });
    w.source.refusesFollows = status;
    const who = await w.join("phone");
    assert.equal((await w.follow(who, ba())).status, 503, String(status));
    assert.deepEqual([await counted(w, "follow"), (await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left], [0, 2], String(status));
  }
});

test("a message about a flight whose follow got no answer says that it was made", async () => {
  const w = world({ flights: [ba()] });
  w.source.losesAnswers = true;
  const who = await w.join();
  await w.follow(who, ba());
  await w.allowPush(who);
  await w.webhook({ follow: "sub_1", flight: ba(117, { gate: "C9", at: NOW + 1000 }) });
  assert.deepEqual(await ask(w, "SELECT upstream_id AS id, upstream_state AS state FROM flights"), [{ id: "sub_1", state: "on" }].map((row) => Object.assign(Object.create(null), row)));
  assert.equal(w.push.sent.length, 1);
});

// MARK: 2. One iPhone, many passes

test("one iPhone gets two free flights, with however many passes at once", async () => {
  const flights = some(40);
  const w = world({ flights, env: { LOOKUPS_PER_MONTH: "400", LOOKUPS_PER_DAY: "400" } });
  const slow = (work) => async (...values) => { await new Promise((done) => setTimeout(done, 20)); return work.apply(w.device, values); };
  w.device.used = slow(w.device.used);
  w.device.setUsed = slow(w.device.setUsed);
  const passes = await Promise.all(flights.map(() => w.join("the same iPhone")));
  const answers = await Promise.all(passes.map((who, i) => w.follow(who, flights[i])));
  assert.equal(answers.filter((a) => a.status === 200).length, 2);
  assert.deepEqual([w.source.follows.size, w.device.bits.get("the same iPhone")], [2, 2]);
});

test("a free flight is only counted by whoever still holds the lock", async () => {
  const w = world({ flights: some(4) });
  const real = w.device.used;
  // Apple takes so long that the lock has gone to someone else meanwhile. The
  // first time it is asked, nobody has the lock yet.
  let asked = -1;
  w.device.used = async function used(token) { const count = await real.call(this, token); if (asked >= 0 && ++asked === 2) { w.now += 2 * MIN; await w.follow(second, w.source.flights[1]); } return count; };
  const first = await w.join("phone"), second = await w.join("phone");
  asked = 0;
  const late = await w.follow(first, w.source.flights[0]);
  assert.deepEqual([late.status, late.body.error.code], [503, "busy"]);
  assert.equal(w.device.bits.get("phone"), 1);
});

test("a no from Apple while the count is written leaves nothing owed", async () => {
  const w = world({ flights: some(4) });
  const who = await w.join("phone"), again = await w.join("phone");
  const { setUsed } = w.device;
  w.device.setUsed = async () => { w.device.setUsed = setUsed; throw new DeviceCheckError("not_a_device"); };
  assert.equal((await w.follow(who, w.source.flights[0])).body.error.code, "no_proof");
  assert.equal((await w.follow(again, w.source.flights[1])).status, 200);
  assert.equal((await w.follow(who, w.source.flights[0])).status, 200);
  assert.equal((await w.follow(who, w.source.flights[2])).body.error.code, "trial_used");
});

test("when Apple can be read but not written, nothing is owed for it later", async () => {
  for (const passes of [1, 10]) {
    const flights = some(30), w = world({ flights, env: { LOOKUPS_PER_MONTH: "500", LOOKUPS_PER_DAY: "500" } });
    const mine = await Promise.all(Array.from({ length: passes }, () => w.join("one iPhone")));
    const { setUsed } = w.device;
    w.device.setUsed = async () => { throw new DeviceCheckError("failed"); };
    for (const [i, who] of mine.entries()) assert.equal((await w.follow(who, flights[i])).body.error.code, "apple_down");
    w.device.setUsed = setUsed;
    const plain = await w.join("one iPhone");
    for (const flight of flights.slice(20, 24)) await w.follow(plain, flight);
    for (const [i, who] of mine.entries()) await w.follow(who, flights[i]);
    assert.equal(w.source.follows.size, 2, `${passes} passes`);
  }
});

test("someone who can't have a free flight is told so without a turn at the lock", async () => {
  const w = world({ flights: some(4) });
  const used = await w.join("used up"), other = await w.join("visitor");
  for (const flight of w.source.flights.slice(0, 2)) await w.follow(used, flight);
  // Someone else holds it, for longer than anybody waits.
  await w.ctx.db.prepare("INSERT INTO locks (name, holder, until) VALUES ('free flights', 'someone', ?)").bind(NOW + MIN).run();
  assert.equal((await w.follow({ ...other, device: "fake" }, w.source.flights[2])).body.error.code, "no_proof");
  assert.equal((await w.follow(used, w.source.flights[2])).body.error.code, "trial_used");
  assert.equal((await w.follow(other, w.source.flights[2])).body.error.code, "busy");
});

// MARK: 3. Someone else's typo

test("a wrong airport doesn't hide the flight from anyone else", async () => {
  const w = world({ flights: [ba()] });
  const typo = { number: "BA117", day: ba().date, from: "AAA", to: "JFK", flight: FLIGHT };
  const [wrong, right] = [await w.join(), await w.join()];
  assert.equal((await w.call("POST", "/v1/follows", { pass: wrong.pass, body: { ...typo, device: wrong.device } })).status, 404);
  assert.equal((await w.look(right, ba(), false)).status, 200);
  assert.equal((await w.follow(right, ba())).status, 200);
  const lookups = w.source.lookups;
  assert.equal((await w.call("POST", "/v1/follows", { pass: wrong.pass, body: { ...typo, device: wrong.device } })).status, 404);
  assert.equal(w.source.lookups, lookups, "the typo is remembered too");
});

test("an empty answer never overrules a flight that is known", async () => {
  const w = world({ flights: [ba()] });
  const who = await w.join();
  assert.equal((await w.look(who, ba(), false)).status, 200);
  w.source.flights = [];
  w.now += 7 * HOUR;
  assert.equal((await w.look(who, ba(), false)).status, 200, "asked again, and it got nothing");
  assert.equal((await w.look(await w.join(), ba())).status, 200, "nor does the empty answer that is remembered now");
});

test("a flight followed weeks ahead goes live even if a stranger followed it from the wrong airport", async () => {
  const at = NOW + 10 * DAY, flight = ba(117, { departs: at });
  const w = world({ flights: [flight] });
  await w.follow(await w.join(), flight, times(at));
  const stranger = await w.join();
  assert.equal((await w.call("POST", "/v1/follows", { pass: stranger.pass, body: { number: "BA117", day: flight.date, from: "AAA", to: "JFK", flight: FLIGHT, device: stranger.device, ...times(at - 5 * MIN) } })).body.state, "waiting");
  w.now = at - 49 * HOUR;
  const live = async () => (await ask(w, "SELECT upstream_state AS s FROM flights WHERE leg LIKE '%@LHR-JFK'"))[0].s === "on";
  while (!(await live()) && w.now < at) { w.now += 5 * MIN; await run(w); }
  assert.ok(at - w.now > 47 * HOUR, `live ${(at - w.now) / HOUR} hours before departure`);
  const spent = w.source.lookups;
  while (w.now < at + 6 * HOUR) { w.now += 15 * MIN; await run(w); }
  const wrong = w.source.lookups - spent;
  assert.ok(wrong < 25, `${wrong} lookups, with the wrong one asked for less and less often`);
});

// MARK: 5 and 6. One flight must not hold up the others

test("a flight the source refuses doesn't keep the others from starting, and is tried less and less", async () => {
  const far = [60, 61, 62].map((hours, i) => ba(400 + i, { departs: NOW + hours * HOUR }));
  const w = world({ flights: far, env: { LOOKUPS_PER_MONTH: "400", LOOKUPS_PER_DAY: "400" } });
  for (const flight of far) await w.follow(await w.join(), flight);
  const real = w.source.fetch;
  let tries = 0;
  w.source.fetch = async (request) => {
    if (request.method === "POST" && (await request.clone().text()).includes('"400"')) { tries += 1; return new Response("{}", { status: 422 }); }
    return real(request);
  };
  w.now += 20 * HOUR;
  await run(w);
  assert.equal(w.source.follows.size, 2);
  for (let i = 0; i < 100; i++) { w.now += 5 * MIN; await run(w); }
  assert.ok(tries > 1 && tries < 10, `${tries} tries in 8 hours`);
});

test("a source that is down for an hour costs a few lookups, not one for every run", async () => {
  const flight = ba(300, { departs: NOW + 2 * HOUR });
  const w = world({ flights: [flight], env: { LOOKUPS_PER_MONTH: "400", LOOKUPS_PER_DAY: "400" } });
  const who = await w.join();
  await w.follow(who, flight);
  const before = await counted(w, "lookup");
  w.source.refuse = 500;
  w.now += 61 * MIN;
  for (let i = 0; i < 12; i++) { await run(w); await w.look(who, flight); w.now += 5 * MIN; }
  assert.ok(await counted(w, "lookup") - before <= 5, `${await counted(w, "lookup") - before} lookups`);
  w.source.refuse = null;
  w.now += HOUR;
  await run(w);
  assert.equal((await w.look(who, flight)).status, 200);
});

test("cancelled flights don't keep the timer from looking after a fourth", async () => {
  const flights = [0, 1, 2, 3].map((i) => ba(500 + i, { departs: NOW + 7 * HOUR + i * MIN }));
  const w = world({ flights });
  for (const flight of flights) await w.follow(await w.join(), flight);
  for (const i of [0, 1, 2]) await w.webhook({ follow: `sub_${i + 1}`, flight: ba(500 + i, { departs: NOW + 7 * HOUR + i * MIN, phase: "cancelled", at: w.now + 1 }) });
  w.now += 3 * HOUR;
  const last = async () => (await ask(w, "SELECT checked_at AS at FROM flights WHERE designator = 'BA503'"))[0].at;
  await run(w);
  assert.equal(await last(), w.now);
});

// MARK: 7 and 8. Apple

test("when Apple saves the count but its answer is lost, no free flight is", async () => {
  for (const isAwayAfter of [false, true]) {
    const w = world({ flights: some(4) });
    const who = await w.join("phone");
    const { setUsed, used } = w.device;
    let isAway = false;
    w.device.setUsed = async function save(...values) { await setUsed.apply(this, values); isAway = isAwayAfter; w.device.setUsed = setUsed; throw new DeviceCheckError("unreachable"); };
    w.device.used = async function count(...values) { if (isAway) throw new DeviceCheckError("unreachable"); return used.apply(this, values); };
    const first = await w.follow(who, w.source.flights[0]);
    assert.equal(first.status, isAwayAfter ? 503 : 200);
    isAway = false;
    // Not even if the next one is another flight.
    if (isAwayAfter) assert.equal((await w.follow(who, w.source.flights[1])).status, 200);
    assert.equal(w.device.bits.get("phone"), 1);
    assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 1);
    assert.equal((await w.follow(who, w.source.flights[2])).status, 200);
    assert.equal((await w.follow(who, w.source.flights[3])).body.error.code, "trial_used");
    assert.equal(w.source.follows.size, 2);
  }
});

const notice = async (w, transaction, notificationType = "REFUND") => w.call("POST", "/v1/webhooks/apple", { body: { signedPayload: await apple.sign({
  notificationType, signedDate: LATER(60), data: { bundleId: "com.personal.flightdeck", environment: "Production", signedTransactionInfo: await buy(transaction) } }) } });

test("a refund ends what it paid for: last year's leaves this year's alone", async () => {
  const w = world({ flights: [ba()], appleRoot: apple.root });
  const who = await w.join("phone", { purchase: await buy({ transactionId: "1001" }) });
  const isActive = async () => (await w.call("GET", "/v1/status", { pass: who.pass })).body.subscription.active;
  const last = { transactionId: "1000", expiresDate: NOW - 20 * DAY, revocationDate: NOW, signedDate: LATER(60) };
  assert.equal((await notice(w, last)).status, 200);
  assert.equal(await isActive(), true);
  await notice(w, { transactionId: "1001", revocationDate: NOW, signedDate: LATER(60) });
  assert.equal(await isActive(), false);
  await notice(w, { transactionId: "1001", signedDate: LATER(20) }, "DID_RENEW");
  assert.equal(await isActive(), false, "older news about the same charge");
  await notice(w, { transactionId: "1002", expiresDate: NOW + 400 * DAY, signedDate: LATER(30) }, "SUBSCRIBED");
  assert.equal(await isActive(), true, "bought again, though word of it was signed before the refund");
});

// MARK: 9. What Cloudflare allows in one run. Every other test here checks it too (helpers.js).

test("eight flights near departure stay under fifty database queries in every run, and all are looked after", async () => {
  const flights = some(8, { departs: NOW + 60 * HOUR });
  const w = world({ flights, env: { LOOKUPS_PER_MONTH: "400", LOOKUPS_PER_DAY: "400" } });
  for (const flight of flights) await w.follow(await w.join(), flight);
  const failed = () => w.lines.filter(([event]) => event === "timer_failed" || event === "bug");
  w.now += 13 * HOUR;
  for (let i = 0; i < 8; i++) { await run(w); w.now += 5 * MIN; }
  assert.equal(w.source.follows.size, 8);
  w.now = Math.ceil((NOW + 55 * HOUR) / HOUR) * HOUR;
  const begun = w.now;
  for (let i = 0; i < 8; i++) { await run(w); w.now += 5 * MIN; }
  assert.equal((await ask(w, "SELECT COUNT(*) AS n FROM flights WHERE checked_at >= ?", begun))[0].n, 8);
  assert.deepEqual(failed(), []);
  assert.ok(w.mostQueries() > 5 && w.mostQueries() <= 50, `${w.mostQueries()} queries`);
});

test("a run with everything at once stays within it too, and the next ones get through the rest", async () => {
  const far = some(12, { departs: NOW + 60 * HOUR }), waiting = Array.from({ length: 12 }, (_, i) => ba(700 + i, { departs: NOW + 20 * DAY }));
  const ending = Array.from({ length: 10 }, (_, i) => ba(800 + i, { departs: NOW + 30 * DAY }));
  const w = world({ flights: [...far, ...waiting], appleRoot: apple.root, env: { LOOKUPS_PER_MONTH: "900", LOOKUPS_PER_DAY: "900", FOLLOWS_PER_MONTH: "900" } });
  for (const flight of far) await w.follow(await w.join(), flight);
  for (const flight of waiting) await w.follow(await w.join(), flight, times(NOW + 20 * DAY));
  const buyer = await w.join("buyer", { purchase: await buy() });
  for (const flight of ending) assert.equal((await w.follow(buyer, flight, times(NOW + 30 * DAY))).status, 200);
  await notice(w, { revocationDate: NOW, signedDate: LATER(60) });
  // Everything is due in the same run, on the hour, with alerts that wait and an Apple that refuses them.
  await w.ctx.db.prepare("UPDATE flights SET departs_at = ?, ends_at = ? WHERE designator LIKE 'BA7%'").bind(NOW + 50 * HOUR, NOW + 60 * HOUR).run();
  w.source.flights = [...far, ...waiting.map((flight) => ({ ...flight, date: "2027-02-01" }))];
  w.now = Math.ceil((NOW + 55 * HOUR) / HOUR) * HOUR;
  for (let i = 0; i < 40; i++) {
    await w.ctx.db.batch([w.ctx.db.prepare("INSERT INTO outbox (id, install, message, created_at) SELECT ?, id, '{}', ? FROM installs LIMIT 1").bind(`a${i}`, w.now)]);
  }
  await w.ctx.db.prepare("UPDATE installs SET push_token = 'ab'").run();
  w.push.answer = "failed";
  const { send } = w.push;
  w.push.send = (...values) => { w.now += 20; return send.apply(w.push, values); };
  await run(w);
  w.push.send = send;
  assert.equal(w.push.sent.length, 40, "each once, not again in the same run");
  for (let i = 0; i < 15; i++) { w.now += 5 * MIN; await run(w); }
  assert.deepEqual(await ask(w, "SELECT COUNT(*) AS n FROM follows WHERE kind = 'paid'").then(([row]) => row.n), 0);
  assert.equal((await ask(w, "SELECT COUNT(*) AS n FROM flights WHERE designator LIKE 'BA2%' AND upstream_state = 'on' AND checked_at > ?", NOW + 54 * HOUR))[0].n, 12);
  assert.deepEqual(w.lines.filter(([event]) => /_failed$|bug/.test(event)), []);
  assert.ok(w.mostQueries() <= 50, `${w.mostQueries()} queries`);
});

test("leaving with twenty flights at once is one request within the same limit", async () => {
  const flights = some(20);
  const w = world({ flights, appleRoot: apple.root, env: { FLIGHTS_PER_BUYER: "20", FOLLOWS_PER_PERSON: "20" } });
  const who = await w.join("phone", { purchase: await buy() });
  for (const flight of flights) assert.equal((await w.follow(who, flight)).status, 200);
  assert.equal((await w.call("DELETE", "/v1/me", { pass: who.pass })).status, 204);
  assert.equal(w.source.running, 0);
  assert.ok(w.mostQueries() <= 50, `${w.mostQueries()} queries`);
});

// MARK: 10. Kept as long as the privacy text says, and no longer

test("a flight nobody ever found is gone within two days of landing, like every other", async () => {
  const at = NOW + 20 * DAY;
  for (const flights of [[], [ba(117, { departs: at })]]) {
    const w = world({ flights });
    await w.follow(await w.join(), ba(117, { departs: at }), times(at));
    w.now = at - 40 * HOUR;
    await run(w);
    w.now = at + 8 * HOUR + 40 * HOUR;
    await run(w);
    assert.equal((await ask(w, "SELECT COUNT(*) AS n FROM flights"))[0].n, 1, "following it again still costs nothing");
    // The last run on the hour before two days are over.
    w.now = Math.floor((at + 8 * HOUR + 48 * HOUR) / HOUR) * HOUR;
    await run(w);
    for (const table of ["flights", "follows", "taken", "searches", "events", "outbox"]) assert.equal((await ask(w, `SELECT COUNT(*) AS n FROM ${table}`))[0].n, 0, `${table}, ${flights.length ? "found" : "not found"}`);
  }
});

test("what is known about a subscription goes 400 days after it ends, also while the app is still used", async () => {
  const w = world({ appleRoot: apple.root });
  const purchase = await buy({ expiresDate: NOW + DAY });
  let who = await w.join("phone", { purchase });
  while (w.now < NOW + 401 * DAY) {
    w.now = Math.ceil((w.now + 5 * DAY) / HOUR) * HOUR;
    // The app goes on showing its old purchase.
    who = await w.join("phone", { pass: who.pass, purchase });
    await run(w);
  }
  const everything = JSON.stringify(await Promise.all(["charges", "installs"].map((table) => ask(w, `SELECT * FROM ${table}`))));
  assert.deepEqual(await ask(w, "SELECT * FROM charges"), []);
  assert.match(everything, /"buyer":null/);
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.subscription, null);
});

test("a copy of the app that isn't used is forgotten after 400 days, with everything about it", async () => {
  const at = NOW + 360 * DAY, w = world();
  await w.follow(await w.join(), ba(117, { departs: at }), times(at));
  w.now = Math.floor((NOW + 400 * DAY) / HOUR) * HOUR;
  await run(w);
  for (const table of ["installs", "follows", "taken", "usage"]) assert.deepEqual(await ask(w, `SELECT * FROM ${table}`), [], table);
});

// MARK: 11. Two messages at the same moment

test("of two messages at once the newer one stays, and nothing is announced twice", async () => {
  const w = world({ flights: [ba()] });
  const who = await w.join();
  await w.follow(who, ba());
  await w.allowPush(who);
  const { batch } = w.ctx.db;
  let release;
  // The older one's write is slow, the newer one's is not.
  w.ctx.db.batch = async (list) => { if (JSON.stringify(list).includes("C1")) await new Promise((done) => { release = done; }); return batch(list); };
  const older = w.webhook({ follow: "sub_1", flight: ba(117, { gate: "C1", at: NOW + 1000 }) });
  while (!release) await new Promise((done) => setTimeout(done, 1));
  w.ctx.db.batch = batch;
  await w.webhook({ follow: "sub_1", flight: ba(117, { gate: "C2", at: NOW + 2000 }) });
  release();
  assert.equal((await older).status, 200);
  assert.equal(JSON.parse((await ask(w, "SELECT data FROM flights"))[0].data).dep.gate, "C2");
  assert.equal(w.push.sent.length, 1);

  // The other way round: the newer one waits, and then tells only what is new.
  release = null;
  w.ctx.db.batch = async (list) => { if (JSON.stringify(list).includes("D2")) await new Promise((done) => { release = done; }); return batch(list); };
  const newer = w.webhook({ follow: "sub_1", flight: ba(117, { gate: "D1", at: NOW + 4000, depEst: NOW + 6 * HOUR, arrEst: NOW + 14 * HOUR, terminal: "D2" }) });
  while (!release) await new Promise((done) => setTimeout(done, 1));
  w.ctx.db.batch = batch;
  await w.webhook({ follow: "sub_1", flight: ba(117, { gate: "D1", at: NOW + 3000 }) });
  release();
  await newer;
  const words = w.push.sent.slice(1).map((m) => m.payload.aps.alert.title);
  assert.equal(words.filter((title) => /gate/i.test(title)).length, 1, words.join(" | "));
  assert.equal(new Set(words).size, words.length, words.join(" | "));
});

// MARK: A subscriber's ten flights a month

const month = (count, first = NOW) => Array.from({ length: count }, (_, i) => ba(600 + i, { departs: first + 3 * HOUR + i * MIN, minutes: 60 }));

test("a subscription covers ten live flights a month, and says when more start", async () => {
  const january = month(12), february = month(1, Date.UTC(2027, 1, 3, 9));
  const w = world({ flights: [...january, ...february], appleRoot: apple.root });
  const who = await w.join("phone", { purchase: await buy() });
  for (const flight of january.slice(0, 10)) assert.equal((await w.follow(who, flight)).body.kind, "paid");
  const refused = await w.follow(who, january[10]);
  assert.deepEqual([refused.status, refused.body.error], [429, { code: "month_limit", limit: 10, month: "2027-01", again: "2027-02-01" }]);
  assert.equal((await w.follow(who, january[0])).status, 200, "one of the ten goes on");
  assert.equal((await w.follow(who, february[0], times(Date.UTC(2027, 1, 3, 12)))).status, 200, "a flight counts in the month it leaves");
  const { subscription, plan } = (await w.call("GET", "/v1/status", { pass: who.pass })).body;
  assert.deepEqual([plan, subscription.months], [{ flightsPerMonth: 10 }, { "2027-01": 10, "2027-02": 1 }]);
  assert.equal(w.source.follows.size, 10);
});

test("stopping doesn't bring one back once it has begun, a second iPhone doesn't add any, and one flight counts once", async () => {
  const flights = month(12);
  const w = world({ flights, appleRoot: apple.root });
  const purchase = await buy();
  const [one, two] = [await w.join("one", { purchase }), await w.join("two", { purchase })];
  for (const phone of [one, two]) for (const flight of flights.slice(0, 5)) assert.equal((await w.follow(phone, flight)).status, 200);
  for (const flight of flights.slice(5, 10)) {
    const { body } = await w.follow(two, flight);
    await w.call("DELETE", `/v1/follows/${body.id}`, { pass: two.pass });
  }
  assert.equal((await w.follow(one, flights[10])).body.error.code, "month_limit");
  // Everything deleted, and the same subscription shown again.
  await w.call("DELETE", "/v1/me", { pass: one.pass });
  await w.call("DELETE", "/v1/me", { pass: two.pass });
  assert.equal((await w.follow(await w.join("three", { purchase }), flights[11])).body.error.code, "month_limit");
  assert.equal(w.source.follows.size, 10);
});

test("a flight taken back after it was deleted costs nothing more, whoever paid for it", async () => {
  const flights = month(4);
  const w = world({ flights, appleRoot: apple.root, env: { FLIGHTS_PER_BUYER: "1" } });
  const again = async (who, flight) => {
    const { body } = await w.follow(who, flight);
    assert.equal((await w.call("DELETE", `/v1/follows/${body.id}`, { pass: who.pass })).status, 204);
    return w.follow(who, flight);
  };
  // A free one, and then a subscription whose month is full.
  let who = await w.join("phone");
  await w.follow(who, flights[0]);
  who = await w.join("phone", { purchase: await buy({ expiresDate: NOW + HOUR }), pass: who.pass });
  assert.equal((await w.follow(who, flights[1])).status, 200);
  assert.equal((await w.follow(who, flights[2])).body.error.code, "month_limit");
  assert.equal((await again(who, flights[0])).status, 200, "it was free");
  assert.deepEqual((await w.call("GET", "/v1/status", { pass: who.pass })).body.subscription.months, { "2027-01": 1 });

  // The subscription ends. Its flight was paid for, and takes no free one.
  w.now += 2 * DAY / 24 + DAY;
  w.source.flights = flights.map((_, i) => ba(600 + i, { departs: NOW + 3 * HOUR + i * MIN, depEst: w.now + 2 * HOUR, arrEst: w.now + 3 * HOUR, minutes: 60, at: w.now }));
  const { subscription, free } = (await w.call("GET", "/v1/status", { pass: who.pass })).body;
  assert.deepEqual([subscription.active, free.left], [false, 1]);
  assert.equal((await again(who, flights[1])).status, 200);
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 1, "it was on the subscription");
});

test("after a refund, a flight taken back needs a free one", async () => {
  const w = world({ flights: month(1), appleRoot: apple.root });
  const who = await w.join("phone", { purchase: await buy({ signedDate: NOW }) });
  const { body } = await w.follow(who, w.source.flights[0]);
  await w.call("DELETE", `/v1/follows/${body.id}`, { pass: who.pass });
  await w.join("phone", { purchase: await buy({ signedDate: NOW + 1000, revocationDate: NOW + 1000 }), pass: who.pass });
  assert.equal((await w.follow(who, w.source.flights[0])).body.kind, "free");
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.free.left, 1);
});

test("two copies on a subscription that has just ended can't share a place that nobody has used yet", async () => {
  const leaves = NOW + 12 * DAY, flights = [200, 201, 202].map((number) => ba(number, { departs: leaves }));
  const w = world({ flights, appleRoot: apple.root });
  const purchase = await buy({ expiresDate: NOW + DAY });
  const [one, two] = [await w.join("one", { purchase }), await w.join("two", { purchase })];
  const ids = [];
  for (const flight of flights) {
    ids.push((await w.follow(one, flight, times(leaves))).body.id);
    await w.follow(two, flight, times(leaves));
  }
  // Over, with its day of grace, and the timer hasn't run.
  w.now += 2 * DAY + MIN;
  const answers = [];
  for (const [i, flight] of flights.entries()) {
    await w.call("DELETE", `/v1/follows/${ids[i]}`, { pass: one.pass });
    const { status, body } = await w.follow(one, flight, times(leaves));
    answers.push(status === 200 ? body.kind : body.error.code);
  }
  await run(w);
  assert.deepEqual(answers, ["free", "free", "trial_used"]);
  const { free, follows } = (await w.call("GET", "/v1/status", { pass: one.pass })).body;
  assert.deepEqual([free.left, follows.length], [0, 2]);
});

test("deleting everything leaves a number for the month, and nothing that says which flights", async () => {
  const flights = month(3);
  const w = world({ flights, appleRoot: apple.root });
  const purchase = await buy();
  const [one, two] = [await w.join("one", { purchase }), await w.join("two", { purchase })];
  const { body } = await w.follow(one, flights[0]);
  await w.call("DELETE", `/v1/follows/${body.id}`, { pass: one.pass });
  await w.follow(one, flights[1]);
  await w.follow(two, flights[1]);
  await w.follow(two, flights[2]);
  await w.call("DELETE", "/v1/me", { pass: one.pass });
  const kept = () => ask(w, "SELECT leg FROM taken ORDER BY leg").then((rows) => rows.map(({ leg }) => leg.split(":")[0]));
  assert.deepEqual(await kept(), ["BA601", "BA602"], "what the other iPhone follows");
  await w.call("DELETE", "/v1/me", { pass: two.pass });
  assert.deepEqual(await kept(), []);
  assert.deepEqual((await ask(w, "SELECT used FROM usage WHERE who LIKE 'b %' AND kind = 'flight'")).map(({ used }) => used), [3]);
});

test("a month counts for as long as its last flights can still be followed", async () => {
  // Eleven leave on the evening of 31 January, a day late.
  const noon = Date.UTC(2027, 0, 31, 12), evening = noon + 11 * HOUR;
  const flights = Array.from({ length: 12 }, (_, i) => ba(600 + i, { departs: evening, depEst: evening + DAY, arrEst: evening + DAY + 8 * HOUR }));
  const w = world({ flights, appleRoot: apple.root, env: { LOOKUPS_PER_MONTH: "500", LOOKUPS_PER_DAY: "500" } });
  w.now = noon;
  const who = await w.join("phone", { purchase: await buy() });
  for (const flight of flights.slice(0, 10)) assert.equal((await w.follow(who, flight)).status, 200);
  const months = async () => (await ask(w, "SELECT used FROM usage WHERE who LIKE 'b %' AND kind = 'flight'")).map(({ used }) => used);
  for (w.now = Date.UTC(2027, 1, 1); w.now <= Date.UTC(2027, 1, 2, 3); w.now += HOUR) await run(w);
  assert.equal((await w.follow(who, flights[10])).body.error.code, "month_limit");
  for (; w.now < Date.UTC(2027, 1, 5); w.now += HOUR) await run(w);
  assert.deepEqual(await months(), [10]);
  for (; w.now <= Date.UTC(2027, 1, 5, 2); w.now += HOUR) await run(w);
  assert.deepEqual(await months(), [], "and no longer than the privacy text says");
});

test("what stays after deleting everything is a few numbers, and for no longer than the privacy text says", async () => {
  const w = world({ flights: month(3), appleRoot: apple.root });
  const who = await w.join("phone", { purchase: await buy() });
  for (const flight of w.source.flights) await w.follow(who, flight);
  await w.call("DELETE", "/v1/me", { pass: who.pass });
  const kinds = async () => (await ask(w, "SELECT kind FROM usage WHERE who LIKE 'b %' ORDER BY kind")).map(({ kind }) => kind);
  assert.deepEqual(await kinds(), ["flight", "follow", "request", "search"]);
  for (w.now = Math.ceil(NOW / HOUR) * HOUR; w.now <= NOW + 3 * DAY; w.now += HOUR) await run(w);
  assert.deepEqual(await kinds(), ["flight", "search"], "the month's");
  for (; w.now <= Date.UTC(2027, 1, 3); w.now += HOUR) await run(w);
  assert.deepEqual(await kinds(), ["flight"]);
});

test("a flight far ahead that is dropped before it begins gives its place back, unless the other iPhone has it", async () => {
  const at = Date.UTC(2027, 2, 9, 12), flight = ba(117, { departs: at });
  const w = world({ flights: [flight], appleRoot: apple.root });
  const purchase = await buy();
  const [one, two] = [await w.join("one", { purchase }), await w.join("two", { purchase })];
  const first = (await w.follow(one, flight, times(at))).body.id, second = (await w.follow(two, flight, times(at))).body.id;
  const used = async () => (await w.call("GET", "/v1/status", { pass: one.pass })).body.subscription.months["2027-03"] ?? 0;
  assert.equal(await used(), 1);
  await w.call("DELETE", `/v1/follows/${first}`, { pass: one.pass });
  assert.equal(await used(), 1);
  await w.call("DELETE", `/v1/follows/${second}`, { pass: two.pass });
  assert.equal(await used(), 0);
});

test("one purchase on thirty phones, all at once, buys ten flights", async () => {
  const flights = month(30);
  const w = world({ flights, appleRoot: apple.root, env: { FOLLOWS_PER_PERSON: "100", LOOKUPS_PER_MONTH: "400", LOOKUPS_PER_DAY: "400" } });
  const purchase = await buy();
  const phones = await Promise.all(flights.map((_, i) => w.join(`stranger ${i}`, { purchase })));
  for (let round = 0; round < 4; round++) await Promise.all(phones.map((phone, i) => w.follow(phone, flights[i])));
  assert.equal(w.source.follows.size, 10);
  assert.equal((await ask(w, "SELECT used FROM usage WHERE kind = 'flight'"))[0].used, 10);
});

test("one subscriber can't use up everyone's month", async () => {
  const w = world({ appleRoot: apple.root, env: { FOLLOWS_PER_MONTH: "100", LOOKUPS_PER_MONTH: "4000", LOOKUPS_PER_DAY: "400" } });
  w.now = Date.UTC(2027, 1, 1, 8);
  const purchase = await buy({ expiresDate: w.now + 300 * DAY });
  for (let day = 0; day < 28; day++) {
    const who = await w.join("phone", { purchase });
    const today = Array.from({ length: 10 }, (_, i) => ba(1000 + day * 10 + i, { departs: w.now + 3 * HOUR, minutes: 60 }));
    w.source.flights.push(...today);
    for (const flight of today) {
      const { body } = await w.follow(who, flight);
      if (body.id) await w.call("DELETE", `/v1/follows/${body.id}`, { pass: who.pass });
    }
    w.now += DAY;
  }
  assert.equal(await counted(w, "follow"), 10);
});

// MARK: Lookups

/** What `deploy.js paid on` allows for a plan. */
const allowed = (name) => {
  const { follows, lookups, perFlight, perDay } = PLANS[name], { guests, guestsPerDay } = guestsOf(PLANS[name]);
  return { FOLLOWS_PER_MONTH: follows, LOOKUPS_PER_MONTH: lookups, LOOKUPS_PER_FLIGHT: perFlight, LOOKUPS_PER_DAY: perDay, GUESTS_PER_MONTH: guests, GUESTS_PER_DAY: guestsPerDay,
    LOOKUPS_PER_SUBSCRIBER: PER_SUBSCRIBER };
};
const packed = allowed("pack");
const searching = (w, who, number, from) => w.call("GET", `/flights/number/ZZ${number}/2027-01-13`, { pass: who.pass, from });
const says = ({ status, body }) => [status, body?.error?.code];

test("one iPhone can't use up everyone's lookups, with however many passes", async () => {
  const w = world({ flights: [ba()], env: packed });
  let number = 1;
  for (let i = 0; i < 30; i++) {
    const who = await w.join("one iPhone");
    for (let n = 0; n < 10; n++) await searching(w, who, number++, "203.0.113.7");
    // Following something made up is no way around it.
    await w.call("POST", "/v1/follows", { pass: who.pass, from: "203.0.113.7", body: { number: `ZZ${number++}`, day: "2027-01-13", from: "LHR", to: "JFK", flight: FLIGHT, device: who.device } });
  }
  assert.equal(await counted(w, "lookup"), 10);
  assert.deepEqual(says(await searching(w, await w.join("someone in the same hotel"), 9000, "203.0.113.7")), [429, "network_limit"]);
  assert.equal((await w.follow(await w.join("someone else"), ba())).status, 200);
});

/** Four flights under one number, one after the other. */
const fourLegs = () => ["LHR", "JFK", "ORD", "DEN"].map((from, i, all) =>
  pretendFlight({ code: "BA", number: "300", from, to: all[i + 1] ?? "SFO", departs: NOW + (1 + 2 * i) * HOUR, at: NOW }));

test("a number with several legs counts as many lookups as it takes, for everyone's limits", async () => {
  const legs = fourLegs();
  const w = world({ flights: legs, env: packed });
  const first = await w.call("GET", `/flights/number/BA300/${legs[0].date}`, { pass: (await w.join()).pass, from: "203.0.113.7" });
  assert.equal(first.body.length, 4);
  assert.deepEqual([w.source.lookups, await counted(w, "lookup"), await counted(w, "guest")], [4, 4, 4]);
  // Six are left of this home's ten.
  for (let i = 0; i < 6; i++) await searching(w, await w.join(`phone ${i}`), i + 1, "203.0.113.7");
  assert.deepEqual(says(await searching(w, await w.join("phone"), 7, "203.0.113.7")), [429, "network_limit"]);
  assert.equal(await counted(w, "lookup"), 10);
});

test("a search that meets a limit halfway says what it found, and is asked again soon", async () => {
  const legs = fourLegs();
  const w = world({ flights: legs, env: { ...packed, SEARCHES_PER_PERSON: "2" } });
  const look = async (who) => w.call("GET", `/flights/number/BA300/${legs[0].date}`, { pass: who.pass });
  assert.equal((await look(await w.join("one"))).body.length, 2);
  assert.equal(w.source.lookups, 2);
  // One it didn't get to can be followed all the same.
  assert.equal((await w.follow(await w.join("two"), legs[3])).status, 200);
  w.now += 31 * MIN;
  w.ctx.cfg.searchesPerPerson = 10;
  assert.equal((await look(await w.join("three"))).body.length, 4);
});

test("one home counts as one, also with its many IPv6 addresses, and the next day it can search again", async () => {
  const w = world({ env: packed });
  // Every phone has a second half of its own, and changes it when it likes.
  for (let i = 0; i < 60; i++) await searching(w, await w.join(`phone ${i}`), i + 1, `2001:db8:1:2:${i}::1`);
  await searching(w, await w.join("written another way"), 99, "2001:0DB8:0001:0002::ab");
  assert.equal(await counted(w, "lookup"), 10);
  await searching(w, await w.join("next door"), 100, "2001:db8:1:3::1");
  assert.equal(await counted(w, "lookup"), 11);
  w.now += DAY;
  await searching(w, await w.join("phone"), 101, "2001:db8:1:2::1");
  assert.equal(await counted(w, "lookup"), 12);
});

test("a subscriber isn't held up by the others at the same airport", async () => {
  const w = world({ flights: [ba()], appleRoot: apple.root, env: packed });
  for (let i = 0; i < 40; i++) await searching(w, await w.join(`phone ${i}`), i + 1, "198.51.100.1");
  const who = await w.join("phone", { purchase: await buy() });
  assert.equal((await searching(w, who, 500, "198.51.100.1")).body.error.code, "not_found");
});

test("an address is never written down, and what is counted for it is gone within three days", async () => {
  const w = world({ env: packed });
  await searching(w, await w.join("phone"), 1, "203.0.113.7");
  const rows = async () => ask(w, "SELECT who FROM usage WHERE who LIKE 'a %'");
  const [{ who: today }] = await rows();
  assert.match(today, /^a [\w-]{20,}$/);
  w.now += DAY;
  await searching(w, await w.join("phone"), 2, "203.0.113.7");
  assert.equal(new Set((await rows()).map(({ who }) => who)).size, 2, "nobody can tell that it is the same one");
  for (w.now = Math.ceil(NOW / HOUR) * HOUR; w.now <= NOW + 4 * DAY; w.now += HOUR) await run(w);
  assert.deepEqual(await rows(), []);
});

const service = async (w) => (await w.call("GET", "/v1/service")).body.service;

test("strangers can't use up the searches kept for subscribers, nor the lookups of the flights that are followed", async () => {
  const { guests } = guestsOf(PLANS.pack);
  const w = world({ flights: some(4), appleRoot: apple.root, env: { ...packed, LOOKUPS_PER_DAY: "4000", GUESTS_PER_DAY: "4000" } });
  const early = await w.join("early");
  assert.equal((await w.follow(early, ba(200))).status, 200);
  for (let i = 0; i < 300; i++) await searching(w, await w.join(`phone ${i}`), i + 1);
  // The follow's own search is one of that flight's, and was given back.
  assert.deepEqual([await counted(w, "guest"), await counted(w, "lookup")], [guests, guests + 1]);
  assert.deepEqual(says(await w.follow(await w.join("late"), ba(201))), [503, "guests_full"]);
  // It works for those who pay, so it may be sold.
  assert.equal(await service(w), "working");
  const buyer = await w.join("buyer", { purchase: await buy() });
  assert.equal((await w.follow(buyer, ba(201))).status, 200);
  assert.equal((await searching(w, buyer, 900)).body.error.code, "not_found");
});

test("one subscriber can't use up what is kept for all of them, and hears whose limit it is and when it ends", async () => {
  const w = world({ flights: some(4), appleRoot: apple.root, env: packed });
  const buyer = async (name, id) => w.join(name, { purchase: await buy({ originalTransactionId: id, transactionId: id }) });
  let number = 1, last;
  for (let i = 0; i < 200; i++) await searching(w, await w.join(`phone ${i}`), number++);
  const greedy = await buyer("greedy", "1");
  for (let day = 0; day < 3; day++, w.now += DAY) {
    for (let i = 0; i < 40; i++) last = await w.call("GET", `/flights/number/ZZ${number++}/${new Date(w.now).toISOString().slice(0, 10)}`, { pass: greedy.pass });
  }
  w.now -= 3 * DAY;
  assert.equal(await counted(w, "search"), guestsOf(PLANS.pack).guests + PER_SUBSCRIBER);
  assert.deepEqual([last.status, last.body.error], [429, { code: "searches_used", limit: PER_SUBSCRIBER, again: "2027-02-01" }]);
  // Another iPhone of the same subscription, and following instead of searching, are no way around it.
  assert.deepEqual(says(await w.follow(await buyer("greedy's iPad", "1"), ba(201))), [429, "searches_used"]);
  assert.equal(await service(w), "working");
  assert.equal((await w.follow(await buyer("somebody else", "2"), ba(201))).status, 200);
  w.now = Date.UTC(2027, 1, 1, 1);
  const next = await w.call("GET", `/flights/number/ZZ${number}/2027-02-02`, { pass: (await buyer("greedy", "1")).pass });
  assert.equal(next.body.error.code, "not_found");
});

test("a subscriber's lookups are enough for ten normal flights and the searches that go wrong", async () => {
  // Ten flights over the month, each found by its number first. Every one of
  // the numbers flies two legs, which takes two lookups.
  const w = world({ appleRoot: apple.root, env: packed });
  const purchase = await buy(), problems = [];
  for (let i = 0; i < 10; i++) {
    const who = await w.join("phone", { purchase });
    const legs = [["LHR", "JFK", 20], ["JFK", "SFO", 23]].map(([from, to, hours]) => pretendFlight({ code: "BA", number: String(500 + i), from, to, departs: w.now + hours * HOUR, minutes: 120, at: w.now }));
    w.source.flights = legs;
    const found = await w.call("GET", `/flights/number/BA${500 + i}/${legs[0].date}`, { pass: who.pass });
    const made = await w.follow(who, legs[0]);
    if (found.status !== 200 || made.status !== 200) problems.push(`flight ${i + 1}: ${found.status} ${made.status} ${made.body?.error?.code}`);
    // Five typing mistakes, and one flight nobody knows, which the app tries
    // again each day until it leaves: 20, 5 and 4 lookups.
    if (i % 2) await w.call("GET", `/flights/number/ZZ${100 + i}/${legs[0].date}`, { pass: who.pass });
    if (i < 4) await w.follow(who, ba(999, { departs: NOW + 70 * HOUR }));
    w.now += DAY;
  }
  assert.deepEqual(problems, []);
  assert.equal((await ask(w, "SELECT used FROM usage WHERE who LIKE 'b %' AND kind = 'search' AND period LIKE 'from%'"))[0].used, 29);
});

test("a lookup that wasn't made counts for nobody", async () => {
  const w = world({ flights: [ba()], appleRoot: apple.root, env: { ...packed, GUESTS_PER_MONTH: "1", LOOKUPS_PER_MONTH: "2" } });
  const own = async () => (await ask(w, "SELECT COALESCE(SUM(used), 0) AS n FROM usage WHERE who != 'all' AND kind = 'search'"))[0].n;
  await searching(w, await w.join("first"), 1);
  assert.equal(await own(), 2, "the person's, and the network's");
  assert.deepEqual(says(await searching(w, await w.join("second"), 2)), [503, "guests_full"]);
  assert.equal(await own(), 2);
  const buyer = await w.join("buyer", { purchase: await buy() });
  // Ten at the same moment are one lookup.
  await Promise.all(Array.from({ length: 10 }, () => w.look(buyer, ba(), false)));
  assert.equal(await own(), 3);
  assert.deepEqual(says(await searching(w, buyer, 4)), [503, "budget_used"]);
  assert.equal(await own(), 3);
});

test("under constant attack, subscribers still get every flight of the month", async () => {
  const flights = some(PLANS.pack.follows), purchases = await Promise.all(Array.from({ length: 10 }, (_, i) => buy({ originalTransactionId: `${i}`, transactionId: `${i}` })));
  const w = world({ flights, appleRoot: apple.root, env: { ...packed, LOOKUPS_PER_DAY: "4000", GUESTS_PER_DAY: "4000" } });
  let number = 1;
  const attack = async (times) => { for (let i = 0; i < times; i++) await searching(w, await w.join(`phone ${number}`), number++); };
  await attack(200);
  const refused = [];
  for (const [i, flight] of flights.entries()) {
    const { status, body } = await w.follow(await w.join(`buyer ${i % 10}`, { purchase: purchases[i % 10] }), flight);
    if (status !== 200) refused.push(`${i + 1}: ${body.error.code}`);
    await attack(3);
  }
  assert.deepEqual(refused, []);
  assert.equal(await counted(w, "guest"), guestsOf(PLANS.pack).guests);
});

test("once it is full, a flight followed weeks ago doesn't put the subscription on sale again", async () => {
  const far = Array.from({ length: 5 }, (_, i) => ba(700 + i, { departs: NOW + (10 + i) * DAY }));
  const w = world({ flights: far, appleRoot: apple.root, env: { ...packed, LOOKUPS_PER_MONTH: "6", GUESTS_PER_MONTH: "4", LOOKUPS_PER_SUBSCRIBER: "6" } });
  for (const [i, flight] of far.entries()) assert.equal((await w.follow(await w.join(), flight, times(NOW + (10 + i) * DAY))).body.state, "waiting");
  const buyer = await w.join("buyer", { purchase: await buy() });
  for (let i = 0; i < 6; i++) await searching(w, buyer, i + 1);
  assert.equal(await service(w), "full");
  const seen = new Set();
  for (; w.now < NOW + 15 * DAY; w.now += HOUR) { await run(w); seen.add(await service(w)); }
  assert.equal(w.source.follows.size, 5);
  // On 1 February a new month begins, and these days are all in January.
  assert.deepEqual([...seen], ["full"]);
});

test("strangers can't use up a day of the others either", async () => {
  const w = world({ flights: some(4), appleRoot: apple.root, env: { ...allowed("growth"), LOOKUPS_PER_DAY: "30", GUESTS_PER_DAY: "20" } });
  for (let i = 0; i < 40; i++) await searching(w, await w.join(`phone ${i}`), i + 1);
  assert.equal(await counted(w, "lookup"), 20);
  assert.equal((await w.follow(await w.join("buyer", { purchase: await buy() }), ba(201))).status, 200);
});

test("when the searches are used up for subscribers too, it says that it is full, and isn't sold", async () => {
  const w = world({ flights: some(9), appleRoot: apple.root, env: { ...packed, LOOKUPS_PER_MONTH: "4", GUESTS_PER_MONTH: "2" } });
  const buyer = await w.join("buyer", { purchase: await buy() });
  for (let i = 0; i < 3; i++) await searching(w, buyer, i + 1);
  assert.equal(await service(w), "working");
  await searching(w, buyer, 4);
  assert.equal(await service(w), "full");
  assert.equal((await w.call("GET", "/v1/status", { pass: buyer.pass })).body.service, "full");
  assert.deepEqual(says(await w.follow(buyer, ba(201))), [503, "budget_used"]);
});

test("every plan keeps a third of the searches for subscribers, and enough for each flight", () => {
  for (const [name, plan] of Object.entries(PLANS)) {
    const { guests, guestsPerDay } = guestsOf(plan);
    assert.ok(guests >= plan.lookups * 0.6 && guests <= plan.lookups * 0.7, name);
    assert.ok(guestsPerDay >= plan.perDay * 0.6 && guestsPerDay <= plan.perDay * 0.7, name);
    assert.ok(plan.perFlight >= 25, name);
  }
});

test("ten people opening the app at the same moment cost one lookup, however long each of them takes to ask", async () => {
  const w = world({ flights: [ba()] });
  const people = await Promise.all(Array.from({ length: 10 }, () => w.join()));
  for (const who of people) await w.follow(who, ba());
  const before = w.source.lookups;
  w.now += 3 * HOUR;
  // Each gets as far as reading what is known, and then waits its turn.
  const { prepare } = w.ctx.db;
  let i = 0;
  w.ctx.db.prepare = (sql) => {
    const made = prepare.call(w.ctx.db, sql);
    if (!sql.startsWith("INSERT INTO searches")) return made;
    const wait = 15 * i++;
    return { bind: (...values) => { const bound = made.bind(...values); return { ...bound, run: async () => { await new Promise((done) => setTimeout(done, wait)); return bound.run(); } }; } };
  };
  assert.deepEqual((await Promise.all(people.map((who) => w.look(who, ba())))).map(({ status }) => status), Array(10).fill(200));
  assert.equal(w.source.lookups - before, 1);
});

// GO_LIVE.md's trial: the free plan, one iPhone, two flights of the same day, one after the other, and somebody who keeps looking.
test("the free plan's lookups are enough for the owner's trial, also when no message comes", async () => {
  const flights = [pretendFlight({ departs: NOW + 8 * HOUR, at: NOW }), pretendFlight({ number: "175", departs: NOW + 14 * HOUR, at: NOW })];
  const w = world({ flights, env: allowed("free") });
  const owner = await w.join("the owner's iPhone"), refused = [];
  assert.equal((await w.follow(owner, flights[0])).status, 200);
  for (let quarter = 1; quarter <= 4 * 24; quarter++) {
    w.now += 15 * MIN;
    if (quarter === 4 * 9) assert.equal((await w.follow(owner, flights[1])).status, 200, "the second flight");
    await run(w);
    for (const flight of quarter < 4 * 9 ? flights.slice(0, 1) : flights) {
      const { status } = await w.look(owner, flight);
      if (status !== 200) refused.push(`${flight.flightNumber} after ${quarter / 4} hours: ${status}`);
    }
  }
  assert.deepEqual(refused, []);
  const { lookups, perFlight } = PLANS.free;
  assert.ok(await counted(w, "lookup") <= (lookups + 2 * perFlight) * 0.8, `${await counted(w, "lookup")} lookups`);
});

// MARK: Which flights stay counted

test("the status says which flights stay counted, so the app promises no more than that", async () => {
  // It can be looked up from 3.6 days ahead, and begins two days ahead.
  const soon = ba(400), later = ba(401, { departs: NOW + 3 * DAY });
  const w = world({ flights: [soon, later], appleRoot: apple.root });
  const who = await w.join("phone");
  const status = async (one = who) => (await w.call("GET", "/v1/status", { pass: one.pass })).body;
  const stop = async (made) => assert.equal((await w.call("DELETE", `/v1/follows/${made.body.id}`, { pass: who.pass })).status, 204);
  const names = async (one) => (await status(one)).counted.map((leg) => `${leg.number} ${leg.day} ${leg.from} ${leg.to}`);
  const name = (flight) => `BA${flight.flightNumber} ${flight.date} LHR JFK`;

  const early = await w.follow(who, later);
  assert.equal(early.body.state, "live", "it has been found, but nobody was asked to follow it yet");
  assert.deepEqual(await names(), []);
  await stop(early);
  assert.deepEqual([(await status()).free.left, await names()], [2, []], "given back, so following it again would use one");

  const near = await w.follow(who, soon);
  assert.deepEqual(await names(), [name(soon)]);
  await stop(near);
  assert.deepEqual([(await status()).free.left, await names()], [1, [name(soon)]]);
  assert.deepEqual(await names(await w.join("another phone")), []);

  // The same for what a subscription has counted, until it is refunded.
  await w.join("phone", { purchase: await buy(), pass: who.pass });
  assert.deepEqual(await names(), [name(soon)], "a free one from before");
  await stop(await w.follow(who, soon));
  const third = await w.follow(who, later);
  w.now += 2 * DAY;
  await run(w);
  await stop(third);
  assert.ok((await names()).includes(name(later)));
  await notice(w, { revocationDate: w.now, signedDate: LATER(60) });
  assert.ok(!(await names()).includes(name(later)));
});
