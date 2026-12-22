# Status

Updated: 2026-12-21 20:12 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 6 of 7, Verify. First test run on GitHub (2026-12-21 20:00): 129 of 130 unit tests passed, and on a
fresh install the walk-through added a real flight with no key. The purchase tests did not pass yet: the
iOS 26.5 simulator has an Apple bug that hides test products, so they now run on iOS 26.2.

**Blocked:** nothing. Builds and tests run on GitHub's own runners (`.github/workflows/overhaul-tests.yml`: this
branch only, read-only, no secrets), not in the shared Mac queue.

**Done**
- Feature inventory with an "after" column (FEATURES.md)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Two independent reviews: 55 findings. All fixed in code or text except the screenshots; the fixes are not yet
  compiled or tested
- Store text rewritten and within Apple's limits

**Running**
- Before/after measurements and pictures of every screen (of the code before the review fixes)

**Next**
1. Push the review fixes; get unit, walk-through, purchase and accessibility tests passing
2. Look at every screen in light, dark and large text, on a large and a small iPhone
3. Store screenshots, CHANGES.md with measurements
4. Open one pull request
