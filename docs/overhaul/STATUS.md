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
- 195 unit tests and 35 tests that use the app on screen: walk-throughs from a fresh install, full lists, imports,
  buttons, maps and Apple's accessibility check. They include buying, restoring and refunding Plus against a local
  test store. In the full run on the Mac on 24 December all passed but one: the test that imports a picture of a
  boarding pass looked for a button by the wrong name, after the app had read the picture. Corrected since
- Measured: the flight page idles at 1.2% CPU instead of 16.9%; the app is 11 MB larger; no launch-time answer

**Can freeze, fixed here:** on 23 December build 10 stopped answering in My Flights, right after a flight was removed.
Four samples of the frozen app show it laying out that list again and again. The list had been a lazy stack since
6 July (`d7ea73c`), so every version since then can freeze there too, not only build 10. It now lays out all its rows
at once, and `FullListTests` removes flights from full lists against a time limit. On the old list that test fails,
because the app stops answering. Without past flights in it, the old list got through 13 removals, which points to
those rows but doesn't prove it. Past Flights is still lazy, because it can hold hundreds.

**Also in build 10, fixed here:** Paste Confirmation closed itself together with Add Flight; Wallet passes were greyed
out in Open a File; a flight over the date line was shown on a map of Africa; most of the map on a flight's page took
no taps; an airport's page said nothing for a long time on a dead connection. Details are in CHANGES.md.

**Seen once, not explained:** a tap on Add Flight right after a start did nothing, and so did one on Remove Flight.
The app kept answering both times.

**Follow-ups:** Refresh on a flight's page still asks for weather and FAA delays one after the other. VoiceOver reads
some labels in the flight form twice ("Gate, Gate"). The scanner needs a camera, so its fix was only read in the code.

**Not built:** live flight data from a paid service. The owner has not chosen an option; docs/live-service.md
holds the notes.

**Running:** nothing

**Next:** the owner's list in SUBMIT.md. Nothing has been seen on a real iPhone
