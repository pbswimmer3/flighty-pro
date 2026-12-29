# DRAFT: App Review notes with live updates

> Not in force. Today's notes are in [docs/store/review-notes.md](../../store/review-notes.md). For the first version with live updates,
> this block replaces the one there and in `docs/overhaul/SUBMIT.md`.

### App Review notes (4000 bytes)
```text
NO SIGN-IN IS NEEDED. Flight Dash has no accounts and nothing to set up. Everything can be reviewed from a fresh install.

HOW TO SEE EVERYTHING (about five minutes)
1. Launch the app, close the Welcome sheet, tap "Load Sample Trip" on the empty Flights tab. It adds four made-up flights around the current time, labelled as samples, one of them in the air.
2. Tap the flight in the air: route map, countdown, Arrival Forecast, timeline, weather. "Track this flight" opens the live map with Ground, Nearby and Route. The Live Activity button is on this page.
3. Real flight: tap +, enter a flight number such as DL 482 or B6 15 and a date, tap Find Flight. Adding it removes the samples.
4. The same screen imports from a boarding pass (camera, photo or Wallet file), the calendar, pasted text or a file. Camera and calendar are asked for only when tapped. Nothing is added without a check screen.
5. Odds tab: compare flights on a route, for example SFO to JFK. The first three routes are free.
6. Logbook tab: totals, map, Delay Tracker, CSV import and export.
7. Airports tab > JFK: FAA status, weather, Airport-Wide Traffic.

NEW: LIVE UPDATES
For a flight someone chooses to follow live, our own small service adds gates, delays, cancellations and belts, and sends alerts while the app is closed. Everything else works without it and stays free.
To see it: add a flight that leaves within two days, open it, tap Follow Live on the Live updates card. The first two flights are free, with no purchase. The third shows the subscription, which is also in Settings > Flight Dash Live. Sample flights are made up and can't be followed.

PURCHASES
Flight Dash Live (com.personal.flightdeck.live.yearly): auto-renewing, one year, no introductory offer. It covers up to 10 live flights a month; more stay in the list with the free data, and the app says when it starts again. The screen shows price, period, this limit, the monthly limit everyone shares, what happens when it ends, Restore Purchase, Manage or Cancel, privacy and terms. If the service is down or full, it says so and doesn't offer the purchase.
Flight Dash Plus (com.personal.flightdeck.plus): non-consumable, unchanged. Settings > Flight Dash Plus, or compare a fourth route in Odds. It unlocks unlimited route comparisons and backup flights on US flights.

DATA AND PRIVACY
The iPhone asks public services directly: nasstatus.faa.gov (airport status), aviationweather.gov (an airport code), api.adsb.lol (a callsign or map area) and vrs-standing-data.adsb.lol (a callsign). People who saved their own AeroDataBox key in an earlier TestFlight version can still use it.
Only for live updates, and for flight numbers not in the built-in timetable, the app talks to our service. It gets the flight number, date and airports, a random number for this copy of the app, the push address and the subscription's receipt. No name, email, location, seat or notes. Flights are deleted there two days after landing, or at once with Settings > Live updates > Delete My Live Data; the host's automatic database backup keeps a copy for up to 30 days more. Apple's DeviceCheck counts the two free flights. No analytics, ads, tracking or third-party SDK. The app does not ask for location.

BACKGROUND
Timed alerts are local. Changes to flights followed live arrive as push; a notification service extension lets them also refresh the widget and the planned alerts, and the remote-notification mode the Live Activity. Background App Refresh updates other flights near departure.

SAFETY
Aircraft positions are estimates. The app says it is not an air-traffic-control tool and must not be used for navigation.

Sources are credited in Settings > Acknowledgements. No airline logos. Not affiliated with any airline or data provider.
```

Count: **3716 / 4000 bytes**

## For the reviewer to be able to test it

- The service has to be on, with room in the month's limit: a reviewer uses up to 3 follows, and App Review may try more than once. FlightByte's
  free plan is too small for that.
- Reviewers buy in Apple's sandbox, and so do TestFlight testers. The server accepts that (`ALLOW_SANDBOX_PURCHASES` in `wrangler.toml`).
  Nobody with the app from the App Store can buy there.
- "Does your app contain third-party content?" stays **Yes**. Add FlightByte, and Avinor for airports in Norway, to the list of sources.
