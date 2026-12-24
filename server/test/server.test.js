import assert from "node:assert/strict";
import test from "node:test";
import { pretendFlight } from "../local/pretend.js";
import { localD1 } from "../local/d1.js";
import { tick } from "../src/timer.js";
import { money } from "../src/usage.js";
import { DAY, FLIGHT, HOUR, MIN, NOW, world } from "./helpers.js";

const ba = (extra = {}) => pretendFlight({ code: "BA", number: "117", from: "LHR", to: "JFK", departs: NOW + 5 * HOUR, gate: "B36", at: NOW, ...extra });

test("no pass, a made-up pass and a pass from another server are all turned away", async () => {
  const w = world({ flights: [ba()] });
  assert.equal((await w.look({}, ba())).status, 401);
  assert.equal((await w.look({ pass: "fd1.abc.9999999999999.00" }, ba())).status, 401);
  const other = world({ env: { SESSION_SECRET: "y".repeat(40) } });
  assert.equal((await w.look(await other.join(), ba())).status, 401);
  assert.equal(w.source.lookups, 0);
});

test("a pass needs proof: an iPhone Apple knows, or a purchase", async () => {
  const w = world();
  assert.equal((await w.call("POST", "/v1/session", { body: {} })).status, 401);
  assert.equal((await w.call("POST", "/v1/session", { body: { device: "fake" } })).status, 401);
  w.device.isDown = true;
  const down = await w.call("POST", "/v1/session", { body: { device: "phone" } });
  assert.deepEqual([down.status, down.body.error.code], [503, "apple_down"]);
});

test("a search gives the schedule and keeps the live details for people who follow", async () => {
  const w = world({ flights: [ba({ depEst: NOW + 6 * HOUR })] });
  const who = await w.join();
  const { status, body } = await w.look(who, ba(), false);
  assert.equal(status, 200);
  assert.equal(body.length, 1);
  assert.equal(body[0].number, "BA 117");
  assert.equal(body[0].departure.scheduledTime.utc, "2027-01-12 15:00Z");
  assert.equal(body[0].arrival.scheduledTime.utc, "2027-01-12 23:00Z");
  assert.equal(body[0].callSign, "BAW117");
  assert.equal(body[0].live, false);
  assert.equal(body[0].departure.gate, undefined);
  assert.equal(body[0].departure.revisedTime, undefined);
  assert.equal(body[0].aircraft, undefined);
});

test("a cancelled flight says so to everyone", async () => {
  const w = world({ flights: [ba({ phase: "cancelled" })] });
  assert.equal((await w.look(await w.join(), ba())).body[0].status, "Canceled");
});

test("a number with two legs gives both", async () => {
  const flights = [pretendFlight({ code: "WF", number: "163", from: "OSL", to: "HOV", departs: NOW + 2 * HOUR, minutes: 70 }),
    pretendFlight({ code: "WF", number: "163", from: "HOV", to: "BGO", departs: NOW + 4 * HOUR, minutes: 55 })];
  const w = world({ flights });
  const { body } = await w.look(await w.join(), flights[0], false);
  assert.deepEqual(body.map((f) => f.departure.airport.iata), ["OSL", "HOV"]);
});

test("ten people following one flight cost one lookup and one follow", async () => {
  const w = world({ flights: [ba()] });
  const people = await Promise.all(Array.from({ length: 10 }, () => w.join()));
  const answers = await Promise.all(people.map((who) => w.follow(who, ba())));
  assert.deepEqual(answers.map((a) => a.status), Array(10).fill(200));
  const looks = await Promise.all(people.map((who) => w.look(who, ba())));
  assert.ok(looks.every((l) => l.body[0].live && l.body[0].departure.gate === "B36"));
  assert.equal(w.source.lookups, 1);
  assert.equal(w.source.follows.size, 1);
  const [made] = w.source.follows.values();
  assert.equal(made.webhookUrl, "https://made-up.example/v1/webhooks/flights");
  assert.equal(made.origin, "LHR");
});

test("the source's follow ends only when the last person leaves", async () => {
  const w = world({ flights: [ba()] });
  const [a, b] = [await w.join(), await w.join()];
  const first = (await w.follow(a, ba())).body.id, second = (await w.follow(b, ba())).body.id;
  assert.equal((await w.call("DELETE", `/v1/follows/${first}`, { pass: b.pass })).status, 204);
  assert.equal(w.source.follows.size, 1, "someone else's follow can't be ended");
  await w.call("DELETE", `/v1/follows/${first}`, { pass: a.pass });
  assert.equal(w.source.follows.size, 1);
  await w.call("DELETE", `/v1/follows/${second}`, { pass: b.pass });
  assert.equal(w.source.running, 0);
});

