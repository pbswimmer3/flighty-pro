# Features: before and after

"Before" is commit `e0e15fd` (the build on TestFlight). Status is one of **kept**, **improved**, **moved**, **new**. The Before column was written before any behaviour changed. The After column describes the code on this branch; what has been seen running is recorded in CHANGES.md, not here.

## Flights tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 1 | Today and Upcoming sections, split by landing + 30 min, not by calendar day | kept | Same |
| 2 | Flight card: airline monogram, number, codes, progress bar, status pill, airport-local times, old time struck through | improved | Pill reads "Scheduled" until something confirms the flight, not "On Time"; new dash bar replaces the plane-on-a-line; light and dark |
| 3 | Live countdown line on the card ("Boards in 42m · Gate C11") | kept | Same |
| 4 | One-sentence VoiceOver summary per card | kept | Same |
| 5 | Recently Flown (last 3) and link to all past flights | kept | Same |
| 6 | Long-press → Remove Flight | improved | Undo for eight seconds after removing |
| 7 | Pull to refresh; refresh every 90 s while open | improved | Also refreshes in the background when iOS allows |
| 8 | Empty state, all-landed state | improved | Empty state leads to adding a flight; the sample trip is a second choice |
| 9 | First-run Welcome sheet, shown once | improved | Opens on adding a flight, and says what the app can't know |
| 10 | Demo Mode banner | improved | Shown only while sample flights are in the list, with a Remove button |
| 11 | Alerts prompt card (Turn On / Not Now) | kept | Same |

## Adding flights

| # | Before | Status | After |
| --- | --- | --- | --- |
| 12 | Search by flight number and date with the user's own AeroDataBox key | moved | For anyone who already saved a key: Settings, "Your data key". New installs search the built-in US timetable with no key |
| 13 | Same search in Demo Mode returns an invented flight, labelled Sample | improved | Invented results are gone. Search finds real US flights or says it can't |
| 14 | Dates past the live window are projected from this week's timetable, labelled, confirmed later | kept | Applies where a schedule service is in use |
| 15 | Route guess from adsbdb while typing, no key | improved | Now from public-domain route files, which may be used in a paid app |
| 16 | Manual entry: number, route, date, local times at each end, terminal, gate; overnight arrival worked out | improved | One form for adding, editing and checking imports |
| 17 | Add Sample Trip (4 flights) | improved | Offered only while the list is empty; leaves when a real flight is added |

## Flight page

| # | Before | Status | After |
| --- | --- | --- | --- |
| 18 | Map header with great-circle route and live or estimated aircraft; opens tracking | improved | Works for hand-added flights too |
| 19 | Stage banner through 13 stages with a ticking countdown and delay badge | kept | Same |
| 20 | Projected-schedule notice | kept | Same |
| 21 | Arrival forecast: chance of 15+ min late, forecast time, likely window, confidence, basis, factors | improved | Built from a year of US government records; says how often that flight was cancelled |
| 22 | Simulated-history warning in Demo Mode | improved | No longer needed: generated history is gone |
| 23 | Flight Intel signals: late inbound, FAA programs, low-visibility weather, confirmed slips | improved | No longer says all is clear about things it did not check |
| 24 | Timeline of six milestones, estimated ones marked "~", day markers | kept | Same |
| 25 | Departure and arrival cards: terminal, gate, baggage, scheduled against latest | improved | Can be edited |
| 26 | "Where's My Plane" inbound card (Demo Mode only in practice) | improved | Renamed "Your aircraft right now" |
| 27 | Aircraft card: type, registration, distance, editable seat | improved | Seat is part of the edit form as well |
| 28 | Weather at both ends with flight category | kept | Same |
| 29 | Menu: Refresh, Remove Flight with confirmation | improved | Adds Edit |

## Live tracking map

| # | Before | Status | After |
| --- | --- | --- | --- |
| 30 | Ground / Nearby / Route scopes with their own radius, pace and map style | kept | Same |
| 31 | Dead-reckoned motion, fading and dropping stale aircraft | improved | Drawn at 30 frames a second at most, and not at all while nothing is on the map |
| 32 | Tap an aircraft: callsign, type, altitude or taxiing/parked, speed, distance, scheduled route | improved | Routes from public-domain data |
| 33 | Own aircraft in white with accuracy ring, never described by a callsign lookup | kept | Same |
| 34 | Camera follow that keeps the user's zoom; drag releases it; zoom buttons | kept | Same |
| 35 | Shared adsb.lol budget with back-off (`AdsbClient`) and honest status text | improved | Says "no signal yet" rather than implying a fault |

