# Status

Updated: 2026-12-21 15:20 · Branch `overhaul/app-store` · Starting commit `e0e15fd`

**Phase:** 5 of 7, Build (step 2, Baseline, is still partly open)

**Blocked**
- Compiling and testing. Queueing a build with `_ios-overhaul/bin/heavy` was stopped once by an
  interruption and then blocked by this session's auto mode check. It needs the owner's OK in the session.
  No other route is being used. Nothing written since the baseline has been compiled or run.

**Done**
- Feature inventory of the starting version (FEATURES.md, "after" column still empty)
- Debug build of the starting commit passes (60 s, taken on an overloaded Mac, so not a usable timing)
- Research: research-market.md, research-data.md
- PLAN.md, MARKET.md, MONETIZATION.md
- Written, not compiled: flights without a key, route lookup from CC0 data, forecast from US records,
  imports (pass, photo, file, calendar, text), one add/edit form, key moved to the Keychain,
  light and dark colours, fixes to the punctuality record

**Running**
- Helper 1: bundled US on-time records and their reader
- Helper 2: widgets and Live Activity

**Next**
1. Baseline of the starting commit: Release build, screenshots, idle CPU
2. Compile the new code, run the unit tests, fix, commit in small steps
3. Add and import screens, Odds tab, Plus purchase, logbook import and export
4. Review by someone who did not write it, then store kit, HUMAN_ACTIONS.md, one pull request
