#!/usr/bin/env bash
# Local tests for the pure helpers in scripts/config.sh. Needs no server.
set -euo pipefail

# shellcheck source=../scripts/config.sh
source "$(dirname "$0")/../scripts/config.sh"

out=$(render_client_conf PRIV PUB 203.0.113.7)
grep -qx 'PrivateKey = PRIV' <<<"$out"
grep -qx 'Address = 10.8.0.2/24' <<<"$out"
grep -qx 'DNS = 1.1.1.1' <<<"$out"
grep -qx 'MTU = 1420' <<<"$out"
grep -qx 'PublicKey = PUB' <<<"$out"
grep -qx 'Endpoint = 203.0.113.7:51820' <<<"$out"
grep -qx 'AllowedIPs = 0.0.0.0/0, ::/0' <<<"$out"
grep -qx 'PersistentKeepalive = 25' <<<"$out"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
SERVER_IP_FILE=$tmp/server-ip

if server_ip 2>"$tmp/err"; then
  echo "FAIL: server_ip succeeded with no server" >&2
  exit 1
fi
grep -q 'Run scripts/create-server.sh first' "$tmp/err"

echo 198.51.100.4 >"$SERVER_IP_FILE"
[[ $(server_ip) == 198.51.100.4 ]]

echo "config tests passed"
