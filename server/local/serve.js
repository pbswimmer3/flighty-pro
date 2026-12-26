import { execFile } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { handle } from "../src/app.js";
import { randomID } from "../src/bytes.js";
import { tick } from "../src/timer.js";
import { context } from "../src/worker.js";
import { allow, localD1 } from "./d1.js";
import { pretendDeviceCheck, pretendFlight, pretendSource, pretendWebhook } from "./pretend.js";

// The server on this Mac, for the app in the Simulator.
//
//   npm start                    made-up flights, nothing leaves this Mac
//   npm start -- --push          alerts go to the Simulator the app runs in
//   npm start -- --real          real lookups with the key in ~/.secrets,
//                                at most 5 per start, and never a follow
//
// Listens on 127.0.0.1 only.

const has = (name) => process.argv.includes(name);
const port = Number(process.env.PORT) || 8787;
const isReal = has("--real");
const secret = randomID();

const HOUR = 3_600_000;
const soon = Math.ceil(Date.now() / 300_000) * 300_000;
/** In about 3 hours, but on the day it is here: the app asks for today's flights. Honolulu is 10 hours behind UTC all year. */
function fromHonolulu(place) {
  const today = new Intl.DateTimeFormat("en-CA").format(Date.now()), begins = Date.parse(`${today}T10:00:00Z`);
  return Math.min(Math.max(soon + 3 * HOUR, begins), begins + 23 * HOUR) + place * 300_000;
}
const flights = [
  pretendFlight({ code: "BA", number: "117", from: "LHR", to: "JFK", departs: soon + 3 * HOUR, gate: "B36", tail: "G-STBA" }),
  pretendFlight({ code: "LH", number: "454", from: "FRA", to: "SFO", departs: soon + 5 * HOUR, minutes: 690, terminal: "1", gate: "Z58", tail: "D-ABYA", model: "Boeing 747-8", arrTerminal: "I" }),
  pretendFlight({ code: "BA", number: "304", from: "LHR", to: "CDG", departs: soon + 26 * HOUR, minutes: 75, tail: "G-EUUA", model: "Airbus A320", arrTerminal: "2B" }),
  // For the walk-through (FlightDeckUITests/LiveWalkthroughTests.swift). From
  // Honolulu, so on a Mac in the US these can leave today at any hour.
  pretendFlight({ code: "JL", number: "73", from: "HNL", to: "HND", departs: fromHonolulu(1), minutes: 510, terminal: "2", gate: "C1", tail: "JA873J", model: "Boeing 787-9", arrTerminal: "3" }),
  pretendFlight({ code: "NH", number: "183", from: "HNL", to: "NRT", departs: fromHonolulu(2), minutes: 525, terminal: "2", gate: "C4", tail: "JA381A", model: "Airbus A380-800", arrTerminal: "1" }),
  pretendFlight({ code: "KE", number: "54", from: "HNL", to: "ICN", departs: fromHonolulu(3), minutes: 580, terminal: "2", gate: "C7", tail: "HL8081", model: "Boeing 787-9", arrTerminal: "2" }),
  pretendFlight({ code: "JL", number: "791", from: "HNL", to: "KIX", departs: fromHonolulu(4), minutes: 555, terminal: "2", gate: "C9", tail: "JA874J", model: "Boeing 787-9", arrTerminal: "1" }),
  // For the two short tests: following a flight again uses no free one, so the
  // long walk has to find its flights new.
  pretendFlight({ code: "JL", number: "793", from: "HNL", to: "NGO", departs: fromHonolulu(5), minutes: 540, terminal: "2", gate: "C1", tail: "JA875J", model: "Boeing 787-9", arrTerminal: "1" }),
  pretendFlight({ code: "JL", number: "795", from: "HNL", to: "NRT", departs: fromHonolulu(6), minutes: 525, terminal: "2", gate: "C2", tail: "JA876J", model: "Boeing 787-9", arrTerminal: "2" }),
];
const source = pretendSource(flights);
const bits = pretendDeviceCheck();

const env = {
  SESSION_SECRET: randomID(), FLIGHTBYTE_WEBHOOK_SECRET: secret,
  FLIGHTBYTE_KEY: isReal ? readFileSync(join(homedir(), ".secrets/flightbyte/api_key"), "utf8").trim() : "made-up",
  FLIGHTS_PER_BUYER: process.env.FLIGHTS_PER_BUYER,
  ALLOW_SIMULATOR: "1", ALLOW_XCODE_PURCHASES: "1", CHECK_SECRET: process.env.CHECK_SECRET,
};

