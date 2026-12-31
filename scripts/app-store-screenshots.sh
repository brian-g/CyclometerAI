#!/usr/bin/env bash
#
# Take the raw App Store captures (#655): the real app on a simulator, replaying the ride in
# assets/app-store/ride/. Sketch adds the frames and captions afterwards.
#
#   scripts/app-store-screenshots.sh                 every device
#   scripts/app-store-screenshots.sh iphone          one or more of: iphone, duo, duo-open
#   APP=/path/to/Cyclometer.app scripts/app-store-screenshots.sh iphone
#
# Images land in assets/app-store/captures/<device>/ (not in git), light and dark, each beside a .txt
# of the numbers on it. The numbers are the same on every run; map tiles can differ.
#
# How it works
# ------------
# `-replayRide` (Cyclometer/Cyclometer/Replay/, simulator Debug builds only) resumes the ride from
# just before a named moment, plays it to that moment and stops time at 9:41. The app then writes
# the .txt, which is this script's cue to capture. Light and dark are the same stopped launch.
#
# The rider's dot is MapKit's own and follows the simulator's location, not the app's, so the same
# stretch of track is fed to `simctl location`.
#
# Each device is a simulator of this script's own, created if needed and left running. `simctl`
# can't open an iPhone Duo and a reboot closes it, so a UI test (DuoHingeTests) opens it when its
# inner display is dark. That needs the script's own build, so not APP, which skips it.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RIDE="$ROOT/assets/app-store/ride/hero-ride.gpx"
OUT="$ROOT/assets/app-store/captures"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/AppStoreScreenshots"
RUNTIME="com.apple.CoreSimulator.SimRuntime.iOS-27-3"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# moment, then screen. An open Duo shows both dashboard pages at once.
SHOTS="cruise:dashboard1 radar:dashboard1 climb:dashboard2 climb:addWidget cruise:startSheet cruise:rideDetail cruise:routeDetail"
OPEN_SHOTS="radar:dashboard1 climb:dashboard1 climb:addWidget cruise:startSheet cruise:rideDetail cruise:routeDetail"

build() {
  xcodebuild build-for-testing -quiet -project "$ROOT/Cyclometer/Cyclometer.xcodeproj" -scheme Cyclometer \
    -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath "$DERIVED"
}

simulator() { # name, device type
  local udid
  udid="$(xcrun simctl list devices --json | NAME="$1" RUNTIME="$RUNTIME" python3 -c '
import json, os, sys
devices = json.load(sys.stdin)["devices"].get(os.environ["RUNTIME"], [])
print(next((d["udid"] for d in devices if d["name"] == os.environ["NAME"] and d.get("isAvailable")), ""))')"
  [ -n "$udid" ] || udid="$(xcrun simctl create "$1" "com.apple.CoreSimulator.SimDeviceType.$2" "$RUNTIME")"
  echo "$udid"
}

capture() { # udid, display, file
  xcrun simctl io "$1" screenshot --display="$2" "$3" >/dev/null 2>&1
}

# A display that is off captures as solid black, which compresses to almost nothing.
is_dark() { # udid, display
  capture "$1" "$2" "$WORK/$1-probe.png"
  [ "$(stat -f %z "$WORK/$1-probe.png")" -lt 200000 ]
}

open_duo() { # udid
  is_dark "$1" 3 || return 0
  local run
  run="$(find "$DERIVED/Build/Products" -maxdepth 1 -name '*.xctestrun' 2>/dev/null | head -1)"
  [ -n "$run" ] || { echo "error: the iPhone Duo is closed, and opening it needs a build; run without APP." >&2; return 1; }
  # Parallel testing would open a clone of the simulator instead.
  xcodebuild test-without-building -quiet -xctestrun "$run" -destination "id=$1" -parallel-testing-enabled NO \
    -only-testing:CyclometerUITests/DuoHingeTests/testOpen
  sleep 3 # The unfolding animation.
  ! is_dark "$1" 3 || { echo "error: the iPhone Duo didn't open." >&2; return 1; }
}

