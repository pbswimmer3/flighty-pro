# Turning live updates on: what only the owner can do

Everything is built and has only ever run on a Mac. No account, key, product or capability was created, and
nothing was bought. Build 10 can go to the App Store as it is; this ships later, as an update.

Do these in order. Nothing costs money before step 4.

| # | What | Cost |
|---|---|---|
| 1 | Cloudflare account and the server | $0. $5 a month if the free tier turns out too small |
| 2 | Two Apple keys and the Push capability | $0, part of the developer membership |
| 3 | The subscription in App Store Connect | $0. Apple keeps 15% of each sale with the Small Business Program, else 30% |
| 4 | A FlightByte plan | $0 for the first try, then $9, $19 or $49 a month (see "What it costs") |
| 5 | A trial with your own flights | up to 3 follows on the free plan |
| 6 | New privacy page, App Privacy answers, review notes | $0 |
| 7 | Set the address and send the update | $0 |

## 1. Cloudflare (20 min)

1. Create a free account at https://dash.cloudflare.com/sign-up. Turn on two-step sign-in.
2. In a terminal, in this repo's `server` folder. The first command downloads Cloudflare's own tool, the second opens the browser to sign in:

   ```bash
   npm install --global wrangler
   ```
   ```bash
   wrangler login
   ```
   ```bash
   wrangler d1 create flightdash-live
   ```
3. The last command prints a `database_id`. Put it in `server/wrangler.toml` in place of `set-by-the-owner`. It isn't secret.
4. Create the tables:

   ```bash
   wrangler d1 migrations apply flightdash-live --remote
   ```
5. Set the two secrets that are only random text. Each command asks for a value; paste the output of `openssl rand -hex 32`, a new one each time:

   ```bash
   wrangler secret put SESSION_SECRET
   ```
   ```bash
   wrangler secret put FLIGHTBYTE_WEBHOOK_SECRET
   ```
6. Put it online. `PAID_CALLS` is `off` in `wrangler.toml`, so it can't spend anything yet:

   ```bash
   wrangler deploy
   ```
7. It prints an address ending in `workers.dev`. Put it in `wrangler.toml` as `PUBLIC_URL`, with `https://` and without a slash at the end, and run `wrangler deploy` again. Open `<address>/v1/health`: it should say `{"ok":true}`.

If it says "exceeded CPU limit" under Workers → flightdash-live → Metrics, switch the account to Workers Paid, $5 a month.

## 2. Apple (15 min)

https://developer.apple.com/account → Certificates, Identifiers & Profiles.

1. **Identifiers** → `com.personal.flightdeck` → tick **Push Notifications** → Save.
2. **Keys** → **+**. Name `Flight Dash Live`. Tick **Apple Push Notifications service (APNs)** (environment: Sandbox & Production) and **DeviceCheck**. Register, then download the `.p8` file. It can be downloaded once.
3. Give the server the key. One key serves for both:

   ```bash
   wrangler secret put APPLE_TEAM_ID
   ```
   ```bash
   wrangler secret put DEVICECHECK_KEY_ID
   ```
   ```bash
   wrangler secret put DEVICECHECK_KEY < ~/Downloads/AuthKey_XXXXXXXXXX.p8
   ```
   ```bash
   wrangler secret put APNS_KEY_ID
   ```
   ```bash
   wrangler secret put APNS_KEY < ~/Downloads/AuthKey_XXXXXXXXXX.p8
   ```
   The team ID is at the top right of the developer site. The key ID is the ten characters in the file's name. Keep the file somewhere safe and never in this repo.
4. In Xcode → target FlightDeck → Build Settings → **Code Signing Entitlements**, change `Config/FlightDeck.entitlements` to `Config/FlightDeck-Live.entitlements`. Do it after point 1: signing fails without the capability.

DeviceCheck keeps two bits per iPhone for all of a developer's apps together. No other app of this account may use them.

## 3. The subscription (15 min)

App Store Connect → Flight Dash → Monetization → **Subscriptions**. The Paid Apps agreement must be active, as for Plus.

| Field | Paste |
|---|---|
| Group reference name | `Flight Dash Live` |
| Group display name (English, US) | `Flight Dash Live` |
| Reference name | `Flight Dash Live Yearly` |
| Product ID | `com.personal.flightdeck.live.yearly` |
| Duration | 1 year |
| Price | $19.99 (US), other countries automatic |
| Family Sharing | Off. Sharing can't be switched off once it is on, and every person followed costs money |
| Display name | `Flight Dash Live` |
| Description | `Live gates, delays and belts` |
| Introductory offer | none; the two free flights are the trial |
| Review screenshot | `docs/overhaul/live/pictures/subscription.png` |

Then App Information → **App Store Server Notifications** → Production URL: `<address>/v1/webhooks/apple`, version 2. Leave the
Sandbox URL empty. This is how the server hears of refunds on the same day.

