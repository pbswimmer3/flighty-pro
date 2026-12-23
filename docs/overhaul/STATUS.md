# Status

Updated: 2026-12-22 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 7 of 7, Hand over. One pull request to `main` is open from this branch. Not merged: a merge uploads a
TestFlight build, so steps 1 to 3 in HUMAN_ACTIONS.md come first.

**Blocked:** nothing here. The App Store submission waits for the owner: [SUBMIT.md](SUBMIT.md) has every field to
paste and what only the owner can do.

**Done**
- Feature inventory with an "after" column (FEATURES.md)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Three rounds of review; every real bug found is fixed (CHANGES.md)
- The 14 main screens seen on a large and a small iPhone in light, dark and large text; faults fixed and the
  large-text ones seen again
- Nine store cards in three sizes, share image and README pictures; store text within Apple's limits
- 188 unit tests, three walk-throughs from a fresh install and Apple's accessibility check pass on the Mac,
  including buying, restoring and refunding Plus against a local test store. GitHub cancelled its run of the
  checkpoint after 15 minutes without a machine
- Measured: the flight page idles at 1.2% CPU instead of 16.9%; the app is 11 MB larger; no launch-time answer

**Not built:** live flight data from a paid service. The owner has not chosen an option; docs/live-service.md
holds the notes.

**Running:** nothing

**Next:** the owner's list in SUBMIT.md. Nothing has been seen on a real iPhone
