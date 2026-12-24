# DRAFT: App Review notes with live updates

> Not in force. Today's notes are in [docs/store/review-notes.md](../../store/review-notes.md). For the first version with live updates,
> replace the three blocks named here and leave the rest.

## New block, after IN-APP PURCHASE

```text
NEW: LIVE UPDATES
For a flight someone chooses to follow live, a small service we run adds gates, delays, cancellations and baggage belts, and sends alerts while the app is closed. Everything the app did before works without it and stays free.
To see it: add a flight that leaves within two days (tap +, enter the number and date), open it, and tap Follow Live on the Live updates card. The first two flights are free and need no purchase or sign-in. The third shows the subscription screen, which is also in Settings > Flight Dash Live.
Sample flights can't be followed live, because they are made up.

SUBSCRIPTION
Flight Dash Live (com.personal.flightdeck.live.yearly), one year, auto-renewing, no introductory offer. It follows every upcoming flight live. The screen shows the price and period, what is included and its limits, what happens to followed flights when it ends, Restore Purchase, Manage or Cancel, and privacy and terms links. It is separate from Flight Dash Plus, which is unchanged. If the service is down or full, the screen says so and doesn't offer the purchase.
```

## In DATA AND PRIVACY, replace "No analytics" and what follows with

```text
Only for live updates and for flight numbers that aren't in the built-in timetable, the app also talks to our own service. It gets the flight number, date and airports, a random number for this copy of the app, and the push address. It gets no name, email, location, seat or notes. A flight is deleted there two days after it lands, and Settings > Live updates > Delete My Live Data deletes everything at once. We use Apple's DeviceCheck to count the two free flights. No analytics, ads, tracking or third-party SDK. The app does not ask for location. App Privacy: Identifiers, Purchases and Other Data, linked, for app functionality only.
```

## Replace BACKGROUND with

```text
Timed alerts are local notifications scheduled on the device. For flights followed live, changes arrive as push notifications. The remote-notification background mode lets such an alert also refresh the widget and the Live Activity. Background App Refresh updates other flights' times near departure.
```

The whole text has to stay under 4,000 bytes; check with `python scripts/check_listing.py` after pasting it into the current file.

## For the reviewer to be able to test it

- The service has to be on, with room in the month's limit: a reviewer uses up to 3 follows, and App Review may try more than once.
- Reviewers buy in the sandbox. Set `ALLOW_SANDBOX_PURCHASES = "1"` on the server while the version is in review, then take it out.
