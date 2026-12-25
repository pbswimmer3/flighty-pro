# DRAFT: Flight Dash Privacy Policy with live updates

> Not in force. The current text is [docs/privacy-policy.md](../../privacy-policy.md). This one replaces it on the day the first
> version with live updates is released, and has to be online before that version is submitted.

Effective date: OWNER: the day the first version with live updates is released

Flight Dash is a flight tracker for iPhone. It has no account, no ads and no analytics, and it does not track you. Most of it works on your iPhone alone. If you use live updates, the flights concerned are sent to a small service the developer runs. This page says exactly what and for how long.

## What stays on your device

- Your list of flights, your logbook and delay history, with seats and notes.
- What it reads from a boarding pass, photo, file, calendar or pasted text. Only the flight is kept, never your name or booking code.
- Your settings, favourite airports and alert choices.
- An AeroDataBox key, if you added one in an earlier version. It is stored in this iPhone's Keychain.

To delete it, use Settings, then Remove All Flights (and Clear Punctuality History), or delete the app.

## Live updates: what is sent to our service

This happens only when you follow a flight live, or search for a flight number that isn't in the app's built-in timetable. With a subscription, the flights ahead in your list are followed without a tap. Once you have followed a flight, the app also asks for the real times of flights you found by number before those were known.

Before that, nothing about you is sent. The page about the subscription asks our service only whether it takes on new flights and how many a subscription includes.

| What | Why | Kept for |
| --- | --- | --- |
| The flight number, date and airports, and a random number the app gives that flight | To find the flight and tell you about changes | Until two days after it lands, also if you stop following it earlier, so that following it again isn't counted twice. A number you only looked up: up to two days after |
| A random number for this copy of the app | So one person's flights and limits can be told from another's. It says nothing about who you are | Until you delete it, or 400 days without use |
| A token from Apple that proves this is a real iPhone | To count your two free live flights, also after a reinstall. Apple keeps that count for this iPhone | The token isn't kept. A copy of the count, 0 to 2, is kept with the random number |
| If you subscribe: Apple's signed receipt for the subscription | To check that it is running | The receipt isn't kept. For each yearly payment we keep the end date, a refund if there was one, and scrambled forms of Apple's numbers for the subscription and the payment, up to 400 days after it ends |
| If you subscribe: how many live flights and look-ups you used in each month | A subscription covers a number of each | Up to 5 days after that month is over |
| How many requests the app made, flights you looked up and flights you followed on a day | To keep one person from using up everybody's share | Up to 3 days |
| If alerts are on: the address Apple gives this app for sending alerts, which kinds you want, and whether you use 24-hour time | To send alerts while the app is closed | Until you turn alerts off, stop following flights, or delete it |

Your name, email address, seat, notes, location and the rest of your flights are never sent.

Like any web service, ours sees your IP address while it answers. The address itself is not written down by us. Without a subscription, look-ups are also counted for the internet connection they come from, so that nobody can use up everybody's share: under a scrambled form of the address that is a different one every day, not connected to you or your flights, and deleted within 3 days. The service runs at Cloudflare, which handles the traffic for us.

Our service gets flight information from FlightByte and, for airports in Norway, from Avinor. They receive flight numbers and dates from our service, not from your iPhone, and nothing that tells them who asked.

**To delete it:** Settings, Live updates, Delete My Live Data. Our service forgets it at once and doesn't use it again. If you subscribed, three things stay for the times given above, under the subscription's scrambled number: the payments' end dates, so that a refunded purchase can't be used again; how many live flights and look-ups the subscription has used in a month; and its requests and follows of the last days, as numbers. None of them says which flights they were or which iPhone it was. If you use the subscription on another iPhone too, delete it there as well. Deleting the app alone doesn't do this, but flights are still removed two days after they land.

**One copy lasts a little longer.** Cloudflare keeps an automatic history of the database, so that it can be put back after a fault. We can't switch that off or delete single entries from it. Everything deleted above, by you or after its time, is therefore gone from Cloudflare's history up to 30 days later. We use that history only to repair the service, never to look anything up.

## Who else the app talks to

The app contacts these directly from your device. They see your IP address and the request itself, under their own privacy policies.

- FAA National Airspace System Status (nasstatus.faa.gov): airport delay status.
- NOAA Aviation Weather Center (aviationweather.gov): airport weather, sent an airport code.
- adsb.lol: live aircraft positions, sent a flight callsign, or an area around an airport or around your flight.
- vrs-standing-data.adsb.lol: route lookup, sent a flight callsign.
- Apple Maps (MapKit): the map tiles, under Apple's privacy policy.
- AeroDataBox via RapidAPI: only if you added your own key in an earlier version and left it on.

## Purchases

Flight Dash Plus and Flight Dash Live are bought through Apple. The developer receives sales totals from Apple, not your name or payment details.

## Notifications

Timed alerts are scheduled on your device. For flights you follow live, changes are sent by our service through Apple's push service, which passes on the text of the alert: a flight number and what changed.

## Location, tracking and children

The app does not ask for your location or contacts. It asks for the camera only to scan a boarding pass, and for your calendar only when you tap Find in Calendar. It sees only the photos you pick. It does not track you across other apps or sites. It is not directed at children.

## Changes

If this policy changes, the effective date above will change with it.

## Contact

Questions or requests: open an issue at https://github.com/pbswimmer3/flight-dash/issues