## 4. FlightByte (10 min)

https://flightbyte.dev. The account and key exist.

1. Give the server the key. Type or paste it when asked:

   ```bash
   wrangler secret put FLIGHTBYTE_KEY
   ```
2. In FlightByte's dashboard, set the **overage cap** to $0 for the first weeks. The server has its own limits too, but this one holds even if the server is wrong.
3. Read their terms once more before paying. They allow showing the data in a paid app and forbid reselling it as a feed. They don't say how long an answer may be kept; the server keeps a flight until two days after it lands. The company is in Istanbul and Turkish law applies.
4. In `wrangler.toml`, set the limits for the plan, then `PAID_CALLS = "on"`, then `wrangler deploy`:

| Plan | Price a month | `FOLLOWS_PER_MONTH` | `LOOKUPS_PER_MONTH` | `LOOKUPS_PER_DAY` |
|---|---|---|---|---|
| Free | $0 | `3` | `100` | `20` |
| Hobby | $9 | `100` | `3800` | `400` |
| Starter | $19 | `1000` | `38000` | `3000` |
| Growth | $49 | `2000` | `76000` | `6000` |

Going past the plan's follows costs extra per flight (8, 5 or 3 cents). It happens only if you raise both `FOLLOWS_PER_MONTH`
here and the overage cap at FlightByte. The table under "What it costs" assumes you do, in the first month.

Set `BUDGET_DAY` to the day of the month the plan renews. **To stop all spending at any time:** set `PAID_CALLS = "off"` and run
`wrangler deploy`. The app goes back to what it does today within minutes, for everyone, without an update.

## 5. Try it (a day of travel, or anyone's)

This needs a build with the address in it (step 7, first part). A build in TestFlight reaches the real testers, so run it from Xcode on
your own iPhone first. On the free plan, follow three real flights. Purchases in such builds are marked as tests; to accept them, run
the server with `ALLOW_SANDBOX_PURCHASES = "1"` for the test, and take it out again before release. What has never been tried for real:

- A real follow and FlightByte's real messages. Everything was built from their documentation, and tested with made-up messages.
- Apple's DeviceCheck and push services.
- The server on Cloudflare itself, instead of on this Mac.

## 6. Words that have to change (30 min)

The drafts are next to this file. None of the current texts was touched.

- [privacy-policy-draft.md](privacy-policy-draft.md) → the public privacy page, **before** the update is submitted.
- [app-privacy-draft.md](app-privacy-draft.md) → App Store Connect → App Privacy, and `PrivacyInfo.xcprivacy`.
- [review-notes-draft.md](review-notes-draft.md) → App Review notes.
- [store-text-draft.md](store-text-draft.md) → subtitle, promotional text, description, What's New.

## 7. Switch it on

Add to `Config/FlightDeck-Info.plist`, with the address from step 1, and build as usual:

```xml
<key>FDLiveServiceURL</key>
<string>https://flightdash-live.example.workers.dev</string>
```

Without this line the app contains the code and shows none of it. One test, `testNoBuildHasAServerAddressYet`, then fails on purpose:
change it to expect the address.

## What it costs

FlightByte charges per flight followed, once, however many people follow it. Assumed: everyone who installs the app uses both free
flights in the same month (the most it can be), 5 in 100 subscribe, and a subscriber takes 2 flights a month.

| People | Followed in the month they all join | FlightByte that month | A month after that | Comes in from subscribers, a month |
|---|---|---|---|---|
| 10 | 21 | $9 (Hobby) | $9, or $0 with no more than 3 flights | $0.70 |
| 100 | 210 | $17.80 (Hobby and 110 extra) | $9 | $7 |
| 1,000 | 2,100 | $52 (Growth and 100 extra) | $9 | $71 |

- The free tries alone are 20, 200 and 2,000 of those flights. For each person who joins, that is about 90 cents at 10 people
  (the smallest plan is mostly unused), 17 cents at 100 and 5 cents at 1,000. It is paid once, in the month they try it.
- Income is $19.99 less Apple's 15%, spread over 12 months: $1.42 a month per subscriber. Seven subscribers pay for the Hobby plan.
- Someone who flies a lot, 8 flights a month, costs about 25 to 70 cents a month, depending on the plan.
- Each follow also needs lookups, about 10 to 15 with the server's hourly check on the day. The plans allow 40 per follow.
- Cloudflare stays free up to 100,000 requests a day. Someone who keeps the app open all day while travelling makes about 150.
- At a full month's limit nothing more is spent: new flights are turned away, free flights aren't used up, and the app says so.

FlightByte's prices were read on 2026-12-23: Hobby $9 with 100 follows, then 8 cents each; Starter $19 with 1,000, then 5 cents;
Growth $49 with 2,000, then 3 cents. There are also packs of 200 flights for $20 that last a year.
