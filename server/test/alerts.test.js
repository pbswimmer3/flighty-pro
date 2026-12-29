import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { pretendFlight } from "../local/pretend.js";
import { payload } from "../src/alerts.js";
import { changesBetween } from "../src/changes.js";
import { read } from "../src/sources/flightbyte.js";
import { tick } from "../src/timer.js";
import { FLIGHT, HOUR, MIN, NOW, world } from "./helpers.js";

const DEPARTS = Date.UTC(2027, 0, 12, 15, 0);
const { cases } = JSON.parse(readFileSync(new URL("change-cases.json", import.meta.url), "utf8"));

function snapshot({ status = "scheduled", ...change }) {
  const at = (minutes, from) => (minutes === undefined ? null : from + minutes * MIN);
  const raw = pretendFlight({ departs: DEPARTS, phase: status, ...change, depEst: at(change.depEst, DEPARTS), depAct: at(change.depAct, DEPARTS), arrEst: at(change.arrEst, DEPARTS + 8 * HOUR) });
  return read(raw, raw.date);
}

for (const { name, old, new: now, says } of cases) {
  test(`wording: ${name}`, () => {
    const said = changesBetween(snapshot(old), snapshot(now)).map(({ kind, title, body }) => [kind, title, body]);
    // Newer systems put a narrow space before PM.
    assert.deepEqual(said.map((line) => line.map((text) => text.replaceAll("\u202f", " "))), says);
  });
}

test("a phone set to 24 hours reads 24-hour times", () => {
  assert.equal(changesBetween(snapshot({}), snapshot({ depEst: 45, arrEst: 45 }), { is24h: true })[0].body, "Now departing 15:45 from LHR.");
});

// MARK: From the source's message to the phone

const flight = (extra = {}) => pretendFlight({ departs: DEPARTS, at: NOW, gate: "B36", ...extra });
async function followed(options) {
  const w = world({ flights: [flight()], ...options });
  const who = await w.join();
  await w.follow(who, flight());
  await w.allowPush(who);
  return { w, who };
}

test("a gate change reaches the phone once, however often it is sent", async () => {
  const { w } = await followed();
  const change = { follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }), id: "evt_same" };
  assert.equal((await w.webhook(change)).status, 200);
  assert.equal((await w.webhook(change)).status, 200);
  assert.equal(w.push.sent.length, 1);
  const [{ token, env, collapse, payload }] = w.push.sent;
  assert.deepEqual([token, env, collapse], ["ab".repeat(32), "production", `${FLIGHT}.gateChange`]);
  assert.deepEqual(payload, { aps: { alert: { title: "BA 117 gate change", body: "Terminal 5, gate C62 — moved from B36." }, sound: "default",
    "thread-id": FLIGHT, "interruption-level": "time-sensitive", "content-available": 1, "mutable-content": 1 }, news: payload.news });
});

test("an alert brings the flight along, in the words the app reads", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", depEst: DEPARTS + 45 * MIN, arrEst: DEPARTS + 8 * HOUR + 45 * MIN, at: NOW + 1000 }) });
  assert.equal(w.push.sent.length, 2);
  const [read] = (await w.look(who, flight())).body;
  for (const { payload: sent } of w.push.sent) {
    assert.deepEqual(JSON.parse(JSON.stringify(sent.news)), JSON.parse(JSON.stringify(read)));
    assert.equal(sent.news.departure.gate, "C62");
    assert.equal(sent.news.updated, new Date(NOW + 1000).toISOString(), "so that the older of two can be told");
    assert.ok(JSON.stringify(sent).length < 1500);
  }
});

test("an alert that waited brings what is known by then", async () => {
  const { w } = await followed();
  w.push.answer = "failed";
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }) });
  w.push.answer = "sent";
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "D1", at: NOW + 2000 }) });
  w.now += 5 * MIN;
  await tick(w.ctx);
  const said = w.push.sent.slice(1).map(({ payload: { aps, news } }) => [aps.alert.body, news.departure.gate]);
  assert.deepEqual(said.sort(), [["Terminal 5, gate C62 — moved from B36.", "D1"], ["Terminal 5, gate D1 — moved from C62.", "D1"]]);
});

test("an alert goes out without the flight when that is gone, or too long for Apple", () => {
  const alert = { title: "BA 117 gate change", body: "Terminal 5, gate C62.", kind: "gateChange", flight: FLIGHT };
  for (const message of [payload(alert), payload(alert, { number: "é".repeat(2000) })]) {
    assert.equal(message.news, undefined);
    assert.equal(message.aps["mutable-content"], undefined, "nothing for the extension to do");
    assert.equal(message.aps.alert.title, "BA 117 gate change");
  }
});

test("the app then reads what the alert said, without another paid lookup", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }) });
  assert.equal((await w.look(who, flight())).body[0].departure.gate, "C62");
  assert.equal(w.source.lookups, 1);
});

test("a message with a bad signature changes nothing", async () => {
  const { w, who } = await followed();
  assert.equal((await w.webhook({ secret: "someone else", follow: "sub_1", flight: flight({ phase: "cancelled", at: NOW + 1 }) })).status, 401);
  assert.equal(w.push.sent.length, 0);
  assert.equal((await w.look(who, flight())).body[0].status, "Expected");
});

