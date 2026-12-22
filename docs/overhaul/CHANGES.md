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

## Tests

There were none before. Now 168 unit tests and three walk-throughs, run on GitHub's machines on an iOS 26.2
simulator. The walk-throughs start from a fresh install: add a real flight by number, remove it, undo, remove it
again; look up a number that isn't in the timetable; buy Plus through the screens. The purchase tests cover
buying, reopening, restoring and a refund, against a local test store and not Apple's.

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
