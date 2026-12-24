-- Times are milliseconds since 1970. Nothing here is a name, an address or an account.

-- One copy of the app. The id is random and made here.
CREATE TABLE installs (
  id TEXT PRIMARY KEY,
  seen_at INTEGER NOT NULL,
  free_used INTEGER NOT NULL DEFAULT 0,    -- what Apple's two bits said last
  free_unsure INTEGER,                     -- a count sent to Apple that nobody got a flight for yet
  free_credit INTEGER NOT NULL DEFAULT 0,  -- free flights owed back: taken, but never got going
  buyer TEXT,
  push_token TEXT,
  push_env TEXT,
  push_prefs TEXT
);
CREATE INDEX installs_by_push ON installs (push_token) WHERE push_token IS NOT NULL;
CREATE INDEX installs_by_buyer ON installs (buyer) WHERE buyer IS NOT NULL;

-- One payment for a subscription: the first, and one for each renewal. The
-- latest decides whether it runs, so a refund ends only what it paid for. Both
-- ids are keyed hashes of Apple's.
CREATE TABLE charges (
  id TEXT PRIMARY KEY,
  buyer TEXT NOT NULL,                     -- the subscription
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  told_at INTEGER NOT NULL                 -- when Apple signed what we know
);
CREATE INDEX charges_by_buyer ON charges (buyer, expires_at);

-- One leg on one day, shared by everyone who asks about it.
CREATE TABLE flights (
  leg TEXT PRIMARY KEY,                    -- DL482:2026-12-24@SFO-JFK
  designator TEXT NOT NULL,                -- DL482
  day TEXT NOT NULL,                       -- local date at the departure airport
  data TEXT,                               -- NULL while it is too far ahead to look up
  version TEXT NOT NULL DEFAULT '',        -- new with every change to data, so none is written over unseen
  told_at INTEGER NOT NULL DEFAULT 0,      -- how old the facts are
  checked_at INTEGER NOT NULL DEFAULT 0,   -- when we last asked anyone
  look_at INTEGER NOT NULL DEFAULT 0,      -- not looked up before this: it failed, or it is over
  look_failures INTEGER NOT NULL DEFAULT 0,
  departs_at INTEGER NOT NULL,
  ends_at INTEGER NOT NULL,                -- two hours after it lands
  -- The source's follow, which costs money:
  -- none      not asked for
  -- starting  someone is about to ask, and nothing is counted yet
  -- asked     counted and asked for; until there is an answer it may exist
  -- on, paused, done
  upstream_state TEXT NOT NULL DEFAULT 'none',
  upstream_id TEXT,
  upstream_at INTEGER NOT NULL DEFAULT 0,  -- when it was last tried
  asks INTEGER NOT NULL DEFAULT 0,         -- in state "asked": requests that got no answer, each of them counted
  start_at INTEGER NOT NULL DEFAULT 0,     -- the timer doesn't try before this
  start_failures INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX flights_by_number ON flights (designator, day);
CREATE INDEX flights_by_upstream ON flights (upstream_id);
CREATE INDEX flights_by_departure ON flights (departs_at);

-- What was asked lately, so "no such flight" is remembered too. An airport in
-- the id means that only its flights were asked for.
CREATE TABLE searches (
  id TEXT PRIMARY KEY,                     -- DL482:2026-12-24 or DL482:2026-12-24@SFO
  legs TEXT,
  good_until INTEGER NOT NULL DEFAULT 0,
  busy_until INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE follows (
  id TEXT PRIMARY KEY,
  install TEXT NOT NULL,
  who TEXT NOT NULL,                       -- whom it counts for: "i" and the copy of the app, or "b" and the subscription
  leg TEXT NOT NULL,
  flight TEXT NOT NULL,                    -- the app's own random id for it, so an alert can open it
  kind TEXT NOT NULL,                      -- free or paid
  created_at INTEGER NOT NULL,
  UNIQUE (install, leg)
);
CREATE INDEX follows_by_leg ON follows (leg);

-- Flights already counted, free or in a subscription's month. Stopping and
-- following the same one again is still one flight.
CREATE TABLE taken (who TEXT NOT NULL, leg TEXT NOT NULL, PRIMARY KEY (who, leg));

-- Counters for every limit: one person's day, a subscription's month,
-- everybody's day, everybody's month.
CREATE TABLE usage (
  who TEXT NOT NULL,
  period TEXT NOT NULL,
  kind TEXT NOT NULL,
  used INTEGER NOT NULL,
  until INTEGER NOT NULL,
  PRIMARY KEY (who, period, kind)
);

-- Who is doing something only one may do at a time.
CREATE TABLE locks (name TEXT PRIMARY KEY, holder TEXT NOT NULL, until INTEGER NOT NULL);

-- Webhooks already handled. They are delivered at least once.
CREATE TABLE events (id TEXT PRIMARY KEY, seen_at INTEGER NOT NULL);

-- Alerts on their way out, and for a while after, so none goes out twice.
CREATE TABLE outbox (
  id TEXT PRIMARY KEY,
  install TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0,
  tried_at INTEGER NOT NULL DEFAULT 0,     -- when it last failed
  sent_at INTEGER
);
CREATE INDEX outbox_waiting ON outbox (created_at) WHERE sent_at IS NULL;

-- Written by deploy.js for the owner, and by nothing else:
--   paid     'on' allows calls that cost money. Anything else, or no row, stops them all.
--   plan     what may be spent, as JSON
--   address  this server's own, for the source's messages
-- Written by the server:
--   pause    no paid calls until then: the source said no
--   full     no new follows until then: the plan has none left
--   timer    when it last ran
CREATE TABLE switches (name TEXT PRIMARY KEY, value TEXT NOT NULL, until INTEGER);

-- What this server shows Apple to say who it is. Good for less than an hour.
CREATE TABLE tokens (name TEXT PRIMARY KEY, value TEXT NOT NULL, until INTEGER NOT NULL);

-- Free airport boards, kept for a few minutes.
CREATE TABLE boards (airport TEXT PRIMARY KEY, body TEXT NOT NULL, fetched_at INTEGER NOT NULL);
