#!/usr/bin/env bash
# Runs the smoke test unattended on an iOS simulator or an Android emulator/device, including
# sending the app to the background and back. Exits 1 if a check fails or the run does not finish.
#
#   example/scripts/run_smoke_test.sh <device id>      (ids: fvm flutter devices)
set -uo pipefail

DEVICE="${1:?device id, see: fvm flutter devices}"
cd "$(dirname "$0")/.."
LOG="$(mktemp -t upshot_smoke)"
FLUTTER="$( [ -x ../.fvm/flutter_sdk/bin/flutter ] && echo ../.fvm/flutter_sdk/bin/flutter || echo flutter )"
ADB="$(command -v adb || echo "$HOME/Library/Android/sdk/platform-tools/adb")"
IOS_APP=com.purpletalk.upshot
ANDROID_APP=com.upshot.flutter_upshot_plugin_example

if xcrun simctl list devices 2>/dev/null | grep -q "$DEVICE"; then
  leave() { xcrun simctl launch "$DEVICE" com.apple.Preferences; }
  come_back() { xcrun simctl launch "$DEVICE" "$IOS_APP"; }
  # Restarting the home screen is the only way to close a permission dialog nobody answered.
  close_dialogs() { xcrun simctl spawn "$DEVICE" launchctl stop com.apple.SpringBoard; }
else
  leave() { "$ADB" -s "$DEVICE" shell input keyevent KEYCODE_HOME; }
  come_back() { "$ADB" -s "$DEVICE" shell am start -n "$ANDROID_APP/.MainActivity"; }
  close_dialogs() { "$ADB" -s "$DEVICE" shell am force-stop com.google.android.permissioncontroller; "$ADB" -s "$DEVICE" shell am force-stop "$ANDROID_APP"; }
fi

# A dialog left open by an earlier run would cover the app and stop the test. The test's last step
# opens one, so this also runs at the end.
close_dialogs >/dev/null 2>&1

"$FLUTTER" run -d "$DEVICE" --dart-define=SMOKE_TEST=true >"$LOG" 2>&1 </dev/null &
RUN=$!
trap 'kill $RUN 2>/dev/null; close_dialogs >/dev/null 2>&1' EXIT

handled=0
built=
deadline=$((SECONDS + ${SMOKE_TIMEOUT:-900}))
until grep -q "\[SMOKE\] DONE" "$LOG"; do
  if [ $SECONDS -gt $deadline ] || ! kill -0 $RUN 2>/dev/null; then
    tail -40 "$LOG"
    echo "The smoke test did not finish. Log: $LOG"
    exit 1
  fi
  if [ -z "$built" ]; then
    grep -Eq "Xcode build done|Built build/app" "$LOG" && built=$SECONDS
  elif ! grep -q "\[SMOKE\]" "$LOG" && [ $((SECONDS - built)) -gt 180 ]; then
    tail -40 "$LOG"
    echo "No result 3 minutes after the build: the app probably crashed at launch. Log: $LOG"
    exit 1
  fi
  requests=$(grep -c "\[SMOKE\] BACKGROUND" "$LOG")
  if [ "$requests" -gt "$handled" ]; then
    handled=$requests
    seconds=$(grep "\[SMOKE\] BACKGROUND" "$LOG" | tail -1 | tr -dc '0-9 ' | awk '{print $NF}')
    leave >/dev/null
    sleep "$seconds"
    come_back >/dev/null
  fi
  sleep 1
done

grep "\[SMOKE\]" "$LOG" | grep -v BACKGROUND
echo "Log: $LOG"
! grep -q "\[SMOKE\] FAILED" "$LOG"
