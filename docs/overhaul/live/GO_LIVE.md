# Switching live flight data on

Everything is built and has only run on a Mac. Nothing is online, bought, or set up in any account.

**Can it start at $0? Yes, as a trial.** FlightByte's free plan follows 3 flights a month, and Cloudflare and the Apple keys cost
nothing. That is enough for you, not for testers: everyone who installs the app has 2 free live flights.
**The first paid step is one $20 pack from FlightByte**, 200 flights, good for 12 months, no subscription. It is needed before a
build with live data goes to TestFlight testers or to App Review.

| Step | Who | Time | Cost |
|---|---|---|---|
| 1. Cloudflare account | you | 5 min | $0 |
| 2. Push and a key at Apple | you | 10 min | $0 |
| 3. Server online | you, 2 commands | 5 min, and a check 15 min later | $0 |
| 4. FlightByte's safety cap, and paid calls on | you | 3 min | $0 |
| 5. A real flight on your own iPhone | Claude makes the build | a travel day, anyone's | $0 |
| 6. The subscription in App Store Connect | you | 15 min | $0; Apple keeps 15% of sales in the Small Business Program, else 30% |
| 7. The $20 pack | you | 3 min | **$20 once** |
| 8. Privacy page, App Privacy, store text | texts are ready | 15 min | $0 |

Steps 1 to 5 are the trial. Steps 6 to 8 come before anyone else gets it.

## 1. Cloudflare (5 min)

1. Sign up at https://dash.cloudflare.com/sign-up and turn on two-step sign-in. The free plan is enough.
2. Open **Workers & Pages** once. It asks for a name for your addresses. Pick something neutral, such as `flightdash`: it becomes part
   of the server's address, which anyone with the app can find out.

## 2. Apple (10 min)

At https://developer.apple.com/account, under Certificates, Identifiers & Profiles:

1. **Identifiers** → `com.personal.flightdeck` → tick **Push Notifications** → Save.
2. **Keys** → **+**. Name it `Flight Dash Live`. Tick **Apple Push Notifications service (APNs)**, for Sandbox & Production, and
   **DeviceCheck**. Register and download the `.p8` file. Apple lets you download it once; leave its name as it is, and keep a copy
   somewhere safe that isn't this repo.

Why DeviceCheck and not App Attest: the two free flights have to stay used after the app is deleted and installed again. Apple keeps
DeviceCheck's two bits per iPhone; an App Attest key is gone with the app. The bits are shared by all apps of this developer account, so no
other app may use them.

## 3. Server online (5 min)

In Terminal, in this repo's `server` folder. The first command opens the browser to sign in:

```bash
npx wrangler@4.177.0 login
```
```bash
node deploy.js up --apple-key ~/Downloads/AuthKey_XXXXXXXXXX.p8
```

It makes the database, puts the server online, hands over the keys, and checks everything. The FlightByte key is read from
`~/.secrets/flightbyte/api_key`. No key is shown or written down anywhere. Paid calls are off. If a line says WRONG, it says what; the
command can be run again at any time.

About 15 minutes later, when Cloudflare has started the timer:

```bash
node deploy.js check
```

Every line should say `ok`.

## 4. FlightByte (3 min)

1. In its dashboard, on the Plan page, set the cap for extra flights to $0. The server has its own limits, but this one holds even if the server
   is wrong.
2. Switch paid calls on:

   ```bash
   node deploy.js paid on --plan free
   ```

**To stop all spending, at any time:** `node deploy.js paid off`. Within a minute the app is back to what it does without the server, for
everyone, without an update.

Read FlightByte's terms once before you pay. They allow showing the data in a paid app and forbid passing it on as a feed. They don't
say how long an answer may be kept; the server keeps a flight until two days after it lands.

## 5. A real flight (a travel day)

Give Claude the address that step 3 printed. One command puts it into the app, together with the push setting and the privacy manifest:

```bash
python3 scripts/switch_live_on.py https://flightdash-live.YOUR-NAME.workers.dev
```

Commit the three files it changes, on a branch and not on `main`: a push to `main` goes to all testers. Codemagic makes new signing files by
itself; if it says a profile doesn't have push, delete the old App Store profile at Apple and build again.

Run that build from Xcode on your own iPhone and follow one flight that leaves today. It has to show a gate, and an alert has to arrive with the
app closed. Only this can prove what has never been tried for real:

