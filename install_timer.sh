#!/usr/bin/env bash
set -euo pipefail

cd /home/rolf/proj/artigos

mkdir -p "$HOME/.config/systemd/user" logs
chmod +x run_openalex.sh

cp systemd/openalex.service "$HOME/.config/systemd/user/openalex.service"
cp systemd/openalex.timer "$HOME/.config/systemd/user/openalex.timer"

systemctl --user daemon-reload
systemctl --user enable --now openalex.timer
systemctl --user list-timers --all | rg openalex || true

