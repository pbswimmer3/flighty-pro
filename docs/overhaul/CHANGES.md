# What changed

Compared with commit `e0e15fd`, the build on TestFlight. FEATURES.md lists every feature, before and after.

## In short

- **Real flights work on a fresh install.** Before, a new user saw invented flights until they got their own
  data key. Now US flights are found by number from built-in government timetables, and followed by the
  aircraft's own signal. No account, key or server.
- **Adding is quicker.** Boarding pass, calendar, pasted email, PDF, calendar file or CSV, always with a check
  before anything is added.
- **It works outside the app.** Widgets, a Live Activity, background refresh, and alerts that open the flight.
- **It says what it doesn't know.** Takeoffs and landings nobody saw read "not confirmed" and don't count as on
  time in the logbook.
- **Flight Dash Plus**, one payment, adds route comparison beyond three free routes, and backup flights.
  Everything the TestFlight build could do is still free.

## Measurements

Release builds of `e0e15fd` (before) and `eb03589` (after), on one GitHub machine, iPhone 17 simulator, newest
iOS. The commits after that change only the text colour on empty screens, tests, pictures and documents.

| Left open, doing nothing | CPU before | CPU after | Memory before | Memory after |
|---|---|---|---|---|
| Flight page | 16.9% | **1.2%** | 67 MB | 72 MB |
| Live map | 16.2% | 14.2% | 73 MB | 76 MB |
| My Flights | 0.2% | 0.5% | 31 MB | 40 MB |
| Logbook | 0% | 0% | 61 MB | 66 MB |
| Airport | 0.1% | 0% | 49 MB | 54 MB |
| Connection | 0% | 0% | 30 MB | 34 MB |
| Settings | 0.1% | 0% | 35 MB | 42 MB |

- **Better:** the flight page no longer redraws all the time. An earlier run on another machine agrees: 13.1% to
  0.6%.
- **Worse:** the app is larger, 13.5 MB to 24.8 MB in the simulator build, which isn't the App Store download
  size. The bundled US flight records are 4.3 MB of that, the widget 1.9 MB, and the rest is code. Memory is 3 to
  9 MB higher.
- **Launch: no answer.** Medians of 15 launches were 3.75 s before and 3.82 s after in this run, 3.46 s and
  3.18 s in the earlier one, on machines so busy that single launches took from 2.2 to 12 s. A real iPhone would tell.

## Found by pressing every button

All of these are in build 10 too.

- **Paste Confirmation closed itself** after less than a second, together with Add Flight, three times out of three.
  Its page hung on a section of the form, so every row in it got one. The scanner was built the same way. These pages
  now hang on Add Flight itself. The other ways in stayed open before the change as well.
- **Wallet passes couldn't be picked** in Open a File. A pass has two types on an iPhone, and the app asked for the
  wrong one.
- **A flight over the date line**, like Honolulu to Tokyo, was shown on a map of Africa. The flight page and the big
  map now show the Pacific.
- **The map on a flight's page** opened only from its words. Taps in the middle and on the left did nothing.
- **An airport's page** asked for FAA delays and weather one after the other, with up to a minute for each. It now asks for
  both at once and gives up after 15 seconds.
- **One flight's page could keep the last one's details.** A link or alert for flight B, opened while A's page was
  showing, changed the page to B but left A's aircraft on it, and an open question about removing A. A seat typed for A
  and not yet saved went to B, and was lost for A. Each flight now gets a page of its own.
- **Refresh on a flight's page** asked for FAA delays and weather one after the other, like the airport page. It now asks
  at once and says so within 25 seconds if nothing answers.
- **VoiceOver read some labels in the flight form twice** ("Gate, Gate").

Not pressed by any test: the scanner, which needs a camera. In the simulator the picture test uses Apple's oldest
barcode reader, because the newer ones don't start there.

## Airports that were not closed

Build 10 said "Airport Closed" for big airports that were open, and added an hour to forecasts there. On 24 December
these were LAX, LAS, SAN, HNL and MLB. The FAA lists every closure the same way, also those that only concern some
aircraft ("closed to non-scheduled flights"). Now:

- A closure counts only if it stops airline flights. One without a reason, or with one the app can't read, still counts.
- It counts only if it holds when the flight leaves or lands, by its dates, weekdays and hours, all in UTC.
- If its hours can't be read, the app says that the FAA lists a closure there and gives its times. It doesn't say that
  the airport is closed.
- A ground stop where the flight leaves from holds flights on their way in, so the text now says the aircraft may be late.
  The minutes added are the same as before.

## Live updates, built and switched off

Gates, delays, cancellations and belts through a small server of our own, with alerts while the app is closed: two flights free, then
$19.99 a year. No build has the server's address, so none of it shows and nothing is sent. [GO_LIVE.md](live/GO_LIVE.md) is what it takes
to switch it on.

Four things are different without it too. All of them are improvements, so they stay:

