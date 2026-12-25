# Submitting Flight Dash 1.0

Everything App Store Connect asks for, in the order it asks. Written 2026-12-22 for branch `overhaul/app-store`.
Nothing here has been entered, uploaded or submitted.

- Copy each `text` block as it is. `python3 scripts/check_listing.py` checks the lengths and that these texts match
  `docs/store/`.
- **NOT VERIFIED** marks what could not be checked from here.
- This repo is public. Your name, address, phone and email go into App Store Connect only.

## Only you can do these

The first three block the submission. The fourth blocks the EU only.

1. **Put the new support and privacy pages online (10 min).** Paste `docs/store/support.md` and
   `docs/privacy-policy.md` into the public pages repo and fill in the effective date. The pages online on
   2026-12-22 are still from November: the privacy page says the app never asks for the camera, and neither page
   mentions Plus. The app now does both, so Apple could reject it for that.
2. **Paid Apps agreement, tax and bank (20 min, then up to a few days at Apple).** App Store Connect → Business.
   Without an active agreement Plus can't be sold.
3. **Create Flight Dash Plus** (10 min). The values are in [part 4](#4-in-app-purchase).
4. **Say whether you are a trader in the EU** (10 min). App Store Connect → Business → Compliance. Selling
   something usually makes you one, but that is your call to make, not this file's. A trader's address, phone and
   email are shown on the EU product page. Apple takes apps without an answer off the EU App Store. If you don't
   want either, leave the EU countries out in part 2.
5. **Try the newest TestFlight build on a real iPhone** (20 min). Nothing has been seen on one yet: the camera
   scan, the widget and Live Activity on a Lock Screen, a real flight from takeoff to landing, and an alert that
   arrives with the app closed.
6. **Fill in parts 1 to 7, then press Submit** (35 min).

The widget needs its own App ID, `com.personal.flightdeck.widgets`. A build with the widget was uploaded on
2026-12-22, so signing works on that Mac. Codemagic's signing is **NOT VERIFIED**: check it before you merge.

## 1. App Information

### Name (30)
```text
Flight Dash: Flight Tracker
```

Count: **27 / 30 characters**

### Subtitle (30)
```text
Live map, delay odds, logbook
```

Count: **29 / 30 characters**

| Field | Answer |
| --- | --- |
| Bundle ID | `com.personal.flightdeck` |
| Primary category | Travel |
| Secondary category | Utilities |
| Content rights | Yes, it shows third-party content, and you have the rights to use it. Sources: [review-notes.md](../store/review-notes.md), section 5 |
| License agreement | Apple's standard one |
| Made for Kids | No |

**NOT VERIFIED:** that the name is still free. App Store Connect says so when you save it. A search on 2026-11-11
found no app called Flight Dash. If the record still carries an older working name, replace it.

### Age rating answers

| Group | Answer |
| --- | --- |
| Parental Controls, Age Assurance | No |
| Unrestricted Web Access | No. Links open in Safari; the app has no browser |
| User-Generated Content, Social Media, Messaging and Chat, Advertising | No |
| Shared Location | No. The app never asks where the phone is |
| Profanity, Horror, Alcohol, Tobacco or Drugs, Dating and Relationships | None |
| Medical or Treatment Information, Health or Wellness Topics | None |
| Sexuality or Nudity, all questions | None |
| Violence, all questions | None |
| Gambling, Simulated Gambling, Contests, Loot Boxes | None |

Expected result: **4+**. **NOT VERIFIED:** the exact wording of each question. Apple's public page lists the topics only.

## 2. Pricing and Availability

| Field | Answer |
| --- | --- |
| Price | Free ($0.00) |
| Availability | All countries. Flight search and FAA status cover the US only, and the description says so |
| Pre-order | No |

## 3. App Privacy

| Field | Answer |
| --- | --- |
| Privacy Policy URL | `https://pbswimmer3.github.io/flight-dash/privacy/` (update the page first, see above) |
| Do you or your third-party partners collect data from this app? | **No, we do not collect data from this app** |
| Tracking | No |

Checked against the code on 2026-12-22. There is no account, analytics, advertising, crash reporting or
third-party code. The only addresses the app contacts:

| Address | What it is sent |
| --- | --- |
| `nasstatus.faa.gov` | nothing but the request |
| `aviationweather.gov` | an airport code |
| `api.adsb.lol` | an aircraft callsign, or an area around an airport or the flight's position |
| `vrs-standing-data.adsb.lol` | an aircraft callsign |
| `aerodatabox.p.rapidapi.com` | flight number, date and the person's own key, only for people who added one in an earlier version |
| Apple | maps and purchases |

None of them gets anything that says who the person is, beyond the internet address every request carries. If you
later run a server for live flight data, answer this section again.

## 4. In-app purchase

App Store Connect → In-App Purchases → +

| Field | Paste |
| --- | --- |
| Type | Non-Consumable |
| Reference Name | `Flight Dash Plus` |
| Product ID | `com.personal.flightdeck.plus` (must be exactly this; it can't be changed later) |
| Price | $14.99 in the US, other countries automatic |
| Availability | Same countries as the app |
| Family Sharing | On (can't be switched off later) |
| Display Name, English (U.S.) | `Flight Dash Plus` (16 of 30) |
| Description, English (U.S.) | `Compare flights and see your backups` (36 of 45) |
| Review screenshot | `docs/store/purchase-screen.png`, 1206 × 2622 |

Review notes for the product:

```text
Settings > Flight Dash Plus. It also opens when you compare a fourth route in the Odds tab. It unlocks unlimited route comparisons and the backup flights card on US flights. One payment, no subscription.
```

Then add it to version 1.0, in the In-App Purchases section of the version page. A first purchase that isn't
attached to a version is not reviewed and can't be bought.

**NOT VERIFIED:** a purchase through Apple. Buying, restoring and refunding were tested against a local test store
only, because the product doesn't exist yet.

## 5. Version 1.0

### Screenshots

Upload one folder per iPhone size, all nine pictures in number order. All are PNG without transparency.

| Folder | Pixels | Where |
| --- | --- | --- |
| `docs/store/screenshots/6.9/` | 1320 × 2868 | iPhone with Dynamic Island, large (6.9") |
| `docs/store/screenshots/6.3/` | 1206 × 2622 | iPhone with Dynamic Island, medium (6.3") |
| `docs/store/screenshots/6.5/` | 1284 × 2778 | iPhone with Face ID, large (6.5"), only if it asks |

Apple's page seemed to ask for the medium size on 2026-12-22 and used to ask for the large one, so both are here.
**NOT VERIFIED:** which one the upload page insists on. No iPad or Watch pictures: the app is iPhone only.
Picture 1 shows an older wording of one small line ("Historically 77% on time", now "Flights like this: 77% on
time"). It can go in as it is.

### Promotional text (170)
```text
Your flight on a live map with the real aircraft around it, how often it runs late, and a logbook that is yours to keep. No account, no setup, no subscription.
```

Count: **159 / 170 characters**

### Description (4000)
```text
Add your flight and it's ready. No account, no setup, no subscription, and your flights stay on this iPhone.

ADD A FLIGHT YOUR WAY
• Search flights within the US by number, on the larger airlines. The timetable is built in.
• Scan a boarding pass, or use a photo, a Wallet pass, your calendar, a confirmation email or a PDF.
• Or type it in, for any airline anywhere. You check everything before it's added.

YOUR FLIGHT, LIVE
• A countdown to the next step, from check-in to bags.
• On the day, takeoff, position and landing time come from the signal the aircraft itself broadcasts.
• Widgets for the Home Screen and Lock Screen, and a Live Activity you can start before you leave.
• Check-in, boarding, gate-close, departure, landing and baggage alerts that arrive with the app closed.
• Every time is shown in the airport's own time zone.

HOW LATE WILL IT BE?
• For US flights, a forecast built on a year of US government records. It shows what it is based on and every factor that moved it, such as FAA delay programs and poor visibility.

EVERY AIRCRAFT AROUND YOU
• Your aircraft on its route with the real traffic around it. Zoom in to see the queue for the runway on satellite imagery.
• Tap any aircraft to see who it is.
• Positions between reports are estimated, and labelled as such. Coverage comes from volunteers: good at big airports, sometimes empty elsewhere.

WILL YOU MAKE THE CONNECTION?
• Layovers are found automatically and rated from Relaxed to Misconnect, using typical minimum connection times.

A LOGBOOK THAT IS YOURS
• Flights, miles, hours, airports, countries and airlines, per year or all time, with a route map and records.
• A Delay Tracker that counts lateness the way the US Department of Transportation does.
• Bring your history in from a CSV file, and take it out again whenever you like.

AIRPORTS
• FAA ground stops and delay programs in plain English, decoded weather worldwide, and live airport traffic.

FLIGHT DASH PLUS (OPTIONAL, ONE PAYMENT)
Everything above is free. Plus adds two tools for flights within the US:
• Compare the regular nonstop flights on a US route by how often each arrived on time and how often it was cancelled. Your first three routes are free.
• See your backups: the later flights on your route, ready if yours goes wrong.
Plus is a single purchase, not a subscription, and works with Family Sharing. Past records are a guide, not a promise.

GOOD TO KNOW
• Flight Dash can't see gate changes or cancellations, so keep your airline's app handy.
• iPhone, iOS 17 or later. Flight search, on-time records and FAA programs cover the US only.
• No ads, no analytics, no tracking, and no location access.

Positions shown on maps are estimates. Flight Dash is not an air-traffic-control tool and must never be used for navigation or separation.

Flight Dash is an independent app. It is not affiliated with, endorsed by or sponsored by any airline, airport or data provider. Airport status comes from the FAA, weather from NOAA, on-time records from the US Bureau of Transportation Statistics, and live aircraft positions from the adsb.lol community network.

Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
```

Count: **3207 / 4000 characters**

### Keywords (100 bytes)
```text
status,airport,boarding,layover,connection,widget,adsb,metar,faa,miles,avgeek,plane,aviation,pass
```

Count: **97 / 100 bytes**

| Field | Answer |
| --- | --- |
| Support URL | `https://pbswimmer3.github.io/flight-dash/` (update the page first, see above) |
| Marketing URL | leave empty |
| Version | 1.0 |
| Copyright | `2026` and your name, as on your developer account. Apple adds the © |
| Build | the newest one |
| What's New | not shown for a first version |

Export compliance is answered inside the build: only standard encryption.

## 6. App Review Information

| Field | Answer |
| --- | --- |
| Sign-in required | No |
| Contact name, phone, email | yours, typed into App Store Connect |
| Attachment | none |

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

## 7. Release

Choose **Manually release this version**, so you pick the day. Then **Add for Review** and **Submit**.

If you want to put off selling Plus, don't submit without it: the description, a screenshot and the review notes
all mention it. Ask for a version without it instead.

## TestFlight

App Store Connect → TestFlight → Test Information, then "What to Test" on the build itself.

### Beta App Description (4000)
```text
Flight Dash tracks the flights you take. Add one by number, or from a boarding pass, your calendar or a confirmation email. You get a countdown to the next step, a forecast of when you'll land, and a live map of the real aircraft around yours. After landing, the flight moves to your logbook.

There is no account and nothing to set up. Flights within the US on the larger airlines are found in a timetable built into the app. For other flights, import them or type them in.

New in this build: search with no key, imports, widgets, Live Activity, the Odds tab, light appearance, editing, and logbook import and export. If you added an AeroDataBox key before, it still works: Settings, Your data key.

Flight Dash Plus is one optional purchase. It may not be for sale in this build yet; everything else works without it. Once it is, buying it in TestFlight costs nothing.

What the app can't see: gate changes and cancellations. Keep your airline's app handy for those.

Positions on maps are estimates. Flight Dash is not an air-traffic-control tool.

Feedback: take a screenshot in the app and choose Send Beta Feedback, or use the TestFlight app. Your feedback goes to the developer's issue tracker.
```

Count: **1202 / 4000 characters**

### What to Test (4000)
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

Count: **1207 / 4000 characters**