test("someone who comes after the last one left costs no second follow, and gets messages again", async () => {
  const w = world({ flights: [ba()] });
  const [a, b] = [await w.join(), await w.join()];
  const { id } = (await w.follow(a, ba())).body;
  await w.call("DELETE", `/v1/follows/${id}`, { pass: a.pass });
  assert.equal(w.source.running, 0);
  assert.equal((await w.follow(b, ba())).status, 200);
  assert.deepEqual([w.source.follows.size, w.source.running], [1, 1]);
  await w.call("DELETE", `/v1/follows/${(await w.follow(b, ba())).body.id}`, { pass: b.pass });
  w.now = Math.ceil((NOW + 13 * HOUR + 3 * DAY) / HOUR) * HOUR;
  await tick(w.ctx);
  await w.settle();
  assert.equal(w.source.follows.size, 0, "nothing is left waiting at the source");
});

test("a lost answer doesn't cost a second follow", async () => {
  const w = world({ flights: [ba()] });
  const who = await w.join();
  w.source.losesAnswers = true;
  assert.equal((await w.follow(who, ba())).status, 200);
  w.source.losesAnswers = false;
  assert.equal((await w.follow(who, ba())).status, 200);
  assert.equal(w.source.follows.size, 1);
  assert.equal(w.device.bits.get(who.device), 1);

  // The same when the server itself stopped half-way.
  await w.ctx.db.prepare("UPDATE flights SET upstream_state = 'starting', upstream_id = NULL, upstream_at = ?").bind(w.now).run();
  w.now += 6 * MIN;
  await tick(w.ctx);
  const state = async () => (await w.ctx.db.prepare("SELECT upstream_state AS s FROM flights").first()).s;
  assert.equal(await state(), "starting", "it may still be under way");
  w.now += 6 * MIN;
  await tick(w.ctx);
  assert.equal(await state(), "on");
  assert.equal(w.source.follows.size, 1);
});

test("a source that names a follow it already has, instead of giving it, is understood", async () => {
  const w = world({ flights: [ba()] });
  const real = w.source.fetch;
  await w.follow(await w.join(), ba());
  await w.ctx.db.prepare("UPDATE flights SET upstream_state = 'none', upstream_id = NULL").run();
  w.source.fetch = (request) => (request.method === "POST" ? new Response("{}", { status: 409 }) : real(request));
  await w.follow(await w.join(), ba());
  assert.equal((await w.ctx.db.prepare("SELECT upstream_id AS id FROM flights").first()).id, "sub_1");
});

test("no such flight is remembered, and a far-off day costs nothing", async () => {
  const w = world();
  const who = await w.join();
  for (let i = 0; i < 3; i++) {
    const { status, body, text } = await w.look(who, ba());
    assert.deepEqual([status, body.error.code], [404, "not_found"]);
    assert.ok(!text.includes("SECRET"));
  }
  assert.equal(w.source.lookups, 1);
  assert.equal((await w.look(who, ba({ departs: NOW + 20 * DAY }))).body.error.code, "out_of_reach");
  assert.equal(w.source.lookups, 1);
});

test("nonsense is refused before it reaches anything", async () => {
  const w = world();
  const who = await w.join();
  for (const path of ["/flights/number/!!/2027-01-12", "/flights/number/BA117/tomorrow", "/flights/number/BA117/2027-13-45", "/flights/number/123456/2027-01-12", "/nothing"]) {
    assert.equal((await w.call("GET", path, { pass: who.pass })).status, 404, path);
  }
  const bad = { number: "BA117", day: "2027-01-12", from: "LHR'--", to: "JFK", flight: FLIGHT };
  assert.equal((await w.call("POST", "/v1/follows", { pass: who.pass, body: bad })).status, 400);
  assert.equal(w.source.lookups, 0);
});

// MARK: Limits

test("one phone can't spoil a far-off flight for everyone else", async () => {
  const w = world();
  const flight = ba({ departs: NOW + 20 * DAY });
  const who = await w.join();
  const at = (from, hours) => ({ departure: new Date(from).toISOString(), arrival: new Date(from + hours * HOUR).toISOString() });
  for (const wrong of [at(NOW + 25 * DAY, 8), at(NOW + 15 * DAY, 8), at(NOW + 20 * DAY, 40), {}]) {
    assert.equal((await w.follow(who, flight, wrong)).status, 404);
  }
  assert.equal((await w.follow(who, flight, at(NOW + 20 * DAY, 8))).body.state, "waiting");
});

