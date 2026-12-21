# Status

Updated: 2026-12-21 15:46 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 5 of 7, Build. The code for the new version is written. **It has never been compiled or run.**

**Blocked:** nothing. Waiting for a turn in the shared build queue. The owner approved builds and tests
through the queue on 2026-12-21.

**Done**
- Feature inventory with an "after" column (FEATURES.md; describes the code, not yet checked on screen)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Unit tests, a fresh-install walk-through, a purchase test and an accessibility audit: written, not run
- Store text rewritten and within Apple's limits

**Running**
- In the queue: first compile of the new version, measurements of the original, then the unit tests

**Next**
1. Fix what the compiler and tests find, commit in small steps
2. Walk-through, purchase and accessibility tests; look at every screen in light, dark and large text
3. Review by someone who did not write it; close every finding
4. Store screenshots, CHANGES.md with measurements, submit checklist, README
5. Push the branch and open one pull request