## Passport tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 36 | All-time or per-year scope | moved | Logbook tab |
| 37 | Flights, miles (× around the world), hours, airports, countries, airlines | moved | Logbook tab |
| 38 | Route map weighted by frequency; names airports it cannot place | moved | Logbook tab |
| 39 | Delay Tracker: time lost, on-time rate, average, breakdown, worst airlines and airports, every delay, how it is counted | improved | Logbook tab. Flights nobody watched are no longer counted as on time |
| 40 | Most flown aircraft type and airframe | improved | Logbook tab. The type is now also filled in from the aircraft's own signal, with no key |
| 41 | Airlines, airports, routes rankings | moved | Logbook tab |
| 42 | How you fly: domestic, international, long haul, red-eye, by weekday | moved | Logbook tab |
| 43 | Records: longest, shortest, top route, top airline, top seat, toward the moon | moved | Logbook tab |
| 44 | Past Flights, grouped by month, searchable by number, airline, airport, aircraft, tail | moved | Logbook tab |

## Airports tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 45 | 110 curated airports, favourites, live FAA badges in the list | kept | Same |
| 46 | Search across about 7,900 world airports | kept | Same |
| 47 | Airport page: local time, FAA status in plain English, decoded METAR and raw text, satellite map, facts, connection times | kept | Same |
| 48 | Airport-Wide Traffic: Ground and Nearby, list of moving aircraft, parked count | kept | Same |

## Connection tab

| # | Before | Status | After |
| --- | --- | --- | --- |
| 49 | Connections detected automatically within 24 h | moved | Odds tab, "Check a Connection". Still free |
| 50 | Pair any two flights by hand | moved | Odds tab |
| 51 | Relaxed / Normal / Tight / Risky / Misconnect from live times, MCT, terminal change +15 min, buffer change, advice | moved | Odds tab |

## Alerts

| # | Before | Status | After |
| --- | --- | --- | --- |
| 52 | Seven timed local alerts: check-in, boarding, gate close, departure, hour before landing, landing, bags | improved | Worded as "should be boarding" and "should be landing", because a timed alert can't know. Tapping one opens the flight |
| 53 | Change alerts while the app is open: delay, gate, cancellation/diversion, aircraft, inbound | improved | Also found during a background refresh. Without a key: delays only, from the aircraft's signal. Gate, cancellation, aircraft and inbound alerts still need a key, as before, and Settings only offers what can work |
| 54 | Six alert groups with switches; test alert; scheduled count; link to iOS Settings when denied | kept | Same |

## Settings and data

| # | Before | Status | After |
| --- | --- | --- | --- |
| 55 | Demo Mode switch and status | moved | Replaced by the opt-in sample trip on the Flights tab and Add screen |
| 56 | AeroDataBox key field | moved | Shown only to people who saved a key; now in the Keychain |
| 57 | Punctuality record: count, window, Clear | kept | Same |
| 58 | Remove All Flights | kept | Same |
| 59 | Counts, version, Privacy Policy, Acknowledgements | improved | Credits use the wording each source asks for |
| 60 | Dynamic Type through `scaledFont`, capped at the largest ordinary size; VoiceOver labels | improved | Cards and rows stack instead of clipping, so the text can grow to the third accessibility size |
| 61 | `-FDScreenshot` harness for store captures | improved | Adds the Odds tab |
| 62 | Flights and history saved as JSON on the device; survives updates | improved | One unreadable entry no longer empties the list; a copy is kept |

## New

| # | Before | Status | After |
| --- | --- | --- | --- |
| 63 | None | new | Find a US flight by number and follow it with no account, key or server |
| 64 | None | new | Add from a boarding pass (camera, photo or Wallet file), calendar, pasted email, PDF or .ics file, always with a check before adding |
| 65 | None | new | Home Screen and Lock Screen widgets for the next flight |
| 66 | None | new | Live Activity on the Lock Screen and Dynamic Island |
| 67 | None | new | Odds tab: compare the regular nonstop flights on a US route by their records (three routes free, then Plus) |
| 68 | None | new | Backup flights on the flight page (Plus) |
| 69 | None | new | Logbook import and export as CSV |
| 70 | None | new | Edit a flight you added. Sample flights and flights kept up to date by a key can't be edited |
| 71 | None | new | Light appearance |
| 72 | None | new | Flight Dash Plus: one optional purchase, with restore |
| 73 | None | new | Links from widgets, alerts and shared files open the right screen |

## Built, not switched on

Live updates need the server in [server/](../../server/README.md). No build has its address, so nobody sees any of this yet.
[GO_LIVE.md](live/GO_LIVE.md) switches it on.

| # | Before | Status | After |
| --- | --- | --- | --- |
| 74 | None | new | Follow a flight live: gate, delays, cancellation and baggage belt, also outside the US |
| 75 | None | new | Alerts for these with the app closed; tapping one opens the flight |
| 76 | None | new | Search finds flights the built-in timetable doesn't have |
| 77 | None | new | Two free live flights per iPhone, also after a reinstall; then Flight Dash Live, a yearly subscription apart from Plus, for up to 10 live flights a month. More stay in the list with the free data, and the app says when it starts again |
| 78 | None | new | Settings: whether the service works, what is followed, how much of the month is used, Delete My Live Data |
| 79 | None | new | Without the service, or when it is down, slow or full, everything above in this list works as before |
