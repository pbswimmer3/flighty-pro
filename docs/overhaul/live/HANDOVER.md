# Live flight data: handover

State on 2026-12-23, 20:20. Branch `overhaul/live-data`, from `overhaul/app-store` at `4fb15b6`. No pull request yet. Nothing
is deployed, bought, or set up in any account.

## Commits

| Commit | What |
|---|---|
| `60e7c10` | The server, in `server/` |
| `3634266` | The app uses it, and works as before without it |
| `5beab95` | Two free live flights, then a yearly subscription, in the local StoreKit file only |
| `f6a949b` | Alerts with the app closed |
| `7770921` | "Where's my plane" tried and left out; `docs/live-service.md` rewritten |
| `5157994` | Release fix: made-up flights at every launch |
| `132adb8` | Release fix: tapping an alert ended the app |
| the two after that | **Unfinished** app changes, then these documents |

The two release fixes also go to `overhaul/app-store`, with more added there (samples left in a saved file). When that is
done, bring that branch in here. It isn't done as of this writing.

## What passed, and on which code

| Check | Result | Code |
|---|---|---|
| Server tests, `npm test` in `server/` | 74 of 74 | the unfinished commit |
| All unit tests | 219 of 219 | `f6a949b` |
| `LiveTests` and `FlightStoreTests` | 47 of 48 | the unfinished commit; see open point 2 |
| The walkthrough without a server address | passes | the unfinished commit |
| The four older walkthroughs, one of them new: tapping an alert | pass | the unfinished commit |
| The live walkthrough | stops at step 6 of 9, see open point 1 | the unfinished commit |
| The 11 accessibility screens | not run on this branch | |

In the live walkthrough these work against the local server: find a flight, the offer, the first free flight, an alert on
the Home Screen, tapping it and seeing the new gate, an alert with the app closed, the service being down, the second free
flight, the subscription page, and buying in the test store. After buying, the third flight is followed by itself.

## Open, in this order

1. **The page closes itself right after buying.** The live walkthrough fails at "You have Live". Cause, read from the code
   and the screen: in `LiveCard.swift` the `.sheet` with `LivePlanView` hangs on `offer`. Buying now follows the flight at
   once, so `offer` is replaced by `following`, and the sheet goes with it. Put `.sheet` and `.closesForLinks` on something
   that stays, around the whole `body`. Not changed or tried yet.
2. **`testAFlightAddedDuringARefreshIsFollowedToo` fails**: one flight is followed, not two. Not looked into. The test is
   new, and so is the code it tests (`next` and `bringInLine` in `LiveStore.refresh`). Two suspects: the made-up service in
   `LiveTests` knows only one flight and answers with it whatever is asked, and the two `async let` calls may run in the
   other order, so that the shorter list comes last and ends the second follow.
3. The rest of the live walkthrough hasn't been reached: subscribed, followed by itself, ended, settings, deleting the data.
4. The picture of the service being down is scrolled past the message. The first alert picture was taken while the
   banner was still sliding in, so it isn't here.
5. Run everything once more at the end: server tests, all unit tests, all of `FlightDeckUI` with the accessibility screens.
6. The draft pull request, into `overhaul/app-store`, not `main`.

Never tried for real, and it can't be without the owner: the server on Cloudflare, a real FlightByte follow and its
messages, Apple's DeviceCheck and push services, a real iPhone.

## Running it

The server needs Node 24 and nothing to install:

```
cd server
npm test
node local/serve.js            made-up flights on http://127.0.0.1:8787
node local/serve.js --push     also shows alerts in the simulator named by $SIM_UDID
```

The made-up flights leave a few hours from now. JL 73, NH 183 and KE 54 from Honolulu stay "today" on a Mac in the US at
nearly any hour, so the walkthrough uses them. `server/README.md` has the `curl` lines for a delay, a new gate and an outage.

App tests go through the Mac's shared queue, `heavy flightdash --purchases --max 40 <script>`, which sets `$SIM_UDID`.
A script for the walkthroughs, from the repo's folder:

```
xcrun simctl uninstall $SIM_UDID com.personal.flightdeck
(cd server && exec node local/serve.js --push) & server=$!
xcodebuild -project FlightDeck.xcodeproj -scheme FlightDeckUI -destination "id=$SIM_UDID" \
  -parallel-testing-enabled NO -derivedDataPath <a folder of your own> test \
  -only-testing:FlightDeckUITests/LiveWalkthroughTests -only-testing:FlightDeckUITests/WalkthroughTests
kill $server
```

- Unit tests are in the scheme `FlightDeck`. Some need the purchases simulator, which is what `--purchases` picks.
- `LiveWalkthroughTests` skips its live part when no server answers.
- The live part leaves flights behind when it fails half-way, so uninstall the app before running it again.
- Its test method isn't `async` on purpose. In an `async` one, taps after a first failure are logged but never sent.
- The app gets its server address from the test, as a launch argument. No build has one, and a test makes sure of it.

## Easy to get wrong

- `LiveStore.follow` and `refresh` start with `isAvailable`. Without it a build with no server address asks Apple for a token.
- The service can move a flight past midnight. `LiveFollow.movedTo` and `covers(_:)` keep the follow; don't compare days directly.
- Notification and push delegate methods use completion handlers. The `async` versions answer iOS off the main thread, and
  iOS then ends the app.
- FlightByte is only ever called at `api.flightbyte.dev`, fixed in code, and only while `PAID_CALLS` is `on`.

## FlightByte lookups

**None of the 20 allowed lookups was used**, and no follow. The server was built from the 31 answers saved before this work
and from FlightByte's public documentation. No raw answer is in the repo; the fixtures are made up in the same shape.

## For the owner

[OWNER.md](OWNER.md) has every step with its cost, in order: Cloudflare, two Apple keys and the push capability, the
subscription product, a FlightByte plan, a try with real flights, the new privacy and store texts, and switching it on.
Nothing costs money before the FlightByte plan. The four `-draft.md` files next to it are drafts; the current texts are
unchanged. `pictures/subscription.png` is the review picture for the subscription product.
