import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { pretendFlight } from "../local/pretend.js";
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
    "thread-id": FLIGHT, "interruption-level": "time-sensitive", "content-available": 1 } });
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

test("the last message ends it, and nobody can turn alerts on with nonsense", async () => {
  const { w, who } = await followed();
  await w.webhook({ follow: "sub_1", type: "subscription.completed", flight: flight({ phase: "arrived", belt: "4", depAct: DEPARTS, arrAct: DEPARTS + 8 * HOUR, at: NOW + 1000 }) });
  assert.deepEqual(w.push.sent.map((m) => m.payload.aps.alert.title), ["Baggage claim 4"]);
  assert.equal((await w.ctx.db.prepare("SELECT upstream_state AS s FROM flights").first()).s, "done");
  assert.equal((await w.allowPush(who, { token: "../../etc" })).status, 400);
  assert.equal((await w.allowPush(who, { token: "simulator-x" })).status, 400);
});
