#!/usr/bin/env bash
# The presentation run: a blocked site fails directly, then loads through the
# VPN, then loads through the SSH proxy.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "$0")/config.sh"

if [[ $# -ne 1 || $1 != https://* ]]; then
  # https only: a blocked http site can answer with the ISP's block page,
  # which looks like success.
  echo "Usage: scripts/demo.sh <blocked-https-url>" >&2
  exit 2
fi
URL=$1
SOCKS_WAIT_SECONDS=10

ip=$(server_ip)
[[ -s $CLIENT_CONF ]] || { echo "No client config. Run scripts/setup-server.sh first." >&2; exit 1; }

ssh_pid=
tunnel_raised=0
cleanup() {
  if [[ -n $ssh_pid ]]; then kill "$ssh_pid" 2>/dev/null || true; fi
  if ((tunnel_raised)); then
    sudo wg-quick down "$CLIENT_CONF" >/dev/null 2>&1 ||
      echo "Could not lower the tunnel. Run: sudo wg-quick down $CLIENT_CONF" >&2
  fi
}
trap cleanup EXIT
trap 'exit 130' INT

step() { printf '\n== %s ==\n' "$1"; }
pause() { read -r -p "[Enter to continue] " _; }

# reachable [extra curl args]: true when the site answers at all. Over https
# any status, even 403, means the real site completed a TLS handshake with us.
# Blocking shows up as no answer: a timeout, a reset or a certificate error,
# which curl reports as status 000.
NO_RESPONSE=000
reachable() {
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time "$REQUEST_TIMEOUT" "$@" "$URL") || true
  [[ -n $code && $code != "$NO_RESPONSE" ]]
}
# show_result [extra curl args]: prints the outcome and returns it.
show_result() {
  if reachable "$@"; then
    echo "$URL  ->  REACHABLE"
  else
    echo "$URL  ->  BLOCKED"
    return 1
  fi
}

# Start from a clean state so step 1 shows the real home address.
sudo wg-quick down "$CLIENT_CONF" >/dev/null 2>&1 || true

step "1. Public IP address without the VPN"
public_ip; echo
pause

step "2. Requesting the site directly"
if show_result; then
  echo "This site is not blocked on this connection. Pick another."
  exit 1
fi
pause

step "3. Raising the WireGuard tunnel"
tunnel_raised=1
sudo wg-quick up "$CLIENT_CONF"
"$(dirname "$0")/check.sh"
pause

step "4. Public IP address through the VPN (server is $ip)"
public_ip; echo
pause

step "5. Requesting the site through the VPN"
show_result || true
pause

step "6. Lowering the tunnel"
sudo wg-quick down "$CLIENT_CONF"
tunnel_raised=0
pause

step "7. Same request through the SSH proxy on port $SSH_ALT_PORT"
if nc -z localhost "$SOCKS_PORT" 2>/dev/null; then
  echo "Port $SOCKS_PORT is already in use. Close what uses it and run again." >&2
  exit 1
fi
ssh "${SSH_OPTS[@]}" -N -D "$SOCKS_PORT" -p "$SSH_ALT_PORT" \
  -o ExitOnForwardFailure=yes -o BatchMode=yes "$ADMIN_USER@$ip" &
ssh_pid=$!
for ((i = 0; i < SOCKS_WAIT_SECONDS; i++)); do
  nc -z localhost "$SOCKS_PORT" 2>/dev/null && break
  sleep 1
done
if ! kill -0 "$ssh_pid" 2>/dev/null; then
  echo "The SSH proxy did not start." >&2
  exit 1
fi
# --socks5-hostname resolves the name on the server. Plain --socks5 would
# ask the ISP's DNS and hit the block again.
proxy=(--socks5-hostname "localhost:$SOCKS_PORT")
echo "Public IP address through the proxy:"
public_ip "${proxy[@]}"; echo
show_result "${proxy[@]}" || true

echo
echo "Demo complete."
