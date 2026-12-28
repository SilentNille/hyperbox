#!/usr/bin/env bash
# Starts the AppImage with the demo in chat mode on a virtual screen, on a clean Ubuntu 24.04 with
# the base libraries of smoke.sh, and fails when no window with content comes up, when the app ends,
# or when the build is not the Chat profile without updates. Run it as root, after smoke.sh:
#   /p/appimage/start.sh <AppImage> <folder for the log and the screenshot>
set -euo pipefail
appimage=$1
out=$2
apt-get install -y -qq --no-install-recommends xvfb x11-utils imagemagick dbus libgl1-mesa-dri >/dev/null
HOME=$(mktemp -d)
export HOME DISPLAY=:99 LANG=C.UTF-8 APPIMAGE_EXTRACT_AND_RUN=1
mkdir "$HOME/.hyperbox-chat"
printf '[appearance]\nmailView=chat\n' > "$HOME/.hyperbox-chat/settings.conf"
Xvfb "$DISPLAY" -screen 0 1440x900x24 >/dev/null 2>&1 &
sleep 2
dbus-run-session -- "$appimage" --demo > "$out/app.log" 2>&1 &
app=$!
fail() { echo "$1"; cat "$out/app.log"; exit 1; }

# A window of the app, not one of Qt's 1x1 helper windows.
window() { xwininfo -root -tree | grep -i hyperbox | grep -qE ' [0-9]{3,4}x[0-9]{3,4}\+'; }
for _ in $(seq 60); do
  window && break
  kill -0 "$app" 2>/dev/null || fail "the app ended before it showed a window"
  sleep 1
done
window || fail "no window after 60 seconds"
sleep 10
kill -0 "$app" 2>/dev/null || fail "the app ended after it showed its window"
import -window root "$out/demo.png"
colors=$(identify -format %k "$out/demo.png")
[ "$colors" -gt 200 ] || fail "the window is empty ($colors colors)"
grep -q "(Chat profile, source build)" "$out/app.log" || fail "not the Chat profile without updates"
! grep -E "panicked|failed to load component|is not a type" "$out/app.log" || fail "errors in the log"
echo "the demo runs ($colors colors on the screen)"
