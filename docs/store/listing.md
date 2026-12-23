# Flight Dash: App Store listing (draft for the owner)

> **Name chosen by the owner (2026-11-11): Flight Dash.** Home Screen name "Flight Dash"; store name "Flight Dash: Flight Tracker". The Xcode target, folders and bundle id keep the code name `FlightDeck` / `com.personal.flightdeck` (users never see them).

Everything App Store Connect asks for on the product page and in TestFlight, ready to paste. Written 2026-11-11 on branch `claude/app-store-prep`, and rewritten 2026-12-21 on branch `overhaul/app-store`, against version 1.0 (build number set by Codemagic per upload). Bundle id `com.personal.flightdeck`, ASC app id 6828448145, iPhone only, iOS 17+.

- Each field sits under a `### <Field> (<limit>)` heading, in a `text` block holding exactly what you paste. Counts are checked by `python scripts/check_listing.py` and rewritten by `python scripts/check_listing.py --write`. Do not edit a count by hand.
- Body copy says "Flight Dash", the Home Screen name (`CFBundleDisplayName`).
- Items marked **OWNER** need a login, a decision or a real iPhone.
- Card images are built by `python scripts/make_store_cards.py` (see "Screenshots").

## Rules this listing follows, and where they come from

| Rule | Source |
| --- | --- |
| Name 2 to 30 characters; subtitle 30 at most; privacy policy URL required for iOS apps | [App information](https://developer.apple.com/help/app-store-connect/reference/app-information) |
| Promotional text 170 characters; description 4000 characters, plain text; keywords 100 bytes, comma-separated, each longer than two characters, no other apps' or companies' names; What's New 4000 characters, not shown for a first version; review notes 4000 bytes; copyright is the year and owner (Apple adds the ©); support URL required | [Platform version information](https://developer.apple.com/help/app-store-connect/reference/platform-version-information) |
| Screenshots 1 to 10 per size, PNG or JPEG, no alpha; 6.9-inch accepts 1320 × 2868; 6.5-inch accepts 1284 × 2778 | [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications) |
| Age rating questions and resulting ratings | [Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/age-ratings-values-and-definitions) |
| **2.1(a)** demo account, or a built-in demo mode in lieu of one with Apple's approval | [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |
| **2.3** metadata must reflect the app's core experience; **2.3.1** no hidden or undocumented features, describe new features specifically in the review notes | same |
| **2.3.3** screenshots show the app in use; **2.3.7** no trademarked terms or popular app names in metadata, subtitle makes no unverifiable claims; **2.3.9** fictional data instead of a real person's | same |
| **4.1** no copycat apps, no other developer's name or brand in the name; **5.2.1** no third-party trademarks without permission, nothing confusingly similar; **5.2.4** do not imply Apple endorses the app | same |

How they were applied: no other flight app and no airline is named in the name, subtitle, keywords or promotional text. The description names data sources (FAA, NOAA, the US Bureau of Transportation Statistics, adsb.lol) only to say where data comes from, and ends with the not-affiliated line. No feature is claimed that is not in the code at HEAD: no Apple Watch, push notifications, iPad layout, accounts or sync.

## Name

**Chosen by the owner: Flight Dash** (2026-11-11). "FlightDeck - Flight Tracker" (id 6759628645, JAC LLC) already exists, so the code name was not used. An App Store search for "Flight Dash" on 2026-11-11 (US, UK, CA, AU, IN, DE, JP) found no app with that name. Final check: App Store Connect rejects a taken name when you save it; a USPTO trademark search is still worth a minute.


### Name (30)
```text
Flight Dash: Flight Tracker
```

Count: **27 / 30 characters**

Earlier candidates are in `store-review.md` section 2.

## Subtitle

### Subtitle (30)
```text
Live map, delay odds, logbook
```

Count: **29 / 30 characters**

| Rank | Subtitle | Count |
| --- | --- | --- |
| 1 | Live map, delay odds, logbook | 29 / 30 |
| 2 | Track, forecast, remember | 25 / 30 |
| 3 | No account. No subscription. | 28 / 30 |

## Promotional text

Can be changed at any time without a new version.

### Promotional text (170)
```text
Your flight on a live map with the real aircraft around it, how often it runs late, and a logbook that is yours to keep. No account, no setup, no subscription.
```

Count: **159 / 170 characters**

## Description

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

## Keywords

Comma-separated, no spaces. No word that is already in the name or the subtitle (Apple indexes those): `dash`, `flight(s)`, `tracker`, `logbook`, `live`, `map`, `delay(s)`, `odds` are left out. No other app's name, no airline, no `free` or `app`.

### Keywords (100)
```text
status,airport,boarding,layover,connection,widget,adsb,metar,faa,miles,avgeek,plane,aviation,pass
```

Count: **97 / 100 bytes**

## What's New (version 1.0)

Apple does not show this for a first version. Kept for 1.0.1, or in case App Store Connect asks.

### What's New (4000)
```text
The first release of Flight Dash. Add a flight by number, boarding pass, calendar or email, follow the real aircraft on a live map, see how often it runs late, and keep a logbook that is yours to export.
```

Count: **203 / 4000 characters**

## TestFlight

Paste into TestFlight → (the app) → Test Information. Both texts are repeated in `review-notes.md` with the rest of the Beta App Review answers.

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

TestFlight fields that are not text blocks:

| Field | Answer |
| --- | --- |
| Feedback email | **OWNER:** `entered in App Store Connect (kept out of this public repo)` |
| Marketing URL (optional) | leave empty |
| Privacy Policy URL | https://pbswimmer3.github.io/flight-dash/privacy/ (hosted from github.com/pbswimmer3/flight-dash; same link as Settings) |
| Beta App Review contact | see `review-notes.md` |
| Sign-in required | No |

## Categories

- Primary: **Travel**.
- Secondary: **Utilities**. Not Navigation: the copy says the app must never be used for navigation.

## Age rating questionnaire

Answer every question with the lowest option. Match the exact labels in App Store Connect.

| Group | Question | Answer |
| --- | --- | --- |
| In-App Controls | Parental Controls | No |
| In-App Controls | Age Assurance | No |
| Capabilities | Unrestricted Web Access | No. The only links open Safari for support, the privacy policy, the terms and the data credits, and iOS Settings; there is no web view |
| Capabilities | User-Generated Content | No |
| Capabilities | Social Media | No |
| Capabilities | Social Media Disabled for Users Under 13 | Not applicable, no social media |
| Capabilities | Messaging and Chat | No |
| Capabilities | Shared Location | No. The app never asks for the phone's location |
| Capabilities | Advertising | No |
| Mature Themes | Profanity or Crude Humor; Horror/Fear Themes; Alcohol, Tobacco, or Drug Use or References; Dating and Relationships | None |
| Medical or Wellness | Medical or Treatment Information; Health or Wellness Topics | None |
| Sexuality or Nudity | all questions | None |
| Violence | all questions | None |
| Chance-Based Activities | Gambling; Simulated Gambling; Contests; Loot Boxes | None |

Expected result: **4+**.

## Copyright

```text
2026 Pradyun Biswas
```

Apple adds the © sign.

## URLs (OWNER)

| Field | Status |
| --- | --- |
| Support URL (required) | https://pbswimmer3.github.io/flight-dash/ (support page; contact is the GitHub issues link) |
| Privacy Policy URL (required) | https://pbswimmer3.github.io/flight-dash/privacy/ |
| Marketing URL (optional) | leave empty, or a one-page site; `docs/store/share-image.png` (1200 × 630) is its link preview |

## Screenshots

Built by `python scripts/make_store_cards.py` from raw captures in `docs/store/raw/` (dry run: `--raw docs/store/raw-before`). The sample trip is fictional data (2.3.9); each card's footer says whether it shows the sample trip or live data.

| # | File | Headline | Line under it | Screen |
| --- | --- | --- | --- | --- |
| 1 | `01-your-flight-live.png` | Your flight, live. | Countdown, timeline, and when you'll really land. | Flight page |
| 2 | `02-who-is-around-you.png` | See who's around you. | Real aircraft on the map, in the air and on the ground. | Tracking map |
| 3 | `03-add-it-your-way.png` | Add it your way. | Number, boarding pass, calendar or email. No account. | Add Flight |
| 4 | `04-how-they-did.png` | See how each flight has done. | Regular US nonstops, by on-time record. | Route comparison (Plus after three routes) |
| 5 | `05-will-you-make-it.png` | Will you make it? | Connections rated from the latest times. | Connection check |
| 6 | `06-logbook.png` | A logbook that's yours. | Miles, hours and airports. Import and export any time. | Logbook |
| 7 | `07-airport-status.png` | Airport status, in plain English. | FAA delays and decoded weather. | Airport page |
| 8 | `08-taxiway.png` | Who's ahead on the taxiway. | Ground traffic on satellite imagery, aircraft by aircraft. | Airport-Wide Traffic |
| 9 | `09-every-minute-lost.png` | Every minute lost, counted. | On-time rate and worst delays, the way the DOT counts them. | Delay Tracker |

| Set | Folder | Size | ASC slot |
| --- | --- | --- | --- |
| 6.9-inch | `docs/store/screenshots/6.9/` | 1320 × 2868 | iPhone 6.9" display |
| 6.5-inch | `docs/store/screenshots/6.5/` | 1284 × 2778 | iPhone 6.5" display |
| 6.3-inch | `docs/store/screenshots/6.3/` | 1206 × 2622 | iPhone 6.3" display ("Dynamic Island, medium") |
| Share image | `docs/store/share-image.png` | 1200 × 630 | not uploaded; link previews |
| Contact sheet | `docs/store/contact-sheet.png` | reduced | not uploaded |

Upload all nine, in order, to each size App Store Connect asks for. Cards 7 and 8 show live data from the day they were captured, and card 2 the sample flight among live aircraft. Card 4 shows real US government records, and card 3 is the empty Add screen. Cards 1, 5, 6 and 9 show the made-up sample trip and history. No iPad set: the app is iPhone only (`TARGETED_DEVICE_FAMILY = 1`).

## App icon

The icon ships inside the build (asset catalog, regenerated by `scripts/make_icon.py` in UI P1), not as a separate upload. It must be 1024 × 1024, no alpha, square corners. It carries no airline or other app's mark.

## Other App Store Connect answers

- Price: **Free**, with one in-app purchase: Flight Dash Plus, `com.personal.flightdeck.plus`, non-consumable, $14.99, Family Sharing on. Fields to paste are in `docs/overhaul/HUMAN_ACTIONS.md` step 6. Availability: all countries (nothing is region-locked; the copy says FAA status is US-only).
- Content rights: **Yes**, the app shows third-party content (public FAA, NOAA, BTS and ADS-B data, public-domain route and airline lists, MIT-licensed airport data, and, for people who already added a key, AeroDataBox data). Attribution is in Settings → Acknowledgements. Details in `review-notes.md`.
- App Privacy: **Data Not Collected**. Reasoning in `app-privacy-answers.md`.
- Export compliance: `ITSAppUsesNonExemptEncryption = NO` is already set (HTTPS only).
- Privacy manifest: `FlightDeck/PrivacyInfo.xcprivacy` is in the project (no tracking, no collected data, UserDefaults reason CA92.1).

## Decisions made for the owner (all reversible)

1. Store name "Flight Dash: Flight Tracker" (owner, 2026-11-11). Set it in App Store Connect → App Information → Name.
2. Subtitle "Live map, delay odds, logbook"; keywords avoid every word in the name and subtitle.
3. Travel primary, Utilities secondary.
4. The "late inbound aircraft" forecast factor is left out of the copy: inbound-flight data only exists in the sample trip today, so it would not be true for a real flight.
5. The description does not name the sample trip's airline or flight numbers.
6. Free with one optional purchase, all countries.
