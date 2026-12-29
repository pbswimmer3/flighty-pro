import { HOUR, MINUTE } from "../config.js";

// Norway's airports publish their own boards, with no key and no charge.
// "Flight data from Avinor", with a link to avinor.no, wherever it is shown;
// at most one request per airport every three minutes, kept in our own cache.
// https://partner.avinor.no/en/services/flight-data/
//
// A board knows its own end of a flight better than anyone: its gates, its
// belts, and whether the aircraft is there. It has no times for the other end,
// so it improves an answer and never makes one.

const AIRPORTS = new Set(("AES ALF ANX BDU BGO BJF BNN BOO BVG EVE FDE FRO HAA HFT HOV HVG KKN KRS KSU LKL LKN LYR MEH MJF MOL " +
  "MQN OSL OSY RRS RVK SDN SOG SSJ SVG SVJ TOS TRD VDS VRY").split(" "));
const FRESH = 3 * MINUTE;

export const avinor = {
  name: "avinor",

  async improve(snapshot, ctx) {
    const now = ctx.now();
    let better = snapshot;
    for (const [end, direction, airport] of [["dep", "D", snapshot.from.iata], ["arr", "A", snapshot.to.iata]]) {
      const due = snapshot[end].scheduled;
      // The board reaches from an hour back to seven hours ahead.
      if (!AIRPORTS.has(airport) || due < now - 6 * HOUR || due > now + 7 * HOUR) continue;
      const row = find(await board(airport, ctx), `${snapshot.code}${snapshot.number}`, direction, due);
      if (row) better = merge(better, end, row);
    }
    return better;
  },
};

async function board(airport, ctx) {
  const now = ctx.now();
  const kept = await ctx.db.prepare("SELECT body, fetched_at FROM boards WHERE airport = ?").bind(airport).first();
  if (kept && now - kept.fetched_at < FRESH) return kept.body;
  // Taking the turn first keeps ten requests at once from becoming ten.
  const turn = await ctx.db.prepare(
    `INSERT INTO boards (airport, body, fetched_at) VALUES (?, '', ?)
     ON CONFLICT (airport) DO UPDATE SET fetched_at = excluded.fetched_at WHERE fetched_at <= ?`).bind(airport, now, now - FRESH).run();
  if (!turn.meta.changes) return kept?.body ?? "";
  try {
    const response = await ctx.fetch(new Request(`https://asrv.avinor.no/XmlFeed/v1.0?TimeFrom=6&TimeTo=7&airport=${airport}`, {
      headers: { "user-agent": "FlightDash/1" }, signal: AbortSignal.timeout(5_000) }));
    if (!response.ok) throw new Error();
    const body = await response.text();
    await ctx.db.prepare("UPDATE boards SET body = ? WHERE airport = ?").bind(body, airport).run();
    return body;
  } catch {
    ctx.log("board_failed", { source: "avinor" });
    return kept?.body ?? "";
  }
}

const field = (xml, name) => xml.match(new RegExp(`<${name}>([^<]{1,40})</${name}>`))?.[1].trim() || null;

/** The row for this number, this way, nearest the time it is due: a number can fly twice a day. */
export function find(xml, designator, direction, due) {
  const rows = [];
  for (const [flight] of xml.matchAll(/<flight .*?<\/flight>/gs)) {
    if (field(flight, "flight_id") !== designator || field(flight, "arr_dep") !== direction) continue;
    const gap = Math.abs(Date.parse(field(flight, "schedule_time")) - due);
    if (!(gap <= 2 * HOUR)) continue;
    const [, code, , time] = flight.match(/<status code="(\w)"( time="([^"]+)")?/) ?? [];
    rows.push({ gap, code, time: Date.parse(time ?? "") || null, gate: field(flight, "gate"), belt: field(flight, "belt") });
  }
  return rows.sort((a, b) => a.gap - b.gap)[0] ?? null;
}

const ORDER = ["scheduled", "boarding", "departed", "en_route", "landed", "arrived"];

/** The board wins about its own gate and belt. A time from it only fills a gap. */
export function merge(snapshot, end, row) {
  const side = { ...snapshot[end], gate: row.gate ?? snapshot[end].gate };
  if (end === "arr") side.belt = row.belt ?? side.belt;
  let status = snapshot.status;
  const reach = (next) => { if (ORDER.indexOf(next) > ORDER.indexOf(status) && ORDER.includes(status)) status = next; };

  if (row.code === "C") status = "cancelled";
  if (row.code === "E") side.estimated ??= row.time;
  if (row.code === "D" && end === "dep" && row.time) { side.actual ??= row.time; reach("departed"); }
  // Landed, not yet at a gate: the gate time stays an estimate.
  if (row.code === "A" && end === "arr" && row.time) { if (side.actual === null) side.estimated = Math.max(side.estimated ?? 0, row.time); reach("landed"); }

  // `toldAt` stays: it puts the main source's own messages in order.
  return { ...snapshot, [end]: side, status, credit: "Avinor" };
}
