#!/bin/bash
# Picture of every screen, from a built simulator app.
#   SIM_UDID=<booted simulator> scripts/screens.sh <FlightDeck.app> <output folder>
# LOOKS picks from "dark light xl store" (xl = light with accessibility-size
# text, store = the sample-trip screens used for the store cards, in dark).
set -u
BID=com.personal.flightdeck
APP=${1:?app}; OUT=${2:?output folder}; mkdir -p "$OUT"
S="xcrun simctl"
$S install "$SIM_UDID" "$APP" || exit 1
$S status_bar "$SIM_UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
snap() { # scene, file, seconds
  $S launch --terminate-running-process "$SIM_UDID" $BID -FDScreenshot "$1" >/dev/null
  sleep "$3"; $S io "$SIM_UDID" screenshot "$OUT/$2.png" >/dev/null 2>&1 || echo "no picture of $2"
}
snap flights warmup 15; rm -f "$OUT/warmup.png"
for look in ${LOOKS:-dark light xl}; do
  if [ $look = xl ]; then
    $S ui "$SIM_UDID" appearance light; $S ui "$SIM_UDID" content_size accessibility-extra-large
  else
    $S ui "$SIM_UDID" appearance ${look/store/dark}; $S ui "$SIM_UDID" content_size large
  fi
  if [ $look = store ]; then
    for sc in flights add compare connection passport delays; do snap $sc store-$sc 4; done
    snap detail store-detail 14
    continue
  fi
  for sc in welcome add plus compare flights odds connection passport delays settings; do snap $sc $look-$sc 4; done
  for sc in detail tracking airports airportTraffic; do snap $sc $look-$sc 12; done
done
$S status_bar "$SIM_UDID" clear; $S uninstall "$SIM_UDID" $BID
ls "$OUT" | wc -l
