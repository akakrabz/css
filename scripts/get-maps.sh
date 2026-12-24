#!/usr/bin/env bash
# Finds and installs maps from https://fastdl.me
#   ./get-maps.sh starter                install the maps in config/starter-maps.txt
#   ./get-maps.sh search bhop_lego       list maps whose name contains the text
#   ./get-maps.sh add bhop_badges bhop_exodus    install maps by exact name
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAPS_DIR="$ROOT/server/cstrike/maps"
MAPCYCLE="$ROOT/config/mapcycle.txt"
CACHE_DIR="$ROOT/.runtime"
INDEX="$CACHE_DIR/fastdl_maps.tsv"
BASE="https://main.fastdl.me"
ZONES="https://srcwr.github.io/zones-cstrike/z"   # ready-made start and end zones

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '2,5s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 1; }

for tool in curl bzip2 sha1sum; do
  command -v "$tool" >/dev/null || die "$tool isn't installed."
done

# The index holds name, sha1, map size and download size. Refreshed weekly.
load_index() {
  mkdir -p "$CACHE_DIR"
  if [[ -s $INDEX && -z "$(find "$INDEX" -mtime +7)" ]]; then return; fi
  echo "Getting the map list from fastdl.me..." >&2
  curl -fsSL --retry 3 -o "$INDEX.csv" "$BASE/maps_index.html.csv"
  sed -nE 's/^(.*),([0-9a-f]{40}),([0-9]+),([0-9]+),.*$/\1\t\2\t\3\t\4/p' "$INDEX.csv" > "$INDEX.new"
  [[ -s $INDEX.new ]] || die "the map list from fastdl.me was empty or has changed format."
  mv "$INDEX.new" "$INDEX"
}

urlencode() {
  local LC_ALL=C text="$1" out="" char i
  for (( i = 0; i < ${#text}; i++ )); do
    char="${text:i:1}"
    case "$char" in
      [a-zA-Z0-9._~-]) out+="$char" ;;
      *) printf -v char '%%%02X' "'$char"; out+="$char" ;;
    esac
  done
  printf '%s' "$out"
}

search() {
  load_index
  TERM_LC="${1,,}" awk -F'\t' '
    index(tolower($1), ENVIRON["TERM_LC"]) {
      n++
      if (n <= 100) printf "%-45s %7.1f MB\n", $1, $3 / 1048576
    }
    END {
      if (n > 100) printf "...and %d more. Try a longer search.\n", n - 100
      if (!n) print "No maps found."
    }' "$INDEX"
}

add_one() {
  local want="$1" row name sha size _ tmp got zone_status
  row="$(WANT="${want,,}" awk -F'\t' '
    $1 == ENVIRON["WANT"] { exact = $0 }
    tolower($1) == ENVIRON["WANT"] && !close_match { close_match = $0 }
    END { print exact ? exact : close_match }' "$INDEX")"
  if [[ -z $row ]]; then
    echo "  $want: not on fastdl.me. Try: ./get-maps.sh search $want" >&2
    return 1
  fi
  IFS=$'\t' read -r name sha size _ <<<"$row"
  if [[ $name == */* || $name == .* || $name == *[[:space:]\;\"]* ]]; then
    echo "  $name: skipped, the server can't use a map name with those characters." >&2
    return 1
  fi

  if [[ -f $MAPS_DIR/$name.bsp ]]; then
    echo "  $name: already installed"
  else
    tmp="$(mktemp -d "$CACHE_DIR/map.XXXXXX")"
    echo "  $name: downloading..."
    if ! curl -fL --retry 3 --progress-bar -o "$tmp/map.bsp.bz2" "$BASE/mapsredir/$(urlencode "$name").bsp.bz2" ||
       ! bzip2 -dk "$tmp/map.bsp.bz2"; then
      rm -rf "$tmp"
      echo "  $name: download failed" >&2
      return 1
    fi
    # The listed checksum is for the uncompressed map.
    got="$(sha1sum < "$tmp/map.bsp" | cut -d' ' -f1)"
    if [[ $sha != "$got" || "$(head -c 4 "$tmp/map.bsp" | tr -d '\0')" != VBSP ]]; then
      rm -rf "$tmp"
      echo "  $name: not installed, the file doesn't match fastdl.me's list. Delete $INDEX and try again." >&2
      return 1
    fi
    mv "$tmp/map.bsp" "$MAPS_DIR/$name.bsp"
    rm -rf "$tmp"
    printf '  %s: installed (%d MB)\n' "$name" "$(( size / 1048576 ))"
  fi

  zone_status="$(curl -sL -o /dev/null -m 15 -w '%{http_code}' "$ZONES/$(urlencode "$name").json" || true)"
  if [[ $zone_status == 404 ]]; then
    echo "  $name: has no ready-made timer zones. An admin can add them in game with !zones"
  fi

  if ! grep -qxF -- "$name" "$MAPCYCLE"; then
    [[ -z "$(tail -c 1 "$MAPCYCLE")" ]] || echo >> "$MAPCYCLE"
    printf '%s\n' "$name" >> "$MAPCYCLE"
  fi
}

install_maps() {
  local map failed=0
  [[ -d $MAPS_DIR ]] || die "the server isn't installed yet. Run ./update.sh first."
  load_index
  for map in "$@"; do add_one "$map" || failed=1; done
  echo "Done. Restart the server to pick up new maps."
  return "$failed"
}

case "${1:-}" in
  starter)
    mapfile -t names < <(grep -vE '^[[:space:]]*(//|$)' "$ROOT/config/starter-maps.txt")
    install_maps "${names[@]}" ;;
  search) [[ $# -ge 2 ]] || usage; shift; search "$*" ;;
  add) [[ $# -ge 2 ]] || usage; shift; install_maps "$@" ;;
  *) usage ;;
esac
