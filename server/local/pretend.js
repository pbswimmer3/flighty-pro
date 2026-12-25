import { hmac, utf8 } from "../src/bytes.js";
import { DeviceCheckError } from "../src/apple/devicecheck.js";

// Stand-ins for everything outside, with made-up flights. Used by the tests
// and by local/serve.js. The answers have FlightByte's shape and none of its data.

const ZONES = { JFK: "America/New_York", SFO: "America/Los_Angeles", LHR: "Europe/London", CDG: "Europe/Paris", OSL: "Europe/Oslo",
  BGO: "Europe/Oslo", HNL: "Pacific/Honolulu", SEA: "America/Los_Angeles", FRA: "Europe/Berlin", HOV: "Europe/Oslo",
  HND: "Asia/Tokyo", NRT: "Asia/Tokyo", KIX: "Asia/Tokyo", NGO: "Asia/Tokyo", ICN: "Asia/Seoul" };
const AIRLINES = { DL: ["DAL", "Delta Air Lines"], BA: ["BAW", "British Airways"], WF: ["WIF", "Wideroe"], LH: ["DLH", "Lufthansa"], AS: ["ASA", "Alaska Airlines"],
  JL: ["JAL", "Japan Airlines"], NH: ["ANA", "All Nippon Airways"], KE: ["KAL", "Korean Air"] };
const MIN = 60_000;

const stamp = (ms) => (ms == null ? null : { utc: new Date(ms).toISOString(), local: "", timezone: "" });
export const localDay = (ms, airport) => new Intl.DateTimeFormat("en-CA", { timeZone: ZONES[airport] ?? "UTC" }).format(ms);

/** One flight as FlightByte would describe it. Everything can be overridden. */
export function pretendFlight({ code = "BA", number = "117", from = "LHR", to = "JFK", departs, minutes = 480, at = Date.now(), phase = "scheduled",
  depEst = null, depAct = null, arrEst = null, arrAct = null, runwayOut = null, runwayIn = null, terminal = "5", gate = null, arrTerminal = "7", arrGate = null, belt = null,
  tail = "G-TEST", model = "Boeing 777-300ER", operatedBy = null, alternates = [] } = {}) {
  const [icao, name] = AIRLINES[code] ?? [null, code];
  const arrives = departs + minutes * MIN;
  const day = localDay(departs, from);
  const airport = (iata) => ({ iata, icao: null, code: iata, name: `${iata} Airport`, timezone: ZONES[iata] ?? "UTC" });
  return {
    flightKey: `${code}${number}:${day}@${from}-${to}`, carrierCode: code, flightNumber: number, date: day, providerFlightId: "1",
    fetchedAt: new Date(at).toISOString(), carrier: { iata: code, icao, name }, operatedBy, codeshares: [],
    departure: { airport: airport(from), terminal, gate, baggage: null, times: {
      scheduledGate: stamp(departs), estimatedGate: stamp(depEst), actualGate: stamp(depAct),
      scheduledRunway: stamp(departs + 15 * MIN), estimatedRunway: null, actualRunway: stamp(runwayOut) } },
    arrival: { airport: airport(to), terminal: arrTerminal, gate: arrGate, baggage: belt, times: {
      scheduledGate: stamp(arrives), estimatedGate: stamp(arrEst), actualGate: stamp(arrAct),
      scheduledRunway: stamp(arrives - 9 * MIN), estimatedRunway: null, actualRunway: stamp(runwayIn) } },
    diverted: null,
    status: { code: "S", label: phase, phase, delayed: false, cancelled: phase === "cancelled", diverted: phase === "diverted" },
    equipment: { tailNumber: tail, iata: "77W", name: model, source: "Actual" }, timeline: [], alternates, fingerprint: "x", cached: false,
  };
}

