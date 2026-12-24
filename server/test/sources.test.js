import assert from "node:assert/strict";
import test from "node:test";
import { pretendFlight, pretendWebhook } from "../local/pretend.js";
import { avinor, find, merge } from "../src/sources/avinor.js";
import { flightByte, read } from "../src/sources/flightbyte.js";
import { answer } from "../src/snapshot.js";
import { HOUR, MIN, NOW, WEBHOOK_SECRET, world } from "./helpers.js";

const departs = NOW + 5 * HOUR;
const reading = (extra) => { const raw = pretendFlight({ departs, at: NOW, ...extra }); return read(raw, raw.date); };

test("times are gate times, worked out from the runway when that is all there is", () => {
  const up = reading({ phase: "en_route", runwayOut: departs + 40 * MIN });
  assert.equal(up.dep.actual, departs + 25 * MIN, "15 minutes of planned taxiing");
  const down = reading({ phase: "landed", depAct: departs, runwayIn: departs + 480 * MIN });
  assert.equal(down.arr.actual, null, "on the ground isn't at the gate");
  assert.equal(down.arr.estimated, departs + 489 * MIN);
  const gate = reading({ phase: "arrived", arrAct: departs + 470 * MIN });
  assert.equal(gate.arr.actual, departs + 470 * MIN);
});

test("who really flies it, and no made-up call sign for them", () => {
  const partner = reading({ operatedBy: "Operated by Example Link on behalf of Example" });
  assert.equal(partner.operatedBy, "Example Link");
  assert.equal(answer(partner, { live: true }).callSign, undefined);
  assert.equal(answer(reading(), { live: true }).callSign, "BAW117");
});

test("an answer with holes in it is no answer, and odd phases are harmless", () => {
  for (const raw of [null, {}, { departure: {}, arrival: {} }]) assert.equal(read(raw, "2027-01-12"), null);
  assert.equal(reading({ phase: "something new" }).status, "scheduled");
  assert.equal(reading({ phase: "redirected" }).status, "diverted");
});

test("the answer has the fields the app reads", () => {
  const full = answer(reading({ phase: "arrived", depEst: departs + 5 * MIN, depAct: departs + 6 * MIN, arrAct: departs + 480 * MIN, gate: "B36", arrGate: "4", belt: "7" }), { live: true });
  assert.deepEqual(full, {
    number: "BA 117", airline: { name: "British Airways", iata: "BA" }, live: true, status: "Arrived", operatedBy: undefined, callSign: "BAW117",
    departure: { airport: { iata: "LHR" }, scheduledTime: { utc: "2027-01-12 15:00Z" }, revisedTime: { utc: "2027-01-12 15:05Z" }, runwayTime: { utc: "2027-01-12 15:06Z" }, terminal: "5", gate: "B36" },
    arrival: { airport: { iata: "JFK" }, scheduledTime: { utc: "2027-01-12 23:00Z" }, revisedTime: undefined, runwayTime: { utc: "2027-01-12 23:00Z" }, terminal: "7", gate: "4", baggageBelt: "7" },
    aircraft: { model: "Boeing 777-300ER", reg: "G-TEST" }, updated: new Date(NOW).toISOString(), credit: undefined,
  });
});

test("a webhook counts only with the right signature, soon after it was signed", async () => {
  const source = flightByte({ key: "k", webhookSecret: WEBHOOK_SECRET, fetch: () => assert.fail("nothing to fetch") });
  const flight = pretendFlight({ departs, at: NOW, gate: "C1" });
  const check = async (options, change = (x) => x, now = NOW) => {
    const request = await pretendWebhook({ secret: WEBHOOK_SECRET, follow: "sub_1", flight, at: NOW, ...options });
    const raw = new Uint8Array(await request.arrayBuffer());
    return source.readWebhook(request.headers, change(raw), now);
  };
  const good = await check({ id: "evt_a" });
  assert.deepEqual([good.eventID, good.followID, good.isLast, good.snapshot.dep.gate], ["evt_a", "sub_1", false, "C1"]);
  assert.equal(await check({ secret: "wrong" }), null);
  assert.equal(await check({}, (raw) => { raw[20] ^= 1; return raw; }), null);
  assert.equal(await check({}, undefined, NOW + 6 * MIN), null, "an old one played again");
  assert.equal(await flightByte({ key: "k", fetch }).readWebhook(new Headers({ "x-flightbyte-signature": "t=1,v1=00" }), new Uint8Array(), 1000), null, "no secret set");
});

const board = (...rows) => `<airport name="OSL"><flights>${rows.join("")}</flights></airport>`;
const row = ({ id = "WF163", way = "D", at = NOW + HOUR, gate = "", belt = "", status = "" }) =>
  `<flight uniqueID="1"><airline>WF</airline><flight_id>${id}</flight_id><schedule_time>${new Date(at).toISOString()}</schedule_time><arr_dep>${way}</arr_dep>`
  + `${gate && `<gate>${gate}</gate>`}${belt && `<belt>${belt}</belt>`}${status}</flight>`;

test("Avinor: the right row, and only its own end of the flight", () => {
  const xml = board(row({ id: "WF16", gate: "X" }), row({ way: "A", gate: "Y" }), row({ at: NOW + 5 * HOUR, gate: "Z" }), row({ gate: "B12" }));
  assert.equal(find(xml, "WF163", "D", NOW + HOUR).gate, "B12");
  assert.equal(find(xml, "WF999", "D", NOW + HOUR), null);
  assert.equal(find("<html>down for maintenance", "WF163", "D", NOW), null);
  const leg = reading({ code: "WF", number: "163", from: "OSL", to: "BGO", gate: "A1", arrGate: "9" });
  const cancelled = merge(leg, "dep", find(board(row({ gate: "B12", status: '<status code="C"/>' })), "WF163", "D", NOW + HOUR));
  assert.deepEqual([cancelled.dep.gate, cancelled.arr.gate, cancelled.status, cancelled.credit], ["B12", "9", "cancelled", "Avinor"]);
  assert.equal(merge({ ...leg, status: "arrived" }, "arr", { code: "A", time: NOW }).status, "arrived", "never backwards");
});

test("Avinor: one request per airport in three minutes, and its failure is no failure", async () => {
  let asked = 0, isDown = false;
  const w = world();
  w.ctx.fetch = async () => { asked += 1; if (isDown) throw new Error(); return new Response(board(row({ gate: "B12" }))); };
  const leg = reading({ code: "WF", number: "163", from: "OSL", to: "LHR", departs: NOW + HOUR });
  for (let i = 0; i < 5; i++) assert.equal((await avinor.improve(leg, w.ctx)).dep.gate, "B12");
  assert.equal(asked, 1);
  isDown = true;
  w.now += 4 * MIN;
  assert.equal((await avinor.improve(leg, w.ctx)).dep.gate, "B12", "the last board is kept");
  assert.equal(asked, 2);
  await avinor.improve(reading({ departs: NOW + HOUR }), w.ctx);
  assert.equal(asked, 2, "not a Norwegian airport");
});
