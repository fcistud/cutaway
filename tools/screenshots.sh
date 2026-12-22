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
  # some of GitHub's Macs are slow: take it again until it's more than the launch screen's one flat colour, and has
  # stopped changing
  local last=0 now=0 try
  for try in 1 2 3 4 5 6 7 8 9 10; do
    xcrun simctl io "$SIM" screenshot --type=png "$OUT/$name.png" >/dev/null 2>&1
    now=$(stat -f%z "$OUT/$name.png")
    if [ "$now" -gt 120000 ] && [ $(( (now > last ? now - last : last - now) * 100 )) -le "$now" ]; then break; fi
    last=$now
    sleep 3
  done
  echo "took $name (look $try)"
}

WAIT=14 shoot warmup home          # the first launch is slow, and draws every sticker once
WAIT=10 shoot warmup things
rm -f "$OUT/warmup.png"
WAIT=8 shoot onboarding onboarding
WAIT=8 shoot home home
WAIT=8 shoot home-room home -lead room
for s in things thing cutout rooms videos videos-empty; do WAIT=8 shoot "$s" "$s"; done
# the camera, with the example clip standing in for a real room
for s in camera camera-hint camera-picked camera-dance camera-sharks camera-snow camera-fit camera-allsizes camera-balloon camera-cutout camera-film; do
  WAIT=12 shoot "$s" "$s"
done
for s in trace trace-height trace-doors; do WAIT=8 shoot "$s" "$s"; done
WAIT=8 shoot studio studio
WAIT=8 shoot studio-edit studio-edit
for s in room3d decorate plan comparebeds sizes numbers paint fit library tape compare overlay settings import empty card report report2; do
  shoot "$s" "$s"
done
WAIT=25 shoot video video               # the video is made first, which takes a while in the Simulator
shoot imperial-plan plan -screenshotUnits imperial
WAIT=9 shoot imperial-camera-fit camera-fit -screenshotUnits imperial

xcrun simctl ui "$SIM" appearance dark
for s in onboarding home things rooms videos room3d numbers fit; do WAIT=7 shoot "dark-$s" "$s"; done
xcrun simctl ui "$SIM" appearance light
