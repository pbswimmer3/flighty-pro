# Status

Updated: 2026-12-23 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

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
- 192 unit tests, five walk-throughs from a fresh install and Apple's accessibility check pass on the Mac,
  including buying, restoring and refunding Plus against a local test store. GitHub cancelled its run of the
  checkpoint after 15 minutes without a machine
- Measured: the flight page idles at 1.2% CPU instead of 16.9%; the app is 11 MB larger; no launch-time answer

**Can freeze, fixed here:** on 23 December build 10 stopped answering in My Flights, right after a flight was removed.
Four samples of the frozen app show it laying out that list again and again. The list had been a lazy stack since
6 July (`d7ea73c`), so every version since then can freeze there too, not only build 10. It now lays out all its rows
at once, and `FullListTests` removes flights from full lists against a time limit. Still open: what set it off, and
whether that test fails on the old list. Past Flights is still lazy, because it can hold hundreds.

**Not built:** live flight data from a paid service. The owner has not chosen an option; docs/live-service.md
holds the notes.

**Running:** nothing

**Next:** the owner's list in SUBMIT.md. Nothing has been seen on a real iPhone
