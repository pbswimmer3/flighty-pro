# Flight Dash: market research and pricing evidence

All sources looked at **2026-12-21** unless a row says otherwise. US storefront. **[F]** = fact from a source, **[J]** = my judgement, **[S]** = read only through a search-result summary (not the page itself; re-check before quoting).

## 0. Bottom line [J]

- The category is large and mature; the leader is excellent, award-winning and has a generous free tier. "A cheaper Flighty" will not win.
- v1.0 cannot justify a price while real flight lookup needs the user's own RapidAPI key and delay alerts need the app open. Ship free. Charge once, later, for things that work out of the box.
- Most likely outcome: a few hundred to a few thousand downloads and under $100/month. $1k/month is a low single-digit percentage shot (section 7).

## 1. Competitors

### 1.1 Ratings and updates [F]
Ratings/dates from Apple's [search](https://itunes.apple.com/search?term=flight+tracker&entity=software&country=us&limit=50) and lookup APIs (`https://itunes.apple.com/lookup?id=<id>&country=us`). Name links go to the product page, where the IAP lists in 1.2 come from. "Best at" is [J].

| App | Avg | Ratings | Updated | Best at |
|---|---|---|---|---|
| [Flighty](https://apps.apple.com/us/app/id1358823008) | 4.85 | 169,173 | 2026-12-19 | delay prediction, alerts, design, Passport |
| [Flightradar24](https://apps.apple.com/us/app/id382233851) | 4.83 | 695,753 | 2026-12-21 | live radar |
| [FlightAware](https://apps.apple.com/us/app/id316793974) | 4.86 | 399,514 | 2026-11-09 | free status and tracking |
| [Flight Tracker+](https://apps.apple.com/us/app/id533365777) | 4.73 | 291,362 | 2026-12-21 | ASO, radar + status |
| [Planes Live](https://apps.apple.com/us/app/id1097815000) | 4.62 | 92,976 | 2026-12-01 | radar, aggressive paywall |
| [FlightStats](https://apps.apple.com/us/app/id572700574) | 4.83 | 80,041 | 2026-12-16 | plain flight status (no IAP section found) |
| [Plane Finder](https://apps.apple.com/us/app/id361273585) | 4.74 | 62,260 | 2026-12-19 | radar, AR |
| [Flightview](https://apps.apple.com/us/app/id399057337) | 3.64 | 6,394 | 2026-01-21 | legacy; users angry at forced login |
| [TripIt](https://apps.apple.com/us/app/id311035142) | 4.84 | 314,870 | 2026-12-17 | itinerary from forwarded email |
| [Tripsy](https://apps.apple.com/us/app/id1429967544) | 4.66 | 5,841 | 2026-12-17 | trip planner |
| [Flight Update Pro](https://apps.apple.com/us/app/id317703490) | 4.54 | 5,295 | 2026-11-06 | power-user alerts |
| [FlightDeck (JAC)](https://apps.apple.com/us/app/id6759628645), released 2026-03-01 | 4.57 | 2,028 | 2026-12-09 | live ATC transcripts, ACARS, 3D, Lock Screen |
| [byAir](https://apps.apple.com/us/app/id6468928108) | 4.86 | 249 | 2026-12-21 | imports App in the Air history |
| United / Delta / American / Southwest apps | 4.78 / 4.85 / 4.81 / 4.84 | 8.56M / 7.00M / 1.90M / 7.33M | Dec 2026 | rebooking, boarding pass, own-flight status |

### 1.2 US in-app purchase lists [F]
The lists show every SKU ever offered, including old price tests; which one a new user sees was not verified.

| App | IAPs as listed |
|---|---|
| Flighty | weekly $4.99, monthly $9.99, annual $59.99, lifetime $299; family monthly $15.99, annual $119, lifetime $449, add-family $199 |
| Flightradar24 (ads) | Silver $2.99/mo, $12.99 or $17.99/yr; Gold $3.99 or $7.99/mo, $34.99 or $39.99/yr |
| FlightAware (ads) | ad removal $1.49/mo, $8.99/yr; Aviator $9.99/mo, $99.99/yr; Aviator+ $19.99/mo, $199.99/yr |
| Flight Tracker+ | weekly $5.99, monthly $2.79, half-year $10.49, yearly $11.99, promo $29.99, "Unlimited" $49.99, others $5.69-$17 |
| Planes Live | $1.99-$17.95; mostly $9.99 (weekly and monthly) |
| Plane Finder | $5.99/mo, $29.99/yr |
| Flightview | $2.99/mo ad-free, $24.99 remove ads |
| TripIt | $48.99/yr |
| Tripsy | $3.99-$9.99 short plans, $39.99 and $59.99/yr |
| Flight Update Pro | consumable tracking packs $1.99-$119.99 |
| FlightDeck (JAC) | $6.99, $12.99, $19.99, $29.99, $39.99, $49.99, $69.99, annual $89.99 |
| byAir | weekly $4.99, monthly $5.99/$9.99, annual $39.99-$59.99, lifetime $249.99 |

Flighty's [pricing page](https://flighty.com/pricing): **free** = unlimited tracking on live data, Passport, Friends; **Pro** = early alerts, Live Activities, unlimited history, calendar/email/TripIt import, airport intelligence, predictions, Connection Assistant; all Pro free on your first flight. Its [App Store page](https://apps.apple.com/us/app/id1358823008) supports Family Sharing.

### 1.3 2025-2026 newcomers [F]

| App (released) | Ratings | Price |
|---|---|---|
| [FlightSky](https://apps.apple.com/us/app/id6753592996) (2025-10) | 2,097 | not checked |
| [Vrolu](https://apps.apple.com/us/app/id6784370261) (2026-07) | 32 | $4.99/wk, $39.99/yr, group $79.99/yr |
| [Airported](https://apps.apple.com/us/app/id6808161457) (2026-12) | 5 | $7.99/wk, $9.99/mo, $59.99/yr, family $119 |
| [FlightTrack](https://apps.apple.com/us/app/id6788552553) (2026-11) | 1 | $4.99/wk, $59.99/yr, **$4.99 one tracked flight** |
| [FlightPassport](https://apps.apple.com/us/app/id6759873665) (2026-11) | 0 | $4/mo, $45/yr, $179-$229 lifetime, **$1.99/$3 one flight** |
| [Flight Passport](https://apps.apple.com/us/app/id6759077117) (2026-03) | 12 | $9.99/yr, $19.99 lifetime |
| [FlightLog diary](https://apps.apple.com/us/app/id6756842867) (2026-01) | 12 | $5.99/mo, $34.99/yr, $119.99 lifetime |
| [Now Boarding](https://apps.apple.com/us/app/id6821230618) (2026-10) | 1 | $9.99 Pro, $2.99 no ads |
| [Turbli+](https://apps.apple.com/us/app/id6762553623) (2026-07) | 46 | $4.99/mo, $19.99/yr |

- Of 257 flight/plane/trip-titled apps returned by my searches, 110 were released in the last 12 months; **102 of those 110 have under 50 ratings and only 2 have 500+** (FlightDeck/JAC 2,028; Sky Radar 897).
- Also seen: [Aviate](https://www.flightelite.app/blog/free-flighty-alternatives/) reported at $39.99/yr [S] (App Store lookup failed: not found). Third-party claims that [Plane Finder is a $4.99 one-time buy](https://www.producthunt.com/products/flighty/alternatives) [S] do not match its current IAP list.

### 1.4 App in the Air
Dead. Shut down in autumn 2024 with little notice; it pointed users to TripIt ([heise](https://heise.de/-9957708), [worldtraveller73](https://worldtraveller73.com/2024/09/26/app-in-the-air-shuts-down-what-users-need-to-know/)) [S].

### 1.5 Free from Apple and Google (the real floor)
- iOS 26 Wallet boarding passes: live flight updates as a shareable Live Activity on Lock Screen and Dynamic Island, gate directions in Maps, bag location via Find My; airline support varies ([MacRumors](https://www.macrumors.com/guide/ios-26-wallet-app/), [9to5Mac](https://9to5mac.com/2025/09/02/ios-26-gives-boarding-passes-three-new-features-for-your-next-flight/)) [F][S].
- Messages and Spotlight: tap or type a flight number for status and a live map ([MacRumors](https://www.macrumors.com/how-to/track-flight-on-iphone)) [F][S].
- iOS 27: Siri can pull flight numbers from mail and calls; no new dedicated flight tracker found ([MacRumors](https://www.macrumors.com/2026/06/09/apple-highlights-ios-27-features/)) [S].
- Google has predicted delays with reasons since [2018](https://techcrunch.com/2018/01/31/google-flights-will-now-predict-airline-delays-before-the-airlines-do/?ncid=rss) [S]; current 2026 behaviour: not found.

### 1.6 What people complain about
Most recent App Store reviews via `https://itunes.apple.com/us/rss/customerreviews/page=N/id=<id>/sortby=mostrecent/json` ([Flighty example](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1358823008/sortby=mostrecent/json)). Counts are keyword matches inside 1-3 star reviews: rough, and categories overlap. Not a random sample of all users.

| App (sample, date range) | 1-3 star | price/sub | ads | crash/blank | bad data |
|---|---|---|---|---|---|
| Flighty (500, Aug-Dec 2026) | 118 | 32 | 3 | 4 | 10 |
| FlightDeck JAC (100, Jun-Dec) | 68 | 40 | 9 | 1 | 3 |
| Planes Live (100, 2024-26) | 84 | 37 | 13 | 2 | 1 |
| Flight Tracker+ (100, 2025-26) | 48 | 22 | 3 | 3 | 3 |
| Flightview (100, Apr-Dec) | 91 | 11 | 31 | 8 | 0 |
| Flightradar24 (100, Nov-Dec) | 34 | 4 | 7 | 12 | 0 |
| FlightAware (100, Sep-Dec) | 19 | 0 | 0 | 2 | 1 |
| TripIt (100, Sep-Dec) | 27 | 3 | 0 | 0 | 3 |

- Flighty, 2026-10-06, 3 stars: a yearly plan makes no sense to someone who "only fly a few times a year"; asks for a per-trip pass (same RSS feed).
- Flighty, 2026-11-27, 2 stars: would pay once but not on a recurring basis.
- Flighty also: repeated rating and upgrade prompts, email/calendar import failures, slow Live Activities, a family plan seen as expensive, one user reporting vanished history.
- [Hacker News thread](https://news.ycombinator.com/item?id=47511589) (about March 2026): user danpalmer argues it is priced far too high for rare travellers; others report bugs and battery drain. Many others there call it worth the money.
- Reddit: not found (searches returned no threads). MacStories criticism: not found.

## 2. Search results a new app would face
From Apple's iTunes Search API, top 10 per term. **This is a proxy: real App Store search ranking (and ads) can differ.** [F]; crowding rating [J].

| Term | Top-10 median ratings | with 1k+ | under 50 | Leaders | Crowding |
|---|---|---|---|---|---|
| flight tracker | 86,507 | 9 | 1 | FR24, Tracker+, FlightAware, Flighty | brutal |
| flight status | 55,444 | 7 | 1 | FlightStats, FlightAware, FR24 | brutal |
| flight delay | 46,553 | 8 | 1 | FlightAware, Flight Board, FlightStats, Flighty | brutal |
| flight live activity | 20,823 | 9 | 0 | FlightStats, Plane Finder | brutal |
| plane spotter | 443 | 4 | 5 | FR24, Skycards, Plane Finder | medium-high, many 2026 entrants |
| flight map | 285 | 4 | 5 | FR24, FlightAware, small apps | medium |
| flight passport | 30 | 2 | 6 | Flight Passport (12), **Flighty #2**, YourFlights (49) | open apart from Flighty |
| flight log | 18 | 3 | 6 | FlightLog diary (12), Flighty, pilot logbooks | open; mixed pilot intent |
| flight logbook | 7 | 3 | 7 | LogTen, MyFlightbook (pilot tools) | pilot intent |
| layover | 1 | 1 | 9 | crew and lounge apps | empty, probably because volume is low |
| delay | 54 | 1 | 5 | audio effects, screen-time apps | useless term |

Search volume per term: not found (needs Apple Search Ads or an ASO tool). "Flight Dash" returned no app with "dash" in its name.

## 3. Market size and spend

**Passengers [F]**
- World: IATA says passengers passed 5 billion in 2026 and forecasts 5.1 billion in 2027, +2.2% ([IATA 2026-12-08](https://www.iata.org/en/pressroom/2026-releases/12-08-airline-margins-will-be-squeezed-in-2027/)). North America +0.3% [S].
- US carriers: about 976.9M enplanements in 2025 vs 987.2M in 2024 ([BTS TranStats](https://www.transtats.bts.gov/TRAFFIC)) [S]; another BTS table shows 1,098M, apparently a different definition; unreconciled.
- 45% of US adults flew in 2025; flyers averaged 4.4 trips (1.15 business, 3.29 personal) ([A4A/Ipsos, March 2026](https://www.airlines.org/wp-content/uploads/2021/05/A4A-Air-Travel-Survey-Key-Findings-March-2026.pdf), n=3,847).

**Top-down [J on F]**: about 269.8M US adults ([Census 2025 via secondary](https://legalunitedstates.com/how-many-adults-in-the-us/) [S]) x 45% = about 121M US adult flyers. If 50-60% use iPhone (my assumption, unsourced): 60-73M. If 5-10% fly or care enough to install a tracker (assumption): 3-7M US addressable. The market is not the constraint; being found is.

**Evidence of spend**
- Flighty: bootstrapped, no outside funding, about 9-10 people ([Review Rounds](https://review-rounds.com/flighty-business-model-bootstrapped-iphone-flight-tracker/), [Tracxn](https://tracxn.com/d/companies/flighty/__wK7MJYkTieKMxlTI7rwsHo1WomilAZklUHOMegrz2wQ) [S]).
- Flighty revenue, third-party estimates only, they disagree widely: about $500k/month (Dec 2024, [Review Rounds](https://review-rounds.com/flighty-business-model-bootstrapped-iphone-flight-tracker/)); about $400k ([Adapty](https://adapty.io/paywall-library/flighty/) [S]); about $800k ([Trendapps](https://trendapps.dev/app/ios/1358823008/) [S]); "$1m, 200k downloads" undated ([Sensor Tower](https://app.sensortower.com/overview/1358823008?country=US) [S]); $220k ARR outlier ([GetLatka](https://getlatka.com/companies/flightly.com) [S]). Company claims 4M+ users. Appfigures: not found.
- US ratings grew from 158,304 (2026-10-23, Review Rounds) to 169,173 (today): about 185 a day.

**Bottom-up [J]**: paid-tracker spend is at least Flighty's roughly $5-10M/year plus FR24, FlightAware and the ad-funded clones. Nearly all goes to apps with years of ratings. A solo entrant competes for the leftover tail: at $14.99 once, net $12.74 after 15%, $1k/month needs about 79 sales a month, i.e. about 3,900 downloads/month at 2% paid or 1,600 at 5%.

## 4. Pricing evidence [F]

| Finding | Source |
|---|---|
| Travel: download-to-trial median 4.1%; trial-to-paid median 43.5% (48.7% in [2025](https://www.revenuecat.com/state-of-subscription-apps-2025)) | [RevenueCat 2026](https://www.revenuecat.com/state-of-subscription-apps) |
| Travel: D35 download-to-paid upper quartile 5.4% iOS; median not found | same |
| Travel: lowest median prices of any category, yearly median $20; 66% of plans sold are yearly; lowest refunds (2.5%) | same |
| Travel: 28.2% of conversions come after week 6 (longest tail) | same |
| Travel: median monthly revenue one year after launch about $35; top 10% about $822 | same |
| All apps: hard paywall 10.7% vs freemium 2.1% D35 conversion; lifetime/other 4-18% of sales by category | same |
| Lifetime-unlock conversion benchmark for utilities: **not found** (an unmeasured blog range of 0.5-3% circulates) | [search only](https://www.airbridge.io/en/blog/subscription-vs-one-time-purchase-app) [S] |
| Small Business Program: 15% commission up to $1M proceeds/year; new developers qualify | [Apple](https://developer.apple.com/app-store/small-business-program/) |

On Flighty's price: HN and reviews split cleanly. Frequent flyers call it worth it, including lifetime at $299; occasional flyers reject a yearly fee (1.6).

### 4.1 Cost and licence constraints on charging [F]
- Flight-number lookup needs the user's own AeroDataBox key (`docs/store/listing.md`). Its free plan is about 400-600 units/month and reportedly **does not allow commercial use** ([API.market](https://api.market/blog/aedbx/aerodatabox/aerodatabox-flight-data-api-tutorial), [Geekflare](https://geekflare.com/guides/flight-data-api/)) [S]. Check the live terms before charging.
- adsb.lol data is ODbL (attribution and share-alike); keyless limit 500 requests/day **per IP** ([docs](https://www.adsb.lol/docs/open-data/api/)). Shared airport Wi-Fi shares that limit [J]. The [API repo](https://github.com/adsblol/api) says a key will be required in future [S].
- adsbdb commercial terms: not checked.

### 4.2 Recommendation [J]
1. **v1.0: free, no IAP.** Goal is ratings and proof that strangers keep it.
2. **Later: free core + one one-time "Pro" unlock, $14.99** (test $9.99-$19.99), Family Sharing on. Put behind it things that cost nothing per use and are yours: 3D/extra traffic views, Passport deep stats, export, year-in-review cards. Keep tracking and basic Passport free, since Flighty's free tier already has both.
3. No weekly plan. No lifetime above about $30: unknown apps cannot anchor on Flighty's $299.
4. If paid data is ever bundled, one-time pricing breaks (recurring cost, plus a server or an extractable key). Then use a per-trip pass ($2.99-$4.99), which reviewers ask for and two newcomers already sell.

## 5. Trademark and App Store risk

- **FLIGHTY** [F]: live US registration 5875568 (serial 88095039), class 9, filed 2018-08-28, registered 2019-10-01, owners Global Airport, Flight, & Airplane Status Tracker LLC / Flighty, LLC; covers flight and airport status apps ([USPTO search](https://tmsearch.uspto.gov/search/search-information), queried via its API; [Justia](https://trademarks.justia.com/880/95/flighty-88095039.html) [S]).
- **Flight Dash** [F]: USPTO wordmark queries for "flight dash", flightdash, flight+dash, "flight dashboard", flydash returned 0 records. App Store searches: none. Elsewhere: a [Google Play puzzle game "Flight Dash"](https://play.google.com/store/apps/details?id=com.paperlittlecove.flightdash) and an old [flight-sim web EFB](https://github.com/brian-mckeown/flightdash) [S]. Common-law, EU/UK and confusing-similarity clearance: not done.
- [J] "Flight Dash" vs "Flighty": shared "Flight-" is descriptive and "Dash" differs, so low-moderate risk. It rises if the icon, layout or wording echo Flighty. Never use "Flighty" in metadata or keywords. "Passport" as a tab name is common (Flight Passport, FlightPassport), but copying Flighty's Passport look is the most exposed point.
- "FlightDeck" (code name) has a same-named competitor and live class 9/42 marks. Keep it invisible.
- **Guidelines** [F] ([Apple](https://developer.apple.com/app-store/review/guidelines/)): 4.1(a) bans copying a popular app or lightly altering its name or UI; 4.1(c) bars another developer's brand in your name or icon; 4.3(b) bans apps indistinguishable from what is already widely available, and lets Apple remove apps in the saturated kinds it lists if they are not updated or do not attract customers. Flight trackers are not on that list.
- [J] 4.3 rejection risk is low-moderate. Lead screenshots and review notes with what is different (traffic around your flight, forecast that shows its working). Demo Mode labelled sample data must not look like the whole product; a reviewer without a RapidAPI key has to be able to use it for real.
- Flighty rating-prompt and messy duplicate-IAP complaints are cheap mistakes to avoid. Reviews of FlightAware also complain about no "iPhone Duo" layout (same RSS feed), a quick compatibility win to check.

## 6. Niches

| Niche | Evidence | Verdict [J] |
|---|---|---|
| (a) Private, no account, no subscription, one price | For: reviewers rejecting recurring fees and asking for a per-trip pass, Flightview reviews furious at new mandatory login (2026), Planes Live users angry at one-time turned subscription. Against: **Flighty's own listing already says no account**; dozens of small apps claim no account/one-time (e.g. [Above You](https://apps.apple.com/us/app/id6801277565), 14 ratings) and have no traction | **Cannot win alone.** Good supporting promise, not a reason to search for you |
| (b) Real traffic around your own plane | For: FR24 has 695k ratings; [OutMyWindow](https://apps.apple.com/us/app/id6748412244) and [Waypoint](https://apps.apple.com/us/app/id6788409283) exist with 13-17; JAC's FlightDeck reached 2,028 ratings in under 10 months with 3D, ATC audio and (per its reviews and listing) social-video attention. Against: FR24 and Flighty own radar; volunteer coverage is patchy; in the air most phones lack internet unless on Wi-Fi. No user request for traffic around their own flight found | **Best chance of being noticed**, because it films well. Only wins with a striking view and short video; most spotter apps stay tiny |
| (c) Flight logbook / passport | For: weak search results (section 2), App in the Air orphaned users (2024), history-loss complaints about Flightview, Flight Tracker+, Flighty; Flighty puts unlimited history in Pro. Against: Passport is free in Flighty; many 2026 copies with 0-12 ratings; the 2024 migration window has passed | **Winnable small niche** only with real import (CSV, Flighty/AITA/myFlightradar24 files, calendar), easy back-entry and export. Manual entry alone will not do it |
| (d) Delay odds that show their working | For: trust complaints about bad data; Flighty and Google already predict. No user request for transparent odds found | **Cannot win.** Trust feature, not an acquisition hook; thinner data than the incumbents. Overclaiming invites bad reviews |
| (e) Family and occasional flyers | For: largest group (flyers average 4.4 trips); occasional-flyer price complaints; family price complaints. Against: they are served free by Wallet, Messages, FlightAware and airline apps, and seldom search for a new app; "no social/sharing" removes the pickup use case | **Cannot win as a target** without sharing. Fine as the tone of the free app |

**Suggested wedge [J]:** "your flight from the window seat" (b) as the hook, plus (c) with import/export as the reason to keep it, with (a) as the trust line. None of the three is proven demand.

## 7. Success odds

**Base rates [F]**
- 17.3% of new subscription apps reach $1k monthly revenue within two years, 4.6% reach $10k; Travel is among the hardest categories ([RevenueCat 2026](https://www.revenuecat.com/state-of-subscription-apps)). These are apps serious enough to integrate billing, so the all-app rate is lower [J].
- 149,497 surviving iOS apps released in 2025: 65.2% have zero ratings, 4.7% reached 50, 1.0% reached 1,000 ([GetAppNiche](https://getappniche.com/answers/how-many-new-apps-get-users), as of 2026-07-09).
- Google Play, about 3.04M listings: 62.7% never passed 1,000 installs ([Testers Community](https://www.testerscommunity.com/research/google-play-statistics)) [S]. iOS share reaching 1,000 downloads: not found.
- Flight apps from my searches released in the last 12 months: 8 of 110 reached 50 ratings (section 1.3; biased towards apps that rank).

**My estimates for Flight Dash, 24 months, no paid ads [J]**, not derived by formula from the above:

| Outcome | No promotion | Sustained promotion (video, communities, updates) and a wedge that lands |
|---|---|---|
| 1,000+ downloads | 10-25% | 40-65% |
| 50+ US ratings | 2-8% | 15-30% |
| $100+/month sustained (needs an IAP) | 2-5% | 8-18% |
| $1k+/month sustained | under 1% | 2-7% |
| $10k+/month | about 0 | under 1% |

Raises the odds: keyless real-flight lookup, Live Activity and widgets (both absent from the v1.0 listing and table stakes; widget folders now appear in the working tree), import, one shareable visual. Lowers them: asking users for a RapidAPI key, alerts that need the app open, launching paid.

## 8. Gaps (not found or not checked)
Search volumes; Flighty current downloads/revenue from a reliable source; Appfigures data; lifetime-unlock conversion benchmark; travel median D35 conversion; Reddit and MacStories criticism; Google's 2026 flight features; EU/UK trademarks; adsbdb terms; live AeroDataBox terms; App Store's own ranking order.
