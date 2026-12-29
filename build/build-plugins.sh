#!/usr/bin/env bash
# Rebuilds files/plugins.tar.gz, the plugin bundle that install.sh unpacks.
# You only need this to move to newer plugin versions or after editing
# something in plugins/. Then run ./install.sh again. The 100-tick plugin is
# separate: build-tickrate.sh makes it.
#
# Every download has a fixed version and checksum. To move to a newer
# version, change its URL and SHA-256 (both are on its GitHub release page).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/tunghop-build"
GH="https://github.com"

die() { printf '\nError: %s\n' "$*" >&2; exit 1; }

for tool in curl tar sha256sum python3; do
  command -v "$tool" >/dev/null || die "$tool isn't installed."
done

rm -rf "$WORK/stage"
mkdir -p "$WORK/stage"

# fetch FILE SHA256 URL
fetch() {
  local file="$WORK/$1" sha="$2" url="$3"
  if [[ ! -f $file ]] || ! sha256sum --status -c <<<"$sha  $file"; then
    echo "Downloading $1..."
    curl -fL --retry 3 --progress-bar -o "$file" "$url"
    sha256sum --status -c <<<"$sha  $file" || die "$1 doesn't match its checksum, so the bundle wasn't changed."
  fi
}

# fetch_source NAME REPO COMMIT SHA256   (checksum covers the unpacked files)
fetch_source() {
  local dir="$WORK/stage/src/$1" sum
  if [[ ! -f $WORK/$1-$3.tar.gz ]]; then
    echo "Downloading $1 source..."
    curl -fL --retry 3 --progress-bar -o "$WORK/$1-$3.part" "$GH/$2/archive/$3.tar.gz"
    mv "$WORK/$1-$3.part" "$WORK/$1-$3.tar.gz"
  fi
  mkdir -p "$dir"
  tar -xzf "$WORK/$1-$3.tar.gz" -C "$dir" --strip-components=1
  sum="$(cd "$dir" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)"
  if [[ $sum != "$4" ]]; then
    rm -f "$WORK/$1-$3.tar.gz"
    die "the $1 source doesn't match its checksum, so the bundle wasn't changed."
  fi
}

# compile SCRIPT_FOLDER FILE.sp OUTPUT_NAME
compile() {
  echo "Compiling $3..."
  if ! (cd "$1" && "$stage/addons/sourcemod/scripting/spcomp64" "$2" \
        -i"$stage/addons/sourcemod/scripting/include" -i"$WORK/stage/include" -i"$1/include" \
        -i"$ROOT/plugins/include" \
        -o"$stage/addons/sourcemod/plugins/$3.smx") > "$WORK/compile.log" 2>&1; then
    cat "$WORK/compile.log" >&2
    die "$3 didn't compile, so the bundle wasn't changed."
  fi
}

# unzip_to FILE FOLDER   (Python handles the emoji in one of the file names)
unzip_to() {
  mkdir -p "$2"
  python3 -I -m zipfile -e "$WORK/$1" "$2"
}

# Metamod:Source and SourceMod: the plugin system
fetch metamod.tar.gz 12605ab107b2dbf0c3820b48c37b0e5fc0dde92acbb8d7282e6a92d06aa36a74 \
  "$GH/alliedmodders/metamod-source/releases/download/1.12.0.1231/mmsource-1.12.0-git1231-linux.tar.gz"
fetch sourcemod.tar.gz cddbf9f07df9d25d11359ea81694c3b823e9a83d67bbbb3270fb40bfcf43d9ff \
  "$GH/alliedmodders/sourcemod/releases/download/1.12.0.7268/sourcemod-1.12.0-git7268-linux.tar.gz"
# bhoptimer: timer, styles, ranks, replays, map votes
fetch bhoptimer.zip bb638493da91b311e576a4bb21ab4a764a267a009352dc35bc3be172e1f3e3ed \
  "$GH/shavitush/bhoptimer/releases/download/v4.0.3/bhoptimer-v4.0.3.zip"
# REST in Pawn: lets bhoptimer download ready-made start and end zones
fetch ripext.zip c3afa6173b2d5210110e139b00cfb03f04c5615f44840d83be46aa60fc497624 \
  "$GH/ErikMinekus/sm-ripext/releases/download/1.3.2/sm-ripext-1.3.2-linux.zip"
