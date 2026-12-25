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
| 6. The subscription in App Store Connect | you | 15 min | $0; Apple keeps 15% of sales in the Small Business Program, else 30% in each subscriber's first year |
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

**To stop all spending, at any time, from any folder or Mac:** `node deploy.js paid off`. It asks the server afterwards, and says "PAID CALLS
ARE NOT SWITCHED OFF" if they aren't. Within a minute the app is back to what it does without the server, for everyone, without an update.
Putting a new version online never switches them on. If the command itself can't get through: in Cloudflare's dashboard, D1 →
`flightdash-live` → Console, run `UPDATE switches SET value = 'off' WHERE name = 'paid'`.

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

### With the app closed, on a real iPhone

A Mac's Simulator can't prove this part. You need the Flight Dash widget on the Home Screen, alerts on, and a flight followed live whose
gate or time is still likely to change, so a few hours before it leaves. Any flight of the day from a busy airport will do.

1. Restart the iPhone, unlock it once, and don't open Flight Dash. Now the app is really closed. (Don't swipe it away in the app switcher:
   iOS never starts an app again that was swiped away.)
2. Wait for an alert about a new gate or a new time. **Don't tap it.** Look at the widget a minute later: it has to show the new gate or time.
   That proves that iOS started the app and that the app asked the server.
3. Still without opening it, switch on Airplane Mode, then open Flight Dash. The flight's page has to show the new gate or time already. The
   planned alerts, such as "should be boarding", are written anew in the same moment as the widget, so one for a cancelled flight goes too.
4. If a time moved: "should be boarding" has to come for the new time, and not for the old one.
5. If the alert comes but the widget stays old, tell Claude. Until it is mended, a cancelled flight could still say "should be boarding".

If nothing changes that day, follow two or three other flights. A cancelled one is the best test there is.

### To confirm on the first day

Do these on FlightByte's free plan with the cap for extra flights at $0. Then the worst that can happen is that one of the month's 3 flights is
used up. All of it together takes two flights.

| What nobody knows yet | How to find out safely | If it's not as hoped |
|---|---|---|
| Is a repeated request charged twice? FlightByte's documentation says the same key returns the same follow, but not what that costs | After the flight above, look at the number of flights used on its Plan page. Let Claude send the same request once more with the same key, and look again. It has to say 1 both times | Tell Claude before step 7. The server already looks a flight up in FlightByte's list before it asks again, so this could only happen when that list is wrong |
| Does a pack renew by itself? The price page calls it a one-time payment | Before you buy: the payment page must not mention a next payment. Afterwards: its billing page must not show one | Cancel there. The server never buys anything |
| Are the prices still the ones below? | Compare the price page with the last paragraph of this page, on the day you buy | A plan with fewer flights: lower its numbers under `PLANS` in `server/deploy.js`, then `paid on` again |
| Does the off switch work out there? | `node deploy.js paid off`, then try to follow a flight: the app has to say that it can't be started right now. Then `paid on --plan free` | Switch it off in Cloudflare's dashboard, as in step 4, and tell Claude |
| Do free flights stay used after the app is deleted? | Follow two flights, delete the app, install it again, try a third. The app has to offer the subscription | Don't let testers in. Each new install could cost 20 cents |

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

This allows 100 flights a month for everyone together, so **a pack lasts about two months at full use**, and up to 12 with less.

**When everyone's month is used up**, nothing is charged and nothing breaks. Flights that are already live go on. New ones aren't followed live,
**also not for people who have subscribed**: the app says that live updates are full for this month and goes on with the free data. Free flights
aren't used up by trying, and the subscription isn't for sale while it lasts. It ends when the next month begins, or at once when you
buy a larger plan and switch to it. `node deploy.js check` shows how many of the month's flights are used; look when it has been a busy week.
Ten subscribers who use all their 10 flights fill a month of 100. The subscription page says all this before anyone buys.

**Keeping room for the people who pay.** The server doesn't keep any back for them, so it is up to the size of the plan:

- **Rule of thumb:** 10 flights for each subscriber, and 2 for each person who joins that month. A pack's 100 a month is enough for 5 subscribers and
  25 new people.
- Look with `node deploy.js check` once a week, and on the day anything about the app is posted. When 70% are used and a week or more is left,
  take the next plan and switch to it. That gives everyone room at once.
