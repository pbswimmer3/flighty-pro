# Flight Dash: App Review and TestFlight Beta Review notes

Everything the reviewers are asked for, in paste order. Rewritten 2026-12-21 for branch `overhaul/app-store`. Contact details are entered straight into App Store Connect and kept out of this public repo. If the store name changes, replace "Flight Dash" in the blocks below.

## 1. App Review notes

Paste into App Store Connect → (version) → App Review Information → Notes. Sign-in required: **No**. Limit 4000 bytes.

### App Review notes (4000 bytes)
```text
NO SIGN-IN IS NEEDED. Flight Dash has no account system and nothing to set up. Everything can be reviewed from a fresh install.

HOW TO SEE EVERYTHING (about four minutes)
1. Launch the app, close the Welcome sheet, and tap "Load Sample Trip" on the empty Flights tab. It adds four made-up flights around the current time, labelled as samples, one of them in the air.
2. Tap the flight in the air: route map, countdown, Arrival Forecast (tap "What's driving this"), timeline, weather. Tap "Track this flight" for the live map with Ground, Nearby and Route. The Live Activity button is on this page.
3. Real flight, no key: tap +, enter a US domestic flight number such as DL 482 or B6 15 and a date, tap Find Flight. Adding a real flight removes the samples. If a number is no longer flown, the app says so; use Enter It Yourself.
4. The same screen imports from a boarding pass (camera, photo or Wallet file), the calendar, pasted text or a file. Camera and calendar are asked for only when tapped. Nothing is added without a check screen.
5. Odds tab: compare flights on a route, for example SFO to JFK. The first three routes are free.
6. Logbook tab: totals, map and Delay Tracker. The menu imports and exports CSV.
7. Airports tab > JFK: live FAA status, decoded weather, Airport-Wide Traffic.

IN-APP PURCHASE
One non-consumable: Flight Dash Plus (com.personal.flightdeck.plus). To reach it: Settings > Flight Dash Plus, or compare a fourth route in Odds. It unlocks unlimited route comparisons and the backup flights card on US flights. The screen shows the price, Restore Purchase, and privacy and terms links. All other features are free.

DATA AND PRIVACY
Requests go straight from the iPhone to public services: nasstatus.faa.gov (airport status), aviationweather.gov (an airport code), api.adsb.lol (a callsign, or a map area around an airport or the flight's estimated position) and vrs-standing-data.adsb.lol (a callsign). People who saved their own AeroDataBox key in an earlier TestFlight version can still use it; new users never see that option. No analytics, ads, tracking or third-party SDK. The app does not ask for location. App Privacy: Data Not Collected.

BACKGROUND
Background App Refresh only updates a flight's times near departure. Alerts are local notifications scheduled on the device. Changes to a flight are found when the app refreshes; Settings says so.

SAFETY
Aircraft positions are estimates. The app says it is not an air-traffic-control tool and must not be used for navigation.

THIRD-PARTY CONTENT
All sources are credited in Settings > Acknowledgements. Airlines appear as text and two-letter monograms, no logos. Not affiliated with any airline or data provider.

Contact details are in the App Review Information section.
```

Count: **2766 / 4000 bytes**

## 2. App Review contact

| Field | Value |
| --- | --- |
| First name | entered in App Store Connect (kept out of this public repo) |
| Last name | entered in App Store Connect (kept out of this public repo) |
| Phone | entered in App Store Connect (kept out of this public repo) |
| Email | entered in App Store Connect (kept out of this public repo) |
| Sign-in required | No |

## 3. TestFlight: Test Information

Paste into TestFlight → Test Information. Same text as `listing.md`.

**Beta App Description** (paste into "Beta App Description"):

```text
Flight Dash tracks the flights you take. Add one by number, or from a boarding pass, your calendar or a confirmation email. You get a countdown to the next step, a forecast of when you'll land, and a live map of the real aircraft around yours. After landing, the flight moves to your logbook.

There is no account and nothing to set up. Flights within the US on the larger airlines are found in a timetable built into the app. For other flights, import them or type them in.

New in this build: search with no key, imports, widgets, Live Activity, the Odds tab, light appearance, editing, and logbook import and export. If you added an AeroDataBox key before, it still works: Settings, Your data key.

Flight Dash Plus is one optional purchase. It may not be for sale in this build yet; everything else works without it. Once it is, buying it in TestFlight costs nothing.

What the app can't see: gate changes and cancellations. Keep your airline's app handy for those.

Positions on maps are estimates. Flight Dash is not an air-traffic-control tool.

Feedback: take a screenshot in the app and choose Send Beta Feedback, or use the TestFlight app. Your feedback goes to the developer's issue tracker.
```

