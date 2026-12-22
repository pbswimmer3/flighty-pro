# Status

Updated: 2026-12-21 23:35 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 7 of 7, Hand over. One pull request to `main` is open from this branch. Not merged: a merge uploads a
TestFlight build, so steps 1 to 3 in HUMAN_ACTIONS.md come first.

**Blocked:** nothing. Builds and tests run on GitHub's own runners (`.github/workflows/overhaul-tests.yml`: this
branch only, read-only, no secrets), not in the shared Mac queue.

**Done**
- Feature inventory with an "after" column (FEATURES.md)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Two independent reviews: 55 findings, all fixed
- The 14 main screens seen on a large and a small iPhone in light, dark and large text; faults fixed and the
  large-text ones seen again
- Nine store cards, share image and README pictures from the finished app; store text within Apple's limits
- 168 unit tests, three walk-throughs from a fresh install and Apple's accessibility check pass on GitHub's
  simulators, including buying, restoring and refunding Plus against a local test store
- Measured: the flight page idles at 1.2% CPU instead of 16.9%; the app is 11 MB larger; no launch-time answer

**Running:** nothing

**Next:** the owner's list, HUMAN_ACTIONS.md. Nothing has been seen on a real iPhone
