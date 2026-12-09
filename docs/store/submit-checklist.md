# Flight Dash: submit checklist

Everything left before Flight Dash goes to App Review. Written 2026-11-29. Paste text comes from [listing.md](listing.md) and [review-notes.md](review-notes.md); counts there come from `python scripts/check_listing.py --write`.

## Done by Claude (this PR)

- [x] Store copy: no old name left in `listing.md`; every count recomputed by the script (the Name count was stale: 27, not 24).
- [x] `check_listing.py --write` exists now and also checks the App Review notes (3135 / 4000 bytes).
- [x] Screenshots: 8 cards per size, right pixel sizes (1320 × 2868, 1284 × 2778), no alpha. Cards 7 and 8 pass the retake test, so ship all eight.
- [x] Privacy answers re-checked against the code: no location, no account, no analytics; only FAA, NOAA, adsb.lol, adsbdb and (with the user's key) AeroDataBox are contacted. Answer stays **Data Not Collected**.
- [x] Review notes: reviewer contact names moved out of the public repo too (phone and email already were).
- [x] App code has not changed since 2026-11-11, so build 6 and every later build are the same app.

## Only the owner can do (App Store Connect, about 35 minutes)

1. **Phone check, ~5 min.** Install the newest TestFlight build and tap through each tab. Open Settings → Privacy Policy and the support page (https://pbswimmer3.github.io/flight-dash/); both must load. Claude could not reach github.io from the cloud to confirm.
2. **App Information, ~5 min.** Subtitle; Category Travel, secondary Utilities; Privacy Policy URL; Content Rights: Yes (review-notes.md section 5); Age Rating questionnaire (listing.md table, all lowest → 4+).
3. **Pricing and Availability, ~2 min.** Free, all countries.
4. **App Privacy, ~2 min.** "No, we do not collect data" → Publish.
5. **Version 1.0 page, ~12 min.** Promotional Text, Description, Keywords, Support URL, Copyright (from listing.md). Upload cards 01–08 from `screenshots/6.9/` and `screenshots/6.5/`, in order.
6. **App Review Information, ~3 min.** Sign-in required: No. Your name, phone and email (here only, never in the repo). Paste the notes block from review-notes.md section 1.
7. **Build, ~2 min.** Pick the newest build. Export compliance is already answered in the build.
8. **Version Release, ~1 min.** Recommended: "Manually release this version", so you choose the day.
9. **Add for Review → Submit, ~1 min.**

Review usually takes one to two days. If Apple asks about the missing demo account, the notes already ask for Demo Mode to stand in (Guideline 2.1(a)).
