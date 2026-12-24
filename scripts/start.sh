#!/usr/bin/env bash
# Starts the server in this terminal. Type "quit" to stop it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="$ROOT/server"
GAME_DIR="$SERVER_DIR/cstrike"

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "don't run the server with sudo. Run it as your normal user."
[[ -f $SERVER_DIR/srcds_run ]] || die "the server isn't installed yet. Run ./update.sh first."
[[ -d $GAME_DIR/addons/sourcemod ]] || die "the bhop plugins are missing. Run the installer again."

# shellcheck source=settings.conf
. "$ROOT/settings.conf"

[[ $PORT =~ ^[0-9]+$ ]] || die "PORT in settings.conf must be a number."
[[ $MAX_PLAYERS =~ ^[0-9]+$ ]] || die "MAX_PLAYERS in settings.conf must be a number."
[[ $TICKRATE =~ ^[0-9]+$ ]] || die "TICKRATE in settings.conf must be a number."
[[ $CHAT_INTERVAL =~ ^[0-9]+$ ]] || die "CHAT_INTERVAL in settings.conf must be a number."
[[ $START_MAP =~ ^[^[:space:]/]+$ ]] || die "START_MAP in settings.conf isn't a valid map name."
if [[ $START_MAP =~ ^(bhop|surf|kz|xc)_ && ! -f $GAME_DIR/maps/$START_MAP.bsp ]]; then
  die "the map $START_MAP isn't installed. Run ./get-maps.sh starter, or ./get-maps.sh add $START_MAP"
fi

args=(-game cstrike -console -usercon -tickrate "$TICKRATE"
      +ip 0.0.0.0 -port "$PORT" +maxplayers "$MAX_PLAYERS")

case "$CONNECT_MODE" in
  relay)
    args+=(-enablefakeip +sv_lan 0)
    note="Steam relay. Look below for \"FakeIP allocation succeeded\" and send friends that address." ;;
  direct)
    args+=(+sv_lan 0)
    note="Direct. Players use your public IP and port $PORT (UDP $PORT must be forwarded)." ;;
  lan)
    args+=(+sv_lan 1)
    note="Local network only. Players use this computer's local IP and port $PORT." ;;
  *) die "CONNECT_MODE in settings.conf must be relay, direct or lan." ;;
esac

if [[ -n ${STEAM_TOKEN:-} ]]; then
  args+=(+sv_setsteamaccount "$STEAM_TOKEN")
fi
args+=(+map "$START_MAP")

# Copy your configs into the server.
SM_DIR="$GAME_DIR/addons/sourcemod"
mkdir -p "$GAME_DIR/cfg/sourcemod"
cp "$ROOT/config/server.cfg" "$ROOT/config/mapcycle.txt" "$GAME_DIR/cfg/"
install -m 600 "$ROOT/config/private.cfg" "$GAME_DIR/cfg/private.cfg"
cp "$ROOT/config/admins.ini" "$SM_DIR/configs/admins_simple.ini"
cp "$ROOT/config/skins.txt" "$SM_DIR/configs/tunghop_skins.txt"
touch "$ROOT/config/weapon-skins.txt"
cp "$ROOT/config/weapon-skins.txt" "$SM_DIR/configs/tunghop_weapons.txt"
for folder in models materials; do
  if [[ -d $ROOT/skins/$folder ]]; then cp -Ru "$ROOT/skins/$folder" "$GAME_DIR/"; fi
done

# Where players download maps and skins from.
if [[ -n ${FASTDL_URL:-} ]]; then
  [[ $FASTDL_URL =~ ^https?://[^[:space:]\"\;]+$ ]] || die "FASTDL_URL in settings.conf isn't a web address."
  download_url="${FASTDL_URL%/}/"
  python3 "$ROOT/fastdl.py" "${FASTDL_PORT:-27080}" &
else
  download_url="http://main.fastdl.me/"
fi
printf 'sv_downloadurl "%s"\n' "$download_url" > "$GAME_DIR/cfg/fastdl.cfg"

# Welcome screen. The first line of motd.txt is the heading and the rest is
# shown exactly as typed. The game ignores a welcome screen over 2048 bytes.
motd="$(tr -d '\r' < "$ROOT/config/motd.txt")"
html="$(sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g' <<<"$motd")"
heading="$(head -n 1 <<<"$html")"
art="$(tail -n +2 <<<"$html" | sed '/./,$!d')"
printf '%s\n' "$motd" > "$GAME_DIR/cfg/motd_text.txt"
cat > "$GAME_DIR/cfg/motd.txt" <<HTML
<!DOCTYPE html><html><head><meta charset="utf-8"><title>$heading</title><style>
body{margin:0;padding:8vh 16px;background:#14161f;color:#e8eaf2;text-align:center;font-family:Verdana,sans-serif}
h1{margin:0 0 28px;font-size:34px;font-weight:bold}
pre{display:inline-block;margin:0;text-align:left;color:#8fdc7c;font:bold 15px/1.25 "Courier New","Liberation Mono",monospace}
</style></head><body><h1>$heading</h1><pre>$art</pre></body></html>
HTML
for file in motd.txt motd_text.txt; do
  size="$(wc -c < "$GAME_DIR/cfg/$file")"
  if (( size > 2048 )); then
    echo "Warning: config/motd.txt is too long by about $(( size - 2048 )) characters, so the game won't show it."
    break
  fi
done

# Chat messages. The timer plugin won't load with an empty list, so keep one
# entry and switch the messages off instead.
messages="$(tr -d '\r\\' < "$ROOT/config/chat-messages.txt" | sed -E '/^[[:space:]]*(\/\/|$)/d' | tr '"' "'")"
if [[ -z $messages ]]; then
  messages="tungHop"
  CHAT_INTERVAL=0
fi
{
  echo '"Advertisements"'
  echo '{'
  awk '{ printf "\t\"%d\" \"%s\"\n", NR - 1, $0 }' <<<"$messages"
  echo '}'
} > "$SM_DIR/configs/shavit-advertisements.cfg"

misc="$GAME_DIR/cfg/sourcemod/plugin.shavit-misc.cfg"
touch "$misc"
sed -i '/^shavit_misc_advertisementinterval /d' "$misc"
printf 'shavit_misc_advertisementinterval "%s"\n' "$CHAT_INTERVAL" >> "$misc"

echo "Connection: $note"
echo "Players join by opening the game console and typing: connect ADDRESS:PORT"
echo

cd "$SERVER_DIR"
export HOME="$ROOT/.runtime"
exec ./srcds_run "${args[@]}"
