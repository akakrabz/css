#!/usr/bin/env bash
# Puts public/index.html online at https://tunghop.rizzfox.com
# The first time, it opens your browser to sign in to Cloudflare. Needs Node.js.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
command -v npx >/dev/null || { echo "Install Node.js first: sudo pacman -S nodejs npm" >&2; exit 1; }
exec npx --yes wrangler@4 deploy --assets public --name tunghop-site \
  --domain "${1:-tunghop.rizzfox.com}" --compatibility-date 2026-12-01
