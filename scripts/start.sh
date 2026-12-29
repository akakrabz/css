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

# Only one server can use this folder at a time, here or in Docker. The lock is
# released when the server stops.
mkdir -p "$ROOT/.runtime"
exec 9>"$ROOT/.runtime/lock"
flock -n 9 || die "this server is already running, or updating, on this computer or in Docker."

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

args=(-game cstrike -console -condebug -usercon -tickrate "$TICKRATE"
      +ip 0.0.0.0 -port "$PORT" +maxplayers "$MAX_PLAYERS")

case "$CONNECT_MODE" in
  relay)
    args+=(-enablefakeip +sv_lan 0)
    note="Steam relay. Look below for \"FakeIP allocation succeeded\". That address works for everyone. Your home IP won't." ;;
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

SM_DIR="$GAME_DIR/addons/sourcemod"
mkdir -p "$GAME_DIR/cfg/sourcemod"

# Color names and gradients. Other settings can use these or web color codes.
declare -A colors

# Turns "pink" or "FF69B4" into a color code, and "pink-blue" into codes with a
# "-" between them. Fails if it isn't a color, or has more than 8.
find_colors() {
  local part code result="" parts
  IFS=- read -ra parts <<<"$1"
  for part in "${parts[@]}"; do
    part="${part//[[:space:]]/}"
    code="${part#\#}"
    if [[ ! $code =~ ^[0-9A-Fa-f]{6}$ ]]; then
      [[ $part =~ ^[A-Za-z]+$ ]] || return 1
      code="${colors[${part,,}]:-}"
      [[ -n $code ]] || return 1
    fi
    result+="${result:+-}$code"
  done
  [[ $result =~ ^.{6}(-.{6}){0,7}$ && $1 != *- ]] && printf '%s' "$result"
}

color_script='s/\{#?([0-9A-Fa-f]{6})\}/{RGB}\1/g'
: > "$SM_DIR/configs/tunghop_colors.txt"
while IFS='=' read -r name code; do
  read -r name <<<"$name"
  read -r code <<<"${code:-}"
  [[ -n $name ]] || continue
  if [[ ! $name =~ ^[a-z]{1,15}$ ]] || ! code="$(find_colors "$code")"; then
    die "\"$name\" in config/colors.txt or gradients.txt isn't written as: name = FF69B4, or name = pink-blue. Names need to be in small letters."
  fi
  colors[$name]="$code"
  color_script+="; s/\\{$name\\}/{RGB}${code:0:6}/g"
  printf '%s = %s\n' "$name" "$code" >> "$SM_DIR/configs/tunghop_colors.txt"
done < <(cat "$ROOT/config/colors.txt" "$ROOT/config/gradients.txt" | tr -d '\r' | sed 's#//.*##')

# Turns {pink} and {FF69B4} into the form the timer uses. Gradients only work in
# tags, so one of those becomes its first color.
fill_colors() { sed -E "$color_script" "$1"; }

# Copy your configs into the server.
cp "$ROOT/config/server.cfg" "$ROOT/config/mapcycle.txt" "$GAME_DIR/cfg/"
install -m 600 "$ROOT/config/private.cfg" "$GAME_DIR/cfg/private.cfg"
touch "$GAME_DIR/cfg/banned_user.cfg" "$GAME_DIR/cfg/banned_ip.cfg"
cp "$ROOT/config/admins.ini" "$SM_DIR/configs/admins_simple.ini"
cp "$ROOT/config/admin-menu.cfg" "$SM_DIR/configs/adminmenu_custom.txt"
fill_colors "$ROOT/config/chat-titles.cfg" > "$SM_DIR/configs/shavit-chat.cfg"
touch "$ROOT/config/tags.txt"
ln -sfn "$ROOT/config/tags.txt" "$SM_DIR/configs/tunghop_tags.txt" # !settag saves to your file
cp "$ROOT/config/skins.txt" "$SM_DIR/configs/tunghop_skins.txt"
touch "$ROOT/config/weapon-skins.txt"
cp "$ROOT/config/weapon-skins.txt" "$SM_DIR/configs/tunghop_weapons.txt"
# The plugin that shows weapon skins stays off until there is one.
if grep -qE '^[^/|]+\|' "$ROOT/config/weapon-skins.txt"; then
  if [[ -f $SM_DIR/plugins/disabled/weaponmodels.smx ]]; then mv -f "$SM_DIR/plugins/disabled/weaponmodels.smx" "$SM_DIR/plugins/"; fi
