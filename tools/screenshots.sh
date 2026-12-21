#!/bin/bash
# Takes a picture of every main screen in the iPhone Simulator, in light and dark mode.
# Needs a Mac with Xcode. GitHub's Macs run it on every push and save the pictures to the "screenshots" branch.
#   tools/screenshots.sh <simulator id> <path to Cutaway.app built for the Simulator> <folder for the pictures>
# Each launch uses `-screenshots <screen>`, which resets the app and fills it with example rooms (ScreenshotMode.swift).
set -euo pipefail
SIM="$1"; APP="$2"; OUT="$3"
BUNDLE=io.github.fcistud.cutaway
mkdir -p "$OUT"

xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl ui "$SIM" appearance light
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl install "$SIM" "$APP"

shoot() {   # shoot <file name> <screen> [more launch arguments]
  local name="$1"; shift
  xcrun simctl terminate "$SIM" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$SIM" "$BUNDLE" -screenshots "$@" >/dev/null
  sleep "${WAIT:-5}"
  xcrun simctl io "$SIM" screenshot --type=png "$OUT/$name.png" >/dev/null 2>&1
  echo "took $name"
}

WAIT=12 shoot warmup home          # the first launch is slow
rm -f "$OUT/warmup.png"
# the video version (this build's default) and the room version (-lead room) open differently
WAIT=8 shoot onboarding onboarding
WAIT=8 shoot home home
WAIT=8 shoot onboarding-room onboarding -lead room
shoot home-room home -lead room
WAIT=14 shoot shot shot                 # the example clip with a T. rex, in the editor
for s in room3d decorate plan comparebeds sizes numbers paint fit library tape compare overlay settings import empty card report report2; do
  shoot "$s" "$s"
done
WAIT=25 shoot video video               # the video is made first, which takes a while in the Simulator
shoot imperial-plan plan -screenshotUnits imperial
shoot imperial-sizes sizes -screenshotUnits imperial

xcrun simctl ui "$SIM" appearance dark
for s in onboarding home room3d comparebeds numbers fit; do shoot "dark-$s" "$s"; done
WAIT=14 shoot dark-shot shot
xcrun simctl ui "$SIM" appearance light
