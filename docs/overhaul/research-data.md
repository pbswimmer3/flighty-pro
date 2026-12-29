# Flight Dash: data, licensing and no-key design

Research date 2026-12-21; every link was accessed that day unless a line says otherwise. "F" = fact from a source or a test, "J" = judgement. "NC" = not confirmed. Not legal advice. Figures that come only from a search summary or a third party are marked (2nd-hand).

## 0. Bottom line (J)

1. **Ship without any user key.** On-device: import (boarding pass, .pkpass, calendar, pasted email), bundled CC0 route/airline tables, bundled BTS history, adsb.lol for live movement.
2. **Paid upgrade = small backend on AeroDataBox direct "Starter" ($19/mo)**: about $0.025 marginal cost per typical user per month, $0.10 heavy.
3. **Drop adsbdb** (route data carries a no-republish condition, and it was wrong more often than the CC0 alternative).
4. **Remove the bring-your-own RapidAPI key from the public build** (free plan is non-commercial; key-in-third-party-app not clearly allowed).

## 1. Sources used today

| Source | Verdict |
|---|---|
| adsb.lol | OK with conditions; also email them |
| adsbdb.com | **Replace** |
| AeroDataBox via user's RapidAPI key | **Replace** (own paid plan behind a proxy) |
| FAA nasstatus | OK with conditions |
| NOAA aviationweather.gov | OK with conditions (small) |
| mwgg/Airports | OK with MIT notice; data origin NC |
| Apple MapKit imagery | OK with conditions |