**What to Test** (paste per build, under the build's "What to Test"):

```text
1. Your flights and logbook from the last build should all still be there. Tell us first if anything is missing.
2. Tap + and search for a US flight you know, such as one you took recently. Check the route and usual times. Flights to or from Arizona, Hawaii and Puerto Rico are worth a try: their arrival times were an hour off before.
3. Scan or photograph a boarding pass, or tap Find in Calendar. Check what it read, the year included, before you add it.
4. On a travel day: open the flight, start the Live Activity, and see whether takeoff, position and landing match. Tell us about any alert that was wrong, early or missing.
5. Add the Flight Dash widget to the Home Screen or Lock Screen.
6. Odds tab: compare flights on a route, and check a connection.
7. Logbook: use the menu to export a CSV, then import it again. Nothing should appear twice.
8. Settings: send a test alert, then tap it.
9. Try light and dark appearance, Larger Text, and VoiceOver on the flights list.

Plus may not be for sale yet, so after three route comparisons you can't open more.

Please report any blank screen, any time in the wrong time zone, and anything that says a flight left, landed or was on time when it wasn't.
```

| TestFlight field | Value |
| --- | --- |
| Feedback email | entered in App Store Connect (kept out of this public repo) |
| Marketing URL | leave empty |
| Privacy Policy URL | https://pbswimmer3.github.io/flight-dash/privacy/ (matches the link in Settings) |
| Beta App Review contact: first name, last name, phone, email | same as section 2 |
| Sign-in required | No |
| Beta App Review notes | paste the App Review notes block from section 1 |

## 4. Export compliance

Already answered in the build: `ITSAppUsesNonExemptEncryption = NO` (the app only uses HTTPS through iOS). No document upload needed.

## 5. Content rights

"Does your app contain, show, or access third-party content?" → **Yes**, and you have the rights to use it:

- Public US government data: FAA airport status (nasstatus.faa.gov), NOAA Aviation Weather Center METARs.
- US Bureau of Transportation Statistics on-time records (public US government data), bundled.
- Community ADS-B positions from adsb.lol, under the Open Database License 1.0, with credit.
- Routes from Virtual Radar Server standing data and airline names from Wikidata, both CC0.
- AeroDataBox data, only for people who added their own key in an earlier version.
- Airport list from mwgg/Airports, MIT License.

All are credited in Settings → Acknowledgements. No airline logos.

## 6. Reviewer walk-through (checklist)

- [ ] Welcome sheet appears once on first launch and leads to Add Flight
- [ ] Load Sample Trip adds labelled samples; Remove clears them
- [ ] Search DL 482 or B6 15 with no key; check, add, samples disappear
- [ ] Flight in the air: forecast card, "What's driving this", "Track this flight", Live Activity
- [ ] Odds: three routes free, the fourth opens Plus with price, restore and links
- [ ] Buy and restore in the sandbox
- [ ] Logbook: export, import, nothing doubled
- [ ] Airports → JFK: FAA status, weather, Airport-Wide Traffic
- [ ] Settings: alerts, Send a Test Alert, Privacy Policy link, Acknowledgements

## 7. Known limitations the reviewer may hit

- **Empty live map.** ADS-B coverage comes from volunteers. At a quiet airport, or when the free adsb.lol quota is low, the map can show "No ADS-B coverage here". Big US airports such as JFK are the best test.
- **FAA status is US-only.** Non-US airports show weather but no FAA programs.
- **Times move with the clock.** The sample trip is rebuilt around the current time, so the numbers and stages differ from the screenshots. It keeps moving afterwards: if the flight in the air has landed, tap **Remove** on the sample banner and load the trip again.
- **Changes are noticed only when the app refreshes,** while it is open or when iOS allows a background refresh.
- **No gates or cancellations.** The app says so and points to the airline.
- **Privacy Policy link.** It opens Safari at the hosted policy; **OWNER:** make sure that page is live before submitting.
