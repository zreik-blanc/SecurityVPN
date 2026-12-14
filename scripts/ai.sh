#!/usr/bin/env bash
# The AI censor: a classifier at the ISP that recognises tunnels from the
# shape of their traffic.
#   scripts/ai.sh collect [sessions]   record labelled traffic (default 100 per kind)
#   scripts/ai.sh train                train the model and print the benchmark
#   scripts/ai.sh watch                judge live traffic and block tunnels
#   scripts/ai.sh demo                 a short scripted run of the live censor
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMPOSE=(docker compose -f "$REPO_ROOT/docker/compose.yaml")
# shellcheck source=../docker/.env
source "$REPO_ROOT/docker/.env"

KINDS=(web wireguard ssh)
DEFAULT_SESSIONS=100
CHAIN=AI_CENSOR
WATCH_LOG=/data/watch.log
PAGE_URL="http://localhost:$INSPECTOR_PORT"
PAGE_WAIT_TRIES=20    # half seconds to wait for the detector to serve its page
SSH_TIMEOUT=6         # seconds; a censor can drop ssh mid-handshake, where it would hang
# What the censor can see: the client's packets, sizes only (-q).
CAPTURE="tcpdump -l -tt -n -q -i any 'host $CLIENT_HOME_IP and (tcp or udp)' 2>/dev/null"

client() { "${COMPOSE[@]}" exec -T client "$@"; }
censor() { "${COMPOSE[@]}" exec -T censor "$@"; }

if ! censor true 2>/dev/null; then
  echo "The lab is not running. Run scripts/up.sh first." >&2
  exit 1
fi

# The censor's live page. Unattended runs (DEMO_NO_PAUSE) only print the address.
show_page() {
  echo "Live page: $PAGE_URL"
  if [[ -z ${DEMO_NO_PAUSE:-} ]] && command -v open >/dev/null; then
    # The detector serves the page, and only once its model is loaded. A
    # browser that asks sooner shows an error page that never retries.
    for ((i = 0; i < PAGE_WAIT_TRIES; i++)); do
      curl -so /dev/null "$PAGE_URL" && break
      sleep 0.5
    done
    open "$PAGE_URL"
  fi
}

need_model() {
  censor test -s /data/model.pkl ||
    { echo "No trained model. Run scripts/ai.sh collect, then scripts/ai.sh train." >&2; exit 1; }
}

# The censor's blocks live in their own chain, so removing them is one flush.
censor_on() {
  censor iptables -N "$CHAIN" 2>/dev/null || censor iptables -F "$CHAIN"
  censor iptables -C FORWARD -j "$CHAIN" 2>/dev/null || censor iptables -I FORWARD -j "$CHAIN"
}
censor_off() {
  censor pkill tcpdump 2>/dev/null || true
  censor iptables -D FORWARD -j "$CHAIN" 2>/dev/null || true
  censor iptables -F "$CHAIN" 2>/dev/null || true
  censor iptables -X "$CHAIN" 2>/dev/null || true
  client pkill -x ssh 2>/dev/null || true
  client wg-quick down wg0 >/dev/null 2>&1 || true
}

collect() {
  local sessions=${1:-$DEFAULT_SESSIONS}
  for kind in "${KINDS[@]}"; do
    echo "Recording $sessions $kind sessions..."
    "${COMPOSE[@]}" exec -d censor sh -c "$CAPTURE >/data/$kind.txt"
    sleep 1
    client /ai/generate.sh "$kind" "$sessions"
    sleep 1
    censor pkill tcpdump
  done
  echo "Done. Next: scripts/ai.sh train"
}

train() {
  censor python3 /ai/train.py
  echo
  echo "Saved to benchmarks/results/ai-censor.md"
}

watch() {
  need_model
  trap censor_off EXIT
  censor_on
  echo "The AI censor is watching. Ctrl-C to stop."
  show_page &
  censor sh -c "$CAPTURE | python3 -u /ai/detect.py --block"
}

demo() {
  need_model
  trap censor_off EXIT
  trap 'exit 130' INT
  censor_off
  censor_on
  "${COMPOSE[@]}" exec -d censor sh -c "$CAPTURE | python3 -u /ai/detect.py --block >$WATCH_LOG 2>&1"
  sleep 2
  show_page

  local shown=0
  # Print what the censor decided since the last call.
  verdicts() {
    local log
    log=$(censor cat "$WATCH_LOG")
    echo "  The AI censor says:"
    echo "$log" | tail -n "+$((shown + 1))" | sed 's/^/    /'
    shown=$(echo "$log" | grep -c . || true)
  }
  step() { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }
  pause() { [[ -n ${DEMO_NO_PAUSE:-} ]] || read -r -p "[Enter] " _; }
  # The demo only needs enough traffic for a verdict, so fail fast once blocked.
  browse() {
    "${COMPOSE[@]}" exec -T -e FETCH_TIMEOUT=3 client /ai/generate.sh "$1" "$2"
    sleep 1
  }
  works() { # [curl args]: can the client still load a page this way?
    if client curl -s -o /dev/null --max-time 4 "$@" "http://$ALLOWED_SITE/text"; then
      echo "  Result: still works"
    else
      echo "  Result: no longer works"
    fi
  }

  step "1. Ordinary browsing"
  echo "No port rule and no name rule. The censor judges traffic by its shape."
  browse web 4
  verdicts
  pause

  step "2. A WireGuard tunnel"
  browse wireguard 2
  verdicts
  client wg-quick up wg0 >/dev/null 2>&1
  works
  client wg-quick down wg0 >/dev/null 2>&1
  pause

  step "3. The SSH proxy on port $SSH_PORT"
  browse ssh 2
  verdicts
  client timeout "$SSH_TIMEOUT" ssh -i /root/ssh_key -f -N -D "$SOCKS_PORT" -p "$SSH_PORT" \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    -o ConnectTimeout=4 "root@$SERVER_IP" 2>/dev/null || true
  sleep 1
  works --socks5-hostname "localhost:$SOCKS_PORT"

  printf '\nDemo complete.\n'
}

case ${1:-} in
  collect) collect "${2:-}" ;;
  train) train ;;
  watch) watch ;;
  demo) demo ;;
  *) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