test("messages that overtake each other don't bring old news back", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 2000 }) });
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "B40", at: NOW + 1000 }) });
  assert.equal(w.push.sent.length, 1);
  assert.equal((await w.look(who, flight())).body[0].departure.gate, "C62");
});

test("everyone who follows it is told, each as they asked", async () => {
  const w = world({ flights: [flight()] });
  const setups = [{ token: "a1".repeat(32) }, { token: "a2".repeat(32), off: ["gate"] }, { token: "a3".repeat(32), is24h: true, env: "development" }, { token: "" }];
  for (const setup of setups) {
    const who = await w.join();
    await w.follow(who, flight());
    await w.allowPush(who, setup);
  }
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", depEst: DEPARTS + 45 * MIN, arrEst: DEPARTS + 8 * HOUR + 45 * MIN, at: NOW + 1000 }) });
  const told = Object.groupBy(w.push.sent, (m) => m.token.slice(0, 2));
  assert.deepEqual(Object.fromEntries(Object.entries(told).map(([k, v]) => [k, v.length])), { a1: 2, a2: 1, a3: 2 });
  assert.equal(told.a3[0].env, "development");
  assert.match(told.a3[0].payload.aps.alert.body, /15:45/);
});

test("a dead address is forgotten; a failure is tried again for half an hour", async () => {
  const { w } = await followed();
  w.push.answer = "failed";
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }) });
  assert.equal(w.push.sent.length, 1);
  w.push.answer = "sent";
  w.now += 5 * MIN;
  await tick(w.ctx);
  assert.equal(w.push.sent.length, 2);
  await tick(w.ctx);
  assert.equal(w.push.sent.length, 2, "sent is sent");

  w.push.answer = "gone";
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "D1", at: w.now }) });
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "D2", at: w.now + 1 }) });
  assert.equal(w.push.sent.length, 3);
});

test("a message that couldn't be saved is not lost", async () => {
  const { w } = await followed();
  const batch = w.ctx.db.batch;
  w.ctx.db.batch = async () => { throw new Error("disk"); };
  const change = { follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }), id: "evt_1" };
  assert.equal((await w.webhook(change)).status, 500, "so the source sends it again");
  w.ctx.db.batch = batch;
  assert.equal((await w.webhook(change)).status, 200);
  assert.equal(w.push.sent.length, 1);
});

test("a restored phone doesn't get everything twice", async () => {
  const { w } = await followed();
  const again = await w.join();
  await w.follow(again, flight());
  await w.allowPush(again);
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }) });
  assert.equal(w.push.sent.length, 1);
});

test("when the source's messages stop, the server looks for itself and still tells", async () => {
  const { w } = await followed();
  w.now = DEPARTS - 3 * HOUR;
  w.source.flights[0] = flight({ phase: "cancelled", at: w.now });
  await tick(w.ctx);
  assert.equal(w.source.lookups, 2);
  assert.equal(w.push.sent[0].payload.aps.alert.title, "BA 117 cancelled");
  await tick(w.ctx);
  assert.equal(w.source.lookups, 2, "over is over");
});

test("a follow the source stopped, or that missed something, is resumed at no cost", async () => {
  const { w } = await followed();
  const state = async () => (await w.ctx.db.prepare("SELECT upstream_state AS s FROM flights").first()).s;
  await w.webhook({ follow: "sub_1", type: "subscription.suspended", flight: flight({ at: NOW + 1000 }) });
  assert.equal(await state(), "paused");
  await tick(w.ctx);
  assert.equal(await state(), "on");

  // Its messages stopped without a word. Looking finds the change; then it is resumed.
  w.source.follows.get("sub_1").isPaused = true;
  w.now = DEPARTS - 3 * HOUR;
  w.source.flights[0] = flight({ gate: "C62", at: w.now });
  await tick(w.ctx);
  await tick(w.ctx);
  assert.deepEqual([await state(), w.source.running, w.source.follows.size], ["on", 1, 1]);
  assert.equal(w.push.sent.length, 1);
});

test("a message without the time its facts are from still counts", async () => {
  const { w } = await followed();
  const change = flight({ gate: "C62" });
  delete change.fetchedAt;
  w.now += MIN;
  await w.webhook({ follow: "sub_1", flight: change });
  assert.equal(w.push.sent.length, 1);
});

