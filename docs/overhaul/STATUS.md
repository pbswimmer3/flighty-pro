# Status

Updated: 2026-12-21 21:00 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 6 of 7, Verify. All 165 unit tests pass on GitHub (iOS 26.2 simulator), including buying Plus, reopening
and a refund. The fresh-install walk-through passed in full once; a later run failed at one step that pressed too
early, and the test now waits. Apple's accessibility check ran on 11 screens; what was real is fixed.

**Blocked:** nothing. Builds and tests run on GitHub's own runners (`.github/workflows/overhaul-tests.yml`: this
branch only, read-only, no secrets), not in the shared Mac queue.

**Done**
- Feature inventory with an "after" column (FEATURES.md)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Two independent reviews: 55 findings. All fixed in code or text except the store screenshots
- Every screen seen on a large iPhone in light, dark and large text, most on a small one; what looked wrong is
  fixed in code, not yet seen again
- First before/after measurements: the flight page idles at 0.6% CPU instead of 13%; the app is 10 MB larger;
  launch time too noisy to call; memory needs a better measure
- Store text rewritten and within Apple's limits

**Running**
- Final round on GitHub: unit tests, walk-through, accessibility, pictures on two iPhones, before/after speed

**Next**
1. Look at the new pictures; build the store screenshots from them
2. CHANGES.md with measurements
3. Open one pull request
