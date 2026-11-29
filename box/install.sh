#!/usr/bin/env bash
# Run once on the Raspberry Pi, inside the copied folder:  bash install.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

# Files copied from Windows may carry CRLF line endings.
sed -i 's/\r$//' ./*.sh .env 2>/dev/null || true

echo "== system packages =="
sudo apt-get update
sudo apt-get install -y python3-venv libportaudio2 pulseaudio-utils espeak-ng unzip wget curl fonts-noto-core
sudo apt-get install -y chromium || sudo apt-get install -y chromium-browser

echo "== python packages =="
python3 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -r requirements.txt

echo "== wake word model (about 40 MB) =="
if [ ! -d models/vosk-wake ]; then
  mkdir -p models
  wget -O models/model.zip https://alphacephei.com/vosk/models/vosk-model-small-hi-0.22.zip
  unzip -q -o models/model.zip -d models
  mv models/vosk-model-small-hi-0.22 models/vosk-wake
  rm models/model.zip
fi

[ -f .env ] || cp .env.example .env
chmod 600 .env

echo
echo "Done. Next:"
echo "  1. nano .env                 (set BACKEND_URL and BOX_API_KEY)"
echo "  2. Pair the Bluetooth speaker and choose it as the output device"
echo "  3. bash run.sh --test-audio"
echo "  4. bash run.sh               (in one terminal)"
echo "  5. bash kiosk.sh             (shows the face on the screen)"
echo "  6. bash autostart.sh         (optional: start both on every boot)"
