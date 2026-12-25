import assert from "node:assert/strict";
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { deploy, PLANS } from "../deploy.js";
import { allow, localD1 } from "../local/d1.js";
import { RUNS } from "../src/timer.js";
import { money, pause } from "../src/usage.js";
import { pretendFlight } from "../local/pretend.js";
import { HOUR, world } from "./helpers.js";

// The script against a stand-in for Cloudflare's tool. Nothing goes online.

const ADDRESS = "https://flightdash-live.made-up.workers.dev";
const APPLE = "-----BEGIN PRIVATE KEY-----\nmade up apple key\n-----END PRIVATE KEY-----\n";

/** Cloudflare, as far as the script uses it: one account, however many folders and Macs. */
function cloudflare() {
  const w = world();
  // Nothing is in the database but its tables.
  w.ctx.db = localD1();
  return { w, signedIn: true, databases: [], secrets: {}, vars: null, deploys: 0, asked: [], refuse: null };
}

function owner({ hasFlightByte = true, cloud = cloudflare(), today = new Date(2027, 0, 12) } = {}) {
  const root = mkdtempSync(join(tmpdir(), "deploy-"));
  const dir = join(root, "server"), home = join(root, "home");
  for (const folder of [dir, join(home, ".secrets/flightbyte"), join(root, "FlightDeck.xcodeproj")]) mkdirSync(folder, { recursive: true });
  cpSync(new URL("../wrangler.toml", import.meta.url), join(dir, "wrangler.toml"));
  writeFileSync(join(root, "FlightDeck.xcodeproj/project.pbxproj"), "DEVELOPMENT_TEAM = MADEUPTEAM;");
  if (hasFlightByte) writeFileSync(join(home, ".secrets/flightbyte/api_key"), "made-up flightbyte key\n");
  writeFileSync(join(home, "AuthKey_ABCDE12345.p8"), APPLE);

  const { w } = cloud;
  const wrangler = (args, input) => {
    cloud.asked.push({ args, input });
    const line = args.join(" ");
    const good = (out = "") => ({ ok: true, out, problem: "" });
    if (cloud.refuse?.test(line)) return { ok: false, out: "", problem: "Cloudflare is having a bad day" };
    if (line === "whoami") return good(cloud.signedIn ? "You are logged in" : "You are not authenticated. Please run `wrangler login`.");
    if (line === "d1 list --json") return good(JSON.stringify(cloud.databases));
    if (line.startsWith("d1 create")) { cloud.databases.push({ name: args[2], uuid: "0000-made-up" }); return good("a drawing, not JSON"); }
    if (args[0] === "d1") {
      // Cloudflare finds the database by the id in the settings file.
      assert.match(readFileSync(join(dir, "wrangler.live.toml"), "utf8"), /database_id = "0000-made-up"/);
      assert.ok(line.startsWith("d1 migrations apply flightdash-live --remote ") || line.startsWith("d1 execute flightdash-live --remote "), line);
      if (args[1] === "migrations") return good();
      const sql = args[args.indexOf("--command") + 1];
      if (cloud.ignoresWrites && !/^SELECT/.test(sql)) return good(JSON.stringify([{ results: [], success: true }]));
      return good(`[WARNING] a notice [1]\n${JSON.stringify(sql.split(";").filter((one) => one.trim()).map((one) => ({ results: w.ctx.db.query(one), success: true, meta: {} })))}`);
    }
    if (line.startsWith("secret list")) return good(`notice\n${JSON.stringify(Object.keys(cloud.secrets).map((name) => ({ name, type: "secret_text" })))}`);
    if (line.startsWith("secret bulk")) { Object.assign(cloud.secrets, JSON.parse(input)); w.ctx.secrets.check = cloud.secrets.CHECK_SECRET; return good("done"); }
    if (args[0] === "deploy") {
      cloud.deploys += 1;
      const text = readFileSync(join(dir, args.includes("--dry-run") ? "wrangler.toml" : "wrangler.live.toml"), "utf8");
      cloud.vars = Object.fromEntries([...text.matchAll(/^(\w+) = "(.*)"$/gm)].map(([, name, value]) => [name, value]));
      return good(`Uploaded flightdash-live\n  ${ADDRESS}\n`);
    }
    assert.fail(`unknown command: ${line}`);
  };
  const lines = [];
  const o = { cloud, lines, w, home, dir, today };
  o.run = (...argv) => deploy(argv, {
    dir, home, wrangler, print: (line) => lines.push(line), sleep: async () => {}, today: o.today,
    fetch: (url, options) => (cloud.isDown ? Promise.reject(new TypeError("no connection")) : w.send(new Request(url, { method: options.method, headers: options.headers, body: options.body })))
      .then(({ status, text }) => new Response(status === 204 ? null : text, { status })),
  });
  // What the server itself goes by, whatever any folder thinks.
  o.money = async () => {
    const { isAllowed, plan, address } = await money(w.ctx);
    return { isAllowed, plan: plan.name, follows: plan.follows, startDay: plan.startDay, address };
  };
  o.files = () => readdirSync(dir).map((name) => readFileSync(join(dir, name), "utf8")).join("\n");
  o.said = () => lines.join("\n");
  o.done = () => rmSync(root, { recursive: true });
  return o;
}

