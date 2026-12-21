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
