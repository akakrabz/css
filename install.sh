#!/usr/bin/env bash
# Installs the tungHop server into ~/css-server, ready to start.
#
#   ./install.sh                  install, or upgrade an existing install
#   ./install.sh --reset-config   also replace your settings with the ones here
#   ./install.sh /some/folder     install somewhere else
#
# This folder is only the installer. The server runs from the install folder,
# and you can run this again at any time: settings you changed there, records,
# maps and skins are kept.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/css-server"
RESET=0

die() { printf '\nError: %s\n' "$*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

for arg in "$@"; do
  case "$arg" in
    --reset-config) RESET=1 ;;
    -*) die "unknown option $arg" ;;
    *) DEST="$(realpath -m -- "$arg")" ;;
  esac
done
[[ $EUID -ne 0 ]] || die "don't run this with sudo. Run it as your normal user."
case "$HERE/" in "$DEST/"*) die "the install folder can't be this folder or one that contains it." ;; esac

step "Checking what's needed"
"$HERE/scripts/update.sh" --check
echo "Everything is here."

step "Copying files to $DEST"
mkdir -p "$DEST/config" "$DEST/skins"
cp "$HERE"/scripts/*.sh "$HERE"/scripts/*.py "$DEST/"
chmod +x "$DEST"/*.sh "$DEST"/*.py

# Settings: copy new files, and keep any that are already there.
copy_setting() {
  if [[ -e $DEST/$1 ]] && ! cmp -s "$HERE/$1" "$DEST/$1"; then
    if (( ! RESET )); then
      echo "Kept your $1"
      return
    fi
    cp -p "$DEST/$1" "$DEST/$1.old"
    echo "Replaced $1 (your old one is $1.old)"
  fi
  cp "$HERE/$1" "$DEST/$1"
}
# Older versions of these two mention knives that are gone. Update them if you
# never changed them.
for old in "61808ec5b18d6fdf643b8d62ddc895221ccb63a9c5151b1a1fb3c312ea1d7f18  config/chat-messages.txt" \
           "c546f02c051e8834895de317550f4fc5cfbb63a3f4e94430fb34a74cb0eb89d8  config/motd-bottom.txt"; do
  if (cd "$DEST" && sha256sum --check --status <<<"$old") 2>/dev/null; then
    cp "$HERE/${old#*  }" "$DEST/${old#*  }"
    echo "Updated ${old#*  }"
  fi
done
copy_setting settings.conf
for file in "$HERE"/config/*; do
  [[ -f $file ]] || continue
  name="config/${file##*/}"
  # The map rotation belongs to the install, because get-maps.sh fills it in.
  if [[ $name == config/mapcycle.txt && -e $DEST/$name ]]; then continue; fi
  copy_setting "$name"
done
# Welcome screens you deleted stay deleted.
if (( RESET )) || [[ ! -d $DEST/config/motds ]]; then
  mkdir -p "$DEST/config/motds"
  cp "$HERE"/config/motds/*.txt "$DEST/config/motds/"
fi
chmod 600 "$DEST/settings.conf" "$DEST/config/private.cfg"
for folder in models materials; do
  if [[ -d $HERE/skins/$folder ]]; then cp -R "$HERE/skins/$folder" "$DEST/skins/"; fi
done

step "Installing the game server"
"$DEST/update.sh"

step "Installing plugins"
game="$DEST/server/cstrike"
stage="$DEST/.runtime/plugins"
rm -rf "$stage"
mkdir -p "$stage"
tar -xzf "$HERE/files/plugins.tar.gz" -C "$stage"
while IFS= read -r -d '' file; do
  if [[ -e $game/$file ]]; then rm -f "$stage/$file"; fi
done < <(cd "$stage" && find cfg addons/sourcemod/configs addons/metamod/metaplugins.ini -type f -print0)
cp -R "$stage/." "$game/"
cp "$HERE"/files/tickrate/tickrate_enabler.* "$game/addons/"
rm -f "$game"/addons/tickrate_x86-32.*   # the older 100-tick plugin, which stopped working
rm -rf "$stage"
echo "Plugins installed."

problems=()
step "Installing maps"
if compgen -G "$game/maps/bhop_*.bsp" >/dev/null; then
  echo "Already installed."
else
  "$DEST/get-maps.sh" starter || problems+=("Some maps didn't download. Try again with: ./get-maps.sh starter")
fi

# These knives came with older versions and didn't work properly.
for skin in butterfly butterfly_blackgold butterfly_redgold butterfly_red butterfly_twotone; do
  if grep -qsF "| $skin |" "$DEST/config/weapon-skins.txt"; then
    if "$DEST/get-skins.py" remove "$skin" >/dev/null; then
      echo "Removed the $skin skin."
    else
      problems+=("The $skin skin wasn't removed. Try: ./get-skins.py remove $skin")
    fi
  fi
done

step "Done"
echo "The server is in $DEST"
for problem in "${problems[@]}"; do echo "Note: $problem"; done
if grep -qE '^sv_password[[:space:]]+""' "$DEST/config/private.cfg"; then
  echo "There's no join password yet. Set one in $DEST/config/private.cfg if you want one."
fi
echo "Start it with:"
printf '  cd %q && ./start.sh\n' "$DEST"
