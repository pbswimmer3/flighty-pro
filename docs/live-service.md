# Live service: the hosted option, not switched on

The app works without this. A hosted relay would add what a phone can't find out by itself: gates, delays
announced by the airline, cancellations, and flights outside the US.

## What the app already does

`LiveService` in `SettingsStore.swift` reads `FDLiveServiceURL` from Info.plist. Without that value, which is
how the app ships, nothing changes. With it, flight lookups go through `AeroDataBoxProvider` to the relay
instead of to RapidAPI. None of this has been tried against a real relay.

## What the relay must do

| Request from the app | Answer |
|---|---|
| `GET <base>/flights/number/<number>/<yyyy-MM-dd>` with the same query the app sends AeroDataBox | AeroDataBox's JSON, unchanged |
| `Authorization: Bearer <token>` | The buyer's App Store transaction, signed by Apple (a JWS) |

1. Check the token's signature against Apple's root certificate, the bundle id `com.personal.flightdeck` and
   the product id. Refuse anything else, so it is never an open feed.
2. Add the AeroDataBox key, which lives only on the relay, and pass the request on.
3. Keep answers for a few minutes. AeroDataBox allows at most seven days.
4. Limit each buyer to a daily number of lookups.
5. Log no flight numbers next to anything that identifies a person.

## What the app still needs first

Setting `FDLiveServiceURL` today would make things worse, not better. In this order:

| # | Change | Where | Why |
|---|---|---|---|
| 1 | Use the relay only when there is a token, and fall back to `OnDeviceProvider` when it fails or doesn't know the flight | `SettingsStore.scheduleService`, `provider(for:)`, `searchProvider` | With the address set, everyone counts as having the service. Someone without Plus has no token, so every search would end in "No flight found", even for US flights the app finds today |
| 2 | Let `hasScheduleService` mean "this person can use it", not "the build has an address" | `SettingsStore`, read by Settings, Add Flight and `FlightStore` | Settings would promise gate and cancellation alerts to people who can't get them, and their flights would only follow the plane while the flight's own page is open |
| 3 | Separate error texts for the relay: not allowed, daily limit reached, relay down | `AeroDataBoxProvider.fetch`, `FlightDataError` | A 401 or 403 now says "AeroDataBox didn't accept your key. Check it in Settings", and those people have no key |
| 4 | Ask less often | `FlightStore.refreshActive`, `isActive` | With the app open, every flight is asked about every 90 seconds from 6 hours before departure to 2 hours after landing: 40 requests an hour per flight |
| 5 | Switch off the past-dates scan for the relay, or let the relay answer it in one request | `FlightDetailView.backfillHistory`, `DelayHistoryBackfill` | Opening a flight outside the US sends 15 requests, one per past date |
| 6 | Keep `operatedBy` and a known `callSign` when an answer has none | `AeroDataBoxProvider.refresh` | The answer replaces the whole flight; only the id, seat and note are kept. Position lookups need the operator's name |
| 7 | A small "Live data" line in Settings: working, not reachable, or limit reached | `SettingsView` | Otherwise a dead relay looks like an app that finds nothing |
| 8 | Put the address in `Config/FlightDeck-Info.plist` (https only) | Info.plist | This is the switch |

Tests to add: no token falls back to the phone's own data; relay down falls back; 401, 404 and 429 each give
the right text; a saved seat, note and operator survive an answer.

### Testers have nothing to prove a purchase with

The token is an App Store transaction, and the Plus product doesn't exist yet, so no TestFlight tester has one.
Purchases made in TestFlight are also marked `Sandbox`, which the relay must accept for test builds only.
Two ways to let testers in:

- **App Attest** (recommended): Apple confirms that the request comes from this app on a real iPhone. It needs the
  App Attest capability on the App ID, which the owner switches on, and one extra request the first time.
- **No proof, hard limits**: a daily cap per address and one for everybody, so the worst case is a known amount of
  money. Quick, but only for a short test. This repo is public, so a shared password in the app would not be secret.

### The answer the app can read

Whatever source is chosen, the relay should answer in this shape. Then the source can change without an app update.
`200` with a list (or `{"flights": [...]}`), `404` for no such flight.

| Field | Needed? | Format |
|---|---|---|
| `number` | yes | `DL 482` |
| `departure.airport.iata`, `arrival.airport.iata` | yes, or the flight is dropped | `JFK` |
| `departure.scheduledTime.utc`, `arrival.scheduledTime.utc` | yes, or the flight is dropped | `2026-07-06 14:20Z` |
| `revisedTime.utc`, `runwayTime.utc` (both ends) | for delays | same |
| `status` | for the stage | `Boarding`, `GateClosed`, `Departed`, `EnRoute`, `Approaching`, `Arrived`, `Canceled`, `Diverted`; anything else counts as scheduled |
| `departure.terminal`, `.gate`, `arrival.terminal`, `.gate`, `.baggageBelt` | for gates and bags | text |
| `callSign`, `aircraft.model`, `aircraft.reg`, `airline.name`, `airline.iata` | nice to have | text |

The date in the request is the departure airport's local day. The app checks origin and destination itself,
because one number can fly several legs a day.

### What the relay needs

- One small web service with a cache shared by all users: 2 to 5 minutes for a flight within 6 hours of departure
  or in the air, an hour or more otherwise. The cache is what keeps 40 requests an hour from becoming 40 paid lookups.
- The data source's key as a secret on the host, never in this repo.
- Limits per person per day and one for everybody, plus a switch that turns all paid lookups off.
- No push at first. Alerts while the app is closed would need Apple push keys, stored push tokens and the data
  source's own alerts: a second project.

### What only the owner can do

Choose the source and pay for it, choose the host, switch on App Attest, and approve the new privacy text.
These say today that there is no server or that flights stay on the phone, and must change with it:
`docs/privacy-policy.md`, `docs/store/review-notes.md`, the App Privacy answers, `PrivacyInfo.xcprivacy`, and two
texts in `SettingsView.swift`.

## Cost

AeroDataBox Starter, bought directly, is $19 a month for 40,000 units, or about 1,500 followed flights.

| | Flights a month | Cost a month |
|---|---|---|
| Typical user | 2 | about $0.025 |
| Heavy user | 8 | about $0.10 |
| Fixed | | $19, plus hosting (a free Cloudflare Workers tier is likely enough at first) |

## Before turning it on

- Ask AeroDataBox to confirm the relay design in writing.
- Try it on 20 real flights, including regional and non-US ones. Its coverage has not been measured.
- Change the privacy policy and App Privacy answers: flight numbers would pass through a server.
- Sell it separately from Plus. A one-time price can't pay a monthly bill.
