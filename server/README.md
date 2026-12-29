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
| `GET /v1/status` | Free flights left, the subscription, what is followed, and `counted`: the flights that can be stopped and followed again without using another |
| `GET /v1/service` | Whether new flights are taken on, and what a subscription includes. Needs no pass, so that the subscription page can be looked at without the server hearing of anyone |
| `PUT /v1/push` | Where alerts go, and which ones |
| `DELETE /v1/me` | Deletes everything about this copy of the app |
| `POST /v1/webhooks/flights`, `/v1/webhooks/apple` | Changes from the data source; renewals and refunds from Apple |
| `POST /v1/check` | For `node deploy.js check` only, with a password it makes each time: do Apple and FlightByte take our keys, does the timer run |

- **Sources** (`src/sources/`) all have the same few functions, so one can be
  replaced without an app update. FlightByte is the paid one. Norway's airports
  publish their boards for free, and those improve what FlightByte says.
- **Limits** (`src/usage.js`, sizes in `src/config.js` and `deploy.js`):
  lookups per person and per internet address per day, without a subscription;
  live flights and lookups per subscription per month; follows per person per
  day; lookups and follows for everyone per day and month. A month's lookups are
  for searches, and 25 more for each flight followed, which no search can use up.
  A third of the searches is kept for people with a subscription. A search counts
  as many as the lookups it takes, up to four for a number with several legs; one
  that leads to a new follow is one of that flight's. Each is taken before the
  call is made, in one database statement, so ten requests at once can't pass a
  limit of nine. One is given back only if no call was made, or after a clear
  refusal. No answer means it may have happened, so it stays counted.
- **One flight, one payment** (`src/follows.js`): however many people follow a
  flight, the source is asked to follow it once, under a key of its own. If the
  answer gets lost, the source's list of follows is read. Only if it isn't there
  is it asked for once more, and that is counted as well. When the last person
  leaves, that follow is paused, not deleted, so someone who comes back doesn't
  cost a second one.
- **The two free flights** are counted at Apple, per iPhone. Nobody can tell two
  passes of one iPhone apart, so reading and writing that count is done by one
  request at a time for the whole server (`src/lock.js`). Stopping a flight and
  following it again doesn't use another one, unless its live updates hadn't
  begun: then the first one was given back.
- **A subscription's month** (`FLIGHTS_PER_BUYER` in `wrangler.toml`): a flight
  counts in the month it leaves, once per subscription.
- **The switch, the plan and its month** are rows in the table `switches`, set
  by `deploy.js`, not settings of a version. No row means off. If the source
  refuses the key or runs out, the server also pauses by itself.
- **The timer** (`src/timer.js`) has two halves, a few minutes apart. Every
  request and every half is written for a free Worker: `src/run.js` counts its
  database queries, and it stops for the next run before 50. Cloudflare's page
  says 1,000 on the free plan (read on 2026-12-23); the tests fail above 50. A
  flight that fails doesn't hold up the others, and is tried again later and
  later.
- **What the limits don't stop**: DeviceCheck says that an iPhone is real, not
  which one it is. Someone with a changed app could ask for pass after pass. One
  internet address gets 10 lookups a day without a subscription, whatever it
  asks with. With many addresses the searches of everyone without a subscription
  could be used up for the month, or the counting of free flights kept busy. An
  IPv6 address is counted by its /64 network, the smallest there is: mobile
  networks give each phone one, next to strangers'. A home can have 256 of them
  or more, so one such home is enough. None of this touches what is kept for
  subscribers, and it can't cost more than the limits.
- **What is kept**: a random number per copy of the app, the flights it
  follows, where to send alerts, and for a subscription the end of each payment.
  An internet address is only counted, under a keyed hash that is another one
  every day.
  A flight is deleted two days after it lands. `src/log.js` can only write a
  fixed list of words and numbers, so a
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
| 429 | `daily_limit`, `too_many` | This person's limit for a day, with `Retry-After`; as many flights as one person may follow at a time |
| 429 | `network_limit` | Everyone at this internet address together, for a day, without a subscription |
| 429 | `searches_used` | The subscription's lookups for this month are used: `limit`, and `again`, the first day that has more |
| 429 | `month_limit` | The subscription's flights for that month are used: `limit`, `month`, and `again`, the first day that has more |
| 503 | `busy` | The same copy of the app is still following or stopping something, or many people are starting a free flight |
| 503 | `guests_full` | Everyone without a subscription has used up their part of the month's or the day's searches |
| 503 | `budget_used`, `paused`, `source_down`, `apple_down` | Nothing to do with this person. The app uses its own data |

## Trying things out

While `npm start` runs:

```
curl -d '{"number":"BA117","delay":45}' http://127.0.0.1:8787/local/change
curl -d '{"number":"BA117","gate":"C62"}' http://127.0.0.1:8787/local/change
curl -d '{"down":true}' http://127.0.0.1:8787/local/down
curl -d '{"limit":1}' http://127.0.0.1:8787/local/flights-per-buyer
curl http://127.0.0.1:8787/local/state
```

`/local/…` exists only in `local/serve.js`, never in the Worker.
