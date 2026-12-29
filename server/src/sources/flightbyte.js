import { hmac, same, sha256, utf8 } from "../bytes.js";
import { HOUR, MINUTE } from "../config.js";
import { legID } from "../snapshot.js";
import { SourceError } from "./index.js";

// FlightByte: schedules, gates, delays, belts and cancellations worldwide.
// https://flightbyte.dev/docs
//
// The key goes to this host and nowhere else, whatever a caller, a setting or
// an answer says.
const HOST = "https://api.flightbyte.dev";

const PHASES = new Set(["scheduled", "boarding", "departed", "en_route", "landed", "arrived", "cancelled", "diverted"]);

export function flightByte({ key, webhookSecret, fetch }) {
  async function call(method, path, body, extra = {}) {
    let response;
    try {
      response = await fetch(new Request(HOST + path, {
        method,
        headers: { "x-api-key": key, accept: "application/json", ...(body ? { "content-type": "application/json" } : {}), ...extra },
        body: body && JSON.stringify(body),
        redirect: "manual",
        signal: AbortSignal.timeout(8_000),
      }));
    } catch {
      throw new SourceError("unreachable");
    }
    if (response.ok) return response.status === 204 ? null : response.json().catch(() => { throw new SourceError("unreadable"); });
    if (response.status === 404) return undefined;
    // No new follows left in the plan. Lookups and the follows it has go on, and
    // the refused one isn't charged, so asking again now and then is free.
    if (response.status === 402 && method === "POST") throw new SourceError("no_follows_left", { status: 402, full: 6 * HOUR });
    // Neither is over in a minute: no key, no credit, or a closed account.
    if ([401, 402, 403].includes(response.status)) throw new SourceError("refused", { status: response.status, pause: 6 * HOUR });
    if (response.status === 429) {
      const seconds = Number(response.headers.get("retry-after")) || 60;
      throw new SourceError("busy", { status: 429, pause: Math.min(seconds * 1000, 24 * HOUR) });
    }
    throw new SourceError("failed", { status: response.status });
  }

  return {
    name: "flightbyte",
    isReady: Boolean(key),

    /** The legs a number flies on a day. Empty when it doesn't. One lookup. */
    async search({ code, number, day, from }) {
      const query = from ? `?origin=${encodeURIComponent(from)}` : "";
      const found = await call("GET", `/v1/flights/${encodeURIComponent(code)}/${encodeURIComponent(number)}/${encodeURIComponent(day)}${query}`);
      const snapshot = found && read(found, day);
      if (!snapshot) return { legs: [], others: [] };
      // The other legs come as a list of airports. Each costs its own lookup.
      const others = (found.alternates ?? []).filter((leg) => !leg.selected && leg.departureIata).map((leg) => leg.departureIata);
      return { legs: [snapshot], others: [...new Set(others)] };
    },

    /**
     * Changes to one leg arrive as webhooks until it has landed. Costs one
     * follow. Its documentation says that the same key gets the same follow,
     * "safe to retry", but not whether a repeat is charged, so `find` comes first.
     */
    async follow(snapshot, webhookURL) {
      const { code, number, day, from, to } = snapshot;
      let made;
      try {
        made = await call("POST", "/v1/subscriptions", {
          carrier: code, flightNumber: number, date: day, origin: from.iata, destination: to.iata,
          webhookUrl: webhookURL, secret: webhookSecret, delayThresholdMinutes: 5,
        }, { "idempotency-key": await sha256(utf8(`${webhookURL} ${snapshot.leg}`)) });
      } catch (error) {
        if (error.status !== 409) throw error;
        // It has it already, and says so instead of naming it.
        made = { id: await this.find(snapshot, webhookURL) };
      }
      if (made === undefined) throw new SourceError("refused", { status: 404 });
      if (!made?.id) throw new SourceError("unreadable");
      return made.id;
    },

    async find({ code, number, day, from, to }, webhookURL) {
      const list = await call("GET", `/v1/subscriptions?carrier=${encodeURIComponent(code)}&flightNumber=${encodeURIComponent(number)}&date=${encodeURIComponent(day)}`);
      const ours = Array.isArray(list?.data) ? list.data.filter((one) => one?.webhookUrl === webhookURL) : null;
      // "Not there" has to be certain: the next step may be to pay for it.
      if (!ours || ours.some((one) => !one.id || typeof one.flightKey !== "string")) throw new SourceError("unreadable");
      return ours.find((one) => one.flightKey.endsWith(`@${from.iata}-${to.iata}`))?.id ?? null;
    },

    pause: (id) => call("POST", `/v1/subscriptions/${encodeURIComponent(id)}/pause`),
    resume: (id) => call("POST", `/v1/subscriptions/${encodeURIComponent(id)}/resume`),
    unfollow: (id) => call("DELETE", `/v1/subscriptions/${encodeURIComponent(id)}`),

    /** For the check after deploying. Asks for the list of follows, which is free. */
    async check() {
      if (!key) return "not set";
      try { return (await call("GET", "/v1/subscriptions?limit=1")) ? "ok" : "answered 404"; }
      catch (error) { return error.reason === "refused" ? "key refused" : error.status ? `answered ${error.status}` : "unreachable"; }
    },

    /** Checks who sent a webhook and turns it into facts. `null` if it isn't theirs. */
    async readWebhook(headers, raw, now) {
      const parts = Object.fromEntries((headers.get("x-flightbyte-signature") ?? "").split(",").map((part) => part.trim().split("=", 2)));
      const sentAt = Number(parts.t) * 1000;
      if (!webhookSecret || !parts.v1 || !(Math.abs(now - sentAt) <= 5 * MINUTE)) return null;
      const signed = new Uint8Array([...utf8(`${parts.t}.`), ...raw]);
      if (!same(await hmac(webhookSecret, signed), parts.v1.toLowerCase())) return null;

      let body;
      try { body = JSON.parse(new TextDecoder().decode(raw)); } catch { return null; }
      if (typeof body?.id !== "string" || typeof body.subscriptionId !== "string") return null;
      const snapshot = body.flight ? read(body.flight, body.flight.date) : null;
      // It puts messages in order, so one without it can't be left at zero.
      if (snapshot) snapshot.toldAt ||= Date.parse(body.createdAt) || sentAt;
      return {
        eventID: body.id, followID: body.subscriptionId, snapshot,
        isLast: body.type === "subscription.completed",
        // Too many of its messages didn't get through. It can be resumed.
        isStopped: body.type === "subscription.suspended",
      };
    },
  };
}

