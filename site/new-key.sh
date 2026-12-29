#!/usr/bin/env bash
# Makes a new key for the server to tell the website its address with. You only
# need this if you lost the old key or someone else has seen it.
#   ./new-key.sh                 for the server in ~/css-server
#   ./new-key.sh /some/folder    for a server installed somewhere else
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
server="${1:-$HOME/css-server}"
[[ -d $server/config ]] || { echo "There's no server in $server." >&2; exit 1; }
key="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
hash="$(printf %s "$key" | sha256sum | cut -d' ' -f1)"
(umask 077; printf '%s\n' "$key" > "$server/config/site-key.txt")
sed -i -E "s/(\"KEY_HASH\": \")[0-9a-f]+/\1$hash/" wrangler.jsonc
echo "Saved. Now run ./publish.sh, so the website accepts the new key."
