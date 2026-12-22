# Status

Updated: 2026-12-21 18:17 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 5 of 7, Build. The app and widgets compiled on GitHub on 2026-12-21. **No test has passed yet.**

**Paused** at 90% of the 5-hour plan limit; it resets at 19:30 and a wake-up is set for just after that.
Builds and unit tests now run on GitHub's own runners
(`.github/workflows/overhaul-tests.yml`: this branch only, read-only, no secrets), not in the shared Mac queue.

**Done**
- Feature inventory with an "after" column (FEATURES.md; describes the code, not yet checked on screen)
- Research, PLAN.md, MARKET.md, MONETIZATION.md, HUMAN_ACTIONS.md, docs/live-service.md
- Code: flights without a key, imports, one add/edit form, widgets, Live Activity, background refresh,
  links, Odds tab, backup flights, Plus purchase, logbook CSV, credits, light and dark
- US on-time records bundled: 12 months to October 2026, 62,507 flights, 4.4 MB; October recounted from the
  source and matches
- Unit tests, a fresh-install walk-through, a purchase test and an accessibility audit: written, not run
- Store text rewritten and within Apple's limits

**Running:** nothing. The last GitHub run (50939187456) did not pass: the unit-test job failed after 77 seconds and
the walk-through job was cancelled after 25 minutes. Neither cause has been looked at yet.

**Next**
1. Fix what the compiler and tests find, commit in small steps; measure the original app on the same runners
2. Walk-through, purchase and accessibility tests; look at every screen in light, dark and large text
3. Review by someone who did not write it; close every finding
4. Store screenshots, CHANGES.md with measurements, submit checklist, README
5. Open one pull request