# RNGFix: fixes random speed loss on slopes and landings
fetch rngfix.zip b082b4cf49a35be8ed0b9f386bf94f3be57e42ab3361ca73d4d1b0974eecc578 \
  "$GH/jason-e/rngfix/releases/download/v1.1.4/rngfix_1.1.4.zip"

# These are built here, so they always match the timer version above.
# DynamicChannels and JumpStats: strafe trainer, sync, speed and jump stats
fetch_source dynamicchannels Vauff/DynamicChannels 9502f2b2798bb6c8e1cf08fa3e35d678366d8473 \
  2604de9875180806fe429e8f1db1e121841b738a0aad3a9dda33378712721013
fetch_source jumpstats KawaiiClan/bhop-get-stats 045aaa8b082b1d07ca4136e133c673711836d793 \
  6c32bed67cb4c136d88adca0288e0cf214245865df517509ef041c0f1d0956f3
# Trails Chroma: colored player trails
fetch_source trails Nickelony/Trails-Chroma 041ff13780f78b6b465bde7dbffe4f2226580d61 \
  6d8ca060599b05f6a545644b77e0123ec0b0c31f4739cd1ae8d295fea4ca1e33
# Showtriggers: makes a map's invisible triggers visible
fetch_source showtriggers ecsr/showtriggers 5afab12fe3397f0d07ef139d15d8efea7dd28ff5 \
  3439b247cf9b0c4d9a4d09740b1b078fd8d637a8bc261551a36abee93285f8ee
# mpbhops: stops bhop platforms from sinking or behaving differently per player
fetch_source mpbhops rtldg/mpbhops_but_working e80a82a58ce9152cf31faf860c071b6ef6438172 \
  8a0eeaa28f234392afc26d62ef8dc5aaf3250d380f59a0dec480ef319fab4a29
# weaponmodels: puts custom weapon models in players' hands
fetch_source weaponmodels Andersso/SM-WeaponModels 96235c0cf21dd7f72bbbcbfc2016ce8bb4169097 \
  b971ed24acb4be8e35a3b6b378d4ba83f01e55497422ed9d9850f3347c7039e5

# ExtraCommands and Teleport: more admin commands
fetch_source extracommands srcdslab/sm-plugin-ExtraCommands d444347e1021c0f0a1c2346f33d74d5db154a305 \
  47125bdca7f9148507218d89cc443474700721ba964d126f511e8578ad6d4589
fetch_source teleport srcdslab/sm-plugin-Teleport 20b7c9ae00214f330493c7ffdb30d424b1181f2f \
  d1c36e445d27392eb420b9e772659864410d4eed43b92b31fe6594cb8fff4e16

echo "Unpacking..."
stage="$WORK/stage/game"
mkdir -p "$stage"
tar -xzf "$WORK/metamod.tar.gz" -C "$stage"
tar -xzf "$WORK/sourcemod.tar.gz" -C "$stage"
unzip_to bhoptimer.zip "$stage"
unzip_to ripext.zip "$stage"
unzip_to rngfix.zip "$WORK/stage/rngfix"
cp -R "$WORK"/stage/rngfix/rngfix_*/. "$stage/addons/sourcemod/"

# Small changes to the sources: fix Windows-style paths, use a trail sprite that
# comes with the game, open trails to everyone, and rename two commands that
# the timer already uses.
src="$WORK/stage/src"
trails="$src/trails/addons/sourcemod"
sed -i '/#include <trails/s#\\#/#' "$trails/scripting/trails-chroma.sp"
sed -i -e '/AddFileToDownloadsTable(TRAILS_BEAM/d' \
  -e 's/"sm_hide"/"sm_hidetrails"/' \
  -e 's/"sm_trails_force_admins_only", "1"/"sm_trails_force_admins_only", "0"/' "$trails/scripting/trails-chroma.sp"
sed -i 's#"materials/trails/beam_01.vmt"#"materials/sprites/laserbeam.vmt"#' "$trails/scripting/include/trails/rendering.inc"
sed -i 's/"sm_showkeys"/"sm_jskeys"/' "$src/jumpstats/scripting/jumpstat/command.sp"
sed -i 's/"%s\[JumpStats\]: %s%s"/"%s%s%s"/' "$src/jumpstats/scripting/jumpstat/util.sp"
sed -i 's/"\[Show Triggers\] /"[SM] /' "$src/showtriggers/addons/sourcemod/scripting/showtriggers.sp"
cp "$trails/configs/trails-list.cfg" "$stage/addons/sourcemod/configs/"

