# Status

Updated: 2026-12-21 15:32 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 5 of 7, Build (step 2, Baseline, is still partly open)

**Blocked:** nothing. The owner approved builds and tests through the shared queue on 2026-12-21.
Nothing written since the baseline has been compiled or run yet.

**Done**
- Feature inventory of the starting version (FEATURES.md, "after" column still empty)
- Debug build of the starting commit passes (60 s, taken on an overloaded Mac, so not a usable timing)
- Research: research-market.md, research-data.md
- PLAN.md, MARKET.md, MONETIZATION.md
- Written, not compiled: flights without a key, route lookup from CC0 data, forecast from US records,
  imports (pass, photo, file, calendar, text), one add/edit form, key moved to the Keychain,
  light and dark colours, fixes to the punctuality record,
  add and review screens, first run, Plus purchase, backup flights

**Running**
- In the queue: baseline of the starting commit, then first compile and unit tests of the new code
- Helper 1: bundled US on-time records and their reader
- Helper 2: widgets and Live Activity

**Next**
1. Baseline of the starting commit: Release build, screenshots, idle CPU
2. Compile the new code, run the unit tests, fix, commit in small steps
3. Odds tab, logbook import and export, background refresh, credits
4. Review by someone who did not write it, then store kit, HUMAN_ACTIONS.md, one pull request
