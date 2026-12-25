import { spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { existsSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";

// Puts this server on Cloudflare, checks it, and switches paid calls on and
// off. The owner's steps around it are in docs/overhaul/live/GO_LIVE.md.
//
//   node deploy.js try                       builds it on this Mac; needs no account
//   node deploy.js up [--apple-key FILE.p8]  online, or up to date; can be run again at any time
//   node deploy.js check                     does everything answer, and does everyone take our keys?
//   node deploy.js paid on --plan NAME       free, pack, hobby, starter or growth
//   node deploy.js paid off                  stops every paid call, for everyone, at once
//
// Whether money may be spent, and how much, is kept in the server's database
// and nowhere else. So it doesn't matter in which folder or on which Mac this
// runs, and `up` never changes it.
//
// No key is ever shown, written to a file here, or put in a command, where
// other programs could see it. They go to Cloudflare through a pipe.

const NAME = "flightdash-live";
const WRANGLER = "wrangler@4.177.0";

// A little below what each plan includes, so nothing is ever charged on top.
// FlightByte refuses lookups beyond a plan and never bills them, but then the
// flights that are followed go without as well.
//
// `lookups` are everyone's searches in a month. Each flight that is followed adds
// `perFlight`, so that searches can't use up what the flights need. A pack's
// 8,000 have to last for its 200 flights, over a year if need be.
// test/deploy.test.js does the sum.
export const PLANS = {
  free: { follows: 3, lookups: 35, perFlight: 25, perDay: 60, text: "FlightByte's free plan: 3 flights a month" },
  pack: { follows: 100, lookups: 190, perFlight: 25, perDay: 400, text: "a $20 pack: 200 flights, good for 12 months" },
  hobby: { follows: 95, lookups: 1_400, perFlight: 25, perDay: 400, text: "Hobby, $9 a month: 100 flights" },
  starter: { follows: 950, lookups: 14_000, perFlight: 25, perDay: 3_000, text: "Starter, $19 a month: 1,000 flights" },
  growth: { follows: 1_900, lookups: 28_000, perFlight: 25, perDay: 6_000, text: "Growth, $49 a month: 2,000 flights" },
};

// This part of the searches is kept for people with a subscription. The rest is
// for everyone, so strangers can't leave those who pay with nothing.
const FOR_SUBSCRIBERS = 1 / 3;

// The most lookups one subscription gets for its searches in a month. Ten flights
// take 10 to 20, as some numbers have two legs, so this leaves room for mistakes.
export const PER_SUBSCRIBER = 30;

/** What of a plan is for people without a subscription. */
export const guestsOf = ({ lookups, perDay }) => {
  const share = (all) => Math.floor(all * (1 - FOR_SUBSCRIBERS));
  return { guests: share(lookups), guestsPerDay: share(perDay) };
};

/** A reason to stop, in words for the owner. */
class Stop extends Error {}

function runWrangler(args, input = "", { cwd }) {
  // A stand-in for tests; otherwise Cloudflare's own tool.
  const [program, ...first] = process.env.FLIGHTDASH_WRANGLER ? [process.env.FLIGHTDASH_WRANGLER] : ["npx", "--yes", WRANGLER];
  const { status, stdout, stderr, error } = spawnSync(program, [...first, ...args], {
    cwd, input, encoding: "utf8", env: { ...process.env, WRANGLER_SEND_METRICS: "false" }, maxBuffer: 1 << 26 });
  return { ok: status === 0, out: stdout ?? "", problem: `${stderr ?? ""}${error?.message ?? ""}` };
}

export async function deploy(argv, { dir = fileURLToPath(new URL(".", import.meta.url)), home = homedir(), wrangler = runWrangler, fetch = globalThis.fetch,
  print = console.log, sleep = (ms) => new Promise((done) => setTimeout(done, ms)), today = new Date() } = {}) {
  const [command, ...rest] = argv;
  const option = (name) => (rest.includes(name) ? rest[rest.indexOf(name) + 1] : undefined);
  const file = (name) => join(dir, name);

  /** wrangler.toml for the database in this account, looked up each time. */
  function writeConfig(database) {
    const text = readFileSync(file("wrangler.toml"), "utf8"), line = /^database_id = ".*"$/gm;
    if (text.match(line)?.length !== 1) throw new Stop("wrangler.toml should have one line for database_id.");
    writeFileSync(file("wrangler.live.toml"), `# Made by deploy.js from wrangler.toml. Changes here are lost.\n${text.replace(line, () => `database_id = "${database}"`)}`);
  }

  const LIVE = ["--config", "wrangler.live.toml"];
  function ask(args, what, input) {
    const answer = wrangler(args, input, { cwd: dir });
    if (!answer.ok) throw new Stop(`${what} didn't work. Cloudflare says:\n${(answer.problem || answer.out).trim().slice(-1_500)}`);
    return answer.out;
  }
  function list(args, what) {
    const out = ask(args, what);
    // Notices can come first, and some of them have brackets too.
    for (const { index } of out.matchAll(/^\s*\[/gm)) try { return JSON.parse(out.slice(index)); } catch {}
    throw new Stop(`${what}: Cloudflare's answer can't be read.`);
  }
  const signIn = () => {
    const answer = wrangler(["whoami"], "", { cwd: dir });
    if (!answer.ok || /not authenticated|not logged in/i.test(answer.out + answer.problem)) throw new Stop(`Sign in to Cloudflare first:\n\n  npx ${WRANGLER} login\n`);
  };

  const findDatabase = () => list(["d1", "list", "--json"], "Reading the databases").find((database) => database.name === NAME)?.uuid;

  /** Signs in and finds the server, from any folder. */
  function connect() {
    signIn();
    const database = findDatabase();
    if (!database) throw new Stop("It isn't online yet, or isn't in this Cloudflare account: node deploy.js up");
    writeConfig(database);
  }

  // MARK: What the owner allows, in the table `switches`

  const sql = (command, what) => list(["d1", "execute", NAME, "--remote", ...LIVE, "--json", "--command", command], what);
  const text = (value) => `'${String(value).replaceAll("'", "''")}'`;
  function readSwitches() {
    const rows = sql("SELECT name, value FROM switches WHERE name IN ('paid', 'plan', 'address')", "Reading the server's settings")[0]?.results;
    if (!Array.isArray(rows)) throw new Stop("Reading the server's settings: Cloudflare's answer can't be read.");
    const now = Object.fromEntries(rows.map((row) => [row.name, row.value]));
    // One that can't be read is no reason to stop: least of all for `paid off`.
    let plan = null;
    try { plan = JSON.parse(now.plan); } catch {}
    return { ...now, plan, written: now };
  }
  /** Writes them, and reads them back: only what is there counts. */
  function writeSwitches(values, more = "") {
    const rows = Object.entries(values).map(([name, value]) => `(${text(name)}, ${text(value)}, NULL)`).join(", ");
    sql(`INSERT INTO switches (name, value, until) VALUES ${rows} ON CONFLICT (name) DO UPDATE SET value = excluded.value, until = NULL${more}`, "Writing the server's settings");
    const now = readSwitches();
    for (const [name, value] of Object.entries(values)) if (now.written[name] !== value) throw new Stop(`Writing the server's settings: "${name}" didn't change.`);
    return now;
  }

  // MARK: Steps

  function putOnline() {
    const out = ask(["deploy", ...LIVE], "Putting it online");
    const address = out.match(new RegExp(`https://${NAME}\\.[a-z0-9-]+\\.workers\\.dev`))?.[0];
    if (!address) throw new Stop("It is online, but Cloudflare didn't say where. Open Workers & Pages in its dashboard once, then run this again.");
    // The server has to know its own address, to be told about changes.
    return writeSwitches({ address });
  }

  function setSecrets(appleKey) {
    const has = new Set(list(["secret", "list", ...LIVE], "Reading which keys are set").map((secret) => secret.name));
    const secrets = {};
    // Made once and never again: a new one would end every pass, and lose track
    // of who has paid.
    for (const name of ["SESSION_SECRET", "FLIGHTBYTE_WEBHOOK_SECRET"]) if (!has.has(name)) secrets[name] = randomBytes(32).toString("hex");
    const flightByte = join(home, ".secrets/flightbyte/api_key");
    if (existsSync(flightByte)) secrets.FLIGHTBYTE_KEY = readFileSync(flightByte, "utf8").trim();
    if (appleKey) {
      const id = basename(appleKey).match(/^AuthKey_([A-Z0-9]{10})\.p8$/)?.[1];
      if (!id) throw new Stop("Apple's key file is called AuthKey_ and ten characters. Leave its name as it was downloaded.");
      const key = readFileSync(appleKey, "utf8");
      if (!key.includes("BEGIN PRIVATE KEY")) throw new Stop("That file isn't a key from Apple.");
      const team = readFileSync(join(dir, "../FlightDeck.xcodeproj/project.pbxproj"), "utf8").match(/DEVELOPMENT_TEAM = (\w{10});/)?.[1];
      if (!team) throw new Stop("The team isn't in the Xcode project.");
      Object.assign(secrets, { APPLE_TEAM_ID: team, DEVICECHECK_KEY_ID: id, DEVICECHECK_KEY: key, APNS_KEY_ID: id, APNS_KEY: key });
    }
    if (Object.keys(secrets).length) ask(["secret", "bulk", ...LIVE], "Giving the server its keys", JSON.stringify(secrets));
    print(`Keys on the server: ${[...new Set([...has, ...Object.keys(secrets)])].filter((name) => name !== "CHECK_SECRET").sort().join(", ")}`);
  }

  /** Asks the server about everything. Returns whether nothing is wrong. */
  async function check() {
    const settings = readSwitches();
    if (!settings.address) throw new Stop("It isn't online yet: node deploy.js up");
    const at = (path, extra) => fetch(settings.address + path, { signal: AbortSignal.timeout(20_000), ...extra }).catch(() => ({ status: 0, json: async () => ({}) }));
    // A password for this one check, so none has to be kept.
    const password = randomBytes(32).toString("hex");
    ask(["secret", "bulk", ...LIVE], "Preparing the check", JSON.stringify({ CHECK_SECRET: password }));
    let found;
    for (let i = 0; i < 20 && !found; i++) {
      const answer = await at("/v1/check", { method: "POST", headers: { authorization: `Bearer ${password}` } });
      if (answer.status === 200) found = await answer.json();
      else await sleep(3_000);
    }
    let isWell = true;
    const say = (good, text, detail = "") => { if (good === false) isWell = false; print(`${good === null ? "to do" : good ? "ok   " : "WRONG"}  ${text}${detail && `: ${detail}`}`); };
    const key = (answer, text) => say(answer === "not set" ? null : answer === "ok", text, answer === "ok" ? "" : answer);
    say((await at("/v1/health")).status === 200, "The server answers", settings.address);
    if (!found) { say(false, "It doesn't answer the check. Wait a minute and try again"); return { isWell, found }; }
    say((await at("/v1/status")).status === 401, "Nobody gets in without a pass");
    say((await at("/v1/webhooks/flights", { method: "POST", body: "{}" })).status === 401, "Nobody can send it made-up flight news");
    say((await at("/local/state")).status === 404 && found.testDoors.length === 0, "No test doors are open", found.testDoors.join(", "));
    say(found.publicURL === settings.address, "It knows its own address");
    say(found.timerMinutesAgo === null ? null : found.timerMinutesAgo <= 11, "The timer runs", found.timerMinutesAgo === null ? "not yet; Cloudflare can take 15 minutes to start it" : `${found.timerMinutesAgo} min ago`);
    key(found.deviceCheck, "Apple takes our key for counting free flights");
    key(found.pushLive, "Apple takes our key for alerts");
    key(found.pushTest, "Apple takes our key for alerts in test builds");
    key(found.flightByte, "FlightByte takes our key");
    say(found.paidCalls === (settings.paid === "on"), "It goes by the switch in its database");
    // These two are no reason to refuse `paid on`, which mends them.
    const hasNoPlan = found.paidCalls && !found.month.follows[1];
    if (hasNoPlan) print("WRONG  Paid calls are on, but how much may be spent can't be read, so nothing is. Say it again: node deploy.js paid on --plan NAME");
    const isPaused = found.paidCalls && found.service === "paused" && found.flightByte === "ok";
    if (isPaused) print("WRONG  The server has paused paid calls by itself, because FlightByte turned it away. It tries again within 6 hours, or at once after: node deploy.js paid on");
    const { month, plan } = found;
    print(`       A subscription includes ${found.flightsPerBuyer} live flights a month.`);
    print(!found.paidCalls ? "       Paid calls are off." : `       Paid calls are ON, plan "${plan}". Since ${month.from}: ${month.follows[0]} of ${month.follows[1]} flights followed, ${month.lookups[0]} of ${month.lookups[1]} lookups.`);
    if (found.paidCalls) print(`       Searches: ${month.searches[0]} of ${month.searches[1]}, ${month.guests[0]} of ${month.guests[1]} by people without a subscription. The rest is kept for those who have one.`);
    return { isWell, needsOn: isPaused || hasNoPlan, found };
  }

  // MARK: Commands

  if (command === "try") {
    ask(["deploy", "--dry-run", "--outdir", join(dir, ".wrangler/try")], "Building it");
    ask(["d1", "migrations", "apply", NAME, "--local"], "Making the tables");
    print("It builds, and its tables can be made. Nothing went online.");
    return 0;
  }
  if (command === "up") {
    signIn();
    let database = findDatabase();
    if (!database) { ask(["d1", "create", NAME], "Making the database"); database = findDatabase(); }
    if (!database) throw new Stop("The database was made, but isn't in Cloudflare's list. Run this again.");
    writeConfig(database);
    ask(["d1", "migrations", "apply", NAME, "--remote", ...LIVE], "Making the tables");
    const { address, paid } = putOnline();
    setSecrets(option("--apple-key"));
    const { isWell } = await check();
    print(`\nAddress for the app: ${address}`);
    print(paid === "on" ? "Paid calls are ON, as before. To stop them: node deploy.js paid off" : "Paid calls are off. To switch them on: node deploy.js paid on --plan NAME");
    return isWell ? 0 : 1;
  }
  if (command === "check") {
    connect();
    const { isWell, needsOn } = await check();
    return isWell && !needsOn ? 0 : 1;
  }
  if (command === "paid" && rest[0] === "off") {
    try {
      connect();
      const { address } = writeSwitches({ paid: "off" });
      const says = address && await fetch(`${address}/v1/health`, { signal: AbortSignal.timeout(20_000) }).then((answer) => (answer.status === 200 ? answer.json() : null)).catch(() => null);
      if (says?.paidCalls) throw new Stop(`${address} still says that paid calls are on. Is there a second server?`);
      print(says ? "Paid calls are off, and the server says so too. The app goes on with what the phone finds out by itself."
        : "Paid calls are off in the server's settings. The server itself doesn't answer just now; it reads them before every paid call.");
      return 0;
    } catch (error) {
      if (!(error instanceof Stop)) throw error;
      throw new Stop(`PAID CALLS ARE NOT SWITCHED OFF, as far as this can tell.\n\n${error.message}\n\nTo stop them another way: delete the API key in FlightByte's dashboard. That ends every paid call at once.`);
    }
  }
  if (command === "paid" && rest[0] === "on") {
    const name = option("--plan"), day = option("--day");
    if (!Object.hasOwn(PLANS, name ?? "")) throw new Stop(`Which plan? --plan ${Object.keys(PLANS).join(" | ")}`);
    if (day !== undefined && !/^([1-9]|[12]\d|3[01])$/.test(day)) throw new Stop("--day is the day of the month on which the plan was bought, 1 to 31.");
    connect();
    const { isWell, found } = await check();
    if (!isWell || [found.deviceCheck, found.flightByte].some((answer) => answer !== "ok")) throw new Stop("Not switched on: something above isn't ready.");
    // A plan's month starts on the day it was bought. Saying the same again
    // must not start a new month, or its limit could be used twice.
    const { plan: before } = readSwitches();
    const startDay = day ? Number(day) : before?.name === name && before.startDay ? before.startDay : ["free", "pack"].includes(name) ? 1 : today.getDate();
    const { follows, lookups, perFlight, perDay } = PLANS[name];
    // It may have paused itself while there was nothing left.
    writeSwitches({ paid: "on", plan: JSON.stringify({ name, follows, lookups, perFlight, perDay, ...guestsOf(PLANS[name]), perSubscriber: PER_SUBSCRIBER, startDay }) }, "; DELETE FROM switches WHERE name IN ('pause', 'full')");
    print(`Paid calls are ON, for ${PLANS[name].text}. Its month starts on day ${startDay}. To stop them: node deploy.js paid off`);
    return 0;
  }
  if (command === "paid") throw new Stop("Paid calls on or off? node deploy.js paid on --plan NAME, or node deploy.js paid off");
  print(readFileSync(fileURLToPath(import.meta.url), "utf8").match(/^(\/\/.*\n)+/m)[0].replace(/^\/\/ ?/gm, ""));
  return 64;
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { process.exitCode = await deploy(process.argv.slice(2)); }
  catch (error) {
    if (!(error instanceof Stop)) throw error;
    console.error(`\n${error.message}`);
    process.exitCode = 1;
  }
}