mkdir -p "$WORK/stage/include"
cp "$src/dynamicchannels/scripting/include/DynamicChannels.inc" \
  "$src/jumpstats/scripting/include/bhop-get-stats.inc" "$WORK/stage/include/"
compile "$src/dynamicchannels/scripting" DynamicChannels.sp DynamicChannels
compile "$src/jumpstats/scripting" bhop-get-stats.sp bhop-get-stats
compile "$src/jumpstats/scripting" jumpstats.sp jumpstats
compile "$trails/scripting" trails-chroma.sp trails-chroma
compile "$src/showtriggers/addons/sourcemod/scripting" showtriggers.sp showtriggers
compile "$src/mpbhops/addons/sourcemod/scripting" mpbhops_but_working.sp mpbhops_but_working

# weaponmodels needs three changes:
#   - the game data number for CS:S after its December 2026 update
#     (https://github.com/Andersso/SM-WeaponModels/issues/14)
#   - a fix so it compiles with SourceMod 1.12
#   - support for more than one skin per weapon
wm="$src/weaponmodels"
python3 -I - "$wm" <<'PYTHON'
import sys
from pathlib import Path

root = Path(sys.argv[1])


def edit(name, *changes):
    path = root / name
    text = path.read_text("utf-8")
    for old, new in changes:
        if old not in text:
            sys.exit(f"{name} has changed, so this patch needs updating")
        text = text.replace(old, new)
    path.write_text(text, "utf-8")


edit("gamedata/plugin.weaponmodels.txt",
     ('"windows"\t"19"\n\t\t\t\t"linux"\t\t"20"', '"windows"\t"21"\n\t\t\t\t"linux"\t\t"22"'))
edit("scripting/include/weaponmodels.inc",
     ("native void WeaponModels_AddWeapon", "native int WeaponModels_AddWeapon"))
api = root / "scripting/weaponmodels/api.sp"
text = api.read_text("utf-8")
start = text.index("\tfor (int i = 0; i < MAX_CUSTOM_WEAPONS; i++)\n\t{\n\t\t// Check if class-name is already used")
end = text.index("\tif (weaponIndex == -1 && (weaponIndex = GetFreeWeaponInfoIndex())", start)
text = text[:start] + text[end:]
api.write_text(text.replace("plugin, GetNativeCell(4))", "plugin, GetNativeFunction(4))"), "utf-8")
PYTHON
cp "$wm/scripting/include/weaponmodels.inc" "$WORK/stage/include/"
cp "$wm/gamedata/plugin.weaponmodels.txt" "$stage/addons/sourcemod/gamedata/"
cp "$wm/config/"*.cfg "$stage/addons/sourcemod/configs/"
compile "$wm/scripting" weaponmodels.sp weaponmodels
compile "$ROOT/plugins" tunghop_skins.sp tunghop_skins
compile "$ROOT/plugins" tunghop_chat.sp tunghop_chat
compile "$ROOT/plugins" tunghop_motd.sp tunghop_motd
compile "$ROOT/plugins" tunghop_zones.sp tunghop_zones

# Admin commands:
#   - rename or drop the ones that the timer or JumpStats already use
#   - limit the ones that change how someone plays to admins with the "f" power
#   - remove their own color tags, so tunghop_chat styles the messages
python3 -I - "$src" <<'PYTHON'
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
renamed = {"sm_teleport": "sm_tploc", "sm_speed": "sm_setspeed"}
dropped = ("sm_rr", "sm_goto")
for_everyone_with_b = ("sm_respawn", "sm_team", "sm_querycvar", "sm_bring", "sm_send", "sm_tpaim")

