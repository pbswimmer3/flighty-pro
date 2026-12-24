-- Times are milliseconds since 1970. Nothing here is a name, an address or an account.

-- One copy of the app. The id is random and made here.
CREATE TABLE installs (
  id TEXT PRIMARY KEY,
  seen_at INTEGER NOT NULL,
  free_used INTEGER NOT NULL DEFAULT 0,    -- what Apple's two bits said last
  free_credit INTEGER NOT NULL DEFAULT 0,  -- free flights owed back: taken, but never got going
  buyer TEXT,
  push_token TEXT,
  push_env TEXT,
  push_prefs TEXT,
  busy_until INTEGER NOT NULL DEFAULT 0    -- one follow started or stopped at a time
);
CREATE INDEX installs_by_push ON installs (push_token) WHERE push_token IS NOT NULL;
CREATE INDEX installs_by_buyer ON installs (buyer) WHERE buyer IS NOT NULL;

-- One subscription. The id is a keyed hash of Apple's transaction id.
CREATE TABLE buyers (
  id TEXT PRIMARY KEY,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  told_at INTEGER NOT NULL                 -- when Apple signed what we know
);

-- One leg on one day, shared by everyone who asks about it.
CREATE TABLE flights (
  leg TEXT PRIMARY KEY,                    -- DL482:2026-12-24@SFO-JFK
  designator TEXT NOT NULL,                -- DL482
  day TEXT NOT NULL,                       -- local date at the departure airport
  data TEXT,                               -- NULL while it is too far ahead to look up
  told_at INTEGER NOT NULL DEFAULT 0,      -- how old the facts are
  checked_at INTEGER NOT NULL DEFAULT 0,   -- when we last asked anyone
  departs_at INTEGER NOT NULL,
  ends_at INTEGER NOT NULL,
  upstream_id TEXT,
  upstream_state TEXT NOT NULL DEFAULT 'none', -- none, starting, on, paused, done
  upstream_at INTEGER NOT NULL DEFAULT 0   -- when it began starting
);
CREATE INDEX flights_by_number ON flights (designator, day);
CREATE INDEX flights_by_upstream ON flights (upstream_id);
CREATE INDEX flights_by_departure ON flights (departs_at);

-- Which legs a number flies on a day, so "no such flight" is remembered too.
CREATE TABLE searches (
  id TEXT PRIMARY KEY,                     -- DL482:2026-12-24
  legs TEXT,
  good_until INTEGER NOT NULL DEFAULT 0,
  busy_until INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE follows (
  id TEXT PRIMARY KEY,
  install TEXT NOT NULL,
  leg TEXT NOT NULL,
  flight TEXT NOT NULL,                    -- the app's own random id for it, so an alert can open it
  kind TEXT NOT NULL,                      -- free or paid
  created_at INTEGER NOT NULL,
  UNIQUE (install, leg)
);
CREATE INDEX follows_by_leg ON follows (leg);

-- Free flights already counted. Stopping and following the same one again is
-- still one flight.
CREATE TABLE taken (install TEXT NOT NULL, leg TEXT NOT NULL, PRIMARY KEY (install, leg));

-- Counters for every limit: one person's day, everybody's day, everybody's month.
CREATE TABLE usage (
  who TEXT NOT NULL,
  period TEXT NOT NULL,
  kind TEXT NOT NULL,
  used INTEGER NOT NULL,
  until INTEGER NOT NULL,
  PRIMARY KEY (who, period, kind)
);

-- Webhooks already handled. They are delivered at least once.
CREATE TABLE events (id TEXT PRIMARY KEY, seen_at INTEGER NOT NULL);

-- Alerts on their way out, and for a while after, so none goes out twice.
CREATE TABLE outbox (
  id TEXT PRIMARY KEY,
  install TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0,
  sent_at INTEGER
);
CREATE INDEX outbox_waiting ON outbox (created_at) WHERE sent_at IS NULL;

-- paid: 'off' stops every paid call until it is changed or runs out.
-- follows: 'off' stops only new follows, when the plan has none left.
-- timer: when it last ran.
CREATE TABLE switches (name TEXT PRIMARY KEY, value TEXT NOT NULL, until INTEGER);

-- What this server shows Apple to say who it is. Good for less than an hour.
CREATE TABLE tokens (name TEXT PRIMARY KEY, value TEXT NOT NULL, until INTEGER NOT NULL);

-- Free airport boards, kept for a few minutes.
CREATE TABLE boards (airport TEXT PRIMARY KEY, body TEXT NOT NULL, fetched_at INTEGER NOT NULL);
