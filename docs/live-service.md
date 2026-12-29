# Live service

What a phone can't find out by itself: gates, delays announced by the airline, cancellations, belts, and flights
outside the US. It is built, runs on a Mac, and is **not switched on**. No build has its address, and without one
the app does what build 10 does.

- The server is in [server/](../server/README.md): how it works, its limits, how to try it.
- What the owner has to set up, in which order, and what it costs: [GO_LIVE.md](overhaul/live/GO_LIVE.md).
- Drafts of the texts that have to change: [overhaul/live/](overhaul/live/).

## Who answers what

| Flight | Who is asked |
|---|---|
| Someone has their own AeroDataBox key switched on | AeroDataBox, as always. The service is never asked |
| Followed live | The service. If it is down, slow (8 seconds, or 25 while following), full, or doesn't know the flight: the phone, as today |
| Every other flight | The phone, as today |
| A search by number | The phone's own timetable first. The service only for a number that isn't in it |

Nothing about anyone is sent to the service before they search for such a number or tap Follow Live. The subscription page asks it only
whether it takes on flights (`GET /v1/service`, without a pass). A flight that was found with another week's times is asked about again only
for someone who has followed one. Positions and FAA status still come
straight from their free sources to the phone. adsb.lol limits requests per address, so one server asking for everyone would run
dry first.

## The price

Two live flights are free per iPhone. After that, Flight Dash Live is one subscription, $19.99 a year, for up to 10 live flights a
month, separate from Plus. It exists only in the local StoreKit file.

