import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { base64url, sha256, utf8 } from "../src/bytes.js";
import { handle } from "../src/app.js";
import { context } from "../src/worker.js";
import { allow, localD1 } from "../local/d1.js";
import { MOST_QUERIES } from "../src/run.js";
import { pretendDeviceCheck, pretendPush, pretendSource, pretendWebhook } from "../local/pretend.js";

export const HOUR = 3_600_000, DAY = 24 * HOUR, MIN = 60_000;
export const NOW = Date.UTC(2027, 0, 12, 10, 0);
export const FLIGHT = "11111111-2222-4333-8444-555555555555";
export const WEBHOOK_SECRET = "made-up webhook secret";

/**
 * A whole server with a clock that can be moved.
 * @param env the Worker's settings, and what the owner allows it to spend
 */
export function world({ env = {}, flights = [], ...instead } = {}) {
  const w = { now: NOW, waiting: [], lines: [] };
  const { PAID_CALLS: paid = "on", FOLLOWS_PER_MONTH: follows = 50, LOOKUPS_PER_MONTH: lookups = 50, LOOKUPS_PER_DAY: perDay = 50, LOOKUPS_PER_FLIGHT: perFlight = 0,
    GUESTS_PER_MONTH: guests = lookups, GUESTS_PER_DAY: guestsPerDay = perDay, LOOKUPS_PER_SUBSCRIBER: perSubscriber = lookups, BUDGET_DAY: startDay = 1,
    PUBLIC_URL: address = "https://made-up.example" } = env;
  w.source = pretendSource(flights, { now: () => w.now });
  w.device = pretendDeviceCheck();
  w.push = pretendPush();
  w.ctx = context({
    SESSION_SECRET: "x".repeat(40), FLIGHTBYTE_KEY: "made-up key", FLIGHTBYTE_WEBHOOK_SECRET: WEBHOOK_SECRET, ...env,
  }, {
    db: localD1(), now: () => w.now, fetch: (request) => w.source.fetch(request), deviceCheck: w.device, push: w.push,
    later: (work) => w.waiting.push(work), sleep: (ms) => new Promise((done) => setTimeout(done, ms / 25)), log: undefined,
    runs: [], ...instead,
  });
  allow(w.ctx.db, { paid, address, plan: { name: "test", follows: Number(follows), lookups: Number(lookups), perDay: Number(perDay), perFlight: Number(perFlight), guests: Number(guests), guestsPerDay: Number(guestsPerDay), perSubscriber: Number(perSubscriber), startDay: Number(startDay) } });
  w.ctx.log = (event, fields) => w.lines.push([event, fields]);
  // Every request and every run of the timer, in every test, has to stay within
  // what Cloudflare may allow.
  w.mostQueries = () => Math.max(0, ...w.ctx.runs.map((run) => run.asked));
  w.settle = async () => {
    while (w.waiting.length) await w.waiting.shift();
    if (w.mostQueries() > MOST_QUERIES) throw new Error(`${w.mostQueries()} database queries in one run`);
  };
  w.send = async (request) => {
    const response = await handle(request, w.ctx);
    await w.settle();
    const text = await response.text();
    return { status: response.status, headers: response.headers, text, body: text ? JSON.parse(text) : null };
  };
  // Cloudflare adds the address. Here everyone is at home, unless a test says where.
  w.call = (method, path, { pass, body, from = `home of ${pass}` } = {}) => w.send(new Request(`https://live.example${path}`, {
    method, headers: { "cf-connecting-ip": from, ...(pass ? { authorization: `Bearer ${pass}` } : {}) }, ...(body ? { body: JSON.stringify(body) } : {}) }));
  w.join = async (device = `phone-${Math.random()}`, extra = {}) => {
    const { body } = await w.call("POST", "/v1/session", { body: { device, ...extra } });
    return { pass: body.pass, device };
  };
  w.follow = (who, flight, extra = {}) => w.call("POST", "/v1/follows", { pass: who.pass, body: {
    number: flight.carrierCode + flight.flightNumber, day: flight.date, from: flight.departure.airport.iata, to: flight.arrival.airport.iata,
    flight: FLIGHT, device: who.device, ...extra } });
  w.look = (who, flight, withRoute = true) => w.call("GET", `/flights/number/${flight.carrierCode}${flight.flightNumber}/${flight.date}`
    + (withRoute ? `?from=${flight.departure.airport.iata}&to=${flight.arrival.airport.iata}` : ""), { pass: who.pass });
  w.webhook = async (options) => w.send(await pretendWebhook({ secret: WEBHOOK_SECRET, at: w.now, ...options }));
  w.allowPush = (who, extra = {}) => w.call("PUT", "/v1/push", { pass: who.pass, body: { token: "ab".repeat(32), ...extra } });
  return w;
}

/**
 * A certificate chain with the same marks as Apple's, made on the spot, so no
 * private key is ever kept in the repository.
 */
export async function pretendApple() {
  const dir = mkdtempSync(join(tmpdir(), "chain-"));
  const run = (...args) => execFileSync("openssl", args, { cwd: dir, stdio: "pipe" });
  const file = (name) => join(dir, name);
  try {
    writeFileSync(file("x.cnf"), ["[req]", "distinguished_name=dn", "[dn]", "[root]", "basicConstraints=critical,CA:TRUE",
      "[mid]", "basicConstraints=critical,CA:TRUE", "1.2.840.113635.100.6.2.1=ASN1:NULL", "[leaf]", "1.2.840.113635.100.6.11.1=ASN1:NULL", ""].join("\n"));
    for (const [name, curve] of [["root", "secp384r1"], ["mid", "secp384r1"], ["leaf", "prime256v1"]]) {
      run("ecparam", "-name", curve, "-genkey", "-noout", "-out", `${name}.key`);
      run("req", "-new", "-key", `${name}.key`, "-subj", `/CN=made up ${name}`, "-config", "x.cnf", "-out", `${name}.csr`);
    }
    const sign = (name, ...by) => run("x509", "-req", "-in", `${name}.csr`, "-sha384", "-days", "3650", "-extfile", "x.cnf", "-extensions", name, "-out", `${name}.pem`, ...by);
    sign("root", "-signkey", "root.key");
    sign("mid", "-CA", "root.pem", "-CAkey", "root.key", "-set_serial", "2");
    sign("leaf", "-CA", "mid.pem", "-CAkey", "mid.key", "-set_serial", "3");
    run("pkcs8", "-topk8", "-nocrypt", "-in", "leaf.key", "-out", "leaf.p8");
    const der = (name) => readFileSync(file(`${name}.pem`), "utf8").replace(/-----[^-]+-----|\s/g, "");
    const chain = ["leaf", "mid", "root"].map(der);
    const p8 = readFileSync(file("leaf.p8"), "utf8");
    const key = await crypto.subtle.importKey("pkcs8", Buffer.from(p8.replace(/-----[^-]+-----|\s/g, ""), "base64"), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
    const signJWS = async (payload, x5c = chain) => {
      const text = [{ alg: "ES256", x5c }, payload].map((part) => base64url(utf8(JSON.stringify(part)))).join(".");
      return `${text}.${base64url(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, utf8(text)))}`;
    };
    return { root: await sha256(Buffer.from(chain[2], "base64")), chain, p8, sign: signJWS };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}
