# Flight Dash: submit checklist

**Use [SUBMIT.md](../overhaul/SUBMIT.md) instead.** It has the same steps with every answer to paste, on one page.

What is left before Flight Dash goes to App Review. Paste text comes from [listing.md](listing.md) and
[review-notes.md](review-notes.md); `python3 scripts/check_listing.py` checks every field against Apple's limits.

The steps that come first (widget App ID, signing, agreements, creating the Plus product) are in
[HUMAN_ACTIONS.md](../overhaul/HUMAN_ACTIONS.md), steps 1 to 8. Finish those before starting here.

## In App Store Connect, about 35 minutes

1. **Phone check, ~5 min.** Install the newest TestFlight build and open every tab. In Settings, open the privacy
   policy and the support page. Both must load and must mention Flight Dash Plus.
2. **App Information, ~5 min.** Subtitle; Category Travel, secondary Utilities; Privacy Policy URL; Content
   Rights: Yes (review-notes.md section 5); Age Rating questionnaire (table in listing.md, comes out at 4+).
3. **Pricing and Availability, ~2 min.** Free, all countries. Plus is priced on its own page.
4. **App Privacy, ~2 min.** "No, we do not collect data", then Publish
   ([app-privacy-answers.md](app-privacy-answers.md)).
5. **Version 1.0 page, ~12 min.** Promotional Text, Description, Keywords, Support URL, Copyright. Upload the
   cards from `screenshots/6.9/` in number order. Apple scales them for smaller iPhones; `screenshots/6.5/` is
   there if it asks.
6. **In-App Purchases, on the same page, ~1 min.** Add Flight Dash Plus to this version. A first purchase that
   isn't attached can't be reviewed or sold.
7. **App Review Information, ~3 min.** Sign-in required: No. Your name, phone and email go here only, never in
   the repo. Paste the notes block from review-notes.md section 1.
8. **Build, ~2 min.** Pick the newest build. Export compliance is already answered inside it.
9. **Version Release, ~1 min.** "Manually release this version", so you choose the day.
10. **Add for Review, then Submit, ~1 min.**

Reviews usually take one to two days. The likeliest questions are how to see the app working without a flight of
their own, and what Plus unlocks. The review notes answer both.