test("one person's searches run out for the day, and come back the next", async () => {
  const flights = Array.from({ length: 4 }, (_, i) => ba({ number: String(200 + i) }));
  const w = world({ flights, env: { SEARCHES_PER_PERSON: "2" } });
  const who = await w.join();
  assert.equal((await w.look(who, flights[0])).status, 200);
  assert.equal((await w.look(who, flights[1])).status, 200);
  assert.equal((await w.look(who, flights[0])).status, 200, "asked before, so it costs nothing");
  const refused = await w.look(who, flights[2]);
  assert.deepEqual([refused.status, refused.body.error.code], [429, "daily_limit"]);
  assert.equal(Number(refused.headers.get("retry-after")), 14 * 3600);
  assert.equal((await w.look(await w.join(), flights[2])).status, 200, "someone else still can");
  w.now += 15 * HOUR;
  assert.equal((await w.look(who, flights[3])).status, 200);
});

test("the month's budget is for everyone together", async () => {
  const flights = Array.from({ length: 4 }, (_, i) => ba({ number: String(200 + i) }));
  const w = world({ flights, env: { LOOKUPS_PER_MONTH: "2" } });
  assert.equal((await w.look(await w.join(), flights[0])).status, 200);
  assert.equal((await w.look(await w.join(), flights[1])).status, 200);
  const refused = await w.look(await w.join(), flights[2]);
  assert.deepEqual([refused.status, refused.body.error.code], [503, "budget_used"]);
  assert.equal(w.source.lookups, 2);
  assert.equal((await w.look(await w.join(), flights[1])).status, 200, "what is already known still is");
});

test("no follow is made past the month's budget, and the free flight isn't taken", async () => {
  const flights = [ba(), ba({ number: "175" })];
  const w = world({ flights, env: { FOLLOWS_PER_MONTH: "1" } });
  assert.equal((await w.follow(await w.join(), flights[0])).status, 200);
  const late = await w.join();
  const refused = await w.follow(late, flights[1]);
  assert.deepEqual([refused.status, refused.body.error.code], [503, "budget_used"]);
  assert.equal(w.device.bits.get(late.device) ?? 0, 0);
  assert.equal((await w.follow(late, flights[0])).status, 200, "a flight already followed costs nothing more");
});

test("the switch stops every paid call", async () => {
  const w = world({ flights: [ba()], env: { PAID_CALLS: "off" } });
  const who = await w.join();
  assert.equal((await w.look(who, ba())).body.error.code, "paused");
  assert.equal((await w.follow(who, ba())).body.error.code, "paused");
  assert.equal((await w.call("GET", "/v1/status", { pass: who.pass })).body.service, "paused");
  await tick(w.ctx);
  assert.equal(w.source.hosts.size, 0);
});

test("paid calls are off unless they are switched on", async () => {
  assert.equal((await money({ ...world({ flights: [ba()] }).ctx, db: localD1() })).isOn, false, "nothing was ever said about it");
  for (const paid of ["off", "true", ""]) assert.equal((await money(world({ env: { PAID_CALLS: paid } }).ctx)).isOn, false, paid);
  assert.equal((await money(world().ctx)).isOn, true);
});

test("401, 402, 403 and 429 from the source pause it, and none of its text gets out", async () => {
  for (const status of [401, 402, 403, 429]) {
    const w = world({ flights: [ba()] });
    w.source.refuse = status;
    const refused = await w.look(await w.join(), ba());
    assert.deepEqual([refused.status, refused.body.error.code], [503, "paused"], String(status));
    assert.ok(!refused.text.includes("SECRET"));
    w.source.refuse = null;
    assert.equal((await w.look(await w.join(), ba({ number: "175" }))).body.error.code, "paused");
    w.now += (status === 429 ? 3 * MIN : 7 * HOUR);
    assert.equal((await w.look(await w.join(), ba({ number: "175" }))).body.error.code, "not_found", "it asks again later");
  }
});

test("a plan with no follows left refuses new ones only; the rest goes on", async () => {
  const flights = [ba(), ba({ number: "175" }), ba({ number: "179" })];
  const w = world({ flights });
  w.source.followsLeft = 1;
  const first = await w.join(), second = await w.join();
  assert.equal((await w.follow(first, flights[0])).status, 200);
  const refused = await w.follow(second, flights[1]);
  assert.deepEqual([refused.status, refused.body.error.code], [503, "budget_used"]);
  assert.ok(!refused.text.includes("SECRET"));
  const { body } = await w.call("GET", "/v1/status", { pass: second.pass });
  assert.deepEqual([body.service, body.free.left], ["full", 2], "and no free flight is gone");
  assert.equal((await w.look(second, flights[2], false)).status, 200, "looking still works");
  assert.equal((await w.follow(second, flights[0])).status, 200, "so does one that is followed already");
  w.source.followsLeft = 3;
  w.now += 6 * HOUR + MIN;
  assert.equal((await w.call("GET", "/v1/status", { pass: (await w.join()).pass })).body.service, "working", "a bigger plan is noticed");
});

