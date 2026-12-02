#!/usr/bin/env bash
# Verifies a tunnel that is already up. Exit 0 means traffic leaves through
# the server; exit 1 prints what failed.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "$0")/config.sh"

# WireGuard renews the handshake every 2 minutes while traffic flows.
MAX_HANDSHAKE_AGE=180

expected=$(server_ip)
failed=0

# Checked first because the request itself triggers the first handshake.
# shellcheck disable=SC2119
actual=$(public_ip || true)
if [[ $actual != "$expected" ]]; then
  echo "FAIL: public IP is '${actual:-unreachable}', expected $expected"
  failed=1
fi

last=$(sudo wg show all latest-handshakes 2>/dev/null | awk '{print $3}' | sort -n | tail -1)
age=$(($(date +%s) - ${last:-0}))
if ((age > MAX_HANDSHAKE_AGE)); then
  echo "FAIL: no WireGuard handshake in the last $MAX_HANDSHAKE_AGE seconds"
  failed=1
fi

((failed == 0)) && echo "OK: tunnel is up, traffic exits from $expected"
exit "$failed"