for name, folder in (("ExtraCommands", "extracommands"), ("Teleport", "teleport")):
    base = src / folder / "addons/sourcemod"
    script = base / f"scripting/{name}.sp"
    phrases = base / f"translations/{name}.phrases.txt"
    lines = []
    for line in script.read_text("utf-8").splitlines(keepends=True):
        command = re.search(r'RegAdminCmd\("(\w+)"', line)
        if command:
            if command[1] in dropped:
                continue
            if command[1] == "sm_setmodel":  # a wrong model name crashes the server
                line = line.replace("ADMFLAG_GENERIC", "ADMFLAG_ROOT")
            elif command[1] not in for_everyone_with_b:
                line = line.replace("ADMFLAG_GENERIC", "ADMFLAG_SLAY")
        lines.append(line)
    text = "".join(lines)
    if name == "ExtraCommands":
        # Log god mode with the player's name, like the other commands do.
        old = 'LogAction(client, -1, "\\"%L\\" %s godmode'
        if old not in text:
            sys.exit("ExtraCommands has changed, so this patch needs updating")
        text = text.replace(old, old.replace("-1", "iTargetCount == 1 ? iTargets[0] : -1"))
    for path, content in ((script, text), (phrases, phrases.read_text("utf-8"))):
        content = re.sub(r"\{(default|green|olive|red|blue)\}", "", content)
        for old, new in renamed.items():
            content = re.sub(rf"\b{old}\b", new, content)
        path.write_text(content, "utf-8")
PYTHON
cp "$ROOT/plugins/shims/multicolors.inc" "$WORK/stage/include/"
for name in ExtraCommands Teleport; do
  folder="$src/${name,,}/addons/sourcemod"
  compile "$folder/scripting" "$name.sp" "$name"
  cp "$folder/translations/$name.phrases.txt" "$stage/addons/sourcemod/translations/"
done

# The timer sends its own chat, so it needs to ask tunghop_chat for players'
# tags and for the color of the server's name.
scripting="$stage/addons/sourcemod/scripting"
python3 -I - "$scripting" <<'PYTHON'
import sys
from pathlib import Path

root = Path(sys.argv[1])


def edit(name, *changes):
    path = root / name
    text = path.read_text("utf-8")
    for old, new, count in changes:
        if text.count(old) != count:
            sys.exit(f"{name} has changed, so this patch needs updating")
        text = text.replace(old, new)
    path.write_text(text, "utf-8")


include = "#pragma newdecls required\n"
load = "public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)\n{\n"
layout = "\tReplaceFormats(sTextFormatting, MAXLENGTH_BUFFER, sName, sColon, %s);\n"
patched = "\tTungHop_MarkTags(sTextFormatting, MAXLENGTH_BUFFER);\n" + layout + \
    "\tTungHop_AddTags(client, sTextFormatting, MAXLENGTH_BUFFER);\n" + \
    "\tTungHop_TryColorName(sTextFormatting, TUNGHOP_MAX_CHAT);\n"
send = '\tHandle hSayText2 = StartMessageOne("SayText2", client, USERMSG_RELIABLE|USERMSG_BLOCKHOOKS);\n'

edit("shavit-chat.sp",
     (include, "#include <tunghop_chat>\n" + include, 1),
     (load, load + "\tTungHop_MarkOptional();\n", 1),
     (layout % "sOriginalText", patched % "sOriginalText", 1),
     (layout % "sSampleText", patched % "sSampleText", 1))
edit("shavit-core.sp",
     (include, "#include <tunghop_chat>\n" + include, 1),
     (load, load + "\tTungHop_MarkOptional();\n", 1),
     (send, "\tTungHop_TryColorName(sBuffer, TUNGHOP_MAX_CHAT);\n" + send, 1))
PYTHON
cp "$ROOT/plugins/include/tunghop_chat.inc" "$scripting/include/"
compile "$scripting" shavit-chat.sp shavit-chat
compile "$scripting" shavit-core.sp shavit-core

# Draw zones with a sprite every player already has.
mkdir -p "$stage/cfg/sourcemod"
echo 'shavit_zones_usecustomsprite "0"' > "$stage/cfg/sourcemod/plugin.shavit-zones.cfg"

# Leave out files for other games, 64-bit servers and Windows.
find "$stage/addons" -depth -type d \( -name x64 -o -name linux64 \) -exec rm -rf {} +
find "$stage/addons" -type f \( -name '*.dll' -o -name 'eventqueuefixfix.autoload' -o -name '*x64*.so' \
  -o -name 'metamod_x64.vdf' \) -delete
find "$stage/addons" -type f -name '*.2.*.so' ! -name '*.2.css.so' -delete

mkdir -p "$ROOT/files"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$stage" -c . | gzip -9n > "$WORK/plugins.tar.gz"
cp "$WORK/plugins.tar.gz" "$ROOT/files/plugins.tar.gz"
rm -rf "$WORK/stage"
echo "Built files/plugins.tar.gz ($(du -h "$ROOT/files/plugins.tar.gz" | cut -f1))"