- **Edit on flights that your own AeroDataBox key fills in.** Before, these had no Edit. Now the terminal, gate and seat can be typed as long
  as AeroDataBox names none, and stay until it does. The form says why the route and times can't be changed there. A gate goes when the flight
  moves to another terminal, and when AeroDataBox takes it back.
- **Times carried over from another week** say who will replace them. Without a key they promised that the real schedule would come by itself, and
  nothing would have brought it. Now they say to check them against the ticket.
- **Undo after removing a flight** starts its few seconds again when the app was left and opened again. Before, they ran out while nobody could see it.
- **A new terminal is an alert of its own** for people with their own key: "Now leaving JFK from Terminal 4, not Terminal 8". Before, only a new gate was.

It brings tests of its own, on top of those below: 83 unit tests, 10 that use the app on screen, and 184 of the server.

## Tests

There were none before. Now 208 unit tests and 48 tests that use the app on screen, on an iOS 26.2 simulator:
walk-throughs, full lists, every way to import a flight, the other buttons, links and alerts for another flight, closed
airports, and maps over the Pacific. The walk-throughs start from a fresh install: add a real flight by number, remove
it, undo, remove it again; look up a number that isn't in the timetable; buy Plus through the screens. The purchase
tests cover buying, reopening, restoring and a refund, against a local test store and not Apple's.

Two walk-through runs failed at the press and hold on a flight card: the app didn't answer for 2 and 19
seconds, and the press then counted as a tap. In the next run, which passed, the machine's load average was 170
to 230, where single digits are normal, and opening a flight took 18.6 seconds instead. So this looks like the
machine, but no recording caught a failure as it happened, and it isn't proven. Runs now wait for the machine to
calm down first. Try it on a real iPhone.

One test written during this work was replaced: `testTaxiingOutIsTheDeparture` said that an aircraft moving on
the ground has departed. A review showed that an arriving aircraft looks the same, so the app could announce a
departure that hadn't happened. `testTaxiingAtTheOriginIsNotADeparture` now checks the opposite.

## Reviews

Two reviewers who didn't write the code found 55 problems. The worst: false departures and landings when one
flight number flies several legs in a day, times from one flight given to another when importing an email, and
store text that promised more than the app does. All were fixed; the code fixes have tests where they can.

A third review on 2026-12-22 covered the update from today's version, live tracking and alerts, imports, widgets,
the Plus purchase, and what a person without a data key is told. It found no crash and no lost data in a normal
update. The real bugs it did find are fixed, each with a test where one is possible:

- **Wrong times.** Arrivals in Arizona, Hawaii and Puerto Rico were an hour off in winter, because the records
  hold October's clock times (about 8% of the timetable). The flight's length is kept now, not the clock time.
- **Wrong flight.** The number's next leg could be saved as a late arrival, or shown on the map as your aircraft.
  With a data key, last night's flight could replace tonight's.
- **Wrong alerts.** Long flights west were announced as half an hour early just after takeoff. An aircraft
  waiting on the ground was announced with a departure time nobody had given, then never again. "Should be
  landing" came after a landing the app had already seen. Alerts due within 30 seconds were dropped, and a
  background refresh could be cut off with the alerts cleared.
- **Things nobody saw.** A flight typed into an older version, and never seen landing, no longer says it landed.
  A landing without a known time now ends the widget and Live Activity, a flight moved to another day leaves the
  Lock Screen, and backup flights that have already left drop off the list.
- **Delays that never happened.** A log with real times but no schedule, or a wait at the gate, no longer counts
  as a late arrival.
- **Imports.** An old boarding pass was read as next year's flight. A corrected flight number kept the old
  aircraft's name. Export and import lost the partner airline and the "usual times" mark.
- **Honest words.** Forecast figures say "flights like this", because they mix a flight's own record with
  similar ones. Weather and FAA delays count only on the day. A date the flight doesn't fly on is pointed out.

One test was changed on purpose. `testTaxiingAtTheOriginIsNotADeparture` expected 20 minutes of delay for an
aircraft taxiing 20 minutes after departure time. A departure time is when it leaves the gate, so that flight
left about on time. The test now expects none, and 25 minutes after 40.

One walk-through failed once, because it was run at 10:52 pm: it adds today's DL 482, which leaves at 7:35 am, and
by then the page rightly says "Landing not confirmed". It now adds a flight that leaves at 11:30 pm.

Found last, while testing the update from build 10: My Flights could stop answering for good after a flight was
removed. The samples point to its lazy list, which now lays out all its rows at once. See STATUS.md for what is
still open.

Left alone: a flight that takes off and returns to the same airport still reads "In the air" for a while.

## Not checked

Everything above was seen in a simulator only. These need a real iPhone, or a real day:

- Scanning a boarding pass with the camera
- The widget and the Live Activity on a Lock Screen
- Following a real flight from takeoff to landing
- Alerts arriving, and opening the flight when tapped
- Background refresh, which iOS runs when it chooses
- A purchase, a restore and a refund through the App Store itself
- VoiceOver used by hand. Apple's automatic check ran on 11 screens; what it still lists is text behind the
  see-through tab bar, a switched-off button, and labels that shrink or wrap in large text
