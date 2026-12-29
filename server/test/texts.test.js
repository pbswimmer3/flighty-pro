import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { config } from "../src/config.js";

// What people are promised and what the server does have to be the same number.

const read = (path) => readFileSync(new URL(`../../${path}`, import.meta.url), "utf8");
const limit = read("server/wrangler.toml").match(/^FLIGHTS_PER_BUYER = "(\d+)"$/m)?.[1];

// Where a subscription's flights a month are written down, and how often.
const PROMISES = [
  ["FlightDeck/Stores/LiveStore.swift", /usualFlightsPerMonth = (\d+)/g, 1],
  ["docs/overhaul/live/store-text-draft.md", /up to (\d+) (?:live flights )?a month/gi, 3],
  ["docs/overhaul/live/review-notes-draft.md", /up to (\d+) live flights a month/gi, 1],
  ["docs/overhaul/live/GO_LIVE.md", /\*\*(\d+) live flights a month\*\*/g, 1],
  ["docs/overhaul/FEATURES.md", /up to (\d+) live flights a month/g, 1],
  ["docs/live-service.md", /up to (\d+) live flights a\s+month/g, 1],
];

test("a subscription's flights a month are the same number everywhere it is promised", () => {
  assert.ok(limit, "wrangler.toml says it");
  assert.equal(config({}).flightsPerBuyer, Number(limit), "and without a setting it is the same");
  const wrong = [];
  for (const [path, words, times] of PROMISES) {
    const found = [...read(path).matchAll(words)].map(([, number]) => number);
    if (found.length !== times || found.some((number) => number !== limit)) wrong.push(`${path}: ${found.join(", ") || "nothing"} (${times} times ${limit} expected)`);
  }
  assert.deepEqual(wrong, []);
});

test("no text still promises every flight", () => {
  for (const path of ["FlightDeck/Views/Live/LivePlanView.swift", "docs/overhaul/live/store-text-draft.md", "docs/overhaul/live/review-notes-draft.md"]) {
    assert.doesNotMatch(read(path), /every (upcoming )?flight you add|every upcoming flight|follows them all|all your flights|new ones a day/i, path);
  }
});
