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
# Everything the older app had written has to be there still, word for word.
python3 -I - "$out/data-before" "$out/data-after" <<'EOF' || { echo "FAILED: data"; failed=1; }
import json, plistlib, sys
def saved(folder):
    with open(folder + "/Application Support/flights.json") as file: flights = {one["id"]: one for one in json.load(file)}
    with open(folder + "/Preferences/com.personal.flightdeck.plist", "rb") as file: settings = plistlib.load(file)
    for key, value in settings.items():
        if isinstance(value, bytes):
            try: settings[key] = json.loads(value)
            except ValueError: pass
    return {**{f"flight {one['airlineCode']} {one['flightNumber']} {key}": value for one in flights.values() for key, value in one.items()},
            **{f"setting {key}": value for key, value in settings.items()}}
before, after = map(saved, sys.argv[1:])
lost = [f"{key}: {value!r} became {after.get(key)!r}" for key, value in before.items() if after.get(key) != value and not key.endswith(" lastUpdated")]
flights = {key.rsplit(" ", 1)[0] for key in before if key.startswith("flight ")}
print(f"data: {len(flights)} flights and {sum(key.startswith('setting ') for key in before)} settings before, {len(lost)} differences after", *lost, sep="\n  ")
sys.exit(bool(lost) or len(flights) != 3)
EOF
xcrun simctl uninstall "$SIM_UDID" $BID
run newer new testAFirstStartWithoutLaunchArguments
run newer again testALaterStartHasEverything
xcrun simctl uninstall "$SIM_UDID" $BID
exit $failed
