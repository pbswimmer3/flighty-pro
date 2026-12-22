# Status

Updated: 2026-12-21 20:28 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 6 of 7, Verify. Before the review fixes, 129 of 130 unit tests passed, and on a fresh install the
walk-through added a real flight with no key. The purchase tests did not pass: the iOS 26.5 simulator never gave
them the test product, so they now run on iOS 26.2. The review fixes are being compiled and tested now.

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
- Every screen seen on a large iPhone in light, dark and large text; what looked wrong is fixed in code, not
  yet seen again
- First before/after measurements: the flight page idles at 0.6% CPU instead of 13%; the app is 10 MB larger;
  launch time too noisy to call; memory needs a better measure
- Store text rewritten and within Apple's limits

**Running**
- Unit, walk-through, purchase and accessibility tests of the review fixes; pictures on a small iPhone

**Next**
1. Fix what those tests find, then measure and take the pictures again
2. Store screenshots, CHANGES.md with measurements
3. Open one pull request
