#!/usr/bin/env bash
# Rebuilds files/tickrate, the plugin that lets CS:S run at 100 tick. You only
# need this if a CS:S update breaks it and its author has fixed it since.
#
# Needs git and a compiler that can make 32-bit programs: g++-multilib on Debian
# and Ubuntu, or lib32-gcc-libs and lib32-glibc on Arch. The result runs on
# systems with the same glibc version or newer. The copy in files/ needs 2.38.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# get FOLDER REPO COMMIT
get() {
  git init -q "$WORK/$1"
  git -C "$WORK/$1" fetch -q --depth 1 "https://github.com/$2" "$3"
  git -C "$WORK/$1" checkout -q FETCH_HEAD
}

echo "Downloading..."
get plugin Ballganda/css-tickrate_enabler f6aaf8982d7d8ca7b6696bcf3088765097ef9dba
get sdk alliedmodders/hl2sdk 286b555929381b82adb0ccc9a1c793bde0e9e0bf

echo "Building..."
HL2SDKCSS="$WORK/sdk" bash "$WORK/plugin/build-linux.sh"
strip --strip-unneeded "$WORK/plugin/build-linux/tickrate_enabler.so"
mkdir -p "$ROOT/files/tickrate"
cp "$WORK/plugin/build-linux/"tickrate_enabler.* "$ROOT/files/tickrate/"
echo "Built files/tickrate. Now run ./install.sh again."
