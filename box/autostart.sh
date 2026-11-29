#!/usr/bin/env bash
# Starts the soundbox and the face on every boot (needs desktop auto login).
set -euo pipefail
DIR="$(dirname "$(readlink -f "$0")")"

mkdir -p ~/.config/systemd/user ~/.config/autostart
cat > ~/.config/systemd/user/munim-box.service <<EOF
[Unit]
Description=Munim soundbox
After=pipewire.service pipewire-pulse.service

[Service]
ExecStart=/usr/bin/env bash "$DIR/run.sh"
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF

cat > ~/.config/autostart/munim-face.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Munim face
Exec=bash "$DIR/kiosk.sh"
EOF

# Raspberry Pi OS with labwc reads its own autostart file; kiosk.sh opens only once.
if [ -d /etc/xdg/labwc ] || [ -d ~/.config/labwc ]; then
  mkdir -p ~/.config/labwc
  touch ~/.config/labwc/autostart
  grep -qF "$DIR/kiosk.sh" ~/.config/labwc/autostart || echo "bash \"$DIR/kiosk.sh\" &" >> ~/.config/labwc/autostart
fi

systemctl --user daemon-reload
systemctl --user enable --now munim-box.service
echo "Autostart enabled. Logs: journalctl --user -u munim-box -f"