/** `simctl push` shows an alert the way Apple's service would, but iOS runs no extension for it. */
const simulatorPush = {
  isReady: true,
  check: async () => "ok",
  async send({ token, payload }) {
    console.log("alert:", payload.aps.alert.title, "|", payload.aps.alert.body);
    if (!has("--push") || !token.startsWith("simulator-")) return "sent";
    const file = join(tmpdir(), `flightdash-${randomID()}.apns`);
    writeFileSync(file, JSON.stringify(payload));
    return new Promise((done) => execFile("xcrun", ["simctl", "push", token.slice(10), "com.personal.flightdeck", file],
      (error) => done(error ? "failed" : "sent")));
  },
};

const ctx = context(env, {
  db: localD1(), deviceCheck: bits, push: simulatorPush, later: (work) => work?.catch?.(() => {}),
  fetch: isReal ? globalThis.fetch : (request) => source.fetch(request),
  ...(isReal ? {} : { free: [] }),
});

const plan = { name: "local", follows: Number(process.env.FOLLOWS_PER_MONTH ?? 1000), lookups: isReal ? 5 : Number(process.env.LOOKUPS_PER_MONTH ?? 1000), perFlight: 0, perDay: isReal ? 5 : 1000, startDay: 1 };
plan.guests = plan.lookups;
plan.guestsPerDay = plan.perDay;
plan.perSubscriber = plan.lookups;
allow(ctx.db, { paid: process.env.PAID_CALLS ?? "on", plan,
  // With no address to be told at, the server never makes a follow.
  address: isReal ? "" : "https://made-up.example" });

let isDown = false, asked = 0;

/** For tests and walk-throughs: make something happen. */
async function control(path, body) {
  if (path === "/local/down") { isDown = body.down !== false; return { isDown }; }
  if (path === "/local/paid") { allow(ctx.db, { paid: body.on === false ? "off" : "on" }); return { paid: body.on !== false }; }
  if (path === "/local/follows-per-month") { allow(ctx.db, { plan: { ...plan, follows: body.limit } }); return {}; }
  if (path === "/local/flights-per-buyer") { ctx.cfg.flightsPerBuyer = body.limit; return {}; }
  if (path === "/local/free-used") { bits.bits.clear(); for (const [token, used] of Object.entries(body)) bits.bits.set(token, used); return {}; }
  if (path === "/local/state") {
    return { lookups: source.lookups, follows: [...source.follows.values()].filter((f) => !f.isPaused).map((f) => `${f.carrier}${f.flightNumber}`),
      paidFor: source.follows.size, freeUsed: [...bits.bits.values()], asked };
  }
  if (path === "/local/tick") { await tick(ctx); return {}; }
  if (path === "/local/change") {
    // { number: "BA117", delay: 45, gate: "C62", phase: "cancelled", ... }
    const i = source.flights.findIndex((f) => f.carrierCode + f.flightNumber === body.number);
    const old = source.flights[i];
    const departs = Date.parse(old.departure.times.scheduledGate.utc), arrives = Date.parse(old.arrival.times.scheduledGate.utc);
    const late = (body.delay ?? 0) * 60_000;
    const next = pretendFlight({
      code: old.carrierCode, number: old.flightNumber, from: old.departure.airport.iata, to: old.arrival.airport.iata,
      departs, minutes: (arrives - departs) / 60_000, at: Date.now(), terminal: old.departure.terminal, gate: old.departure.gate,
      arrTerminal: old.arrival.terminal, tail: old.equipment.tailNumber, model: old.equipment.name,
      ...(late ? { depEst: departs + late, arrEst: arrives + late } : {}), ...body, number: old.flightNumber });
    source.flights[i] = next;
    const ids = [...source.follows].filter(([, f]) => !f.isPaused && f.carrier + f.flightNumber === body.number).map(([id]) => id);
    for (const follow of ids) await handle(await pretendWebhook({ secret, follow, flight: next }), ctx);
    return { told: ids.length };
  }
  return null;
}

createServer(async (incoming, outgoing) => {
  const chunks = [];
  for await (const chunk of incoming) chunks.push(chunk);
  const body = Buffer.concat(chunks);
  const url = `http://127.0.0.1:${port}${incoming.url}`;
  let response;
  if (incoming.url.startsWith("/local/")) {
    const done = await control(incoming.url, body.length ? JSON.parse(body) : {}).catch((error) => ({ error: error.message }));
    response = new Response(JSON.stringify(done), { status: done ? 200 : 404 });
  } else if (++asked && isDown) {
    response = new Response("", { status: 502 });
  } else {
    response = await handle(new Request(url, { method: incoming.method, headers: incoming.headers, ...(body.length ? { body } : {}) }), ctx);
  }
  outgoing.writeHead(response.status, Object.fromEntries(response.headers));
  outgoing.end(Buffer.from(await response.arrayBuffer()));
}).listen(port, "127.0.0.1", () => console.log(`Flight Dash live data on http://127.0.0.1:${port}${isReal ? " with real lookups" : ", made-up flights"}`));

setInterval(() => tick(ctx), 60_000).unref();
