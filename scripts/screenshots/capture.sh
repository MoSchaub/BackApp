#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Captures raw App Store screenshots on the iOS simulators listed in config.json
# by running the ReadmeScreenshots UI test once per device and language.
#
# Output: build/appstore-screenshots/raw/<device>/<lang>/<screen>.png, and the screens that
#         are also shown in the dark appearance in build/appstore-screenshots/raw/<device>/<lang>/dark/
#
# Usage: scripts/screenshots/capture.sh [device_key ...]
#   e.g. scripts/screenshots/capture.sh iphone_6_3 ipad_13
# Environment: LANGUAGES="en de" to override the languages from config.json
#              POSE_COMMAND / SCREENSHOT_COMMAND to replace duoctl for the iPhone Duo
#              TEST_TIMEOUT=900: seconds after which a hanging UI test run is stopped and tried again

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
CONFIG="$HERE/config.json"
RAW_DIR="$ROOT/build/appstore-screenshots/raw"
RESULTS_DIR="$ROOT/build/appstore-screenshots/results"
mkdir -p "$RESULTS_DIR"
DERIVED_DATA="$ROOT/build/appstore-screenshots/DerivedData"
SCHEME="Back App Debug"
TEST_ID="Back App iOSUITests/ReadmeScreenshots/testTakeReadmeScreenshots"

json() { python3 -c "import json,sys; c=json.load(open('$CONFIG')); $1"; }