const time = (value) => {
  const ms = Date.parse(value?.utc ?? "");
  return Number.isFinite(ms) ? ms : null;
};
const text = (value) => {
  const trimmed = typeof value === "string" ? value.trim() : typeof value === "number" ? String(value) : "";
  return trimmed ? trimmed.slice(0, 40) : null;
};

/** "Operated by SAS Link on behalf of SAS" becomes "SAS Link". */
const operator = (value) => text(typeof value === "string" ? value.replace(/^operated by\s+/i, "").replace(/\s+on behalf of .*$/i, "") : value?.name);

/** `null` for an answer without the airports and times everything else hangs on. */
export function read(raw, day) {
  const [dep, arr] = [raw?.departure, raw?.arrival];
  const [from, to] = [text(dep?.airport?.iata), text(arr?.airport?.iata)];
  const code = text(raw?.carrier?.iata) ?? text(raw?.carrierCode);
  const number = text(raw?.flightNumber);
  const left = dep?.times ?? {}, came = arr?.times ?? {};
  const scheduledOut = time(left.scheduledGate) ?? time(left.scheduledRunway);
  const scheduledIn = time(came.scheduledGate) ?? time(came.scheduledRunway);
  if (!from || !to || !code || !number || scheduledOut === null || scheduledIn === null) return null;

  // Taxiing, from the airline's own plan where there is one.
  const taxi = (gate, runway, usual) => {
    const planned = Math.abs(time(runway) - time(gate));
    return time(runway) !== null && time(gate) !== null && planned < HOUR ? planned : usual;
  };
  const out = taxi(left.scheduledGate, left.scheduledRunway, 12 * MINUTE);
  const into = taxi(came.scheduledGate, came.scheduledRunway, 7 * MINUTE);
  const shift = (value, by) => (time(value) === null ? null : time(value) + by);

  const status = raw.status ?? {};
  let phase = PHASES.has(status.phase) ? status.phase : status.phase === "redirected" ? "diverted" : "scheduled";
  if (status.cancelled === true) phase = "cancelled";
  else if (status.diverted === true) phase = "diverted";

  return {
    leg: legID(code, number, day, from, to),
    code, icao: text(raw.carrier?.icao), airline: text(raw.carrier?.name) ?? code, number, day,
    operatedBy: operator(raw.operatedBy),
    status: phase,
    from: { iata: from, zone: text(dep.airport.timezone) ?? "UTC" },
    to: { iata: to, zone: text(arr.airport.timezone) ?? "UTC" },
    dep: {
      scheduled: scheduledOut,
      estimated: time(left.estimatedGate) ?? shift(left.estimatedRunway, -out),
      actual: time(left.actualGate) ?? shift(left.actualRunway, -out),
      terminal: text(dep.terminal), gate: text(dep.gate),
    },
    arr: {
      scheduled: scheduledIn,
      estimated: time(came.estimatedGate) ?? shift(came.actualRunway, into) ?? shift(came.estimatedRunway, into),
      actual: time(came.actualGate),
      terminal: text(arr.terminal), gate: text(arr.gate), belt: text(arr.baggage),
    },
    tail: text(raw.equipment?.tailNumber), model: text(raw.equipment?.name),
    toldAt: Date.parse(raw.fetchedAt) || 0,
  };
}