- New people use most of it, with their free flights. Before a busy month, such as a launch, start with the larger plan.
- If there can't be a larger plan, take the subscription off sale: App Store Connect → Subscriptions → Flight Dash Live Yearly → Availability. The
  people who have it keep it, and nobody new pays for flights that aren't there.
- Not built, but small: free flights could stop at, say, 80% of the month, so that the rest is left for subscribers. Ask Claude for it when there
  are the first 5 subscribers.

| When | What to do | Command |
|---|---|---|
| Fewer than about 100 flights a month | $20 packs | `--plan pack` |
| 100 people join in one month | Starter, $19, for that month | `--plan starter` |
| 1,000 people join in one month | Growth, $49, for that month | `--plan growth` |
| About 50 subscribers, few new people | Hobby, $9 a month | `--plan hobby` |

A monthly plan's count starts on the day you first switch it on. If you go back to a plan that is still running, add the day you bought it, such
as `--plan hobby --day 12`.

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
- Income is $19.99 less Apple's share, spread over 12 months: $1.42 a month per subscriber at 15%, $1.17 at 30%. Apple takes 30% in a
  subscriber's first year and 15% after that. In the Small Business Program it takes 15% from the first day; you have to apply for it at
  https://developer.apple.com/app-store/small-business-program/. **Do that before the subscription is on sale.** Taxes come off as well.
- The server stops a little short of each monthly plan, at 95, 950 or 1,900 flights, so a count that is off by a few costs nothing. The
  numbers are `follows` under `PLANS` in `server/deploy.js`; `paid on` puts a changed one to work.
- For 1,000 people joining in one month, extra flights have to be allowed at FlightByte: $3 as the cap, and `follows` for `growth` raised from
  1,900 to 2,100. Without that, the last 200 flights wait for the next month.
- If every subscriber used all 10 flights every month: $0.50 a month with 10 people, $5 with 100, $19 with 1,000. Still less than they bring in.
- Cloudflare stays at $0. Its free plan takes 100,000 requests and 100,000 database writes a day; 1,000 people make a few thousand. If it is ever
  too small, the paid plan is $5 a month.

### If someone floods the server

Two addresses answer anyone, without a pass: `/v1/health` and `/v1/service`. They give nothing away and never ask FlightByte, so a flood
**can't cost money**. But every request counts towards the 100,000 a day, also one that is refused, so a limit inside the server wouldn't help:
Cloudflare counts it before the server sees it. At one request a second for a day it is nearly used up.

- **What happens then:** until midnight UTC (4 or 5 in the afternoon in California) Cloudflare turns everyone away, FlightByte's messages too. The app
  says that the live service can't be reached and goes on with the free data. No live alerts come. Follows and subscriptions stay as they are.
- **How you notice:** `node deploy.js check` fails, and Workers & Pages → `flightdash-live` shows the number of requests.
- **What to do:** the $5 plan has 10 million requests a month and works at once. If it goes on, put the server on a domain of its own at Cloudflare:
  there, one free rule can turn away an address that asks too often. The workers.dev address has to be switched off then. Not needed to begin with.

### The monthly limit

A subscription covers **10 live flights a month**, counted in the month they leave. Later ones stay in the list with the free data, and the app
says from which date there are more.

- **The most one subscriber can cost:** 10 flights a month, $1 at a pack's 10 cents a flight. A year bought late in a month, such as on
  31 January, touches 14 calendar months, so 140 flights, $14. It brings in $16.99 if Apple takes 15%, and $13.99 if it takes 30%: then that
  one subscriber costs a cent more than they pay. After a refund the money for the flights is gone, up to $1 for each month they had it.
- **Without the limit** one subscriber could follow 10 a day: everyone's 100 would be gone in 10 days.
- **To change it**, decide it together with the price, before the subscription is on sale. Set `FLIGHTS_PER_BUYER` in `server/wrangler.toml`, run
  `node --test test/texts.test.js` in `server`, change every place it names, then `node deploy.js up`. The app shows the server's number
  within one opening, without an update. After people have bought it, only raise it: they paid for 10.

Prices read on 2026-12-23. Free: 3 flights a month. Packs: 200 flights $20, 600 for $55, 2,000 for $180, good for 12 months. Hobby $9 with 100
flights, Starter $19 with 1,000, Growth $49 with 2,000; extra flights 8, 5 and 3 cents.