**Why 10 a month.** Every new flight costs up to 10 cents, and all subscribers share what the server may spend. Without a limit, one of
them could follow 10 a day, use up everybody's month in 10 days, and cost far more than they pay. A flight counts in the month
it leaves, by the date on the ticket, once per subscription however many iPhones follow it. Its live updates begin two days before
departure; one that is dropped before that gives its place back. A flight that was stopped can be followed again without counting twice,
free ones too, and the app offers that when everything else is used up. The service says which ones those are (`counted` in `GET /v1/status`). The app goes by the last answer it got, so its promise "doesn't use another one" can be out of date until the next one: after a refund while the iPhone was offline, or when another iPhone with the same subscription deletes its data. Past the limit a flight stays in the list and
is tracked by the phone, as without a subscription, and the app says from which date there are more. Changing the number:
[GO_LIVE.md](overhaul/live/GO_LIVE.md#the-monthly-limit).

**The free count is kept with DeviceCheck, not App Attest.** It has to survive a reinstall, and Apple says that App Attest keys don't.
DeviceCheck keeps two bits per iPhone at Apple, which is just enough to count to two, and it tells us nothing else about the phone.
The bits are shared by all apps of one developer, so no other app of this account may use them.

**When a subscription ends**, a flight that has begun its live updates or leaves within 48 hours is seen through to landing. Later
ones go back to the phone's own tracking. Nothing is deleted. After a refund, live updates stop at once.

## The 8 changes the app needed

| # | Change | Where it is now |
|---|---|---|
| 1 | Use the service only for someone who can, and fall back to the phone | `LiveProvider`, `LiveSearchProvider`, `SettingsStore.provider(for:)` |
| 2 | "Has a schedule service" means this person has one | `SettingsStore.hasScheduleService`, `isKeptUpToDate` |
| 3 | An own text for each thing that can go wrong | `LiveError`, `LiveCard.explain` |
| 4 | Ask less often | `LiveStore.isDue`: about every 5 minutes in the last 3 hours, every hour more than a day ahead, instead of every 90 seconds |
| 5 | No scan of past dates through the service | `FlightDetailView.backfillHistory`: own key only |
| 6 | What an answer leaves out stays as it was, except a gate the service itself had named | `Flight.keepingOwnDetails(of:)`, for every source |
| 7 | A "Live data" line in Settings | `LiveSettingsSection` |
| 8 | The address in `Config/FlightDeck-Info.plist`, https only | `LiveService.address`. Not set: this is the switch. `scripts/switch_live_on.py` sets it, with the push capability, its background mode and the privacy manifest |

For testing, a debug build takes the address from a launch argument: `-FDLiveService http://127.0.0.1:8787`, or `none`.

## Alerts with the app closed

FlightByte tells the server about a change, the server works out what is worth saying, and Apple's push service brings it. The rules
are in `server/src/changes.js` and, for when the app itself notices, in `FlightChange.swift`. `server/test/change-cases.json` holds
both to the same words. A phone that gets alerts from the server doesn't also announce the same change itself, and remembers that when iOS starts the app for an alert.

An alert has to change more than the Lock Screen: a widget with the old gate, or "should be boarding" for a flight that was cancelled, is
worse than none. The app can't be counted on for that, because iOS starts it for an alert when it likes, minutes later or not at all. So:

1. The alert carries the flight, as `news`, in the shape described below (`payload` in `server/src/alerts.js`).
2. iOS runs the extension `FlightDashAlerts` before it shows the alert. `AlertNews` writes the widget and the flight's planned alerts, and
   keeps the news. It knows the flight from `KeptFlights`, a copy that the app keeps in the shared Keychain for followed flights only.
3. The app takes the news in before it asks the server (`FlightStore.takeNews`).

The extension has no code of its own for any of this. The app's files for flights, texts, planned alerts and the widget are compiled into it, so
the two can't say different things. Only the airport database stays out, because iOS gives such an extension about 24 MB; the two airports come along
with the kept flight. Of two pieces of news, the one with the later `updated` counts, in whatever order they arrive.

If iOS does start the app for an alert, it also updates the Live Activity, and lets go of a flight that was deleted.

## The answer the app can read

This is the contract between app and server. Whatever source is behind it, the server answers in this shape, so the source can change
without an app update. `200` with a list (or `{"flights": [...]}`), `404` for no such flight.

| Field | Needed? | Format |
|---|---|---|
| `number` | yes | `DL 482` |
| `departure.airport.iata`, `arrival.airport.iata` | yes, or the flight is dropped | `JFK` |
| `departure.scheduledTime.utc`, `arrival.scheduledTime.utc` | yes, or the flight is dropped | `2026-07-06 14:20Z` |
| `revisedTime.utc`, `runwayTime.utc` (both ends) | for delays | same |
| `status` | for the stage | `Boarding`, `GateClosed`, `Departed`, `EnRoute`, `Approaching`, `Arrived`, `Canceled`, `Diverted`; anything else counts as scheduled |
| `departure.terminal`, `.gate`, `arrival.terminal`, `.gate`, `.baggageBelt` | for gates and bags | text |
| `callSign`, `aircraft.model`, `aircraft.reg`, `airline.name`, `airline.iata` | nice to have | text |
| `live` | no; missing means `true` | `false` when these are only planned times, as for a flight nobody follows |
| `operatedBy` | no | the airline that flies it, if another one sells it |
| `credit` | no | a source that has to be named next to the data, such as `Avinor` |
| `updated` | for alerts | when the source said this, `2026-07-06T14:20:00.000Z`. News in an alert counts only with it, and only if it is later than what the app has |

The date in the request is the departure airport's local day. The app checks origin and destination itself,
because one number can fly several legs a day. For a flight someone follows, the same number leaving the same airport at the same time for
another destination is shown as diverted.

Most fields that are left out change nothing in the app: the airline's name, the aircraft, a landing the phone saw. Two kinds do mean
something, because going by the old ones is how someone misses a flight:

- **A new departure time.** Before departure, an answer without one means that the old delay is over.
- **Terminals, gates and the belt.** The app remembers what the service said about them (`Flight.heard`), so the service can take it back by leaving it
  out. A gate also goes when its terminal changes, one that was typed too, even if no terminal was named in between
  (`Flight.gateTerminal`). What the person typed or had on a ticket otherwise stays until the service names something else, and
  can be corrected while the flight is followed. Once a flight has left, the gate it left from stays, for the logbook.

A state or kind of follow that an older app doesn't know is skipped. An error without an `error.code` isn't from the service but from something
in between, and counts as no answer.

## "Where's my plane": tried, and left out

The idea: from the tail number of a flight, show where that aircraft is now, on its way to pick you up.

On 2026-12-23 the free position feed (adsb.lol) was asked about the 20 aircraft from the saved test flights. One request was
turned away for coming too soon. Of the other 19 it knew 7, 6 in the air and 1 on the ground. For the remaining 12 it answered with
nothing, and that can mean parked with the radio off, over an ocean, or simply out of reach of its volunteers. The app couldn't tell
which. FlightByte's answers don't say either where an aircraft comes from.

A line that is empty two times out of three, just before departure, is worse than none. A paid position feed would fix it. The
"Track this flight" map is unaffected: it follows the flight by its call sign, once it is flying.

## Not tried for real

Real lookups at FlightByte were read correctly on 2026-12-23. Everything else was tested with made-up flights and messages on a Mac.
Not yet tried: a real follow and FlightByte's real messages, Apple's
DeviceCheck and push services, and the server on Cloudflare. GO_LIVE.md has a trial for these before anything is released.
