# DRAFT: App Privacy answers with live updates

> Not in force. Today's answers are in [docs/store/app-privacy-answers.md](../../store/app-privacy-answers.md): "Data Not Collected".
> Change them in App Store Connect when the first version with live updates is submitted, not before.

## The answer

**"Yes, we collect data from this app."** Apple counts data as collected when it leaves the phone and is kept longer than it takes to
answer. Our service keeps followed flights until two days after landing, so it counts, even though nothing in it says who someone is.

| Data type in Apple's list | Collected | Linked to the user | Tracking | Purposes to tick |
| --- | --- | --- | --- | --- |
| Identifiers → **Device ID** (the address for alerts, and the random number for this copy of the app) | Yes | **Yes** | No | App Functionality |
| Purchases → **Purchase History** (that Live is running, until when, a refund, and how many live flights a month it was used for) | Yes | **Yes** | No | App Functionality |
| Usage Data → **Product Interaction** | No | | | |
| **Other Data** (flight numbers and dates followed or looked up) | Yes | **Yes** | No | App Functionality |

Why "linked": there is no name or account, but the flights, the alert address and the subscription hang on the same random number, and
Apple counts data tied to a device as linked. The careful answer is the right one here.

Everything else stays **No**: contact info, location, contacts, photos, search history, diagnostics. A looked-up flight number is kept
as "a flight someone asked about", without who asked, so it isn't a search history.

The product page then shows **Data Linked to You**: Purchases, Identifiers, Other Data. Tracking: none.

## Privacy manifest

`FlightDeck/PrivacyInfo.xcprivacy` gets the same three from `scripts/switch_live_on.py`, and a unit test makes sure that a build with a
server address has them. What it writes:

```xml
<key>NSPrivacyCollectedDataTypes</key>
<array>
	<dict>
		<key>NSPrivacyCollectedDataType</key><string>NSPrivacyCollectedDataTypeDeviceID</string>
		<key>NSPrivacyCollectedDataTypeLinked</key><true/>
		<key>NSPrivacyCollectedDataTypeTracking</key><false/>
		<key>NSPrivacyCollectedDataTypePurposes</key><array><string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string></array>
	</dict>
	<dict>
		<key>NSPrivacyCollectedDataType</key><string>NSPrivacyCollectedDataTypePurchaseHistory</string>
		<key>NSPrivacyCollectedDataTypeLinked</key><true/>
		<key>NSPrivacyCollectedDataTypeTracking</key><false/>
		<key>NSPrivacyCollectedDataTypePurposes</key><array><string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string></array>
	</dict>
	<dict>
		<key>NSPrivacyCollectedDataType</key><string>NSPrivacyCollectedDataTypeOtherDataTypes</string>
		<key>NSPrivacyCollectedDataTypeLinked</key><true/>
		<key>NSPrivacyCollectedDataTypeTracking</key><false/>
		<key>NSPrivacyCollectedDataTypePurposes</key><array><string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string></array>
	</dict>
</array>
```

## Facts behind it

| Fact | Where it is true |
| --- | --- |
| What the server stores | `server/migrations/0001_live.sql`, fourteen small tables, each with a comment |
| When it is deleted | `forget` in `server/src/timer.js`; "Delete My Live Data" is `forgetPerson` in `server/src/app.js` |
| No flight number in a log next to a person | `server/src/log.js` can only write a fixed list of fields; tested in `server/test/server.test.js` |
| Internet addresses aren't kept, only counted for a day under a keyed hash that changes daily, so they aren't an identifier | `home` in `server/src/follows.js`; tested in `server/test/review.test.js` |
| Deleted data stays in Cloudflare's history of the database (Time Travel) for 7 days on its free plan, 30 on the paid one, and can't be taken out | [its documentation](https://developers.cloudflare.com/d1/reference/time-travel/), read on 2026-12-25 |
| Cloudflare's own request logs are off | `[observability]` in `server/wrangler.toml` |
| Nothing is sent before someone follows a flight live, or searches a number the phone doesn't know | `testNothingIsSentBeforeSomeoneWantsIt`, `testSearchAsksTheServiceOnlyWhenThePhoneDoesNotKnow` in `FlightDeckTests/LiveTests.swift` |
| The subscription page and flights with another week's times don't change that | `testTheSubscriptionPageSaysNothingAboutAnyone`, `testTimesFromAnotherWeekAreLookedUpOnlyForThoseWhoFollowedLive` in `FlightDeckTests/LiveReviewTests.swift` |
