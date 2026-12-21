# Features: before and after

"Before" is commit `e0e15fd` (the build on TestFlight). Status is one of **kept**, **improved**, **moved**, **new**. Written before any behaviour changed; the After column is filled in as work lands and checked by a reviewer who did not write the code.

## Flights tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 1 | Today and Upcoming sections, split by landing + 30 min, not by calendar day | | |
| 2 | Flight card: airline monogram, number, codes, progress bar, status pill, airport-local times, old time struck through | | |
| 3 | Live countdown line on the card ("Boards in 42m · Gate C11") | | |
| 4 | One-sentence VoiceOver summary per card | | |
| 5 | Recently Flown (last 3) and link to all past flights | | |
| 6 | Long-press → Remove Flight | | |
| 7 | Pull to refresh; refresh every 90 s while open | | |
| 8 | Empty state, all-landed state | | |
| 9 | First-run Welcome sheet, shown once | | |
| 10 | Demo Mode banner | | |
| 11 | Alerts prompt card (Turn On / Not Now) | | |

## Adding flights

| # | Before | Status | After |
| --- | --- | --- | --- |
| 12 | Search by flight number and date with the user's own AeroDataBox key | | |
| 13 | Same search in Demo Mode returns an invented flight, labelled Sample | | |
| 14 | Dates past the live window are projected from this week's timetable, labelled, confirmed later | | |
| 15 | Route guess from adsbdb while typing, no key | | |
| 16 | Manual entry: number, route, date, local times at each end, terminal, gate; overnight arrival worked out | | |
| 17 | Add Sample Trip (4 flights) | | |

## Flight page

| # | Before | Status | After |
| --- | --- | --- | --- |
| 18 | Map header with great-circle route and live or estimated aircraft; opens tracking | | |
| 19 | Stage banner through 13 stages with a ticking countdown and delay badge | | |
| 20 | Projected-schedule notice | | |
| 21 | Arrival forecast: chance of 15+ min late, forecast time, likely window, confidence, basis, factors | | |
| 22 | Simulated-history warning in Demo Mode | | |
| 23 | Flight Intel signals: late inbound, FAA programs, low-visibility weather, confirmed slips | | |
| 24 | Timeline of six milestones, estimated ones marked "~", day markers | | |
| 25 | Departure and arrival cards: terminal, gate, baggage, scheduled against latest | | |
| 26 | "Where's My Plane" inbound card (Demo Mode only in practice) | | |
| 27 | Aircraft card: type, registration, distance, editable seat | | |
| 28 | Weather at both ends with flight category | | |
| 29 | Menu: Refresh, Remove Flight with confirmation | | |

## Live tracking map

| # | Before | Status | After |
| --- | --- | --- | --- |
| 30 | Ground / Nearby / Route scopes with their own radius, pace and map style | | |
| 31 | Dead-reckoned motion, fading and dropping stale aircraft | | |
| 32 | Tap an aircraft: callsign, type, altitude or taxiing/parked, speed, distance, scheduled route | | |
| 33 | Own aircraft in white with accuracy ring, never described by a callsign lookup | | |
| 34 | Camera follow that keeps the user's zoom; drag releases it; zoom buttons | | |
| 35 | Shared adsb.lol budget with back-off (`AdsbClient`) and honest status text | | |

## Passport tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 36 | All-time or per-year scope | | |
| 37 | Flights, miles (× around the world), hours, airports, countries, airlines | | |
| 38 | Route map weighted by frequency; names airports it cannot place | | |
| 39 | Delay Tracker: time lost, on-time rate, average, breakdown, worst airlines and airports, every delay, how it is counted | | |
| 40 | Most flown aircraft type and airframe | | |
| 41 | Airlines, airports, routes rankings | | |
| 42 | How you fly: domestic, international, long haul, red-eye, by weekday | | |
| 43 | Records: longest, shortest, top route, top airline, top seat, toward the moon | | |
| 44 | Past Flights, grouped by month, searchable by number, airline, airport, aircraft, tail | | |

## Airports tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 45 | 110 curated airports, favourites, live FAA badges in the list | | |
| 46 | Search across about 7,900 world airports | | |
| 47 | Airport page: local time, FAA status in plain English, decoded METAR and raw text, satellite map, facts, connection times | | |
| 48 | Airport-Wide Traffic: Ground and Nearby, list of moving aircraft, parked count | | |

## Connection tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 49 | Connections detected automatically within 24 h | | |
| 50 | Pair any two flights by hand | | |
| 51 | Relaxed / Normal / Tight / Risky / Misconnect from live times, MCT, terminal change +15 min, buffer change, advice | | |

## Alerts

| # | Before | Status | After |
| --- | --- | --- | --- |
| 52 | Seven timed local alerts: check-in, boarding, gate close, departure, hour before landing, landing, bags | | |
| 53 | Change alerts while the app is open: delay, gate, cancellation/diversion, aircraft, inbound | | |
| 54 | Six alert groups with switches; test alert; scheduled count; link to iOS Settings when denied | | |

## Settings and data

| # | Before | Status | After |
| --- | --- | --- | --- |
| 55 | Demo Mode switch and status | | |
| 56 | AeroDataBox key field | | |
| 57 | Punctuality record: count, window, Clear | | |
| 58 | Remove All Flights | | |
| 59 | Counts, version, Privacy Policy, Acknowledgements | | |
| 60 | Dynamic Type through `scaledFont`; VoiceOver labels | | |
| 61 | `-FDScreenshot` harness for store captures | | |
| 62 | Flights and history saved as JSON on the device; survives updates | | |
