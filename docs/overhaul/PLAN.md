# Plan

Based on research-market.md and research-data.md (both 2026-12-21).

## What the app becomes

A flight tracker that works the moment it is installed: no account, no key, no server, no subscription.
People find it for the live map around their own flight and keep it for a logbook they own. One optional
purchase helps them choose a flight before they book.

## Main decisions

| Question | Decision | Why |
|---|---|---|
| Real flights on a fresh install | On the device: US timetable in the app, imports, the aircraft's own signal on the day | Works today with no hosting. Cannot see gates, cancellations or delays announced before departure, and says so |
| The user's own AeroDataBox key | Kept for people who already saved one, not offered to anyone new | Its free plan is for non-commercial use, and use inside a paid app is not confirmed as allowed |
| adsbdb route lookups | Replaced by the Virtual Radar Server table (CC0) | adsbdb's route data may not be republished without permission |
| Flat 21% delay baseline | US DOT on-time records, bundled | Real figures for the actual flight. US domestic only |
| Gates, cancellations, push alerts | Provider ready for a small relay, switched off | Needs hosting: $19 a month plus about $0.025 per typical user a month |
| Made-up demo flights | Opt-in sample trip, always labelled, removed when a real flight is added | They looked real and leaked into statistics |
| Submit the current 1.0 first? | No, wait for this version | 1.0 needs a RapidAPI key for real lookups and depends on adsbdb |

## Work, in order

| # | Change | Who | Checked by |
|---|---|---|---|
| 1 | Baseline of the starting commit | lead | Release build, screenshots, idle CPU |
| 2 | Wrong punctuality statistics, codes such as B6 rejected, one bad entry wiping the log | lead | unit tests |
| 3 | Flights without a key, live times from the aircraft | lead | unit tests, then a real flight in the simulator |
| 4 | On-time records and reader | helper 1 | hand counts against the source, unit tests |
| 5 | Widgets and Live Activity | helper 2 | unit tests, simulator in light, dark and tinted |
| 6 | Imports and one add/edit form | lead | unit tests with sample passes, calendars and emails |
| 7 | Odds tab: compare flights, backup flights, connection check (moved here, still free) | helper 3 | unit tests, simulator |
| 8 | Plus purchase and local StoreKit file | helper 3 | buy, restore, refund, offline |
| 9 | Logbook (was Passport): CSV import and export | helper 4 | round-trip test |
| 10 | First run, settings, credits, background refresh | lead | fresh install walk-through |
| 11 | Accessibility, large text, small and large iPhones | reviewer | walk-through of every screen |
| 12 | Full review and FEATURES.md walk | fresh reviewer | written findings, all closed |
| 13 | Store kit, privacy answers, screenshots, owner steps | lead | read against the finished app |

At most two helpers at once, never on the same files. Every compile goes through the shared queue.

## Not doing

- Accounts, ads, analytics, subscriptions.
- A hosted server. The app side is prepared and the cost is known. Hosting is the owner's call.
- Copying Flighty: no plane-on-a-line bar, no "Passport", no "Where's My Plane".