elif [[ -f $SM_DIR/plugins/weaponmodels.smx ]]; then
  mv -f "$SM_DIR/plugins/weaponmodels.smx" "$SM_DIR/plugins/disabled/"
fi
for folder in models materials; do
  if [[ -d $ROOT/skins/$folder ]]; then cp -Ru "$ROOT/skins/$folder" "$GAME_DIR/"; fi
done

# Where players download maps and skins from.
if [[ -n ${FASTDL_URL:-} ]]; then
  [[ $FASTDL_URL =~ ^https?://[^[:space:]\"\;]+$ ]] || die "FASTDL_URL in settings.conf isn't a web address."
  download_url="${FASTDL_URL%/}/"
else
  download_url="http://main.fastdl.me/"
fi
printf 'sv_downloadurl "%s"\n' "$download_url" > "$GAME_DIR/cfg/fastdl.cfg"

# Sends out skins, and tells the website which address to join. It finds the
# address in console.log, which starts empty each time.
: > "$GAME_DIR/console.log"
python3 "$ROOT/fastdl.py" "${FASTDL_PORT:-27080}" 9>&- &

# Admin roles. Each line of roles.txt becomes a SourceMod admin group.
roles=""
: > "$SM_DIR/configs/tunghop_roles.txt"
while IFS='|' read -r name powers rank color; do
  read -r name <<<"$name"
  read -r powers <<<"$powers"
  read -r rank <<<"$rank"
  read -r color <<<"$color"
  [[ -n $name ]] || continue
  if [[ ! $name =~ ^[A-Za-z0-9\ _-]{1,24}$ || ! $powers =~ ^[a-z]+$ || ! $rank =~ ^[0-9]+$ ]] || ! code="$(find_colors "$color")"; then
    die "the role \"$name\" in config/roles.txt isn't written as: Name | powers | rank | color. The color must be a name from colors.txt or gradients.txt, a code such as FF69B4, or a mix such as pink-blue."
  fi
  printf '%s | %s | %s | %s\n' "$name" "$powers" "$rank" "$code" >> "$SM_DIR/configs/tunghop_roles.txt"
  # SourceMod reads this file one setting per line.
  roles+="$(printf '  "%s"\n  {\n    "flags"    "%s"\n    "immunity" "%s"\n  }' "$name" "$powers" "$rank")"$'\n'
done < <(tr -d '\r' < "$ROOT/config/roles.txt" | sed 's#//.*##')
[[ -n $roles ]] || die "config/roles.txt has no roles in it."
printf 'Groups\n{\n%s}\n' "$roles" > "$SM_DIR/configs/admin_groups.cfg"

# Chat style.
chat_style() {
  local value
  value="$(tr -d '\r"\\' < "$ROOT/config/chat-style.txt" | sed 's#//.*##' |
    sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p" | tail -n 1)"
  printf '%s' "${value:-$2}"
}
chat_color() {
  local value
  value="$(find_colors "$(chat_style "$1" "$2")")" || value=""
  [[ $value =~ ^.{6}$ ]] || die "$1 in config/chat-style.txt must be one color: a name from colors.txt, or a code such as $2."
  printf '%s' "$value"
}
prefix="$(chat_style prefix tungHop)"
(( $(wc -c <<<"$prefix") <= 40 )) || die "the prefix in config/chat-style.txt is too long."
name_color="$(chat_color tunghop FF69B4)"
text_color="$(chat_color text F5F5FA)"
highlight="$(chat_color highlight 8FD8FF)"
highlight2="$(chat_color highlight2 C9A7FF)"
warning="$(chat_color warning FF7070)"
style="$(chat_color style A8F0C6)"
muted="$(chat_color muted 9A9FB3)"
printf 'prefix = %s\ntunghop = %s\ntext = %s\n' "$prefix" "$name_color" "$text_color" > "$SM_DIR/configs/tunghop_chat.txt"
cat > "$SM_DIR/configs/shavit-messages.cfg" <<CFG
"Messages"
{
  "CS:S"
  {
    "prefix"    "{RGB}$name_color$prefix"
    "text"      "{RGB}$text_color"
    "warning"   "{RGB}$warning"
    "variable"  "{RGB}$highlight"
    "variable2" "{RGB}$highlight2"
    "style"     "{RGB}$style"
  }
}
CFG
player="{tags}{name}{RGB}$text_color{colon} {msg}"
cat > "$SM_DIR/configs/shavit-chatsettings.cfg" <<CFG
"Chat Messages"
{
  "CS:S"
  {
    "Cstrike_Chat_CT_Loc"   "{RGB}$muted(CT) $player"
    "Cstrike_Chat_CT"       "{RGB}$muted(CT) $player"
    "Cstrike_Chat_T_Loc"    "{RGB}$muted(T) $player"
    "Cstrike_Chat_T"        "{RGB}$muted(T) $player"
    "Cstrike_Chat_CT_Dead"  "{RGB}$muted*DEAD* (CT) $player"
    "Cstrike_Chat_T_Dead"   "{RGB}$muted*DEAD* (T) $player"
    "Cstrike_Chat_Spec"     "{RGB}$muted(Spectator) $player"
    "Cstrike_Chat_All"      "$player"
    "Cstrike_Chat_AllDead"  "{RGB}$muted*DEAD* $player"
    "Cstrike_Chat_AllSpec"  "{RGB}$muted*SPEC* $player"
  }
}
CFG

# Welcome screens. In each file the first line is the heading, and the rest is
# shown exactly as typed. Players get motd.txt or one from motds/, with
# motd-bottom.txt underneath. Admins get motd-staff.txt. The game ignores a
# screen over 2048 bytes.
SCREENS="$SM_DIR/configs/tunghop_motd"
rm -rf "$SCREENS"
mkdir -p "$SCREENS"
to_html() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s#tung \?hop#<i>&</i>#Ig' <<<"$1"; }

# make_screen FILE NAME BOTTOM
make_screen() {
  local text heading art bottom="" size
  text="$(tr -d '\r' < "$1")"
  heading="$(to_html "$(head -n 1 <<<"$text")")"
  art="$(to_html "$(tail -n +2 <<<"$text" | sed '/./,$!d')")"
  if [[ -n $3 ]]; then
    bottom="<br><pre class=b>$(to_html "$3")</pre>"
    text+=$'\n\n'"$3"
  fi
  printf '%s\n' "$text" > "$SCREENS/$2.txt"
  cat > "$SCREENS/$2.html" <<HTML
<!DOCTYPE html><html><head><meta charset="utf-8"><title>tungHop</title><style>
body{margin:0;padding:6vh 16px;background:#14161f;color:#e8eaf2;text-align:center;font-family:Verdana,sans-serif}
h1{margin:0 0 24px;font-size:30px;font-weight:bold}
i{color:#$name_color;font-style:normal}
pre{display:inline-block;margin:0 0 24px;text-align:left;color:#8fdc7c;font:bold 15px/1.25 "Courier New","Liberation Mono",monospace}
.b{color:#9a9fb3;font-size:13px}
</style></head><body><h1>$heading</h1><pre>$art</pre>$bottom</body></html>
HTML
  size="$(wc -c < "$SCREENS/$2.html")"
  if (( size > 2047 )); then
    echo "Warning: ${1#"$ROOT/"} is too long by about $(( size - 2047 )) characters, so it won't be shown."
    rm -f "$SCREENS/$2.html" "$SCREENS/$2.txt"
    return 1
  fi
}

bottom=""
if [[ -f $ROOT/config/motd-bottom.txt ]]; then bottom="$(tr -d '\r' < "$ROOT/config/motd-bottom.txt")"; fi
screens=0
for file in "$ROOT/config/motd.txt" "$ROOT"/config/motds/*.txt; do
  if [[ -s $file ]] && make_screen "$file" "$(( screens + 1 ))" "$bottom"; then screens=$(( screens + 1 )); fi
done
if [[ -s $ROOT/config/motd-staff.txt ]]; then make_screen "$ROOT/config/motd-staff.txt" staff "" || true; fi
if (( screens )); then
  cp "$SCREENS/1.html" "$GAME_DIR/cfg/motd.txt"
  cp "$SCREENS/1.txt" "$GAME_DIR/cfg/motd_text.txt"
fi

# Chat messages. The timer plugin won't load with an empty list, so keep one
# entry and switch the messages off instead.
messages="$(fill_colors "$ROOT/config/chat-messages.txt" | tr -d '\r\\' | sed -E '/^[[:space:]]*(\/\/|$)/d' | tr '"' "'")"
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
password="$(sed -nE 's/^[[:space:]]*sv_password[[:space:]]+"([^"]+)".*/\1/p' "$ROOT/config/private.cfg" | tail -n 1)"
echo "Players join by opening the game console and typing: connect ADDRESS:PORT${password:+; password $password}"
echo

cd "$SERVER_DIR"
export HOME="$ROOT/.runtime"
exec ./srcds_run "${args[@]}"
