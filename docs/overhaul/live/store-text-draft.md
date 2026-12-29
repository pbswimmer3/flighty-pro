# DRAFT: store text with live updates

> Not in force. Today's text is in [docs/store/listing.md](../../store/listing.md). It says "no subscription" in four places, and
> that stops being true. Nothing here may be used before live updates are really on. Then these blocks replace the ones of the same name
> there and in `docs/overhaul/SUBMIT.md`. Lengths: `python3 scripts/check_listing.py docs/overhaul/live/store-text-draft.md`.

The subtitle, name and keywords stay. The spare subtitle "No account. No subscription." can no longer be used.

### Promotional text (170)
```text
Your flight on a live map, how often it runs late, and a logbook that is yours to keep. New: live gates, delays and belts. Your first two flights are free. No account.
```

Count: **167 / 170 characters**

### Description (4000)
```text
Add your flight and it's ready. No account and no setup, and your list of flights stays on this iPhone.

ADD A FLIGHT YOUR WAY
• Search by flight number. The timetable of the larger US airlines is built in.
• Scan a boarding pass, or use a photo, a Wallet pass, your calendar, a confirmation email or a PDF.
• Or type it in, for any airline anywhere. You check everything before it's added.

YOUR FLIGHT, LIVE
• A countdown to the next step, from check-in to bags.
• On the day, takeoff, position and landing time come from the signal the aircraft itself broadcasts.
• Widgets for the Home Screen and Lock Screen, and a Live Activity you can start before you leave.
• Check-in, boarding, gate-close, departure, landing and baggage alerts that arrive with the app closed.
• Every time is shown in the airport's own time zone.

GATES, DELAYS AND BELTS (NEW)
• Follow a flight live: its gate, new times, a cancellation and the baggage belt, with alerts even with the app closed.
• Your first two live flights are free. After that, Flight Dash Live covers up to 10 a month for one yearly price.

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
Plus adds two tools for flights within the US:
• Compare the regular nonstop flights on a US route by how often each arrived on time and how often it was cancelled. Your first three routes are free.
• See your backups: the later flights on your route, ready if yours goes wrong.
Plus is a single purchase and works with Family Sharing. Past records are a guide, not a promise.

FLIGHT DASH LIVE (OPTIONAL, YEARLY)
• Up to 10 live flights a month, counted in the month they leave, while the monthly limit everyone shares has room. Others keep usual times.
• $19.99 a year in the US, charged to your Apple Account. It renews each year until you cancel in your App Store subscriptions, at least a day before.
• When it ends, nothing is deleted, and flights in the air or leaving within two days stay live.
Live and Plus are separate. Everything else is free.

GOOD TO KNOW
• Without live updates, Flight Dash can't see gate changes or cancellations. Live data can be late or wrong too, so check the airport's screens.
• iPhone, iOS 17 or later. On-time records and FAA programs cover the US only.
• No ads, no analytics, no tracking, and no location access.

Positions shown on maps are estimates. Flight Dash is not an air-traffic-control tool and must never be used for navigation or separation.

Flight Dash is an independent app. It is not affiliated with, endorsed by or sponsored by any airline, airport or data provider. Airport status comes from the FAA, weather from NOAA, on-time records from the US Bureau of Transportation Statistics, live aircraft positions from the adsb.lol community network, and live flight data from FlightByte and, for airports in Norway, Avinor.

Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
```

Count: **3998 / 4000 characters**

### What's New (4000)
```text
Live updates. Follow a flight live and Flight Dash tells you about its gate, delays, a cancellation and the baggage belt, also with the app closed. Your first two flights are free. After that there is one yearly subscription for up to 10 live flights a month.

Everything that was free stays free, and Flight Dash Plus is unchanged.

You can now also search for flights outside the US by number.
```

Count: **395 / 4000 characters**

## TestFlight

In the Beta App Description, "What the app can't see: gate changes and cancellations" becomes: `Live updates are new: your first two flights are free. Buying the
subscription in TestFlight costs nothing.` In What to Test, add: `Follow a flight live that leaves today. Tell us if a gate, a time or an alert was wrong or late.`

## Pictures

The six current pictures stay right. One new one is worth making once the service is real: a flight page with a gate and a live alert.
