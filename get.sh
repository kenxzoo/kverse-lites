#!/usr/bin/env bash
# Installer satu baris kverse-lites
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Jalankan sebagai root (sudo -i)"; exit 1; }
DIR=/opt/kverse-lites
apt-get update -q
apt-get install -yq git curl
if [ -d "$DIR/.git" ]; then
  git -C "$DIR" checkout -q -- package-lock.json
  git -C "$DIR" pull --ff-only
else
  git clone https://github.com/kenxzoo/kverse-lites.git "$DIR"
fi
exec bash "$DIR/install.sh"
