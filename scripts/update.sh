#!/usr/bin/env bash
# Downloads the CS:S server, or updates it after a game update.
# With --check it only looks for missing packages.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STEAMCMD_DIR="$ROOT/steamcmd"
SERVER_DIR="$ROOT/server"
RUNTIME_HOME="$ROOT/.runtime"   # keeps SteamCMD away from your desktop Steam
STEAMCMD_URL="https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz"
APP_ID=232330

die() { printf '\nError: %s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "don't run this with sudo. Run it as your normal user."
if pgrep -u "$EUID" -x srcds_linux >/dev/null 2>&1; then die "stop the server first."; fi
[[ $(uname -m) == x86_64 ]] || die "the server needs an x86_64 computer."

package_command() {
  local ids=""
  if [[ -r /etc/os-release ]]; then
    ids="$(. /etc/os-release; echo " ${ID:-} ${ID_LIKE:-} ")"
  fi
  if [[ -e /run/ostree-booted ]]; then
    echo "sudo rpm-ostree install glibc.i686 libstdc++.i686 libgcc.i686 unar   (then reboot)"
    return
  fi
  case "$ids" in
    *" ubuntu "*|*" debian "*)
      echo "sudo dpkg --add-architecture i386 && sudo apt update && sudo apt install -y lib32gcc-s1 lib32stdc++6 curl tar bzip2 python3 unar" ;;
    *" fedora "*|*" rhel "*)
      echo "sudo dnf install -y glibc.i686 libstdc++.i686 libgcc.i686 curl tar bzip2 python3 unar" ;;
    *" arch "*)
      echo "sudo pacman -S --needed lib32-glibc lib32-gcc-libs curl tar bzip2 python unrar   (needs the [multilib] repo enabled in /etc/pacman.conf)" ;;
    *suse*)
      echo "sudo zypper install glibc-32bit libstdc++6-32bit libgcc_s1-32bit curl tar bzip2 python3 unar" ;;
    *)
      echo "install the 32-bit versions of glibc, libstdc++ and libgcc, plus curl, tar, bzip2, python3 and unar, with your package manager" ;;
  esac
}

# --- 1. Check what's needed ---
missing=()
for tool in curl tar bzip2 python3; do
  command -v "$tool" >/dev/null || missing+=("$tool")
done
if ! command -v unrar >/dev/null && ! command -v 7z >/dev/null && ! command -v 7zz >/dev/null &&
   ! command -v unar >/dev/null && ! command -v bsdtar >/dev/null; then
  missing+=("unrar or unar")
fi
if [[ ! -e /lib/ld-linux.so.2 && ! -e /usr/lib/ld-linux.so.2 ]]; then
  missing+=("32-bit glibc")
fi
libs="$(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p 2>/dev/null || true)"
libs32="$(grep -F 'libstdc++.so.6 ' <<<"$libs" | grep -vE 'x86-64|x32' || true)"
[[ -n $libs32 ]] || missing+=("32-bit libstdc++")

if (( ${#missing[@]} )); then
  echo "Missing:"
  printf '  - %s\n' "${missing[@]}"
  echo
  echo "Install them with this, then try again:"
  echo "  $(package_command)"
  exit 1
fi

if [[ ${1:-} == --check ]]; then exit 0; fi

mkdir -p "$STEAMCMD_DIR" "$SERVER_DIR" "$RUNTIME_HOME"

# start.sh holds this lock while the server runs, also when that's in Docker.
exec 9>"$RUNTIME_HOME/lock"
flock -n 9 || die "stop the server first. It's running on this computer or in Docker."

# --- 2. SteamCMD, Valve's download tool ---
if [[ ! -x $STEAMCMD_DIR/steamcmd.sh ]]; then
  echo "Downloading SteamCMD..."
  curl -fL --retry 3 -o "$STEAMCMD_DIR/steamcmd_linux.tar.gz" "$STEAMCMD_URL"
  tar -xzf "$STEAMCMD_DIR/steamcmd_linux.tar.gz" -C "$STEAMCMD_DIR"
fi

# --- 3. The server. SteamCMD often fails once while updating itself. ---
log="$RUNTIME_HOME/install.log"
installed=0
for attempt in 1 2 3; do
  echo "Installing the server (attempt $attempt of 3). The first run downloads several GB..."
  HOME="$RUNTIME_HOME" "$STEAMCMD_DIR/steamcmd.sh" \
    +force_install_dir "$SERVER_DIR" \
    +login anonymous \
    +app_update "$APP_ID" validate \
    +quit 2>&1 | tee "$log" || true
  if grep -qF "Success! App '$APP_ID'" "$log" && [[ -f $SERVER_DIR/srcds_run ]]; then
    installed=1
    break
  fi
  sleep 3
done
(( installed )) || die "the download didn't finish. SteamCMD's output is in $log"

# --- 4. The server looks for Steam's library in this place ---
for bits in 32 64; do
  if [[ -f $STEAMCMD_DIR/linux$bits/steamclient.so ]]; then
    mkdir -p "$RUNTIME_HOME/.steam/sdk$bits"
    ln -sfn "$STEAMCMD_DIR/linux$bits/steamclient.so" "$RUNTIME_HOME/.steam/sdk$bits/steamclient.so"
  fi
done

# --- 5. Look for any other missing system libraries ---
not_found=""
for file in srcds_linux bin/dedicated_srv.so bin/engine_srv.so; do
  if [[ -f $SERVER_DIR/$file ]]; then
    result="$(LD_LIBRARY_PATH="$SERVER_DIR/bin:$SERVER_DIR" ldd "$SERVER_DIR/$file" 2>/dev/null || true)"
    not_found+="$(grep -F 'not found' <<<"$result" || true)"$'\n'
  fi
done
not_found="$(sed '/^[[:space:]]*$/d' <<<"$not_found" | sort -u)"
if [[ -n $not_found ]]; then
  echo
  echo "Warning: the server may not start until these 32-bit libraries are installed:"
  echo "$not_found"
fi

echo "The game server is up to date."