LANGUAGES="${LANGUAGES:-$(json 'print(" ".join(c["languages"]))')}"
if [[ $# -gt 0 ]]; then
    DEVICES="$*"
else
    DEVICES="$(json 'print(" ".join(c["devices"].keys()))')"
fi

# Finds the UDID of the first available simulator matching one of the configured names
# (newest runtime first).
find_simulator() {
    local key="$1"
    xcrun simctl list devices available --json | python3 -c "
import json, re, sys
names = json.load(open('$CONFIG'))['devices']['$key'].get('simulators', [])
runtimes = json.load(sys.stdin)['devices']

def version(runtime):  # 'com.apple.CoreSimulator.SimRuntime.iOS-26-10' -> (26, 10)
    match = re.search(r'iOS[- ]([0-9]+(?:[.-][0-9]+)*)', runtime)
    return tuple(int(part) for part in re.split(r'[.-]', match.group(1))) if match else None

ios = sorted((r for r in runtimes if version(r)), key=version, reverse=True)
for name in names:
    for runtime in ios:
        for device in runtimes[runtime]:
            if device['name'] == name:
                print(device['udid'], device['name'], sep='\t')
                sys.exit(0)
"
}

echo "▸ Building app and UI tests"
xcodebuild build-for-testing \
    -project "$ROOT/BackApp.xcodeproj" \
    -scheme "$SCHEME" \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DERIVED_DATA" \
    -quiet

# Foldable simulators (iPhone Duo) are handled with duoctl (https://github.com/skarol/duoctl,
# `brew install skarol/tap/duoctl`), because simctl can neither fold the Duo nor screenshot
# the display that is showing. The commands can be overridden in config.json
# ("pose_command", "screenshot_command") or via $POSE_COMMAND / $SCREENSHOT_COMMAND.
template() {
    local env_value="$1" key="$2"
    if [[ -n "$env_value" ]]; then echo "$env_value"; else json "print(c['$key'])"; fi
}
fill() {   # fill <template> <udid> [pose] [path]
    local cmd="${1//\{udid\}/$2}"
    cmd="${cmd//\{pose\}/${3:-}}"
    echo "${cmd//\{path\}/${4:-}}"
}

# Folds ("close", outer display) or unfolds ("open", inner display) the simulator.
set_pose() {
    local udid="$1" pose="$2" cmd
    cmd="$(fill "$(template "${POSE_COMMAND:-}" pose_command)" "$udid" "$pose")"
    if ! command -v "${cmd%% *}" >/dev/null; then
        echo "⚠︎  ${cmd%% *} not found – install it with 'brew install skarol/tap/duoctl'. Skipping."
        return 1
    fi
    echo "  ▸ $cmd"
    eval "$cmd"
    sleep 2   # the active display switches 1–2.5 s after the hinge moves
}

# For foldables the UI test can't tell which display is live, so it asks for each
# screenshot by creating <name>.request in the output folder; this loop answers with
# the screenshot command and the test continues once <name>.png exists.
serve_screenshots() {
    local udid="$1" dir="$2" template req name cmd
    template="$(template "${SCREENSHOT_COMMAND:-}" screenshot_command)"
    while true; do
        for req in "$dir"/*.request; do
            [[ -e "$req" ]] || continue
            name="$(basename "$req" .request)"
            cmd="$(fill "$template" "$udid" "" "$dir/.$name.partial.png")"
            if eval "$cmd" >/dev/null; then
                mv "$dir/.$name.partial.png" "$dir/$name.png"
            else
                echo "    ⚠︎ screenshot failed: $cmd"
            fi
            rm -f "$req"
        done
        sleep 0.3
    done
}

# Warns when the captured screens don't have the aspect ratio of the App Store size,
# e.g. because the Duo was in the wrong pose.
check_aspect() {
    local key="$1" dir="$2"
    python3 - "$CONFIG" "$key" "$dir" <<'PY'
import json, struct, sys
from pathlib import Path
config, key, directory = sys.argv[1:]
device = json.load(open(config))["devices"][key]
w, h = sorted(device["size"])
if device.get("orientation") == "landscape":
    w, h = h, w

def exif_orientation(data):
    """EXIF orientation from a PNG's eXIf chunk (1 if there is none)."""
    pos = 8
    while pos + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        if kind == b"eXIf":
            tiff = data[pos + 8:pos + 8 + length]
            order = "<" if tiff[:2] == b"II" else ">"
            ifd = struct.unpack(order + "I", tiff[4:8])[0]
            for i in range(struct.unpack(order + "H", tiff[ifd:ifd + 2])[0]):
                entry = tiff[ifd + 2 + 12 * i:ifd + 14 + 12 * i]
                if struct.unpack(order + "H", entry[:2])[0] == 0x0112:
                    return struct.unpack(order + "H", entry[8:10])[0]
            return 1
        if kind == b"IDAT":
            return 1
        pos += 12 + length
    return 1

def displayed_size(png):
    """Pixel size as shown, i.e. after the EXIF orientation (landscape iPad captures are stored rotated)."""
    try:
        from PIL import Image, ImageOps
        return ImageOps.exif_transpose(Image.open(png)).size
    except ImportError:
        data = png.read_bytes()
        pw, ph = struct.unpack(">II", data[16:24])
        return (ph, pw) if exif_orientation(data) in (5, 6, 7, 8) else (pw, ph)

for png in sorted(Path(directory).glob("*.png")):
    pw, ph = displayed_size(png)
    if abs(pw / ph - w / h) > 0.03:
        print(f"    ⚠︎ {png.name} is {pw}×{ph}, expected the aspect ratio of {w}×{h}")
PY
}

# Runs a command, killing it after $1 seconds (macOS has no `timeout`). Returns its status, 124 on timeout.
# A UI test can hang forever when Xcode loses the simulator ("unable to connect to …lockdown").
with_timeout() {
    local seconds="$1" pid watchdog status=0 start=$SECONDS
    shift
    "$@" &
    pid=$!
    ( sleep "$seconds"; kill -TERM "$pid" 2>/dev/null; sleep 10; kill -KILL "$pid" 2>/dev/null ) 2>/dev/null &
    watchdog=$!
    wait "$pid" || status=$?
    pkill -P "$watchdog" 2>/dev/null || true   # its sleep
    kill "$watchdog" 2>/dev/null || true
    wait "$watchdog" 2>/dev/null || true
    if (( SECONDS - start >= seconds )); then
        echo "    ⚠︎ the test did not finish within $seconds s" >&2
        status=124
    fi
    return "$status"
}
# a test run takes 2–6 minutes; a hung one is stopped after this and tried again
TEST_TIMEOUT="${TEST_TIMEOUT:-900}"

# Screens that are also needed in the dark appearance (screens with "appearance" in config.json)
DARK_SCREENS="$(json 'print(",".join(dict.fromkeys(s.get("screen", s["id"]) for s in c["screens"] if s.get("appearance"))))')"

# Runs the UI test once: run_test <output folder> <language>
# Uses $key, $udid, $pose and $orientation of the current device. The test saves the screens in
# $DARK_SCREENS a second time in the dark appearance (dark-<screen>.png); they go to <output folder>/dark/.
run_test() {
    local out="$1" lang="$2" server="" attempt result dark
    mkdir -p "$out"
    if [[ -n "$pose" ]]; then
        serve_screenshots "$udid" "$out" &
        server=$!
    fi
    # The first UI test on a freshly booted simulator can fail with "Timed out while loading
    # Accessibility" (seen with iOS 26.5 on GitHub Actions), so try once more before giving up.
    # The test results show why a capture failed, the workflow uploads them then.
    for attempt in 1 2; do
        result="$RESULTS_DIR/$key-$lang-$attempt.xcresult"
        rm -rf "$result"
        if TEST_RUNNER_SCREENSHOT_DIR="$out" \
            TEST_RUNNER_SCREENSHOT_LANGUAGE="$lang" \
            TEST_RUNNER_SCREENSHOT_ORIENTATION="$orientation" \
            TEST_RUNNER_SCREENSHOT_CAPTURE="$([[ -n "$pose" ]] && echo host || echo device)" \
            TEST_RUNNER_SCREENSHOT_DARK_SCREENS="$DARK_SCREENS" \
            with_timeout "$TEST_TIMEOUT" xcodebuild test-without-building \
                -project "$ROOT/BackApp.xcodeproj" \
                -scheme "$SCHEME" \
                -destination "id=$udid" \
                -derivedDataPath "$DERIVED_DATA" \
                -only-testing:"$TEST_ID" \
                -testLanguage "$lang" \
                -resultBundlePath "$result" \
                -quiet; then
            break
        fi
        if [[ $attempt == 2 ]]; then
            echo "✗ capturing $key ($lang) failed twice, see $RESULTS_DIR" >&2
            [[ -n "$server" ]] && { kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; }
            return 1
        fi
        echo "    capturing failed, restarting the simulator and trying again"
        # a simulator whose accessibility server stopped answering stays broken until it is restarted
        [[ -n "$server" ]] && { kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; }
        xcrun simctl shutdown "$udid" || true
        prepare_simulator || { echo "✗ $key: the simulator did not come back" >&2; return 1; }
        if [[ -n "$pose" ]]; then
            serve_screenshots "$udid" "$out" &
            server=$!
        fi
    done
    [[ -n "$server" ]] && { kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; }
    for dark in "$out"/dark-*.png; do
        [[ -e "$dark" ]] || continue
        mkdir -p "$out/dark"
        mv "$dark" "$out/dark/${dark##*/dark-}"
    done
    echo "    $(find "$out" -maxdepth 1 -name '*.png' | wc -l | tr -d ' ') screenshots"
}

# Boots the simulator $udid, sets the appearance and status bar, and folds a foldable into $pose.
prepare_simulator() {
    xcrun simctl boot "$udid" 2>/dev/null || true
    xcrun simctl bootstatus "$udid" -b >/dev/null
    xcrun simctl ui "$udid" appearance light
    xcrun simctl status_bar "$udid" override \
        --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
        --cellularMode active --cellularBars 4 --operatorName "" \
        --batteryState charged --batteryLevel 100
    [[ -z "$pose" ]] || set_pose "$udid" "$pose"
}

trap 'jobs -p | xargs kill 2>/dev/null || true' EXIT

FAILED=()
for key in $DEVICES; do
    match="$(find_simulator "$key" || true)"
    if [[ -z "$match" ]]; then
        echo "⚠︎  $key: none of the configured simulators is installed – skipping"
        echo "   (compose.py will use the 'fallback' device's screenshots if configured)"
        rm -rf "${RAW_DIR:?}/$key"   # don't let screenshots of an earlier run stand in for this one
        continue
    fi
    udid="${match%%$'\t'*}"
    name="${match#*$'\t'}"

    echo "▸ $key: $name ($udid)"
    orientation="$(json "print(c['devices']['$key'].get('orientation', 'portrait'))")"
    pose="$(json "print(c['devices']['$key'].get('pose', ''))")"
    # only one simulator at a time: the runners have little memory, and with a second one still
    # running (the Duo is kept booted between its poses) Xcode lost the connection to the iPad
    xcrun simctl list devices booted -j | python3 -c "
import json, sys
for devices in json.load(sys.stdin)['devices'].values():
    for device in devices:
        if device['udid'] != '$udid':
            print(device['udid'])
" | while read -r other; do xcrun simctl shutdown "$other" || true; done
    if ! prepare_simulator; then
        xcrun simctl shutdown "$udid" || true
        rm -rf "${RAW_DIR:?}/$key"   # use the fallback device instead of an earlier run's screenshots
        continue
    fi

    for lang in $LANGUAGES; do
        out="$RAW_DIR/$key/$lang"
        rm -rf "$out"
        mkdir -p "$out"
        echo "  ▸ $lang ($orientation)"
        if ! run_test "$out" "$lang"; then
            # carry on with the other devices; compose.py then uses the fallback device for this one
            # (if it has one), but the run fails, so nothing is uploaded to App Store Connect
            FAILED+=("$key")
            rm -rf "${RAW_DIR:?}/$key"
            break
        fi
        check_aspect "$key" "$out"
        if [[ -d "$out/dark" ]]; then check_aspect "$key" "$out/dark"; fi
    done

    xcrun simctl status_bar "$udid" clear
    # keep foldables booted so the next pose can be applied without re-folding from scratch
    [[ -z "$pose" ]] && { xcrun simctl shutdown "$udid" || true; }
done

if [[ ${#FAILED[@]} -gt 0 ]]; then
    echo "✗ capturing failed for ${FAILED[*]}; the other devices' raw screenshots are in $RAW_DIR" >&2
    exit 1
fi
echo "✓ Raw screenshots in $RAW_DIR"
