# Flight Dash live data

A small service between the app and the companies that sell flight data. It
holds the key, shares one answer among everyone who asks, and stops when the
month's budget is used. The app works without it.

**Nothing here is deployed.** It runs on a Mac with Node 24 and nothing to
install. It is written for a free Cloudflare Worker with a D1 database; that
part hasn't been tried. How to put it online, and what it costs, is in
[GO_LIVE.md](../docs/overhaul/live/GO_LIVE.md); `deploy.js` does the work.

```
npm test                 every test
npm start                the server on http://127.0.0.1:8787, with made-up flights
npm start -- --real      up to 5 real lookups with your own key, never a follow
node deploy.js           what it can do: try, up, check, paid on, paid off
```

## How it works

| Request | What it does |
| --- | --- |
| `POST /v1/session` | Hands out a 7-day pass for a DeviceCheck token or a purchase signed by Apple |
| `GET /flights/number/{number}/{date}?from&to` | The flight, in the format from [live-service.md](../docs/live-service.md). Live details only for flights this person follows |
| `POST /v1/follows`, `DELETE /v1/follows/{id}` | Follow a flight live, or stop |
| `GET /v1/status` | Free flights left, the subscription, what is followed |
| `PUT /v1/push` | Where alerts go, and which ones |
| `DELETE /v1/me` | Deletes everything about this copy of the app |
| `POST /v1/webhooks/flights`, `/v1/webhooks/apple` | Changes from the data source; renewals and refunds from Apple |
| `POST /v1/check` | For `node deploy.js check` only, with a password it makes each time: do Apple and FlightByte take our keys, does the timer run |

- **Sources** (`src/sources/`) all have the same few functions, so one can be
  replaced without an app update. FlightByte is the paid one. Norway's airports
  publish their boards for free, and those improve what FlightByte says.
- **Limits** (`src/usage.js`, sizes in `src/config.js`): searches and follows
  per person per day; lookups and follows for everyone per month. Each is taken
  before the call is made, in one database statement, so ten requests at once
  can't pass a limit of nine.
- **One flight, one payment** (`src/follows.js`): however many people follow a
  flight, the source is asked to follow it once, under a key that makes asking
  twice harmless. When the last person leaves, that follow is paused, not
  deleted, so someone who comes back doesn't cost a second one.
- **The two free flights** are counted at Apple, per iPhone. Stopping a flight
  and following it again doesn't use another one.
- **The switch**: paid calls happen only while `PAID_CALLS` is `on`. If the
  source refuses the key or runs out, the server also pauses by itself.
- **What the limits don't stop**: DeviceCheck says that an iPhone is real, not
  which one it is. Someone with a changed app could ask for pass after pass and
  use up the day's lookups for everyone. It can't cost more than the limits.
- **What is kept**: a random number per copy of the app, the flights it
  follows, and where to send alerts. A flight is deleted two days after it
  lands. `src/log.js` can only write a fixed list of words and numbers, so a
  flight number or a person can't end up in a log.

A free Worker gets 10 ms of computing per request. The heaviest step, checking a
purchase against Apple's certificates, takes about 1.3 ms on a Mac, a status
question 0.2 ms.

## Errors the app has to know

| Status | `error.code` | Meaning |
| --- | --- | --- |
| 401 | `no_pass`, `no_proof` | Ask for a new pass; Apple doesn't vouch for this iPhone |
| 402 | `trial_used` | Both free flights are used and there is no subscription |
| 404 | `not_found`, `out_of_reach` | No such flight; too far ahead for anyone to know |
| 429 | `daily_limit`, `too_many` | This person's limit, with `Retry-After` |
| 503 | `busy` | The same copy of the app is still following or stopping something |
| 503 | `budget_used`, `paused`, `source_down`, `apple_down` | Nothing to do with this person. The app uses its own data |

## Trying things out

While `npm start` runs:

```
curl -d '{"number":"BA117","delay":45}' http://127.0.0.1:8787/local/change
curl -d '{"number":"BA117","gate":"C62"}' http://127.0.0.1:8787/local/change
curl -d '{"down":true}' http://127.0.0.1:8787/local/down
curl http://127.0.0.1:8787/local/state
```

`/local/…` exists only in `local/serve.js`, never in the Worker.
