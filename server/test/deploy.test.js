import assert from "node:assert/strict";
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { deploy, PLANS } from "../deploy.js";
import { world } from "./helpers.js";

// The script against a stand-in for Cloudflare's tool. Nothing goes online.

const ADDRESS = "https://flightdash-live.made-up.workers.dev";
const APPLE = "-----BEGIN PRIVATE KEY-----\nmade up apple key\n-----END PRIVATE KEY-----\n";

function owner({ hasFlightByte = true } = {}) {
  const root = mkdtempSync(join(tmpdir(), "deploy-"));
  const dir = join(root, "server"), home = join(root, "home");
  for (const folder of [dir, join(home, ".secrets/flightbyte"), join(root, "FlightDeck.xcodeproj")]) mkdirSync(folder, { recursive: true });
  cpSync(new URL("../wrangler.toml", import.meta.url), join(dir, "wrangler.toml"));
  writeFileSync(join(root, "FlightDeck.xcodeproj/project.pbxproj"), "DEVELOPMENT_TEAM = MADEUPTEAM;");
  if (hasFlightByte) writeFileSync(join(home, ".secrets/flightbyte/api_key"), "made-up flightbyte key\n");
  writeFileSync(join(home, "AuthKey_ABCDE12345.p8"), APPLE);

  const cloud = { signedIn: true, databases: [], secrets: {}, vars: null, deploys: 0, asked: [], refuse: null };
  const w = world();
  const wrangler = (args, input) => {
    cloud.asked.push({ args, input });
    const line = args.join(" ");
    const good = (out = "") => ({ ok: true, out, problem: "" });
    if (cloud.refuse?.test(line)) return { ok: false, out: "", problem: "Cloudflare is having a bad day" };
    if (line === "whoami") return good(cloud.signedIn ? "You are logged in" : "You are not authenticated. Please run `wrangler login`.");
    if (line === "d1 list --json") return good(JSON.stringify(cloud.databases));
    if (line.startsWith("d1 create")) { cloud.databases.push({ name: args[2], uuid: "0000-made-up" }); return good("a drawing, not JSON"); }
    if (line.startsWith("d1 ")) return good();
    if (line.startsWith("secret list")) return good(`notice\n${JSON.stringify(Object.keys(cloud.secrets).map((name) => ({ name, type: "secret_text" })))}`);
    if (line.startsWith("secret bulk")) { Object.assign(cloud.secrets, JSON.parse(input)); w.ctx.secrets.check = cloud.secrets.CHECK_SECRET; return good("done"); }
    if (args[0] === "deploy") {
      cloud.deploys += 1;
      const text = readFileSync(join(dir, args.includes("--dry-run") ? "wrangler.toml" : "wrangler.live.toml"), "utf8");
      cloud.vars = Object.fromEntries([...text.matchAll(/^(\w+) = "(.*)"$/gm)].map(([, name, value]) => [name, value]));
      w.ctx.cfg.publicURL = cloud.vars.PUBLIC_URL;
      w.ctx.cfg.paidCalls = cloud.vars.PAID_CALLS === "on";
      return good(`Uploaded flightdash-live\n  ${ADDRESS}\n`);
    }
    assert.fail(`unknown command: ${line}`);
  };
  const lines = [];
  const run = (...argv) => deploy(argv, {
    dir, home, wrangler, print: (line) => lines.push(line), sleep: async () => {}, today: new Date(2027, 0, 12),
    fetch: (url, options) => w.send(new Request(url, { method: options.method, headers: options.headers, body: options.body }))
      .then(({ status, text }) => new Response(status === 204 ? null : text, { status })),
  });
  const files = () => readdirSync(dir).map((name) => readFileSync(join(dir, name), "utf8")).join("\n");
  return { cloud, lines, run, w, home, dir, files, said: () => lines.join("\n"), done: () => rmSync(root, { recursive: true }) };
}

test("the first time: online, with its own address, its keys, and nothing it could spend", async () => {
  const o = owner();
  assert.equal(await o.run("up", "--apple-key", join(o.home, "AuthKey_ABCDE12345.p8")), 0, o.said());
  assert.deepEqual([o.cloud.vars.PUBLIC_URL, o.cloud.vars.database_id, o.cloud.vars.PAID_CALLS, o.cloud.vars.FOLLOWS_PER_MONTH], [ADDRESS, "0000-made-up", "off", "3"]);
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

  // Even if this Mac has forgotten everything.
  for (const name of ["live.json", "wrangler.live.toml"]) rmSync(join(o.dir, name));
  assert.equal(await o.run("up"), 0);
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
  assert.equal(o.cloud.vars.PAID_CALLS, "off");
  o.w.source.refuse = null;
  assert.equal(await o.run("paid", "on", "--plan", "hobby"), 0);
  assert.deepEqual([o.cloud.vars.PAID_CALLS, o.cloud.vars.FOLLOWS_PER_MONTH, o.cloud.vars.LOOKUPS_PER_DAY, o.cloud.vars.BUDGET_DAY], ["on", "100", "400", "12"]);
  await o.run("up");
  assert.equal(o.cloud.vars.PAID_CALLS, "on", "bringing it up to date leaves the switch alone");
  assert.equal(await o.run("paid", "off"), 0);
  assert.deepEqual([o.cloud.vars.PAID_CALLS, o.cloud.vars.PUBLIC_URL], ["off", ADDRESS]);
  o.done();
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
  for (const [name, plan] of Object.entries(PLANS)) assert.ok(plan.follows <= included[name][0] && plan.lookups < included[name][1], name);
});

test("run for real, it hands keys over through a pipe", async () => {
  const root = mkdtempSync(join(tmpdir(), "deploy-"));
  const tool = join(root, "stand-in"), log = join(root, "log");
  writeFileSync(tool, `#!/bin/sh\necho "$@" >> '${log}'\ncat >> '${log}.input'\necho built\n`);
  chmodSync(tool, 0o755);
  const { spawnSync } = await import("node:child_process");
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
