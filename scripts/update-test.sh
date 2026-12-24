#!/bin/bash
# Does an update keep everything? Runs the older app and fills it, puts this
# version over it, and looks. Then the same for a new phone, without an update.
#   SIM_UDID=<booted simulator> scripts/update-test.sh <commit of the older version> <folder for builds and results>
# The app is started without launch arguments, as on a real phone.
set -u
BID=com.personal.flightdeck
old=${1:?commit}; out=${2:?folder}; mkdir -p "$out"; out=$(cd "$out" && pwd); cd "$(dirname "$0")/.."
build() { # folder of the source, name
  (cd "$1" && xcodebuild -project FlightDeck.xcodeproj -scheme FlightDeckUI -destination "id=$SIM_UDID" -jobs 3 \
    -derivedDataPath "$out/$2" build-for-testing) > "$out/$2.log" 2>&1 || { echo "$2 doesn't build"; exit 1; }
}
rm -rf "$out/source" && mkdir "$out/source" && git archive "$old" | tar -x -C "$out/source"
# The older app, driven by today's test.
cp FlightDeckUITests/UpdateTests.swift "$out/source/FlightDeckUITests/"
build "$out/source" older; build . newer
failed=0
run() { # which build, part, test
  rm -rf "$out/$2.xcresult"
  TEST_RUNNER_FD_PART=$2 xcodebuild test-without-building -xctestrun "$(ls "$out/$1"/Build/Products/*.xctestrun)" -destination "id=$SIM_UDID" \
    -parallel-testing-enabled NO -resultBundlePath "$out/$2.xcresult" -only-testing:"FlightDeckUITests/UpdateTests/$3" > "$out/$2.log" 2>&1
  local rc=$?
  grep -E "error:|Test Case.*(passed|failed|skipped)" "$out/$2.log"
  [ $rc = 0 ] && ! grep -q "skipped (" "$out/$2.log" || { echo "FAILED: $2"; failed=1; }
}
keep() { # what the app has written, for comparing
  local data; data=$(xcrun simctl get_app_container "$SIM_UDID" $BID data) && rm -rf "$out/data-$1" && mkdir "$out/data-$1" &&
    cp -R "$data/Library/Preferences" "$data/Library/Application Support" "$data/Documents" "$out/data-$1/" 2>/dev/null
}
xcrun simctl uninstall "$SIM_UDID" $BID
run older old testAFirstStartWithoutLaunchArguments; keep before
run newer updated testALaterStartHasEverything; keep after
xcrun simctl uninstall "$SIM_UDID" $BID
run newer new testAFirstStartWithoutLaunchArguments
run newer again testALaterStartHasEverything
xcrun simctl uninstall "$SIM_UDID" $BID
exit $failed
