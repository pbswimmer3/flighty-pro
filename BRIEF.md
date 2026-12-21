# FlightDeck
My personal flight tracker for iPhone, built without a Mac.
**Now:** Everything Claude can do for the App Store is done; submitting is App Store Connect form-filling only you can do.
**Next:** Follow [submit-checklist.md](docs/store/submit-checklist.md). ~35 min
Updated 2026-12-21

## Needs you
- [ ] **Submit to App Store review**: 9 steps in App Store Connect. ~35 min
  1. Open [submit-checklist.md](docs/store/submit-checklist.md) and work top to bottom
  2. Good looks like: version 1.0 shows "Waiting for Review"
- [ ] **Send the Friends TestFlight link** to dad and friends. ~5 min
- [ ] **Put the newest build in the Friends group** before build 6 expires around 2027-02-09: submit it for beta review in App Store Connect, then add it to Friends. ~10 min

## Later
- [ ] **Revoke the Codemagic token pasted into chat on 2026-10-29**, if not done. ~3 min
- [ ] **Add a Codemagic token to the cloud environment** so Claude can check builds. ~5 min

## What changed
- ✅ **2026-12-21 · Feedback pipeline proven end to end.** A tester's report (issue #28, multi-stop flights) became fix PR #30 (manual-add route now reads as an editable guess), which you merged. Pipeline 1.0.1 and 1.0.2 (#29, #31) fixed the "@claude" follow-ups. The merges to main start a new TestFlight build; Claude can't confirm it without a Codemagic token.
- ✅ **2026-12-09 · Store kit PR merged.** No TestFlight feedback PRs were open; all feedback issues are closed.
- ✅ **2026-11-29 · Store kit final check.** Old name gone from the listing, counts recomputed by script, all 8 screenshot cards approved, privacy answers re-checked against the code, reviewer names out of the public repo.
- ✅ **2026-11-23 · TestFlight feedback pipeline 1.0.0** merged.
- ✅ **2026-11-11 · New UI, App Store kit, rename to Flight Dash** merged; build 6 approved for outside testers.

## Decisions
- **2026-11-11 · iPhone-only for version 1** _(auto)_
  - Why: no layout was checked on iPad; reviewers test there.
  - Undo: TARGETED_DEVICE_FAMILY back to "1,2" in the Xcode project.
- **2026-11-11 · Store name "Flight Dash: Flight Tracker"** _(Prad)_
  - Why: "FlightDeck - Flight Tracker" is taken on the store.
  - Undo: change the name in App Store Connect and listing.md.
- **2026-11-29 · Ship all 8 screenshot cards; recommend manual release** _(auto)_
  - Why: cards 7 and 8 show real traffic and a seeded delay history; manual release lets you pick the day.
  - Undo: delete cards 7–8 in App Store Connect; switch release option.
- **2026-11-11 · Work happens on a branch, not main** _(auto)_
  - Why: every push to main uploads a TestFlight build.
  - Undo: merge or close the pull request.

## More
- UI review: [docs/ui-review.md](docs/ui-review.md)
- Store plan: [docs/store/store-review.md](docs/store/store-review.md)
- Listing copy: [docs/store/listing.md](docs/store/listing.md)
