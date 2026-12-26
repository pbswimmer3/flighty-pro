# Switching live flight data on

Everything is built and has only run on a Mac. Nothing is online, bought, or set up in any account.

**Can it start at $0? Yes, as a trial.** FlightByte's free plan follows 3 flights a month, and Cloudflare and the Apple keys cost
nothing. That is enough for you, and the trial in step 5 is written to fit. It isn't enough for testers: everyone who installs the app has
2 free live flights.
**The first paid step is one $20 pack from FlightByte**, 200 flights, good for 12 months, no subscription. It is needed before a
build with live data goes to TestFlight testers or to App Review.

| Step | Who | Time | Cost |
|---|---|---|---|
| 1. Cloudflare account | you | 5 min | $0 |
| 2. Push and a key at Apple | you | 10 min | $0 |
| 3. Server online | you, 2 commands | 5 min, and a check 15 min later | $0 |
| 4. FlightByte's safety cap, and paid calls on | you | 3 min | $0 |
| 5. The trial: 2 real flights on your own iPhone | Claude makes the build | one or two days, anyone's flights | $0 |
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
   is wrong. Only flights that are followed can ever cost more than the plan. Too many look-ups are refused, not billed (its
   [documentation](https://flightbyte.dev/docs/authentication) and terms, read on 2026-12-25).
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

## 5. The trial (one or two days)

Give Claude the address that step 3 printed. One command puts it into the app, together with the push setting and the privacy manifest:

```bash
python3 scripts/switch_live_on.py https://flightdash-live.YOUR-NAME.workers.dev
```

Commit the three files it changes, on a branch and not on `main`: a push to `main` goes to all testers. Codemagic makes new signing files by
itself; if it says a profile doesn't have push, delete the old App Store profile at Apple and build again.

**The alert extension needs signing of its own.** Since the first run of C the app contains a second extension, `com.personal.flightdeck.alerts`.
It needs its own App ID and its own profile, without any capability to tick. Xcode makes both: open the project in Xcode's window, choose the
target `FlightDashAlerts`, then Signing & Capabilities, with the team selected. Do this before a build from the command line or from Codemagic:
Codemagic makes profiles, but no App ID.

Run that build from Xcode on your own iPhone. Only this can prove what has never been tried for real: FlightByte's follows and messages, Apple's
count of free flights and its push service, and the server on Cloudflare instead of on a Mac.

**There are 3 flights to spend at FlightByte this month and 2 on this iPhone, so do it in this order.** It uses 2 of each, and one stays in
reserve. The flights can be anyone's. You need alerts on and the Flight Dash widget on the Home Screen. Your network has 10 look-ups a day and
the free plan 23 a month. That is plenty for this, but not for trying out many foreign flight numbers.

| | Do this | What has to happen | FlightByte's 3 | Your 2 |
|---|---|---|---|---|
| **A** | **The off switch.** Add flight 1: it leaves in 5 to 10 hours from a busy airport, and the airport's site shows **no gate yet**. Run `node deploy.js paid off`, then tap Follow Live | "Live updates can't be started right now" | 0 | 0 |
| **B** | **The first follow.** Run `node deploy.js paid on --plan free` and tap Follow Live again | "On." A few minutes later FlightByte's Plan page shows 1 flight used | 1 | 1 |
| **C** | **With the app closed**, see below | The alert comes, and the widget has the new gate | 1 | 1 |
| **D** | **The second follow.** Take flight 2, chosen like flight 1. If nothing changed on flight 1, do C again with this one | "On." The Plan page shows 2 | 2 | 2 |
| **E** | **Stop and go on.** On flight 2: Stop Live Updates, then Follow Live | It can be followed again, "it doesn't use another one", and the Plan page still shows 2 | 2, at worst 3 | 2 |
| **F** | **Free ones stay used.** When C has worked: delete the app, install it again, add any flight that leaves tomorrow and tap Follow Live. A new install doesn't know yet that they are used | "Your free live flights are used", and then the subscription instead of Follow Live | 2, at worst 3 | 2 |
| **G** | **Never charged twice.** Claude sends the request for flight 2 once more, with the same key | The Plan page still shows 2 | 2, at worst 3 | 2 |

If one of E to G counts a flight too many, stop there and tell Claude.

**Before F, export your flights** (Logbook → the menu at the top → Export CSV) and import the file afterwards: deleting the app deletes them,
with its settings. If you have an iPhone with nothing in Flight Dash that you want to keep, do the whole trial on that one.

### C. With the app closed, on a real iPhone

A Mac's Simulator can't prove this part. A gate nearly always comes, so a flight that has none yet nearly always brings an alert.

1. Restart the iPhone, unlock it once, and don't open Flight Dash. Now the app is really closed. (Don't swipe it away in the app switcher:
   iOS never starts an app again that was swiped away.)
2. Wait for an alert about a gate or a new time. **Don't tap it.** Look at the widget a minute later: it has to show the new gate or time.
3. Still without opening it, switch on Airplane Mode, then open Flight Dash. The flight's page has to show the new gate or time already.
   The app has no connection then, so the news was on the iPhone before: from the extension or, if iOS was quick this time, from the app
   itself. The planned alerts, such as "should be boarding", are written anew in the same moment as the widget, so one for a cancelled
   flight goes too.
4. If a time moved: "should be boarding" has to come for the new time, and not for the old one.

**The first run, on 26 December 2026, failed at 2 and 3.** Two alerts, for a gate and for a delay of two hours, were on the iPhone two seconds
after the server had sent them. The widget and the page in Airplane Mode still had the old time and no gate. The iPhone's own log says why. The
server had also asked iOS to start the app, which is all that could be asked for then. iOS had put that in a queue. Two and a half minutes later,
when the app was opened by hand, it hadn't come to it, and it did so 47 seconds after that. Low Power Mode was off. As soon as the app had a
connection, it brought the page, the widget and all planned alerts in line by itself. So Apple's "content-available" can't be relied on for this.

**What was mended.** The app has an extension, `FlightDashAlerts`, that iOS runs with every alert before showing it, whether or not the app is
open. The server now sends the flight along with the alert. The extension writes the widget and that flight's planned alerts from it, and leaves
the news for the app, which takes it in before it asks the server. The alert is shown unchanged, after 8 seconds at the latest. And an alert now
says "delayed 2h 12m" instead of "delayed 2h 12m late".

**To do C again:** put the server of this version online (`node deploy.js up`), and install a build with the extension. Open the app once with the
flight followed, so that the extension has something to go by. Then steps 1 to 4. An older build goes on as before with the new server.

What only this can show: that iOS runs the extension, that the extension may change the app's planned alerts, and how soon iOS redraws the
widget. The Simulator shows alerts without running the extension. What the extension does is tested there as part of the app, and that an
extension may change the app's planned alerts was seen there with another kind of extension.

### If something isn't as hoped

| | Then |
|---|---|
| A: the flight starts anyway | Switch paid calls off in Cloudflare's dashboard, as in step 4, and tell Claude. That was flight 1 of 3, so go on with C |
| B or D: no gate, although the airport shows one | Tell Claude. The follow or FlightByte's messages were built from its documentation and tested with made-up messages |
| C: the alert comes, the page is right in Airplane Mode, but the widget stays old | Tell Claude. The news arrived, and iOS is making the widget wait: it limits how often one is redrawn |
| C: the alert comes, but widget and page both stay old | Tell Claude. The extension didn't run or had nothing to go by. Until that is mended, a cancelled flight could still say "should be boarding" |
| E or G: the Plan page counts one more | Tell Claude before step 7. The server looks a flight up in FlightByte's list before it asks again, so for G this could only happen when that list is wrong |
| F: the flight starts | Don't let testers in. Each new install could cost 20 cents. Leave out G: that was the third flight |

### What has to wait

FlightByte's third flight can't be followed from this iPhone, because its two free ones are used. On another iPhone it can, if G left it over.
These need that, or next month's 3 flights and the subscription from step 6 (free in a TestFlight build), or the pack:

- C once more, if neither flight changed at all.
- A flight that is really cancelled. It is the best test there is, but nobody can plan one.
- Apple's messages about renewals and refunds, which come only after step 6.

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

Look at three things first. Nobody knows them from the outside:

| Check | If it's not as hoped |
|---|---|
| Steps B to G of the trial are done, and nothing was counted twice | Wait |
| The payment page mentions no next payment. The price page calls a pack a one-time payment. Afterwards, the billing page must not show a next one either | Cancel there. The server never buys anything |
| The price page still says what the last paragraph of this page says, also that a pack includes 40 look-ups for each flight | With fewer flights or look-ups, Claude lowers the numbers under `PLANS` in `server/deploy.js` before `paid on` |

Buy the $20 pack on FlightByte's Plan page, then:

```bash
node deploy.js paid on --plan pack
```

This allows 100 flights a month for everyone together, so **a pack lasts about two months at full use**, and up to 12 with less.

**Look-ups are shared out so that they last as long as the flights.** A pack has 8,000. Each month they go to three places:

| For | A pack | Hobby | Starter | Growth |
|---|---|---|---|---|
| Each flight that is followed. No search can use these up | 25 | 25 | 25 | 25 |
| Searches of people without a subscription, all together | 126 | 933 | 9,333 | 18,666 |
| Searches kept for subscribers, a third of all | 64 | 467 | 4,667 | 9,334 |

- A search is for a flight number that isn't in the phone's own timetable, or for a flight someone starts to follow; the second kind counts as the
  flight's own once it is followed. A number with several legs takes up to 4 look-ups, and counts as that many.
- **One internet address gets 10 look-ups a day without a subscription,** whatever someone does to the app. A hotel or a mobile network can share one.
  The app then says that it is the network, and that another one or tomorrow will do.
- **One subscription gets 30 look-ups a month** (`PER_SUBSCRIBER`). Ten flights take 10 to 20, so there is room for mistakes. At the limit the app
  says that it is the subscription's own, and the day it gets more. So three subscribers together could use up the 64 of a pack, one can't.
- **When the 126 are used up:** one address needs 13 days for that, but someone with bad intent only one day, because a home with IPv6 can have
  hundreds of addresses that look like different homes. Then free flights can't be started and searches find
  only what the phone knows, until next month or a larger plan. Subscribers and all flights that are followed go on.
- When the subscribers' part is gone too, the app says that live updates are full, and the subscription isn't sold.
- An empty pack refuses look-ups; it is never billed for more. `node deploy.js check` shows all of these counts.
- **To change them:** `lookups`, `FOR_SUBSCRIBERS` and `PER_SUBSCRIBER` in `server/deploy.js`, then `paid on` again; a line `SEARCHES_PER_ADDRESS = "20"` under
  `[vars]` in `server/wrangler.toml`, then `node deploy.js up`.

**When everyone's month is used up**, nothing is charged and nothing breaks. Flights that are already live go on. New ones aren't followed live,
**also not for people who have subscribed**: the app says that live updates are full for this month and goes on with the free data. Free flights
aren't used up by trying, and the subscription isn't for sale while it lasts. It ends when the next month begins, or at once when you
buy a larger plan and switch to it. `node deploy.js check` shows how many of the month's flights are used; look when it has been a busy week.
Ten subscribers who use all their 10 flights fill a month of 100. The subscription page says all this before anyone buys.

**Keeping room for the people who pay.** The server keeps a third of the searches for them, but none of the 100 flights, so those are up to the size
of the plan:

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
  too small, the paid plan is $5 a month, and then a flood can cost money: see below.
- What is deleted from the server stays in Cloudflare's own history of the database for 7 days on the free plan, 30 on the paid one. It can't be
  switched off. The privacy draft says so.

### If someone floods the server

Two addresses answer anyone, without a pass: `/v1/health` and `/v1/service`. They give nothing away and never ask FlightByte, so a flood never
costs anything there. But every request counts at Cloudflare, also one that is refused, so a limit inside the server wouldn't help:
Cloudflare counts it before the server sees it.

**On the free plan it can't cost money.** There are 100,000 requests a day; one request a second for a day nearly uses them up.

- **What happens then:** until midnight UTC (4 or 5 in the afternoon in California) Cloudflare turns everyone away, FlightByte's messages too. The app
  says that the live service can't be reached and goes on with the free data. No live alerts come. Follows and subscriptions stay as they are.
- **How you notice:** `node deploy.js check` fails, and Workers & Pages → `flightdash-live` shows the number of requests.

**On the $5 plan it can cost money.** It works at once and includes 10 million requests a month. After that Cloudflare charges $0.30 for each
further million, and $0.02 for each million milliseconds of computing beyond the 30 million included
([prices](https://developers.cloudflare.com/workers/platform/pricing/), read on 2026-12-25). 100 requests a second for a whole month would be
about 260 million: some $75, and a few dollars more for computing.

- **On the day you take that plan,** set a Workers spending limit in Cloudflare's dashboard, such as $5. When it is reached, Cloudflare stops
  the server, and every other Worker in the account, and the app goes on with the free data. The limit doesn't include the $5 for the plan.
- If it goes on, put the server on a domain of its own at Cloudflare: there, one free rule can turn away an address that asks too often. The
  workers.dev address has to be switched off then. Not needed to begin with.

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

Prices read on 2026-12-23. Free: 3 flights and 120 look-ups a month. Packs: 200 flights $20, 600 for $55, 2,000 for $180, with 40 look-ups for
each flight, good for 12 months. Hobby $9 with 100 flights, Starter $19 with 1,000, Growth $49 with 2,000; extra flights 8, 5 and 3 cents.