test("the first time: online, with its own address, its keys, and nothing it could spend", async () => {
  const o = owner();
  assert.equal(await o.run("up", "--apple-key", join(o.home, "AuthKey_ABCDE12345.p8")), 0, o.said());
  assert.equal(o.cloud.vars.database_id, "0000-made-up");
  assert.deepEqual(await o.money(), { isAllowed: false, plan: "none", follows: 0, startDay: 1, address: ADDRESS });
  assert.deepEqual(Object.keys(o.cloud.secrets).sort(), ["APNS_KEY", "APNS_KEY_ID", "APPLE_TEAM_ID", "CHECK_SECRET", "DEVICECHECK_KEY", "DEVICECHECK_KEY_ID",
    "FLIGHTBYTE_KEY", "FLIGHTBYTE_WEBHOOK_SECRET", "SESSION_SECRET"]);
  assert.equal(o.cloud.secrets.FLIGHTBYTE_KEY, "made-up flightbyte key");
  assert.deepEqual([o.cloud.secrets.APPLE_TEAM_ID, o.cloud.secrets.APNS_KEY_ID, o.cloud.secrets.APNS_KEY], ["MADEUPTEAM", "ABCDE12345", APPLE]);
  assert.ok(o.cloud.secrets.SESSION_SECRET.length === 64 && o.cloud.secrets.SESSION_SECRET !== o.cloud.secrets.FLIGHTBYTE_WEBHOOK_SECRET);
  assert.match(o.said(), /to do {2}The timer runs/);
  assert.doesNotMatch(o.said(), /WRONG/);
  o.done();
});

test("no key is shown, kept in a file, or put in a command", async () => {
  const o = owner();
  await o.run("up", "--apple-key", join(o.home, "AuthKey_ABCDE12345.p8"));
  await o.run("check");
  const everything = [o.said(), o.files(), JSON.stringify(o.cloud.asked.map((a) => a.args))].join("\n");
  for (const secret of [...Object.values(o.cloud.secrets), "made up apple key"].filter((value) => !["MADEUPTEAM", "ABCDE12345"].includes(value))) assert.ok(!everything.includes(secret));
  o.done();
});

test("again: nothing is made twice, and who has paid stays known", async () => {
  const o = owner();
  await o.run("up");
  const { SESSION_SECRET: first, CHECK_SECRET: check } = o.cloud.secrets;
  o.cloud.deploys = 0;
  assert.equal(await o.run("up"), 0);
  assert.deepEqual([o.cloud.databases.length, o.cloud.deploys], [1, 1]);
  assert.equal(o.cloud.secrets.SESSION_SECRET, first);
  assert.notEqual(o.cloud.secrets.CHECK_SECRET, check);

  // Even from another folder, or a Mac that knows nothing about it.
  const other = owner({ cloud: o.cloud });
  assert.equal(await other.run("up"), 0);
  assert.equal(o.cloud.secrets.SESSION_SECRET, first);
  assert.equal(o.cloud.databases.length, 1);

  // And if Cloudflare won't say which keys are set, none is replaced.
  o.cloud.refuse = /secret list/;
  await assert.rejects(o.run("up"), /bad day/);
  assert.equal(o.cloud.secrets.SESSION_SECRET, first);
  o.done();
});

