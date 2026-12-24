#!/usr/bin/env bash
# Optional: runs the server in the background with systemd.
#   ./service.sh install    set it up and start it now and at each login
#   ./service.sh remove     stop it and undo the setup
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT="css-server.service"

case "${1:-}" in
  install)
    [[ -f $ROOT/server/srcds_run ]] || { echo "The server is not installed yet. Run ./update.sh first." >&2; exit 1; }
    mkdir -p "$UNIT_DIR"
    cat > "$UNIT_DIR/$UNIT" <<UNITFILE
[Unit]
Description=Counter-Strike: Source server

[Service]
ExecStart="$ROOT/start.sh"
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
UNITFILE
    systemctl --user daemon-reload
    systemctl --user enable --now "$UNIT"
    echo "Running. See its output with: journalctl --user -u css-server -f"
    echo "To keep it running while you're logged out: loginctl enable-linger" ;;
  remove)
    systemctl --user disable --now "$UNIT" || true
    rm -f "$UNIT_DIR/$UNIT"
    systemctl --user daemon-reload
    echo "Removed." ;;
  *) sed -n '2,4s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 1 ;;
esac