/** api.flightbyte.dev, answering from `flights`. Remembers what it was asked. */
export function pretendSource(flights = [], { now = Date.now } = {}) {
  // `follows` are the ones paid for; `running` leaves out those that are paused.
  const me = { flights, lookups: 0, follows: new Map(), refuse: null, followsLeft: Infinity, losesAnswers: false,
    // For the worst cases: a follow refused by itself, a source that forgets the key that makes asking twice safe.
    refusesFollows: null, forgetsKeys: false, asked: 0, keys: new Set(), hosts: new Set(),
    get running() { return [...this.follows.values()].filter((f) => !f.isPaused).length; } };
  me.fetch = async (request) => {
    const url = new URL(request.url);
    me.hosts.add(url.host);
    if (url.host !== "api.flightbyte.dev") return new Response("", { status: 404 });
    me.keys.add(request.headers.get("x-api-key"));
    if (me.refuse === "down") throw new TypeError("no connection");
    const say = (status, body, headers) => new Response(JSON.stringify(body), { status, headers });
    if (me.refuse) return say(me.refuse, { statusCode: me.refuse, message: "SECRET upstream text" }, me.refuse === 429 ? { "retry-after": "120" } : {});
    const [, , , named, act] = url.pathname.split("/");
    if (request.method === "POST" && act) {
      const known = me.follows.get(named);
      if (!known) return say(404, { statusCode: 404 });
      if (known.isPaused === (act === "pause")) return say(400, { statusCode: 400 });
      known.isPaused = act === "pause";
      return say(200, { id: named });
    }
    if (request.method === "POST") {
      me.asked += 1;
      if (me.refusesFollows) return say(me.refusesFollows, { statusCode: me.refusesFollows, message: "SECRET upstream text" });
      const key = request.headers.get("idempotency-key");
      const again = !me.forgetsKeys && [...me.follows].find(([, f]) => f.key === key);
      if (again) return say(200, { id: again[0], status: "active" });
      if (me.follows.size >= me.followsLeft) return say(402, { statusCode: 402, code: "watched_flight_limit", message: "SECRET upstream text" });
      const id = `sub_${me.follows.size + 1}`;
      // It was made, and then nobody hears of it.
      me.follows.set(id, { ...(await request.json()), key, isPaused: false });
      if (me.losesAnswers) throw new TypeError("no connection");
      return say(201, { id, status: "active" });
    }
    if (request.method === "DELETE") { me.follows.delete(url.pathname.split("/").at(-1)); return new Response(null, { status: 204 }); }
    if (url.pathname === "/v1/subscriptions") return say(200, { total: me.follows.size, data: [...me.follows].map(([id, f]) => ({ id, webhookUrl: f.webhookUrl, flightKey: `${f.carrier}${f.flightNumber}:${f.date}@${f.origin}-${f.destination}` })) });
    me.lookups += 1;
    const [, , , code, number, day] = url.pathname.split("/");
    const legs = me.flights.filter((f) => f.carrierCode === code && f.flightNumber === number && f.date === day);
    const origin = url.searchParams.get("origin");
    const leg = origin ? legs.find((f) => f.departure.airport.iata === origin) : legs[0];
    if (!leg) return say(404, { statusCode: 404, message: "SECRET upstream text" });
    const alternates = legs.length < 2 ? [] : legs.map((f) => ({ departureIata: f.departure.airport.iata, arrivalIata: f.arrival.airport.iata, selected: f === leg }));
    return say(200, { ...leg, fetchedAt: new Date(now()).toISOString(), alternates });
  };
  return me;
}

let events = 0;
/** A signed message like the ones FlightByte sends. */
export async function pretendWebhook({ secret, follow, flight, type = "flight.updated", at = Date.now(), id = `evt_${++events}`, host = "http://127.0.0.1" }) {
  const body = JSON.stringify({ id, type, createdAt: new Date(at).toISOString(), subscriptionId: follow, flightKey: flight?.flightKey, flight, changes: [] });
  const t = Math.floor(at / 1000);
  return new Request(`${host}/v1/webhooks/flights`, {
    method: "POST", body,
    headers: { "content-type": "application/json", "x-flightbyte-event-id": id, "x-flightbyte-signature": `t=${t},v1=${await hmac(secret, utf8(`${t}.${body}`))}` },
  });
}

/** Apple's two bits per iPhone. Any token names an iPhone, except "fake". */
export function pretendDeviceCheck(bits = new Map()) {
  return {
    bits, isReady: true, isDown: false,
    verify(token) {
      if (this.isDown) throw new DeviceCheckError("unreachable");
      if (token === "fake") throw new DeviceCheckError("not_a_device");
    },
    async used(token) { this.verify(token); return bits.get(token) ?? 0; },
    async setUsed(token, count) { this.verify(token); bits.set(token, count); },
    check: async () => "ok",
  };
}

export function pretendPush() {
  return { isReady: true, sent: [], answer: "sent", async send(message) { this.sent.push(message); return this.answer; }, check: async () => "ok" };
}