# The track up to a moment, for the rider's dot. The app knows when its moments are; ask its source.
waypoints() { # moment
  python3 - "$RIDE" "$ROOT/Cyclometer/Cyclometer/Replay/ReplayMoment.swift" "$1" <<'PY'
import re, sys
from datetime import datetime
from xml.etree import ElementTree

ride, moments, moment = sys.argv[1:]
holds_at = float(re.search(rf"case \.{moment}: ([\d_]+)", open(moments).read())[1].replace("_", ""))
root = ElementTree.parse(ride).getroot()
gpx = {"g": root.tag[1:].split("}")[0]}
date = lambda element: datetime.fromisoformat(element.find("g:time", gpx).text.replace("Z", "+00:00"))
start = date(root.find("g:metadata", gpx))
for point in root.iterfind(".//g:trkpt", gpx):
    if holds_at - 20 <= (date(point) - start).total_seconds() <= holds_at:
        print(f"{point.get('lat')},{point.get('lon')}")
PY
}

accepted_size() { # file
  local size
  size="$(sips -g pixelWidth -g pixelHeight "$1" | awk '/pixel/ { print $2 }' | paste -sd x -)"
  case "$size" in
    1320x2868 | 1398x2034 | 2034x1398 | 2007x2853 | 2853x2007) ;;
    *) echo "error: $1 is $size, which App Store Connect doesn't take." >&2; return 1 ;;
  esac
}

shoot() { # udid, display, folder, moment, screen
  local udid="$1" display="$2" folder="$3" moment="$4" screen="$5"
  local name="$folder/$moment-$screen" track="$WORK/$1-track.txt" waited=0 appearance
  waypoints "$moment" >"$track"
  rm -f "$name.txt"
  xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl ui "$udid" appearance light
  xcrun simctl location "$udid" set "$(head -1 "$track")"
  xcrun simctl launch "$udid" "$BUNDLE" -replayRide "$moment" -replayFile "$RIDE" \
    -replayScreen "$screen" -replayReady "$name.txt" >/dev/null
  # Faster than the ride, so the dot is there first.
  xcrun simctl location "$udid" start --speed=20 - <"$track" >/dev/null 2>&1
  until [ -f "$name.txt" ]; do
    [ "$waited" -lt 90 ] || { echo "error: $name never became ready." >&2; return 1; }
    sleep 1
    waited=$((waited + 1))
  done
  for appearance in light dark; do
    xcrun simctl ui "$udid" appearance "$appearance"
    sleep 6 # Map tiles.
    capture "$udid" "$display" "$name-$appearance.png"
    accepted_size "$name-$appearance.png"
  done
  echo "$(basename "$folder"): $moment $screen"
}

device() { # iphone, duo or duo-open
  local udid display shots shot folder="$OUT/$1"
  case "$1" in
    iphone) udid="$(simulator "Screenshots iPhone" iPhone-18-Pro-Max)" display=1 shots="$SHOTS" ;;
    duo) udid="$(simulator "Screenshots Duo" iPhone-Duo)" display=1 shots="$SHOTS" ;;
    duo-open) udid="$(simulator "Screenshots Duo Open" iPhone-Duo)" display=3 shots="$OPEN_SHOTS" ;;
  esac
  mkdir -p "$folder"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  [ "$1" != duo-open ] || open_duo "$udid"
  xcrun simctl install "$udid" "$APP"
  # After the install: without it the map widget never settles.
  xcrun simctl privacy "$udid" grant location-always "$BUNDLE"
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState discharging --batteryLevel 100 \
    --wifiBars 3 --cellularMode active --cellularBars 4
  # The first switch after a boot can leave the Dynamic Island in a capture.
  xcrun simctl ui "$udid" appearance dark
  sleep 2
  for shot in $shots; do
    shoot "$udid" "$display" "$folder" "${shot%%:*}" "${shot##*:}"
  done
}

[ $# -gt 0 ] || set -- iphone duo duo-open
for name in "$@"; do
  case "$name" in iphone | duo | duo-open) ;; *) echo "error: no device \"$name\"." >&2; exit 1 ;; esac
done

if [ -z "${APP:-}" ]; then
  echo "Building..."
  build
  APP="$DERIVED/Build/Products/Debug-iphonesimulator/Cyclometer.app"
fi
BUNDLE="$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")"

pids=""
for name in "$@"; do
  device "$name" &
  pids="$pids $!"
done
failed=0
for pid in $pids; do wait "$pid" || failed=1; done
[ "$failed" = 0 ] || { echo "error: some captures failed." >&2; exit 1; }
echo "Captures are in $OUT"