test("switching paid calls on takes a plan and working keys, and off is off", async () => {
  const o = owner();
  await assert.rejects(o.run("check"), /isn't online yet/);
  await o.run("up");
  await assert.rejects(o.run("paid", "on"), /Which plan/);
  await assert.rejects(o.run("paid", "on", "--plan", "toString"), /Which plan/);
  o.w.source.refuse = 401;
  await assert.rejects(o.run("paid", "on", "--plan", "hobby"), /Not switched on/);
  assert.equal((await o.money()).isAllowed, false);
  o.w.source.refuse = null;
  assert.equal(await o.run("paid", "on", "--plan", "hobby"), 0, o.said());
  assert.deepEqual(await o.money(), { isAllowed: true, plan: "hobby", follows: PLANS.hobby.follows, startDay: 12, address: ADDRESS });
  assert.equal(await o.run("paid", "off"), 0);
  assert.deepEqual(await o.money(), { isAllowed: false, plan: "hobby", follows: PLANS.hobby.follows, startDay: 12, address: ADDRESS });
  await assert.rejects(o.run("paid"), /on or off/);
  o.done();
});

// MARK: What the review of 23 December found

test("off in one folder stays off, whatever any other folder does next", async () => {
  const first = owner();
  await first.run("up");
  await first.run("paid", "on", "--plan", "pack");
  // A folder that has never seen this server.
  const second = owner({ cloud: first.cloud });
  assert.equal(await second.run("paid", "off"), 0, second.said());
  assert.equal((await first.money()).isAllowed, false);
  assert.equal(await first.run("up"), 0);
  assert.equal((await first.money()).isAllowed, false, "bringing it up to date never switches it on");
  assert.match(first.lines.at(-1), /Paid calls are off/);
  for (const o of [first, second]) { assert.doesNotMatch(o.files(), /undefined/); assert.ok(!existsSync(join(o.dir, "live.json"))); o.done(); }
});

test("bringing it up to date from anywhere leaves the switch, the plan and its month alone", async () => {
  const first = owner();
  await first.run("up");
  await first.run("paid", "on", "--plan", "starter");
  const before = await first.money();
  const second = owner({ cloud: first.cloud, today: new Date(2027, 0, 20) });
  assert.equal(await second.run("up"), 0);
  assert.deepEqual(await first.money(), before);
  assert.match(second.said(), /Paid calls are ON/);
  first.done(); second.done();
});

test("switching off says so loudly if it didn't work", async () => {
  const o = owner();
  await assert.rejects(o.run("paid", "off"), /NOT SWITCHED OFF[^]*isn't in this Cloudflare account[^]*FlightByte/);
  await o.run("up");
  await o.run("paid", "on", "--plan", "pack");
  for (const [name, change] of Object.entries({
    "Cloudflare refuses": { refuse: /d1 execute/ }, "not signed in": { signedIn: false }, "it can't be found": { databases: [] },
    "it says yes and does nothing": { ignoresWrites: true } })) {
    const was = { refuse: null, signedIn: true, databases: o.cloud.databases, ignoresWrites: false };
    Object.assign(o.cloud, change);
    await assert.rejects(o.run("paid", "off"), /NOT SWITCHED OFF[^]*FlightByte/, name);
    Object.assign(o.cloud, was);
    assert.equal((await o.money()).isAllowed, true, name);
  }
  // It goes by what the server says, not only by what was written.
  const { ctx } = o.w, { db } = ctx;
  const another = localD1();
  allow(another, { paid: "on" });
  o.cloud.w.send = ((send) => async (request) => { ctx.db = another; try { return await send(request); } finally { ctx.db = db; } })(o.cloud.w.send);
  await assert.rejects(o.run("paid", "off"), /NOT SWITCHED OFF[^]*still says/);
  // A server that doesn't answer can't spend anything either, but that is said too.
  o.cloud.isDown = true;
  assert.equal(await o.run("paid", "off"), 0);
  assert.match(o.lines.at(-1), /doesn't answer/);
  assert.equal((await o.money()).isAllowed, false);
  o.done();
});

test("a script that failed ends with an error, so nobody takes silence for off", () => {
  const root = mkdtempSync(join(tmpdir(), "deploy-"));
  const tool = join(root, "stand-in");
  writeFileSync(tool, "#!/bin/sh\necho no >&2\nexit 1\n");
  chmodSync(tool, 0o755);
  const { status, stderr } = spawnSync(process.execPath, [new URL("../deploy.js", import.meta.url).pathname, "paid", "off"], { env: { ...process.env, FLIGHTDASH_WRANGLER: tool }, encoding: "utf8" });
  assert.equal(status, 1);
  assert.match(stderr, /NOT SWITCHED OFF/);
  rmSync(root, { recursive: true });
});

test("saying it again doesn't start the month's count again", async () => {
  const o = owner();
  await o.run("up");
  await o.run("paid", "on", "--plan", "hobby");
  o.today = new Date(2027, 0, 20);
  await o.run("paid", "on", "--plan", "hobby");
  await o.run("paid", "off");
  await o.run("paid", "on", "--plan", "hobby");
  assert.equal((await o.money()).startDay, 12);
  // Another plan is another purchase, and the owner can always say which day.
  await o.run("paid", "on", "--plan", "starter");
  assert.equal((await o.money()).startDay, 20);
  await o.run("paid", "on", "--plan", "starter", "--day", "3");
  assert.equal((await o.money()).startDay, 3);
  await assert.rejects(o.run("paid", "on", "--plan", "starter", "--day", "tomorrow"), /1 to 31/);
  await o.run("paid", "on", "--plan", "pack");
  assert.equal((await o.money()).startDay, 1, "a pack has no month of its own");
  o.done();
});

test("switching on ends a pause the server made by itself", async () => {
  const o = owner();
  await o.run("up");
  await o.run("paid", "on", "--plan", "free");
  const now = o.w.now;
  await pause(o.w.ctx, "pause", 6 * 3_600_000);
  await pause(o.w.ctx, "full", 6 * 3_600_000);
  assert.equal((await money(o.w.ctx)).isOn, false);
  assert.equal(await o.run("check"), 1);
  assert.match(o.said(), /WRONG {2}The server has paused/);
  await o.run("paid", "on", "--plan", "pack");
  const { isOn, isFull } = await money(o.w.ctx);
  assert.deepEqual([isOn, isFull, o.w.now], [true, false, now]);
  o.done();
});

test("a damaged row stops spending, not the script", async () => {
  for (const plan of ["{oops", "null", "{}", "[]", `{"name":"x","follows":"lots","lookups":"lots","perDay":"lots","startDay":1}`, `{"name":"x","follows":2.5,"lookups":-1,"perDay":null}`]) {
    const o = owner();
    await o.run("up");
    await o.run("paid", "on", "--plan", "pack");
    const spoil = () => o.w.ctx.db.prepare("UPDATE switches SET value = ? WHERE name = 'plan'").bind(plan).run();
    await spoil();
    const { plan: allowed } = await money(o.w.ctx);
    assert.deepEqual([allowed.follows, allowed.lookups, allowed.perDay, allowed.startDay], [0, 0, 0, 1], plan);
    o.w.source.flights = [pretendFlight({ departs: o.w.now + 5 * HOUR, at: o.w.now })];
    assert.equal((await o.w.follow(await o.w.join(), o.w.source.flights[0])).status, 503, plan);
    assert.deepEqual([o.w.source.lookups, o.w.source.asked], [0, 0], plan);
    assert.equal(await o.run("up"), 0, plan);
    assert.equal(await o.run("check"), 1, plan);
    assert.match(o.said(), /WRONG {2}Paid calls are on, but how much may be spent can't be read/);
    assert.equal(await o.run("paid", "off"), 0, plan);
    assert.equal((await o.money()).isAllowed, false);
    await spoil();
    assert.equal(await o.run("paid", "on", "--plan", "pack"), 0, plan);
    assert.deepEqual([(await o.money()).follows, (await o.money()).isAllowed], [100, true], plan);
    o.done();
  }
});

test("both halves of the timer are set, and the server knows them", () => {
  const [, list] = readFileSync(new URL("../wrangler.toml", import.meta.url), "utf8").match(/^crons = (\[.*\])$/m);
  assert.deepEqual(JSON.parse(list), Object.keys(RUNS));
});

test("what isn't ready is said in words, and stops it", async () => {
  const o = owner({ hasFlightByte: false });
  o.cloud.signedIn = false;
  await assert.rejects(o.run("up"), /Sign in to Cloudflare first/);
  o.cloud.signedIn = true;
  await assert.rejects(o.run("up", "--apple-key", join(o.home, ".secrets")), /AuthKey_/);
  assert.equal(await o.run("up"), 0);
  assert.ok(!("FLIGHTBYTE_KEY" in o.cloud.secrets));
  o.w.ctx.cfg.allowSimulator = true;
  assert.equal(await o.run("check"), 1);
  assert.match(o.said(), /WRONG {2}No test doors are open: ALLOW_SIMULATOR/);
  o.done();
});

test("the limits stay under what each plan includes", () => {
  const included = { free: [3, 120], pack: [200, 8_000], hobby: [100, 4_000], starter: [1_000, 40_000], growth: [2_000, 80_000] };
  for (const [name, plan] of Object.entries(PLANS)) {
    assert.ok(plan.follows <= included[name][0], name);
    // A pack's follows are for one month, and its lookups for all of them.
    assert.ok(plan.lookups + plan.follows * (plan.perFlight + 1) < included[name][1], name);
  }
});

test("a pack's lookups last for all of its flights, whether that takes two months or twelve", () => {
  // Read on 2026-12-25 at https://flightbyte.dev/docs/authentication: a credit
  // brings 40, after the free plan's 120 a month. Every request counts, so also
  // following a flight, pausing it and going on.
  const { follows, lookups, perFlight } = PLANS.pack, others = 3;
  for (let months = 2; months <= 12; months++) {
    // The free plan's three flights a month come on top of the pack's.
    const flights = 200 + 3 * months;
    // A search that led to a follow doesn't count among the month's.
    assert.ok(months * lookups + flights * (perFlight + 1 + others) <= 200 * 40 + months * 120, `${months} months`);
  }
  assert.ok(follows <= 100 && perFlight >= 25);
});

test("run for real, it hands keys over through a pipe", async () => {
  const root = mkdtempSync(join(tmpdir(), "deploy-"));
  const tool = join(root, "stand-in"), log = join(root, "log");
  writeFileSync(tool, `#!/bin/sh\necho "$@" >> '${log}'\ncat >> '${log}.input'\necho built\n`);
  chmodSync(tool, 0o755);
  const script = new URL("../deploy.js", import.meta.url);
  const done = spawnSync(process.execPath, [script.pathname, "try"], { env: { ...process.env, FLIGHTDASH_WRANGLER: tool }, encoding: "utf8" });
  assert.equal(done.status, 0, done.stderr);
  assert.match(readFileSync(log, "utf8"), /^deploy --dry-run --outdir .*\nd1 migrations apply flightdash-live --local\n$/);
  assert.ok(existsSync(`${log}.input`));
  const help = spawnSync(process.execPath, [script.pathname], { encoding: "utf8" });
  assert.equal(help.status, 64);
  assert.match(help.stdout, /paid off/);
  rmSync(root, { recursive: true });
});