### adsb.lol
F:
- API and published data are ODbL 1.0 ([OpenAPI description](https://api.adsb.lol/api/openapi.json), [API page](https://www.adsb.lol/docs/open-data/api/)). ODbL requires attribution, licence notice, and share-alike for publicly used adapted databases ([summary](https://opendatacommons.org/licenses/odbl/summary/)).
- No commercial-use restriction or grant found beyond ODbL ([privacy-license](https://www.adsb.lol/docs/privacy-license), [API page](https://www.adsb.lol/docs/open-data/api/)).
- Keyless: 500 requests/day per IP, `429` + `Retry-After`; free "adhoc" key 1,000/day; feeder 7,200; sponsor up to 360,000 ([OpenAPI](https://api.adsb.lol/api/openapi.json)). That text also labels the anonymous tier "30 days, no account"; what expires is NC.
- Future key: the [README](https://github.com/adsblol/api) says "In the future, you will require an API key", obtained by feeding. No date. The newer OpenAPI says a key is optional today.
- Test: `x-ratelimit-limit: 500, 500;w=86400` on `/v2/callsign`.

J: conditions are (a) attribution, (b) never build and publish a database from it, (c) support an `x-api-key` value fetched or shipped later, (d) every feature must degrade without it (no SLA; volunteer network). The 500/day is per user IP, so direct-from-device scales; a server proxying it would not. Ask info@adsb.lol to confirm a paid app is fine.

Show: `Live aircraft data © adsb.lol contributors, available under the Open Database License (ODbL) 1.0.` (link both).

### adsbdb.com
F:
- [README](https://github.com/mrjackwills/adsbdb) credits routes to David Taylor and Jim Mason and states the data may not be copied, published or put into other databases without Taylor's explicit permission.
- No terms of use, data licence, commercial-use statement or rate limit found (NC). The MIT-style code licence, if any, does not cover the data.
- Test (6 airline callsigns seen over San Francisco): adsbdb answers for SWA972 (MDW-MSP), ASA655 (ABQ-SEA) and UAL448 (BOS-DEN) do not fit the aircraft positions; see 3a for proof on SWA972.

J: replace. Guideline 5.2.2 needs you to be "specifically permitted", and you cannot show that. If kept briefly: `Route lookups: adsbdb.com (route data by David Taylor and Jim Mason).` and ask permission.

### AeroDataBox
F ([Terms, updated 2026-10-11](https://aerodatabox.com/terms/)):
- Commercial use only for content obtained through a paid channel (Art. 5.3).
- Attribution with link required only for free/trial content; optional for paid (5.4).
- Cache only for the operational need, at most the longest of 7 days, the `max-age`, or the plan's period (5.5). Longer retention for reference identifiers, a user's own records of a flight they have a real interest in, and delivered outputs; these cannot be pooled to serve other users (5.8).
- No redistribution or data feed; a qualifying "Application" must have value beyond the data (5.2, Definitions).
- API keys must not be shared with third parties (6.1).
- Not for safety-critical aviation use.

J:
- **Developer proxy + cache: allowed on a paid plan** (app is an "Application"; authenticate the proxy so it is not an open feed; cache <= 7 days; keep each user's own flight record for the Passport under 5.8).
- **BYO key in our paid app: NC, avoid.** The terms do not address it. A RapidAPI Basic user is on a free channel, hence non-commercial and attribution-bound, inside a commercial product.
- Ask AeroDataBox: confirm the proxy design, and whether one upstream response may serve several users of the same flight inside 7 days.

Show: `Flight data: AeroDataBox` linked to https://aerodatabox.com (required on free data; recommended anyway).

### FAA nasstatus.faa.gov
F: US Government works carry no US copyright ([17 U.S.C. 105](https://www.law.cornell.edu/uscode/text/17/105)). Endpoint `/api/airport-status-information` returns XML, keyless, `cache-control: no-cache` (tested). No terms, spec or rate limit found for it (NC; faa.gov policy page refused fetch). Third-party catalogues describe it as unauthenticated with no spec (2nd-hand, [apis.io](https://apis.io/providers/faa/)).
J: OK with: treat as unofficial (can change), cache >= 2 min (the app does 120 s), no FAA logo or implied endorsement.
Show: `Airport status: U.S. Federal Aviation Administration (nasstatus.faa.gov). Not endorsed by the FAA.`

### NOAA aviationweather.gov
F: NWS information is public domain unless noted; don't claim it as yours or imply endorsement; works mostly made of it must say so ([disclaimer](https://www.weather.gov/disclaimer)). API: 100 requests/min, 429 over, set a custom User-Agent, METARs update about hourly ([Data API](https://aviationweather.gov/data/api/)).
J: OK. Add a generic User-Agent such as `FlightDash/1.x` in `WeatherService.swift` (it sends the default today). No personal email needed.
Show: `Weather: NOAA/NWS Aviation Weather Center (public domain). Not endorsed by NOAA or the NWS.`

### mwgg/Airports
F: MIT, Copyright (c) 2014 mwgg ([repo](https://github.com/mwgg/Airports), LICENSE read). README names TimeZoneDB and TimeAPI for time zones only; origin of the other fields is not stated (NC).
J: OK; the app already ships the notice. Low risk (factual data). Cleaner provenance if wanted: OurAirports (public domain per [OpenFlights](https://openflights.org/data.php)) plus a time-zone derivation.
Show: `Airport data: mwgg/Airports, Copyright (c) 2014 mwgg, MIT License` + full licence text.

### Apple MapKit satellite imagery
F ([Developer Program License Agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/), Apple Maps Service attachment): do not remove or obscure Apple's logo or legal links (2.1); no bulk download or derived database (2.2); Map Data cached only temporarily as needed (2.5).
J: OK. Check no overlay or card covers the logo/"Legal" link. Nothing extra to write; MapKit draws attribution. Share images made with `MKMapSnapshotter` (none found in the code) would need their own attribution check.

## 2. Schedule and status by flight number

| Provider | Price / minimum | Commercial and redistribution | Cache | Alerts | History | Note |
|---|---|---|---|---|---|---|
| AeroDataBox direct | Starter $19/40k units; Growth $99/400k ([pricing](https://aerodatabox.com/pricing/)) | paid = yes; no raw feed | 7 d + user records | webhooks, 1 credit per flight item, credit = unit ([billing](https://aerodatabox.com/flight-alert-api-credit-billing)) | 180/365 d | status = Tier 2 = 2 units ([spec](https://doc.aerodatabox.com/docs/openapi-direct-v1.json)) |
| AeroDataBox RapidAPI / API.Market | RapidAPI $0, $8/5k, $40/50k, $200/500k; API.Market $7.50, $37.50, $187.50 (same page) | paid = yes | same | yes | 180-365 d | flight-plan hit may bill x2 |
| FlightAware AeroAPI | $0.005 per status result set; history and future `/schedules` $0.02; alert delivery $0.02; Standard min **$100/mo** ([pricing](https://www.flightaware.com/commercial/aeroapi/)) | Personal = personal only; Standard allows consumer apps ([licence, Mar 2025](https://www.flightaware.com/commercial/aeroapi/AeroAPI_Standard_License_Mar2025.pdf)) | raw <= 30 d; derived forever | yes | yes | see blockers below |
| AirLabs | about $49/25k, $99/100k (2nd-hand, NC; page is script-rendered, [site](https://airlabs.co/)) | no data clause found in [ToS](https://airlabs.co/terms-of-service): NC | NC | Flight Alert API listed | NC | ask first |
| Aviationstack | $49.99/10k; $149.99/50k; free = non-commercial ([pricing](https://aviationstack.com/pricing)) | paid = commercial | NC ([terms](https://aviationstack.com/terms) are generic) | none listed | 12 mo | |
| FlightLabs | $24.99/4k; $149.99/100k (2nd-hand, [site](https://www.goflightlabs.com/)) | paid allows commercial and redistribution; commercial use of obtained data ends with the subscription ([terms](https://www.goflightlabs.com/terms)) | tied to subscription | NC | NC | |
| FlightByte (new) | $0/3 flights; $9/100; $19/1,000; $49/2,000; $99/5,000 watched flights ([pricing](https://flightbyte.dev/pricing)) | commercial yes, no resale as feed ([terms, 2026-11-12](https://flightbyte.dev/terms)) | NC | signed webhooks included | NC | young vendor (Istanbul company); upstream sources unnamed |
| FlightRadar24 API | $9/30k credits, $90/333k ([credits](https://fr24api.flightradar24.com/docs/credit-overview), 2nd-hand) | commercial yes, no raw redistribution (2nd-hand, [ToS](https://www.flightradar24.com/terms-of-service)) | 30 d max (2nd-hand) | no push (2nd-hand) | up to 3 y | no schedules/gates (2nd-hand): unsuitable |
| OAG | free trial tier, production quote ([portal](https://developers.oag.com/), 2nd-hand) | NC | NC | NC | yes | sales process |
| Cirium FlightStats | 30-day evaluation; volume/contract pricing ([developer](https://developer.cirium.com/apis/overview), 2nd-hand) | contract | NC | yes (contract) | yes | sales process |
| Amadeus Self-Service | **dead 2026-07-17** ([PhocusWire](https://www.phocuswire.com/amadeus-shut-down-self-service-apis-portal-developers), 2nd-hand) | n/a | | | | |
| OpenSky | n/a | any for-profit or operational API use needs a written licence ([terms](https://opensky-network.org/about/terms-of-use)) | | none | positions only | no schedules: exclude |
| FAA SWIM (SCDS) | fee NC | Service Access Agreement; public-release data ([get connected](https://www.faa.gov/air_traffic/technology/swim/products/get_connected)) | NC | streaming (Solace JMS) | build it | always-on server + US only: not for v1 |
| Airport/airline open data | per airport/airline, terms differ (e.g. [Schiphol](https://developer.schiphol.nl/apis/flight-api/conditions)) | varies | varies | varies | little | no global coverage: not a base |

Coverage quality was not measured for any paid provider (no accounts created): NC. J: trial AeroDataBox against 20 real flights, including non-US and regional, before committing.

FlightAware blockers (F, same licence): no use "in conjunction with or as a backfill" to another real-time provider without written permission (clashes with adsb.lol); data given to third parties "without additional fee or charge" (clashes with a paid unlock); no commercial aircraft situational displays. J: written clarification needed before any use.

### Recommendation and cost (J, on F prices)
**AeroDataBox direct, Starter.** Cheapest with published caching and commercial rules, existing `AeroDataBoxProvider` decoding mostly reusable (new base URL/auth server-side), webhooks, direct-terms match. Fallback/second quote: FlightByte (flat per flight, alerts included) once its data sources are known.

Model: 1 add + 12 refreshes = 13 lookups = 26 units. Typical user 2 flights = 52 units; heavy 8 = 208.

| Option | per flight | typical user/mo | heavy user/mo |
|---|---|---|---|
| ADB Starter ($0.000475/unit) | $0.012 | $0.025 | $0.10 |
| ADB Growth ($0.00025/unit) | $0.0064 | $0.013 | $0.05 |
| ADB RapidAPI Ultra ($0.0008/unit) | $0.021 | $0.042 | $0.17 |
| FlightByte Starter | $0.019 | $0.038 | $0.15 |
| Aviationstack Basic | $0.065 | $0.13 | $0.52 |
| FlightAware (polling, before $100 min) | $0.065 | $0.13 | $0.52 |

Fixed floor dominates early: ADB Starter at 100 users = $0.19/user; capacity about 1,500 flights (770 typical users); 5,000 typical users fit Growth at $0.02 each.
Webhooks: AeroDataBox alerts cost 1 credit per flight item per notification. Count per flight NC (FlightByte's comparison claims about 30, [link](https://flightbyte.dev/compare/aerodatabox)); if true, 1 lookup + alerts is about 32 units, no cheaper than polling but gives real push (and APNs Live Activity updates). Use webhooks for paid users, poll only on app open otherwise.
Give free users the on-device tier; meter any free trial lookups (e.g. 2) through App Attest.

## 3. No key, no server

### 3a. adsb.lol by callsign
F:
- `/v2/callsign/<CS>` returns readsb/ADSBx-v2 records: lat, lon, alt_baro (or "ground"), gs, track, baro_rate, hex, registration, type, seen_pos, nav fields. No origin, destination or schedule. Empty when not airborne/covered (tested UAL1, BAW117).
- `/1/trace/full/<hex>` answered keyless (metered): the day's track with timestamps and "ground" markers. For SWA972 (hex ac0f6c): airborne from HNL 19:10:39Z, matching a Hawaii to SJC flight.
- Routes: `POST /api/0/routeset` returned 201 with an empty body and `GET /api/0/route/<cs>` returned 503 in tests. The static file `https://vrs-standing-data.adsb.lol/routes/BA/BAW117.json` worked (route + airports, no times).
- That data is [vradarserver/standing-data](https://github.com/vradarserver/standing-data), **CC0** (LICENSE read): routes and airlines CSVs, updated by GitHub action.

Route comparison (tiny sample, plausibility judged from position, J):

| Callsign | adsbdb | VRS standing-data | hexdb | Fits |
|---|---|---|---|---|
| SWA972 | MDW-MSP | HNL-SJC | none | VRS (trace proves HNL) |
| UAL871 | SFO-TPE | SFO-TPE | SFO-TPE | all |
| ASA655 | ABQ-SEA | SEA-SFO | DFW-PDX | VRS likely |
| UAL448 | BOS-DEN | SFO-TPA | BOS-DEN-LAS | VRS likely |
| SWA2273 | PSP-OAK | LAS-DAL | none | adsbdb likelier |
| ASA1399 | MZT-LAX | SFO-MMSD | JFK-LAX | NC |

J, derivable on device:
- Actual departure: ground-to-airborne transition (poll while open, or one trace fetch later, from the hex). This is wheels-up, not gate-out.
- Live ETA: great-circle distance to the known destination / gs, plus an approach allowance. Destination must come from the imported flight or route table.
- Landing: airborne-to-ground near destination, or later from the trace. Signal loss is not landing.
- Not available: gates, delays before departure, cancellations, scheduled times, coverage over oceans.
- Callsign is not always the flight number (alphanumeric European callsigns, regional operators flying for majors). Show "not found" honestly; allow the user to edit the callsign; store the hex once matched.

Other keyless mirrors:

| Mirror | Terms for a paid app |
|---|---|
| [adsb.fi](https://github.com/adsbfi/opendata) | No: "personal, non-commercial use only"; 1 req/s |
| [airplanes.live](https://airplanes.live/api-plans/) | No keyless access now (403 tested); commercial from $125/mo |
| [ADSB One](https://github.com/ADSB-One/api) | NC: no terms stated; 1 req/s; test hit a Cloudflare 403 |
| [hexdb.io](https://hexdb.io/terms) | Public app needs a plan from 2027-01-01; paid app $69/yr; route data looked stale (2017-2019 stamps) |

J: no drop-in backup exists; keep adsb.lol behind a protocol so a paid feed can replace it.

### 3b. IATA flight number to ATC callsign
| Dataset | Licence | J |
|---|---|---|
| VRS standing-data `airlines/schema-01/airlines.csv` (Code, Name, ICAO, IATA) | CC0 | **Use this** (UA/UAL, BA/BAW, WN/SWA checked) |
| Wikidata (P229 IATA, P230 ICAO) | [CC0](https://www.wikidata.org/wiki/Wikidata:Licensing) | cross-check |
| OpenFlights airlines.dat (about 6,200 rows) | [ODbL + DbCL](https://openflights.org/data.php) | avoid: share-alike; "active" flag unreliable |

Bundle airlines + routes (size of the routes set not measured). Resolve: number to ICAO prefix to candidate callsign, confirm against the route table. IATA codes can be shared/reused: prefer the entry with routes.

### 3c. Boarding pass barcode (BCBP, IATA Resolution 792)
F ([IATA](https://www.iata.org/en/programs/passenger/common-use/), version 8; [guide v7](https://www.iata.org/contentassets/1dccc9ed041b4f3bbdcf8ee8682e75c4/2021_03_02-bcbp-implementation-guide-version-7-.pdf); widths from [KDE KItinerary source](https://invent.kde.org/pim/kitinerary)):
- Header: `M`, leg count (1), passenger name (20), e-ticket flag (1).
- Per leg: PNR (7), from (3), to (3), operating carrier (3), flight number (5), date as day of year (3), compartment/cabin (1), seat (4), check-in sequence (5), status (1), hex size of variable part (2).
- Optional conditional data: year digit + day of issue, marketing carrier, frequent-flyer number.
- No departure time, gate or terminal. The date has no year.
- Symbologies: PDF417, Aztec, QR, Data Matrix (guide appendices).

iOS F: [DataScannerViewController](https://developer.apple.com/documentation/visionkit/scanning-data-with-the-camera) (iOS 16+, A12+, needs `NSCameraUsageDescription`); [Vision barcode requests](https://developer.apple.com/documentation/vision/vnbarcodesymbology) on photos/screenshots (PhotosPicker needs no library permission).
J: infer year as the occurrence nearest today (use issue year digit if present). Parse on device; discard name, PNR and frequent-flyer number immediately. Ask only for departure time, or fill it from schedule data/history.

### 3d. .pkpass
F:
- `pass.json`: `relevantDate` (deprecated for `relevantDates`), `barcodes[]` (`format`, `message`; old `barcode`), `boardingPass`, `semantics` ([Pass](https://developer.apple.com/documentation/walletpasses/pass), [barcodes](https://developer.apple.com/documentation/walletpasses/pass/barcodes-data.dictionary)).
- [SemanticTags](https://developer.apple.com/documentation/walletpasses/semantictags): `airlineCode`, `flightNumber`, `flightCode`, `departureAirportCode`, `destinationAirportCode`, `originalDepartureDate`, `currentDepartureDate`, `originalArrivalDate`, `currentArrivalDate`, `departureGate`, `departureTerminal`, `destinationGate`, `destinationTerminal`, `seats`, `confirmationNumber`. All optional; how many airlines fill them: NC.
- [PKPassLibrary.passes()](https://developer.apple.com/documentation/passkit/pkpasslibrary/passes()) returns only passes your entitlements cover: you cannot read airline passes from Wallet.

J: a file the user picks in Files (`fileImporter`, type `com.apple.pkpass`) or shares to the app is a ZIP; read `pass.json` yourself (zero dependencies means a small ZIP reader with the Compression framework). Whether Mail/Safari offer a third-party app in the share sheet for pkpass, rather than only Wallet: NC, test on a device. Priority: semantics, else BCBP in `barcodes[].message`, plus `relevantDate(s)` as an approximate departure/boarding time.

### 3e. Calendar (EventKit)
F: iOS 17+ needs `NSCalendarsFullAccessUsageDescription` to read events, via `requestFullAccessToEvents` ([Apple](https://developer.apple.com/documentation/eventkit/accessing-the-event-store)). Suggested string: `Flight Dash reads your calendar to find flights you have booked. Events stay on this iPhone.`
Formats: **NC** (no primary source found; personal calendars were not opened). Working patterns to verify with real samples:
- Gmail-generated: title like `Flight to Chicago (UA 1234)`; airport in location; confirmation code in notes.
- TripIt feed: title like `UA1234 SFO to ORD`; notes with confirmation, times.
- Airline .ics: `United 1234 SFO-ORD`, `Flight AA 100: JFK - LHR`.
J: don't depend on templates. Match airline code/name + number (validated against the airline table) and two IATA codes or city names anywhere in title, location, notes; use event start/end as scheduled times; show a confirm screen.

### 3f. Pasted emails
F:
- `NSDataDetector` [transitInformation](https://developer.apple.com/documentation/foundation/nstextcheckingresult/checkingtype/transitinformation) yields only [airline](https://developer.apple.com/documentation/foundation/nstextcheckingkey/airline) and [flight](https://developer.apple.com/documentation/foundation/nstextcheckingkey/flight).
- [Foundation Models](https://developer.apple.com/documentation/foundationmodels): iOS 26+, on-device model, [guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation) into `@Generable` types; check [availability](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel).
- Devices: Apple Intelligence hardware and region; iPhone 15 Pro/Pro Max, iPhone 16 or later, Air, Duo ([Apple](https://support.apple.com/en-us/121115), list shown for iOS 27).
- No per-call fee for the on-device model is mentioned in the docs; explicit "free" statement NC. Private Cloud Compute terms not checked.
J: regex + data detectors + airport table as the iOS 17 path; model as an enhancement; always confirm, and validate every extracted code against the tables (models invent).

### 3g. BTS On-Time Performance (replaces the flat 21%)
F (downloaded October 2026 and unzipped, to scratch space):
- Scriptable, no login: `https://transtats.bts.gov/PREZIP/On_Time_Reporting_Carrier_On_Time_Performance_1987_present_2026_10.zip` (month without zero padding). Marketing-carrier variant also exists: `.../On_Time_Marketing_Carrier_On_Time_Performance_Beginning_January_2018_2026_10.zip` (37.4 MB).
- Latest month: **October 2026** (file dated 2026-12-16); November returns 404.
- Size: 32.0 MB zip, 282.6 MB CSV per month (June-September 28-33 MB).
- 623,037 rows, about 110 columns, 12 reporting carriers, 353 origin airports, 5,840 airport pairs. Arrival-15+ rate 20.0%.
- Columns needed: `FlightDate, Reporting_Airline, IATA_CODE_Reporting_Airline, Flight_Number_Reporting_Airline, Origin, Dest, CRSDepTime, CRSArrTime, DepDel15, ArrDelay, ArrDel15, Cancelled, Diverted` (+ cause columns).
- Measured compact tables, one month, zlib: flight+O/D with modal CRS times and late counts: 43,825 rows, 1.33 MB raw, **418 KB**. Airline+route: 9,291 rows, **50 KB**.
- US Government work ([17 U.S.C. 105](https://www.law.cornell.edu/uscode/text/17/105)); a BTS-specific reuse statement: NC (bts.gov refused fetch).

J:
- Build script over 12 months: (a) airline/origin/dest/dep-hour delay rate, cancel rate, delay percentiles; (b) flight-number table with latest typical local times. Estimate 1-2 MB compressed; refresh with app updates. Zero running cost.
- Back off with shrinkage (flight, route-hour, route, origin, airline, national), matching `ArrivalForecaster`.
- Use the Marketing file (or both) so "UA 5xxx" regional flights resolve.
- US domestic only; times are "usually", never "scheduled for your date"; schedules change seasonally; show the data months. Keep the 21%-style baseline elsewhere.

Show: `On-time history: U.S. DOT Bureau of Transportation Statistics, <months>. US domestic flights only.`

### Best no-server design (J)
1. Add flight: scan/screenshot boarding pass, open .pkpass, pick calendar event, paste email, or type a number.
2. Fill gaps from bundled CC0 airlines/routes and BTS typical times, labelled as typical and editable.
3. Before departure: BTS-based forecast + FAA + METAR + inbound aircraft if its hex/registration is known.
4. Day of travel: adsb.lol by callsign for takeoff, position, ETA, landing; local notifications and Live Activity updated while the app runs.
5. Cannot do: gates, pre-departure delay notices, cancellations, push. These are the paid backend.

## 4. Apple rules

F:
- Live Activity: active up to 8 hours, then up to 4 more on the Lock Screen (12 max); static + dynamic data <= 4 KB; `staleDate` flips it to stale; update/end from foreground or background tasks ([Apple](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)).
- Start needs foreground (or LiveActivityIntent); iOS 26+ can [schedule a start](https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:style:alertconfiguration:start:)) with an alert.
- Push updates have an hourly budget; priority 5 does not count ([Apple](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications)). No numeric local-update limit found (NC).
- Background refresh: [earliestBeginDate](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) is only a floor; launch time is not guaranteed.
- [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity): hardware key certified by Apple, server verifies with one-time challenges; ramp up [gradually](https://developer.apple.com/documentation/devicecheck/preparing-to-use-the-app-attest-service).
- StoreKit [jwsRepresentation](https://developer.apple.com/documentation/storekit/verificationresult/jwsrepresentation-21vgo) can be verified server-side with Apple's App Store Server Library.
- [Guidelines](https://developer.apple.com/app-store/review/guidelines/): 5.2.2 requires being "specifically permitted" by each third-party service's terms, proof on request. 5.2.3 is about audio/video downloading, so not relevant here. 5.2.1 bars unlicensed marks.

J:
- Long-haul exceeds 8 h: start near boarding/departure, set `staleDate`, show times that count down by themselves; never promise a live position without push.
- Treat background refresh as a bonus.
- Backend auth, no accounts: App Attest (genuine app) + verified StoreKit JWS (entitlement); rate-limit per originalTransactionId and attest key; verify server-side; keys never in this public repo.
- A backend changes the privacy story: flight number/date and a push token leave the device. Update the privacy policy, App Privacy answers and review notes ("no server").
- Keep `docs/store/review-notes.md` section 5 in step: it currently lists adsbdb and user-key AeroDataBox.

## 5. Emails to send (owner)
1. adsb.lol: paid app using the keyless API directly from devices OK? key timeline?
2. AeroDataBox: proxy/cache design, shared cache across users, coverage.
3. David Taylor / adsbdb: only if adsbdb is kept.
4. FlightByte: data sources and caching rights (only if quoted as alternative).
