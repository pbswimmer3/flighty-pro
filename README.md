<div align="center">

<img src="docs/screenshots/icon.png" width="96" alt="Flight Dash icon" />

# Flight Dash

**A flight tracker for iPhone: live tracking, honest delay odds, and a logbook that stays yours.**

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?logo=apple&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-MapKit-FF9F0A?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-0-30D158)
![Setup](https://img.shields.io/badge/works%20with-no%20API%20key-BF5AF2)

<br />

<img src="docs/screenshots/flights.png" width="30%" alt="My Flights" />
&nbsp;
<img src="docs/screenshots/detail.png" width="30%" alt="Flight detail with arrival forecast" />
&nbsp;
<img src="docs/screenshots/tracking.png" width="30%" alt="Live tracking map" />

</div>

<br />

No accounts, no subscription, no server. Open the project, press Run, and add a real US flight by its number.

---

## What it does

<table>
<tr>
<td width="34%"><img src="docs/screenshots/flights.png" alt="My Flights" /></td>
<td>

### ✈️ My Flights

- Flight cards with a live progress bar and status pill
- Delays shown as ~~old time~~ **new time**, in the *airport's* timezone
- Countdown to the next thing: boarding, gate close, landing
- Alerts for check-in, boarding, departure, landing and bags, plus delays
- Flights move to Past 30 minutes after landing

</td>
</tr>
<tr>
<td><img src="docs/screenshots/detail.png" alt="Arrival forecast" /></td>
<td>

### 📈 Arrival forecast

- **Chance of delay**, a predicted arrival, and a likely arrival window
- Built from a year of US government on-time records plus live conditions
- Always says what it's based on and what moved the number
- Also on the page: timeline, gates, weather at both ends, "where's my plane"

</td>
</tr>
<tr>
<td><img src="docs/screenshots/tracking.png" alt="Live tracking" /></td>
<td>

### 🛰️ Live tracking

- Your aircraft on its great-circle route, with real ADS-B traffic around it
- Three scopes: **Ground** (who's ahead in the taxi queue), **Nearby**, **Route**
- Tap any aircraft to see who it is and where it's going
- Smooth motion between position fixes, clearly marked when estimated

</td>
</tr>
<tr>
<td><img src="docs/screenshots/passport.png" alt="Passport" /></td>
<td>

### 🌍 Logbook

- Lifetime or per-year totals: flights, miles, hours, airports, countries
- Route map weighted by how often you fly each city pair
- Delay tracker: hours lost, on-time rate, worst airlines and airports
- Records, most-flown aircraft, and searchable past flights
- Import and export as a CSV file

</td>
</tr>
<tr>
<td><img src="docs/screenshots/airport.png" alt="Airport Intelligence" /></td>
<td>

### 🏢 Airport Intelligence

- 110 major airports, bundled offline
- Live FAA ground stops and delay programs, in plain English (US airports)
- Decoded weather worldwide, with the raw METAR for the curious
- Airport-wide live traffic on satellite imagery

</td>
</tr>
<tr>
<td><img src="docs/screenshots/connection.png" alt="Connection Assistant" /></td>
<td>

### 🎲 Odds

- Compare the regular nonstops on a US route by how often each arrives on time
- Connection check: **Relaxed → Normal → Tight → Risky → Misconnect**
- Uses the latest times, typical minimum connection times and terminal changes

</td>
</tr>
</table>

---

## Quick start

```bash
git clone https://github.com/pbswimmer3/flighty-pro.git
cd flighty-pro
open FlightDeck.xcodeproj
```

Pick an iPhone simulator and press **⌘R**. You need Xcode 16+ and nothing else.

Unit tests: the `FlightDeck` scheme. Fresh-install walk-through, purchase and accessibility tests: the
`FlightDeckUI` scheme.

<details>
<summary><b>Run it on your own iPhone</b> (free Apple ID is enough)</summary>

<br />

1. In Xcode: **FlightDeck** target (the code name; the app shows as Flight Dash) → **Signing & Capabilities** → tick *Automatically manage signing* and choose your team.
2. If the bundle ID collides, change `com.personal.flightdeck` to something unique.
3. On the phone, turn on **Settings → Privacy & Security → Developer Mode**.
4. Select your iPhone in the toolbar and press **⌘R**.
5. First launch only: **Settings → General → VPN & Device Management** → trust your Apple ID.

With a free account the app expires after 7 days — press ⌘R again to reinstall.

</details>

<details>
<summary><b>How flights are found without a key</b></summary>

<br />

- **US flights:** search by number. The usual times come from government on-time records bundled with the app, and
  are marked as usual times until something confirms them.
- **Anything else:** scan or import a boarding pass, a photo of one, a calendar event, an email or a file, or type
  the flight in.
- **On the day:** the aircraft's own position, from volunteer receivers, moves the estimate.

Gates, terminals and cancellations need a paid data service, so the app doesn't claim to know them.
[docs/live-service.md](docs/live-service.md) has the design and cost of adding one.

</details>

<details>
<summary><b>TestFlight feedback fixes itself</b> (optional)</summary>

<br />

Submit feedback from TestFlight and, a few minutes later, there's a GitHub issue with your report and a pull request from Claude that fixes it, compile-checked by Codemagic. Reply `@claude …` on the issue or PR to send it back. A Cloudflare Worker relays App Store Connect's webhook to GitHub Actions. One-time setup, written so a browser agent can do it: [docs/feedback-autofix.md](docs/feedback-autofix.md).

</details>

---

## Where the data comes from

Every source is free and none needs a key.

| Data | Source | Terms |
|---|---|---|
| Usual times and on-time records (US) | [Bureau of Transportation Statistics](https://www.transtats.bts.gov), bundled | US government |
| Live aircraft positions | [adsb.lol](https://adsb.lol) | ODbL, credited in the app |
| Callsign → route | [VRS standing data](https://github.com/vradarserver/standing-data) | CC0 |
| Airlines | [Wikidata](https://www.wikidata.org), bundled | CC0 |
| Airport delay programs (US) | [FAA NAS Status](https://nasstatus.faa.gov) | US government |
| Weather, worldwide | [NOAA Aviation Weather](https://aviationweather.gov) | US government |
| Airports | Curated `airports.json` and about 7,900 more from [mwgg/Airports](https://github.com/mwgg/Airports), bundled | MIT |

`scripts/build_ontime.py`, `scripts/build_airlines.py` and `scripts/build_world_airports.py` rebuild the bundled files.

---

## How it's built

SwiftUI, MapKit, iOS 17+, zero third-party dependencies.

```
FlightDeck/
├── Models/      Flight, FlightDraft, DelayProfile, PassportStats …  (pure values)
├── Import/      Boarding passes, calendar, email, wallet passes, CSV
├── Services/    On-time records, positions, FAA, weather, forecaster, alerts
├── Stores/      App state: flights, settings, Plus, live traffic
├── Views/       Flights · Odds · Logbook · Airports · Settings
└── Resources/   airports, airlines, ontime.sqlite
FlightDashShared/    What the app and the widgets both use
FlightDashWidgets/   Home and Lock Screen widgets, Live Activity
FlightDashAlerts/    Runs with an alert from the live service (built from the app's own files)
```

A few choices worth knowing:

- **Times are stored in UTC and shown in the airport's timezone** — never the phone's.
- **The logbook is computed from the flight log on demand**, so it can't drift out of sync.
- **Estimates are labelled as estimates.** Usual times, extrapolated positions and missing coverage all say so on screen.
- **Alerts are local notifications.** No server, so a delay is noticed when the app is open or when iOS grants it a background refresh.

More detail:
[design notes](docs/design-notes.md) ·
[live traffic design](docs/live-traffic-plan.md) ·
[Flighty feature research](docs/flighty-research.md) ·
[simulator test plan](docs/simulator-test-plan.md) ·
[feedback auto-fix](docs/feedback-autofix.md) ·
[build plan](plan.md)

---

## Not included

A Watch app. Live gates, delays, cancellations and alerts with the app closed are built but not
switched on: [docs/live-service.md](docs/live-service.md). Live traffic is volunteer-fed, so coverage is
patchy away from major hubs.

> ⚠️ Not an ATC tool. Never use it for navigation or separation.

<div align="center">
<sub>Screenshots are from the iOS Simulator, showing a sample trip.</sub>
</div>

## App Store

Everything needed to list Flight Dash on TestFlight (outside testers) or the App Store: nine 6.9-inch screenshot cards (6.3-inch and 6.5-inch sets are next to it in `docs/store/screenshots/`), listing copy, review notes and privacy answers. The cards are rendered from real simulator captures.

<div align="center">
<img src="docs/store/screenshots/6.9/01-your-flight-live.png" width="18%" alt="your flight live">
<img src="docs/store/screenshots/6.9/02-who-is-around-you.png" width="18%" alt="who is around you">
<img src="docs/store/screenshots/6.9/03-add-it-your-way.png" width="18%" alt="add it your way">
<img src="docs/store/screenshots/6.9/04-how-they-did.png" width="18%" alt="how they did">
<img src="docs/store/screenshots/6.9/05-will-you-make-it.png" width="18%" alt="will you make it">
<br />
<img src="docs/store/screenshots/6.9/06-logbook.png" width="18%" alt="logbook">
<img src="docs/store/screenshots/6.9/07-airport-status.png" width="18%" alt="airport status">
<img src="docs/store/screenshots/6.9/08-taxiway.png" width="18%" alt="taxiway">
<img src="docs/store/screenshots/6.9/09-every-minute-lost.png" width="18%" alt="every minute lost">
</div>

| What | Where |
|---|---|
| Listing copy and character limits | [docs/store/listing.md](docs/store/listing.md) |
| App Review notes | [docs/store/review-notes.md](docs/store/review-notes.md) |
| App Privacy answers | [docs/store/app-privacy-answers.md](docs/store/app-privacy-answers.md) |
| Support page text | [docs/store/support.md](docs/store/support.md) |
| Privacy policy | [docs/privacy-policy.md](docs/privacy-policy.md) |
| UI review | [docs/ui-review.md](docs/ui-review.md) |
| Store strategy and card spec | [docs/store/store-review.md](docs/store/store-review.md) |
| Regenerate | `SIM_UDID=<booted iPhone 17 Pro Max> LOOKS=dark scripts/screens.sh <FlightDeck.app> build/shots`, copy the pictures without their `dark-` prefix into `docs/store/raw/`, then `python scripts/make_store_cards.py` (needs Pillow) and `python scripts/check_listing.py` |
| Share image, contact sheet | [share-image.png](docs/store/share-image.png) · [contact-sheet.png](docs/store/contact-sheet.png) |