test("a source that is down is a 503, and asked again next time", async () => {
  const w = world({ flights: [ba()] });
  w.source.refuse = "down";
  assert.equal((await w.look(await w.join(), ba())).body.error.code, "source_down");
  w.source.refuse = null;
  assert.equal((await w.look(await w.join(), ba())).status, 200);
});

test("a follower gets the last known answer while it is fresh enough, then an honest refusal", async () => {
  const w = world({ flights: [ba({ departs: NOW + HOUR })] });
  const who = await w.join();
  await w.follow(who, ba({ departs: NOW + HOUR }));
  w.source.refuse = "down";
  w.now += 50 * MIN;
  assert.equal((await w.look(who, ba({ departs: NOW + HOUR }))).status, 503, "nearly an hour old, an hour before departure");
  const w2 = world({ flights: [ba({ departs: NOW + 30 * HOUR })] });
  const far = await w2.join();
  await w2.follow(far, ba({ departs: NOW + 30 * HOUR }));
  w2.source.refuse = "down";
  w2.now += 50 * MIN;
  assert.equal((await w2.look(far, ba({ departs: NOW + 30 * HOUR }))).status, 200);
});

// MARK: What is kept and what is written down

test("the key goes to one host only", async () => {
  const w = world({ flights: [ba()] });
  await w.follow(await w.join(), ba());
  assert.deepEqual([...w.source.hosts], ["api.flightbyte.dev"]);
  assert.deepEqual([...w.source.keys], ["made-up key"]);
});

test("no log line names a flight, a person or a key", async () => {
  const lines = [];
  const { logger } = await import("../src/log.js");
  const w = world({ flights: [ba()] });
  w.ctx.log = logger((line) => lines.push(line));
  const who = await w.join();
  await w.follow(who, ba());
  await w.look(who, ba());
  await w.webhook({ follow: "sub_1", flight: ba({ gate: "C1", at: NOW + 1 }) });
  w.ctx.log("mistake", { flight: "BA117", install: who.pass, kind: "a".repeat(80) });
  assert.ok(lines.length >= 5);
  const all = lines.join("\n");
  for (const secret of ["117", "LHR", who.pass, who.pass.split(".")[1], who.device, FLIGHT, "made-up key"]) assert.ok(!all.includes(secret), secret);
});

test("two days after landing nothing about the flight is left", async () => {
  const w = world({ flights: [ba()] });
  await w.follow(await w.join(), ba());
  w.now += 13 * HOUR + 3 * DAY;
  await tick(w.ctx);
  for (const table of ["flights", "follows", "events", "outbox", "searches"]) {
    assert.equal((await w.ctx.db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).first()).n, 0, table);
  }
});

test("someone can have everything about them deleted", async () => {
  const w = world({ flights: [ba()] });
  const who = await w.join();
  await w.follow(who, ba());
  await w.allowPush(who);
  assert.equal((await w.call("DELETE", "/v1/me", { pass: who.pass })).status, 204);
  assert.equal(w.source.running, 0);
  assert.equal((await w.ctx.db.prepare("SELECT COUNT(*) AS n FROM taken").first()).n, 0);
  assert.equal((await w.ctx.db.prepare("SELECT COUNT(*) AS n FROM installs").first()).n, 0);
  assert.equal((await w.look(who, ba())).status, 401);
});

test("whether it takes on flights, and what a subscription includes, anyone may ask without becoming known", async () => {
  const about = async (env) => {
    const w = world({ env });
    const { status, body } = await w.call("GET", "/v1/service");
    assert.equal(status, 200);
    assert.equal((await w.ctx.db.prepare("SELECT COUNT(*) AS n FROM installs").first()).n, 0, "somebody was written down");
    assert.equal(w.source.lookups, 0);
    return body;
  };
  assert.deepEqual(await about({}), { service: "working", plan: { flightsPerMonth: 10 } });
  assert.deepEqual(await about({ FLIGHTS_PER_BUYER: "12" }), { service: "working", plan: { flightsPerMonth: 12 } });
  assert.equal((await about({ FOLLOWS_PER_MONTH: "0" })).service, "full");
  assert.equal((await about({ PAID_CALLS: "off" })).service, "paused");
});