test("a hundred people on one flight are all told, once each, within what Cloudflare allows", async () => {
  const w = world({ flights: [flight()] });
  const count = 100;
  await w.ctx.db.batch(Array.from({ length: count }, (_, i) => [
    w.ctx.db.prepare("INSERT INTO installs (id, seen_at, push_token, push_env, push_prefs) VALUES (?, ?, ?, 'production', '{}')").bind(`i${i}`, NOW, `token${i}`),
    w.ctx.db.prepare("INSERT INTO follows (id, install, who, leg, flight, kind, created_at) VALUES (?, ?, ?, ?, ?, 'free', ?)").bind(`f${i}`, `i${i}`, `i i${i}`, "BA117:2027-01-12@LHR-JFK", FLIGHT, NOW),
  ]).flat());
  await w.follow(await w.join(), flight());
  // 48 requests to others in each run, as in worker.js.
  let before = 0;
  w.ctx.fetchesLeft = () => 48 - (w.push.sent.length - before);
  await w.webhook({ follow: "sub_1", flight: flight({ gate: "C62", at: NOW + 1000 }) });
  assert.equal(w.push.sent.length, 48);
  for (let i = 0; i < 3; i++) { before = w.push.sent.length; w.now += 5 * MIN; await tick(w.ctx); await w.settle(); }
  assert.equal(w.push.sent.length, count);
  assert.equal(new Set(w.push.sent.map((m) => m.token)).size, count);
});

test("the last message ends it, and nobody can turn alerts on with nonsense", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", type: "subscription.completed", flight: flight({ phase: "arrived", belt: "4", depAct: DEPARTS, arrAct: DEPARTS + 8 * HOUR, at: NOW + 1000 }) });
  assert.deepEqual(w.push.sent.map((m) => m.payload.aps.alert.title), ["Baggage claim 4"]);
  assert.equal((await w.ctx.db.prepare("SELECT upstream_state AS s FROM flights").first()).s, "done");
  assert.equal((await w.allowPush(who, { token: "../../etc" })).status, 400);
  assert.equal((await w.allowPush(who, { token: "simulator-x" })).status, 400);
});

test("a source that only names another airport has diverted the flight", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", flight: flight({ phase: "en_route", depAct: DEPARTS, at: NOW + 1000 }) });
  w.push.sent.length = 0;
  const elsewhere = flight({ to: "BOS", phase: "en_route", depAct: DEPARTS, arrEst: DEPARTS + 6 * HOUR, arrGate: "E7", at: NOW + 2000 });
  await w.webhook({ follow: "sub_1", flight: elsewhere });
  assert.deepEqual(w.push.sent.map(({ payload }) => payload.aps.alert), [{ title: "BA 117 diverted", body: "The flight is no longer heading to JFK." }]);
  // It is still found under the name it was followed by, and the app hears both.
  const [seen] = (await w.look(who, flight())).body;
  assert.deepEqual([seen.live, seen.status, seen.arrival.airport.iata], [true, "Diverted", "BOS"]);
  // Down, but not where it was going.
  await w.webhook({ follow: "sub_1", flight: flight({ to: "BOS", phase: "arrived", depAct: DEPARTS, arrGate: "E7", belt: "2", at: NOW + 3000 }) });
  assert.equal((await w.look(who, flight())).body[0].status, "Diverted");
  assert.equal(w.push.sent.length, 1);
});

test("another flight of the same number is never taken for a diversion", async () => {
  const { w, who } = await followed({ env: { PUBLIC_URL: "" } });
  w.source.flights.splice(0, 1, flight({ to: "BOS", departs: DEPARTS + 5 * HOUR, gate: "Z9", at: NOW + 1000 }));
  w.now += 3 * HOUR;
  const [seen] = (await w.look(who, flight())).body;
  assert.deepEqual([seen.status, seen.arrival.airport.iata, seen.departure.gate], ["Expected", "JFK", "B36"]);
  assert.equal(w.push.sent.length, 0);
});

test("a message about a flight from another airport is not about this one", async () => {
  // One number, two legs: LHR to JFK is followed, and BOS to ORD is told about.
  const { w, who } = await followed();
  const other = { from: "BOS", to: "ORD", at: NOW + 1000 };
  for (const [name, message] of Object.entries({
    "another airport": flight({ ...other, gate: "Z9" }),
    "another airport, at the same time": flight({ ...other, departs: DEPARTS, phase: "cancelled" }),
    "the same airport, hours later": flight({ to: "BOS", departs: DEPARTS + 5 * HOUR, gate: "Z9", at: NOW + 1000 }),
  })) {
    assert.equal((await w.webhook({ follow: "sub_1", flight: message })).status, 200, name);
    assert.deepEqual(w.push.sent.map(({ payload }) => payload.aps.alert.title), [], name);
    const [seen] = (await w.look(who, flight())).body;
    assert.deepEqual([seen.status, seen.arrival.airport.iata, seen.departure.gate], ["Expected", "JFK", "B36"], name);
  }
  // What it says about the follow itself still counts.
  await w.webhook({ follow: "sub_1", type: "subscription.suspended", flight: flight(other) });
  assert.equal((await w.ctx.db.prepare("SELECT upstream_state AS s FROM flights").first()).s, "paused");
});

test("the phone hears that the terminal has moved, before there is a gate", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", flight: flight({ terminal: "3", gate: null, at: NOW + 1000 }) });
  assert.deepEqual(w.push.sent.map(({ payload }) => [payload.aps.alert.title, payload.aps["interruption-level"]]), [["BA 117 terminal change", "time-sensitive"]]);
  const [seen] = (await w.look(who, flight())).body;
  assert.deepEqual([seen.departure.terminal, seen.departure.gate], ["3", undefined]);
});
