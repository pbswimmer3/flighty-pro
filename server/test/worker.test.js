import assert from "node:assert/strict";
import test from "node:test";
import { localD1 } from "../local/d1.js";
import { pretendFlight } from "../local/pretend.js";
import worker, { context } from "../src/worker.js";
import { HOUR, NOW, world } from "./helpers.js";

// The Worker as Cloudflare calls it, with its own database binding.

const SECRETS = { SESSION_SECRET: "x".repeat(64), CHECK_SECRET: "c".repeat(64) };
function running() {
  const waiting = [];
  return { waiting, execution: { waitUntil: (work) => waiting.push(work) } };
}

test("work goes on when the phone hangs up", async () => {
  const { waiting, execution } = running();
  const answer = worker.fetch(new Request("https://live.example/v1/health"), { ...SECRETS, DB: localD1() }, execution);
  assert.equal(waiting.length, 1, "Cloudflare is told to wait for it");
  assert.equal((await answer).status, 200);
  assert.equal((await waiting[0]).status, 200);
});

test("the timer runs on an empty database and leaves its mark", async () => {
  const { waiting, execution } = running();
  const DB = localD1();
  worker.scheduled({}, { ...SECRETS, DB }, execution);
  await Promise.all(waiting);
  assert.ok((await DB.prepare("SELECT until FROM switches WHERE name = 'timer'").first()).until > 0);
});

test("without its secret it doesn't start", () => {
  assert.throws(() => context({}, { db: localD1() }), /SESSION_SECRET/);
  assert.throws(() => context({ SESSION_SECRET: "short" }, { db: localD1() }), /SESSION_SECRET/);
});

test("the check needs its own secret, and says how everything is without naming anything", async () => {
  const flight = pretendFlight({ departs: NOW + 5 * HOUR });
  const w = world({ flights: [flight], env: { CHECK_SECRET: SECRETS.CHECK_SECRET } });
  await w.follow(await w.join(), flight);
  const check = (secret) => w.send(new Request("https://live.example/v1/check", { method: "POST", headers: { authorization: `Bearer ${secret}` } }));
  assert.equal((await check("wrong")).status, 404);
  const { status, body, text } = await check(SECRETS.CHECK_SECRET);
  assert.equal(status, 200);
  assert.deepEqual([body.flightByte, body.deviceCheck, body.pushLive, body.service, body.month.follows], ["ok", "ok", "ok", "working", [1, 50]]);
  assert.equal(body.timerMinutesAgo, null);
  assert.ok(!/117|LHR|made-up key/.test(text));
  w.source.refuse = 401;
  assert.equal((await check(SECRETS.CHECK_SECRET)).body.flightByte, "key refused");
  const none = world();
  assert.equal((await none.send(new Request("https://live.example/v1/check", { method: "POST", headers: { authorization: "Bearer " } }))).status, 404, "no secret, no check");
});
