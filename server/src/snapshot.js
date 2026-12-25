// One leg on one day, in this server's own words. Every source is turned into
// this, and the app's answer and the alerts are made from it, so a source can
// be changed without either noticing.
//
// {
//   leg, code, icao, airline, number, day, operatedBy,
//   status: scheduled | boarding | departed | en_route | landed | arrived | cancelled | diverted,
//   from: { iata, zone }, to: { iata, zone },
//   dep: { scheduled, estimated, actual, terminal, gate },
//   arr: { scheduled, estimated, actual, terminal, gate, belt },
//   tail, model, toldAt, credit
// }
// Times are gate times in milliseconds: when it leaves the gate and when it
// reaches one, which is what a ticket shows.

import { DAY, HOUR, MINUTE } from "./config.js";

export const legID = (code, number, day, from, to) => `${code}${number}:${day}@${from}-${to}`;
/** Where the people following it want to go. */
export const destination = (leg) => leg.slice(leg.lastIndexOf("-") + 1);
export const origin = (leg) => leg.slice(leg.lastIndexOf("@") + 1, leg.lastIndexOf("-"));

/**
 * Whether what a source says is about this leg. One number can fly from several
 * airports a day, and more than once from the same one. Only one that leaves
 * from here for somewhere else at the same time is this one, diverted: no
 * aircraft leaves twice.
 * @param known what was last said about the leg
 */
export function isAbout(leg, s, known) {
  if (s.from.iata !== origin(leg)) return false;
  return s.to.iata === destination(leg) || (known != null && Math.abs(s.dep.scheduled - known.dep.scheduled) < HOUR);
}

/**
 * What a source says about a leg, under the name people followed it by, wherever
 * it ends up. Some sources say that it was diverted, some only name another airport.
 */
export function under(leg, s) {
  const isElsewhere = s.to.iata !== destination(leg);
  return { ...s, leg, status: isElsewhere && s.status !== "cancelled" ? "diverted" : s.status };
}

export const departure = (s) => s.dep.actual ?? s.dep.estimated ?? s.dep.scheduled;
export const arrival = (s) => s.arr.actual ?? s.arr.estimated ?? s.arr.scheduled;
export const isOver = (s) => s.status === "arrived" || s.status === "cancelled";

/** When nobody needs to hear about it any more: bags are out by then. */
export const endsAt = (s) => arrival(s) + 2 * HOUR;

/**
 * How long an answer may be handed out before asking again.
 * @param hasWebhook changes come to us by themselves, so asking is only a safety net.
 */
export function goodFor(s, now, hasWebhook = false) {
  if (isOver(s) || now > endsAt(s)) return 12 * HOUR;
  const wait = departure(s) - now;
  // The plan has 40 lookups for each flight followed.
  if (hasWebhook) return wait > 6 * HOUR ? 2 * HOUR : 45 * MINUTE;
  if (wait > DAY) return HOUR;
  if (wait > 3 * HOUR) return 15 * MINUTE;
  return 4 * MINUTE;
}

const STATUS = {
  scheduled: "Expected", boarding: "Boarding", departed: "Departed", en_route: "EnRoute",
  landed: "Arrived", arrived: "Arrived", cancelled: "Canceled", diverted: "Diverted",
};

/** "2026-12-24 14:20Z" */
const minute = (ms) => (ms == null ? undefined : { utc: `${new Date(ms).toISOString().slice(0, 16).replace("T", " ")}Z` });

/**
 * The answer format in docs/live-service.md.
 * @param live false for someone who isn't following this flight: they get the
 *   schedule, and a cancellation, because nobody should be sent to the airport
 *   for a flight that isn't there.
 */
export function answer(s, { live }) {
  const flight = {
    number: `${s.code} ${s.number}`,
    airline: { name: s.airline, iata: s.code },
    live,
    status: live || s.status === "cancelled" ? STATUS[s.status] : "Expected",
    operatedBy: s.operatedBy ?? undefined,
    // A partner airline flies under its own name, which we don't know here.
    callSign: s.icao && !s.operatedBy ? `${s.icao}${s.number}` : undefined,
    departure: { airport: { iata: s.from.iata }, scheduledTime: minute(s.dep.scheduled) },
    arrival: { airport: { iata: s.to.iata }, scheduledTime: minute(s.arr.scheduled) },
  };
  if (!live) return flight;
  Object.assign(flight.departure, {
    revisedTime: minute(s.dep.estimated), runwayTime: minute(s.dep.actual),
    terminal: s.dep.terminal ?? undefined, gate: s.dep.gate ?? undefined,
  });
  Object.assign(flight.arrival, {
    revisedTime: minute(s.arr.estimated), runwayTime: minute(s.arr.actual),
    terminal: s.arr.terminal ?? undefined, gate: s.arr.gate ?? undefined, baggageBelt: s.arr.belt ?? undefined,
  });
  flight.aircraft = { model: s.model ?? undefined, reg: s.tail ?? undefined };
  flight.updated = new Date(s.toldAt).toISOString();
  // A source that asks to be named next to its data.
  flight.credit = s.credit ?? undefined;
  return flight;
}