- Following a flight at FlightByte, and its messages. Built from its documentation, tested with made-up messages.
- Apple's count of free flights, and Apple's push service. The check in step 3 proves that both take the key.
- The server on Cloudflare instead of on a Mac.

## 6. The subscription (15 min)

App Store Connect → Flight Dash → **Subscriptions**. The Paid Apps agreement must be active, as for Plus.

| Field | Paste |
|---|---|
| Group reference name, and its display name in English (US) | `Flight Dash Live` |
| Reference name | `Flight Dash Live Yearly` |
| Product ID | `com.personal.flightdeck.live.yearly` |
| Duration | 1 year |
| Price | $19.99 (US), other countries automatic |
| Family Sharing | Off. It can never be switched off again, and every flight followed costs money |
| Display name | `Flight Dash Live` |
| Description | `Live gates, delays and belts` |
| Introductory offer | none; the two free flights are the trial |
| Billing Grace Period | off, as it is by default: the server goes by the date on the purchase |
| Review screenshot | `docs/overhaul/live/pictures/subscription.png` |

Then App Information → **App Store Server Notifications**: put `https://YOUR-ADDRESS/v1/webhooks/apple` in both the Production and the Sandbox
field, version 2. This is how the server hears of a refund on the same day.

Purchases in TestFlight are free for testers but follow real flights. They count towards the same limits.

## 7. The pack (3 min)

Buy the $20 pack on FlightByte's Plan page, then:

```bash
node deploy.js paid on --plan pack
```

This allows 100 flights a month for everyone together. When a month is full, nobody is charged and nothing breaks: new flights are
turned away, free flights aren't used up, the subscription isn't offered, and followed flights go on.

| When | What to do | Command |
|---|---|---|
| Fewer than about 100 flights a month | $20 packs | `--plan pack` |
| 100 people join in one month | Starter, $19, for that month | `--plan starter` |
| 1,000 people join in one month | Growth, $49, for that month | `--plan growth` |
| About 50 subscribers, few new people | Hobby, $9 a month | `--plan hobby` |

## 8. Texts (15 min)

- [privacy-policy-draft.md](privacy-policy-draft.md) → the public privacy page, **before** the version is submitted.
- [app-privacy-draft.md](app-privacy-draft.md) → App Store Connect → App Privacy → Publish. Only you can state this.
- [review-notes-draft.md](review-notes-draft.md) and [store-text-draft.md](store-text-draft.md) → the version's page.

## What it costs

FlightByte charges once per flight followed, however many people follow it. Assumed: everyone who installs the app uses both free flights in the
same month, which is the most it can be; 5 in 100 subscribe; a subscriber takes 2 flights a month; nobody shares a flight.

| People | Flights in the month they join | FlightByte that month | Flights a month after that | FlightByte after that | Subscribers bring in, a month |
|---|---|---|---|---|---|
| 10 | 21 (20 of them free tries) | one $20 pack, which lasts the year | 1 | $0, in the free plan | about $0.70 |
| 100 | 210 (200 free tries) | $19, Starter | 10 | about $2, one $20 pack a year | about $7 |
| 1,000 | 2,100 (2,000 free tries) | $52, Growth and 100 extra flights | 100 | $9, Hobby | about $71 |

- **The free tries are nearly all of it, once per person:** 10 cents a flight from a pack, 2 to 3 cents on Starter or Growth. That is at most 20
  cents for each person who joins.
- Income is $19.99 less Apple's 15%, spread over 12 months: $1.42 a month per subscriber.
- For 1,000 people joining in one month, extra flights have to be allowed at FlightByte: $3 as the cap, and `FOLLOWS_PER_MONTH` in
  `deploy.js` raised to match. Without that, the last 100 flights wait for the next month.
- Cloudflare stays at $0. Its free plan takes 100,000 requests and 100,000 database writes a day; 1,000 people make a few thousand. If it is ever
  too small, the paid plan is $5 a month.

Prices read on 2026-12-23. Free: 3 flights a month. Packs: 200 flights $20, 600 for $55, 2,000 for $180, good for 12 months. Hobby $9 with 100
flights, Starter $19 with 1,000, Growth $49 with 2,000; extra flights 8, 5 and 3 cents.
