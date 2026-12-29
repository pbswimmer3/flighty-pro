#!/bin/bash
# Boot a simulator on a GitHub runner and put its id in SIM_UDID for later steps.
#   scripts/ci-simulator.sh "iPhone 17"         newest iOS on the machine
#   scripts/ci-simulator.sh "iPhone 17" 26-2    that iOS
# A fresh runner can take a while to list any simulator at all, so this asks until it does.
set -u
want=${1:?device name}
version=${2:-[0-9-]+}
for try in $(seq 1 30); do
  runtime=$(xcrun simctl list runtimes available 2>/dev/null | tr ' ' '\n' | grep -oE 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-'"$version"'$' | sort -V | tail -1)
  [ -n "$runtime" ] && break
  sleep 5
done
[ -n "${runtime:-}" ] || { echo "no iOS simulator runtime on this machine"; xcrun simctl list runtimes; exit 1; }
udid=$(xcrun simctl create overhaul "$want" "$runtime") || { xcrun simctl list devicetypes; exit 1; }
xcrun simctl boot "$udid" && xcrun simctl bootstatus "$udid" -b > /dev/null || exit 1
echo "$want on $runtime: $udid"
echo "SIM_UDID=$udid" >> "$GITHUB_ENV"
