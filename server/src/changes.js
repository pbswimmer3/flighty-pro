// What is worth an alert, and how it reads on a Lock Screen.
//
// The same rules and words as `FlightChange.swift`, which speaks for the app
// while it is open; test/change-cases.json holds both to it.

import { destination } from "./snapshot.js";

const MATERIAL = 10;   // minutes; estimates wobble by a few with every look
const minutes = (from, to) => Math.trunc((to - from) / 60_000);
const HAS_LEFT = new Set(["departed", "en_route", "landed", "arrived"]);
const IS_DOWN = new Set(["landed", "arrived"]);

const delays = (s) => ({
  dep: minutes(s.dep.scheduled, s.dep.actual ?? s.dep.estimated ?? s.dep.scheduled),
  arr: minutes(s.arr.scheduled, s.arr.actual ?? s.arr.estimated ?? s.arr.scheduled),
});

// Making one takes longer than everything else here together.
const clocks = new Map();
function clock(ms, zone, is24h) {
  const name = `${zone} ${is24h}`;
  if (!clocks.has(name)) {
    const options = { hour: is24h ? "2-digit" : "numeric", minute: "2-digit", hourCycle: is24h ? "h23" : "h12" };
    let format, suffix = "";
    try { format = new Intl.DateTimeFormat("en-US", { ...options, timeZone: zone }); }
    catch { [format, suffix] = [new Intl.DateTimeFormat("en-US", { ...options, timeZone: "UTC" }), " UTC"]; }
    if (clocks.size > 200) clocks.clear();
    clocks.set(name, (at) => format.format(at) + suffix);
  }
  return clocks.get(name)(ms);
}

function span(by) {
  const total = Math.abs(by), h = Math.floor(total / 60), m = total % 60;
  return h ? `${h}h ${m}m` : `${m}m`;
}
const punctual = (by) => (by === 0 ? "on time" : `${span(by)} ${by > 0 ? "late" : "early"}`);

/** "T5", "Terminal 5" and "5" are one place, whichever source says it. */
const terminal = (text) => text?.replace(/^(terminal\s+|t(?=\d))/i, "") ?? null;

/** @returns [{ kind, title, body }], kind being one of the app's `FlightAlert`s. */
export function changesBetween(old, now, { is24h = false } = {}) {
  const changes = [];
  const say = (kind, title, body) => changes.push({ kind, title, body });
  const number = `${now.code} ${now.number}`;
  const cancelled = now.status === "cancelled";
  const hasLeft = now.dep.actual !== null || HAS_LEFT.has(now.status);

  if (cancelled && old.status !== "cancelled") {
    say("disruption", `${number} cancelled`, `${now.from.iata} → ${now.to.iata} has been cancelled. Check with ${now.airline} for rebooking.`);
  }
  if (!cancelled && old.status === "cancelled") {
    say("disruption", `${number} is flying after all`, `It was cancelled before. Now departing ${clock(now.dep.estimated ?? now.dep.scheduled, now.from.zone, is24h)} from ${now.from.iata}.`);
  }
  if (now.status === "diverted" && old.status !== "diverted") {
    say("disruption", `${number} diverted`, `The flight is no longer heading to ${destination(now.leg)}.`);
  }
  if (cancelled) return changes;

  const [before, after] = [delays(old), delays(now)];
  const departure = hasLeft ? 0 : after.dep - before.dep;
  if (Math.abs(departure) >= MATERIAL) {
    say("delay", departure < 0 ? `${number} is leaving earlier` : after.dep > 0 ? `${number} delayed ${span(after.dep)}` : `${number} is leaving ${punctual(after.dep)}`,
      `Now departing ${clock(now.dep.estimated ?? now.dep.scheduled, now.from.zone, is24h)} from ${now.from.iata}.`);
  }
  // When it reaches another airport says nothing about being late.
  const landing = now.status === "diverted" ? 0 : after.arr - before.arr;
  if (Math.abs(landing) >= MATERIAL && Math.abs(landing - departure) >= MATERIAL && !IS_DOWN.has(now.status)) {
    say("delay", landing > 0 ? `${number} arriving ${punctual(after.arr)}` : `${number} arriving earlier`,
      `New arrival ${clock(now.arr.actual ?? now.arr.estimated ?? now.arr.scheduled, now.to.zone, is24h)} at ${now.to.iata}.`);
  }

  if (now.dep.gate && now.dep.gate !== old.dep.gate && !hasLeft) {
    const where = now.dep.terminal ? `Terminal ${terminal(now.dep.terminal)}, ` : "";
    say("gateChange", old.dep.gate ? `${number} gate change` : `${number} gate assigned`,
      `${where}gate ${now.dep.gate}${old.dep.gate ? ` — moved from ${old.dep.gate}.` : ` at ${now.from.iata}.`}`);
  }
  // Often moved hours before there is a gate, and a long way to walk.
  else if (now.dep.terminal && old.dep.terminal && terminal(now.dep.terminal) !== terminal(old.dep.terminal) && !hasLeft) {
    say("gateChange", `${number} terminal change`, `Now leaving ${now.from.iata} from Terminal ${terminal(now.dep.terminal)}, not Terminal ${terminal(old.dep.terminal)}. `
      + (now.dep.gate ? `The gate is ${now.dep.gate}.` : "It has no gate yet."));
  }
  if (now.arr.gate && old.arr.gate && now.arr.gate !== old.arr.gate && now.to.iata === old.to.iata) {
    say("gateChange", `${number} arrival gate change`, `Now arriving at gate ${now.arr.gate} in ${now.to.iata}.`);
  }

  // Belts are planned hours ahead and moved about. The one that counts is the
  // one it has once the aircraft is down.
  if (now.arr.belt && IS_DOWN.has(now.status) && (now.arr.belt !== old.arr.belt || !IS_DOWN.has(old.status))) {
    say("bags", `Baggage claim ${now.arr.belt}`, `${number} bags are coming out at claim ${now.arr.belt} in ${now.to.iata}.`);
  }

  if (!hasLeft && now.tail && old.tail && now.tail !== old.tail) {
    say("aircraft", `${number} aircraft change`, `Now operated by ${now.tail}${now.model ? ` (${now.model})` : ""}.`);
  } else if (!hasLeft && now.model && old.model && now.model !== old.model) {
    say("aircraft", `${number} aircraft change`, `Now scheduled to be a ${now.model}.`);
  }
  return changes;
}

/** The app's Settings switch for each kind. */
export const GROUP = { disruption: "disruption", delay: "disruption", gateChange: "gate", bags: "bags", aircraft: "aircraft" };
export const URGENT = new Set(["disruption", "gateChange"]);
