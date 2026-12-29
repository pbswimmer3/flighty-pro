#!/bin/bash
# Compare two Release builds on one simulator: launch time, size, CPU and memory.
#   SIM_UDID=<booted> scripts/measure.sh <products folder with the UI tests> <xctestrun> <before.app> <after.app>
# The UI tests launch whichever FlightDeck.app sits in the products folder, so each round swaps it.
set -u
BID=com.personal.flightdeck
PRODUCTS=${1:?}; RUN=${2:?}; BEFORE=${3:?}; AFTER=${4:?}
app() { [ $1 = before ] && echo "$BEFORE" || echo "$AFTER"; }
for v in before after; do 
  echo "SIZE $v $(du -sk "$(app $v)" | cut -f1) KB"
  (cd "$(app $v)" && du -ak . | sort -rn | sed -n 2,9p | awk -v v=$v '{print "SIZE " v " part " $1 " KB " $2}')
done
for round in 1 2 3; do for v in before after; do
  rm -rf "$PRODUCTS/FlightDeck.app"; cp -R "$(app $v)" "$PRODUCTS/FlightDeck.app"
  xcrun simctl uninstall "$SIM_UDID" $BID
  xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$SIM_UDID" \
    -only-testing:FlightDeckUITests/LaunchPerformanceTests > launch.log 2>&1 || tail -15 launch.log
  echo "LAUNCH $v round $round $(grep -oE 'average: [0-9.]+.*values: \[[^]]*\]' launch.log | head -1)"
done; done
seconds() { ps -o time= -p "$1" | awk -F: '{s=0; for(i=1;i<=NF;i++) s=s*60+$i; print s}'; }
for sc in flights detail passport airports connection settings tracking; do for v in before after; do
  xcrun simctl install "$SIM_UDID" "$(app $v)"
  pid=$(xcrun simctl launch --terminate-running-process "$SIM_UDID" $BID -FDScreenshot $sc | awk '{print $2}'); sleep 8
  a=$(seconds $pid); sleep 10; b=$(seconds $pid)
  # rss counts system frameworks every app shares; the footprint is what iOS holds an app to.
  own=$(vmmap -summary $pid 2>/dev/null | awk '/^Physical footprint:/ {print $3}')
  echo "IDLE $sc $v cpu_percent=$(echo "($b - $a) * 10" | bc) footprint=${own:-unknown} rss_mb=$(( $(ps -o rss= -p $pid) / 1024 ))"
done; done
xcrun simctl uninstall "$SIM_UDID" $BID
