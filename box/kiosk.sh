#!/usr/bin/env bash
# Opens the face full screen. Close it with Ctrl+W or Alt+F4.
URL="http://127.0.0.1:${FACE_PORT:-8765}"

# Also works when started over SSH while the desktop is running on the Pi.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -S "$XDG_RUNTIME_DIR/wayland-0" ]; then export WAYLAND_DISPLAY=wayland-0; fi
export DISPLAY="${DISPLAY:-:0}"

if pgrep -f -- "--app=$URL" >/dev/null; then echo "The face is already open."; exit 0; fi
for _ in $(seq 1 60); do curl -fs "$URL" >/dev/null && break; sleep 1; done

BROWSER="$(command -v chromium || command -v chromium-browser)"
exec "$BROWSER" --kiosk --app="$URL" --user-data-dir="$HOME/.config/munim-face" \
  --noerrdialogs --disable-infobars --disable-session-crashed-bubble --no-first-run \
  --password-store=basic --check-for-update-interval=31536000 --overscroll-history-navigation=0
