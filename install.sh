#!/bin/bash
set -euo pipefail

INSTALL_DIR="/home/kitchen/tempest-station"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/dodger6/tempest-station/main}"
USER_NAME="${SUDO_USER:-kitchen}"
HOME_DIR="$(eval echo ~"$USER_NAME")"

echo "[1/5] Downloading tempest-station.tgz..."
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
curl -fsSL "$REPO_RAW/tempest-station.tgz" -o "$TMP_DIR/tempest-station.tgz"

echo "[2/5] Installing to $INSTALL_DIR..."
if [ -d "$INSTALL_DIR" ]; then
  rm -rf "${INSTALL_DIR}.prev"
  mv "$INSTALL_DIR" "${INSTALL_DIR}.prev"
fi
mkdir -p "$INSTALL_DIR"
tar -xzf "$TMP_DIR/tempest-station.tgz" -C "$INSTALL_DIR"
chmod +x "$INSTALL_DIR/kiosk.sh"
chown -R "$USER_NAME:$USER_NAME" "$INSTALL_DIR"

echo "[3/5] Installing systemd service tempest-station.service..."
cat <<UNIT | sudo tee /etc/systemd/system/tempest-station.service >/dev/null
[Unit]
Description=Tempest Station Weather Display
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$USER_NAME
WorkingDirectory=$INSTALL_DIR
Environment=WFPICONSOLE_INI=$HOME_DIR/wfpiconsole/wfpiconsole.ini
ExecStart=/usr/bin/python3 $INSTALL_DIR/app.py --host 0.0.0.0 --port 8095
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable --now tempest-station.service

echo "[4/5] Verifying live health on port 8095..."
for i in $(seq 1 20); do
  if curl -sf http://localhost:8095/api/health >/dev/null; then
    break
  fi
  sleep 1
done
curl -sf http://localhost:8095/api/health
echo ""

echo "[5/5] Updating labwc autostart (backing up existing autostart)..."
AUTOSTART="$HOME_DIR/.config/labwc/autostart"
if [ -f "$AUTOSTART" ]; then
  if [ ! -f "${AUTOSTART}.wxdash.bak" ]; then
    cp "$AUTOSTART" "${AUTOSTART}.wxdash.bak"
  fi
  sed -i 's|/home/kitchen/wxdash/kiosk.sh|/home/kitchen/tempest-station/kiosk.sh|g' "$AUTOSTART"
  if ! grep -q "tempest-station/kiosk.sh" "$AUTOSTART"; then
    echo "$INSTALL_DIR/kiosk.sh &" >> "$AUTOSTART"
  fi
fi

echo "Install complete. Stopping wxdash-update.timer and wxdash.service (kept installed for rollback)..."
sudo systemctl disable --now wxdash-update.timer 2>/dev/null || true
sudo systemctl disable --now wxdash.service 2>/dev/null || true

echo "DONE"
