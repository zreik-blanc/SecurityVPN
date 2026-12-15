#!/usr/bin/env bash
# The presentation run. Each step states what should happen and the script
# exits non-zero if it does not, so a full run is also the project's test.
# DEMO_NO_PAUSE=1 runs it without waiting for Enter.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMPOSE=(docker compose -f "$REPO_ROOT/docker/compose.yaml")
# shellcheck source=../docker/.env
source "$REPO_ROOT/docker/.env"

REQUEST_TIMEOUT=5
CAPTURE_SECONDS=3
WG_BLOCK_RULE=(FORWARD -p udp --dport "$WG_PORT" -j DROP)
PROXY=(--socks5-hostname "localhost:$SOCKS_PORT")
BROWSER_PROXY=(--proxy "http://localhost:$BROWSER_PROXY_PORT")
BROWSER_PROXY_CONF=/etc/tinyproxy.conf

client() { "${COMPOSE[@]}" exec -T client "$@"; }
censor() { "${COMPOSE[@]}" exec -T censor "$@"; }

if ! client true 2>/dev/null; then
  echo "The lab is not running. Run scripts/up.sh first." >&2
  exit 1
fi

# Return the lab to its starting state. Runs first and on every exit, so an
# interrupted demo never leaves the next one broken.
# browser_via_ssh_proxy <on|off>: whether the browser's traffic is sent on
# through the SSH proxy. tinyproxy rereads its config on SIGUSR1.
browser_via_ssh_proxy() {
  client sed -i '/^upstream /d' "$BROWSER_PROXY_CONF"
  if [[ $1 == on ]]; then
    client sh -c "echo 'upstream socks5 localhost:$SOCKS_PORT' >>$BROWSER_PROXY_CONF"
  fi
  client pkill -USR1 tinyproxy
}

reset_lab() {
  browser_via_ssh_proxy off 2>/dev/null || true
  client pkill ssh 2>/dev/null || true
  client wg-quick down wg0 >/dev/null 2>&1 || true
  censor iptables -D "${WG_BLOCK_RULE[@]}" 2>/dev/null || true
}
trap reset_lab EXIT
trap 'exit 130' INT
reset_lab

step() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }
pause() { [[ -n ${DEMO_NO_PAUSE:-} ]] || read -r -p "[Enter] " _; }

# visit <reachable|blocked> <site> [curl args]: request the site from the
# client and fail the demo if the outcome is not the expected one.
visit() {
  local expected=$1 site=$2 actual=blocked body
  shift 2
  if body=$(client curl -s --max-time "$REQUEST_TIMEOUT" "$@" "http://$site/text"); then
    actual=reachable
    echo "  $body"
  else
    echo "  $site: no answer, the connection was cut"
  fi
  if [[ $actual != "$expected" ]]; then
    echo "UNEXPECTED: $site should be $expected here" >&2
    exit 1
  fi
}

# watch_isp <command...>: run the command while capturing the client's
# traffic at the ISP, then show what the ISP could read.
watch_isp() {
  local capture
  capture=$(mktemp)
  censor timeout "$CAPTURE_SECONDS" tcpdump -n -l -A -i any \
    "host $CLIENT_HOME_IP and (tcp port 80 or udp port $WG_PORT)" >"$capture" 2>/dev/null &
  sleep 1
  "$@"
  wait || true
  echo "  What the ISP saw on the wire:"
  grep -E -m 2 'Host: |UDP, length' "$capture" | sed 's/^/    /' || echo "    nothing"
  rm -f "$capture"
}

step "1. An ordinary site, straight through the ISP"
echo "The ISP can read the site name in the request."
watch_isp visit reachable "$ALLOWED_SITE"
pause

step "2. The blocked site, straight through the ISP"
echo "Same server, same address. The ISP sees the name and resets the connection."
visit blocked "$BLOCKED_SITE"
pause

step "3. Raising the WireGuard tunnel to my server"
client wg-quick up wg0 2>&1 | sed 's/^/  /'
pause

step "4. The blocked site, through the VPN"
echo "The request now leaves from the VPN server's address ($SERVER_IP)."
watch_isp visit reachable "$BLOCKED_SITE"
echo "Encrypted UDP only: no site name for the ISP to match."
pause

step "5. The ISP starts blocking WireGuard itself"
echo "Real censors do this by recognising WireGuard's packets."
censor iptables -I "${WG_BLOCK_RULE[@]}"
visit blocked "$BLOCKED_SITE"
pause

step "6. Fallback: a SOCKS proxy over SSH on port $SSH_PORT"
client wg-quick down wg0 >/dev/null 2>&1
# The lab server gets new host keys on every start, so there is no stored
# key to check against. A real server needs host key checking left on.
client ssh -i /root/ssh_key -f -N -D "$SOCKS_PORT" -p "$SSH_PORT" \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ExitOnForwardFailure=yes "root@$SERVER_IP"
echo "A proxy carries one program's traffic. Without it, the site is still blocked:"
visit blocked "$BLOCKED_SITE"
echo "Through the proxy:"
visit reachable "$BLOCKED_SITE" "${PROXY[@]}"
pause

step "7. Pointing the browser at the proxy"
echo "The browser is still blocked until it is told to use the proxy. Now it is:"
browser_via_ssh_proxy on
sleep 1
visit reachable "$BLOCKED_SITE" "${BROWSER_PROXY[@]}"
echo "Reload $BLOCKED_SITE in the browser. The proxy stays up until you press Enter."
pause

printf '\nDemo complete.\n'
