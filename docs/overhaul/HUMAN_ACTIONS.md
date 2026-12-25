# What only the owner can do

Ordered. Steps 1 to 3 come **before** merging, because a merge to `main` uploads a TestFlight build.
Times are for a person doing it by hand. Everything to paste for the App Store is on one page: [SUBMIT.md](SUBMIT.md).

## Before merging

**1. Register the widget's App ID (5 min).** Probably done: a build with the widget was uploaded from the Mac on
2026-12-22. The build now contains a widget, and signing fails without it.
Apple Developer → Certificates, Identifiers & Profiles → Identifiers → + → App IDs → App.
- Description: `Flight Dash Widgets`
- Bundle ID (Explicit): `com.personal.flightdeck.widgets`
- Capabilities: none to tick. Keychain sharing needs no switch there.

**2. Check how Codemagic signs (5 min).** Codemagic → the app → Code signing identities. If it uses automatic
signing with the App Store Connect key, nothing more is needed. If profiles are uploaded by hand, add an App
Store profile for `com.personal.flightdeck.widgets`.

**3. Try the branch on a real iPhone (20 min).** The simulator has no camera and can't show these properly:
scan a boarding pass; add the widget; start a Live Activity; follow a real US flight on the day; send a test
alert and tap it; press and hold a flight card and check that its menu opens at once.

## To sell Plus

**4. Agreements, tax and bank (20 min, then up to a few days at Apple).** App Store Connect → Business. The
Paid Apps agreement must be Active, or the product never loads.

**5. Join the Small Business Program (5 min).** Lowers Apple's share from 30% to 15%:
https://developer.apple.com/app-store/small-business-program/

**6. Create the product (10 min).** App Store Connect → the app → In-App Purchases → +

| Field | Paste |
|---|---|
| Type | Non-Consumable |
| Reference Name | `Flight Dash Plus` |
| Product ID | `com.personal.flightdeck.plus` |
| Price | $14.99 (US), other countries automatic |
| Family Sharing | On. This can't be switched off later |
| Display Name | `Flight Dash Plus` |
| Description | `Compare flights and see your backups` |
| Review screenshot | `docs/store/purchase-screen.png` |

Attach it to version 1.0 before submitting: a first purchase has to go in with a version.

## To publish

**7. Update the public support and privacy pages (10 min).** They live in the companion pages repo. Paste the
new text from `docs/store/support.md` and `docs/privacy-policy.md`. Do this before submitting: on 2026-12-22 the
pages online still said that the app never asks for the camera, which is no longer true.

**8. Say whether you are a trader in the EU (10 min).** App Store Connect → Business → Compliance. A trader's
address, phone and email are shown on the EU product page. Apple takes apps without an answer off the EU App
Store. The other way out is to leave the EU countries out of Availability.

**9. Fill in the store page and submit (35 min).** Follow [SUBMIT.md](SUBMIT.md) from top to bottom.

## Worth doing, not blocking

**10. Ask adsb.lol about use in a paid app (5 min).** Their licence allows it with credit, which the app gives.
They plan to require keys one day, so it is worth being known to them. To `info@adsb.lol`:

> I make Flight Dash, an iPhone flight tracker with one optional purchase. The app asks your API for the
> position of the user's own flight and nearby aircraft, directly from the phone, with ODbL credit in the app.
> Is that fine with you, and how should I prepare for API keys?

**11. Decide about live gates and cancellations (15 min to read).** `docs/live-service.md` has the design and
the cost: $19 a month plus about $0.025 per typical user. Needs an AeroDataBox account and hosting.

**12. Trademark check (15 min, or a lawyer).** Searches found no flight app or US mark called "Flight Dash",
but that is not legal clearance.
