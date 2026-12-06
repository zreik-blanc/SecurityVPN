#!/usr/bin/env bash
# Runs in the client. Reaches the site one way and prints one raw measurement
# per line, for scripts/bench.sh to summarise.
#   measure.sh <direct|wireguard|openvpn|ssh> <setup|request|download> <runs>
#     setup     ms from starting the tunnel to the first page through it
#     request   ms for one small page, with the tunnel already up
#     download  Mbit/s, then bytes on the wire per byte downloaded
set -euo pipefail

way=$1
what=$2
runs=$3
PAGE=http://$ALLOWED_SITE/text
BIG_FILE=http://$ALLOWED_SITE/blob/$BENCH_FILE_KB
POLL_SECONDS=0.02
CONNECT_LIMIT_US=20000000
OPENVPN_LOG=/tmp/openvpn.log

now_us() { echo "${EPOCHREALTIME/./}"; }

fetch() {
  if [[ $way == ssh ]]; then
    curl --socks5-hostname "localhost:$SOCKS_PORT" "$@"
  else
    curl "$@"
  fi
}

# Through any tunnel the site sees the VPN server's address. Waiting for that
# proves the page did not go straight through the ISP.
if [[ $way == direct ]]; then via=$CENSOR_INTERNET_IP; else via=$SERVER_IP; fi
through_tunnel() { [[ $(fetch -s --max-time 2 "$PAGE") == *"from $via" ]]; }

# wait_for <command...>: retries it until it succeeds, within the limit.
wait_for() {
  until "$@"; do
    if (($(now_us) - start > CONNECT_LIMIT_US)); then
      echo "could not reach the site through $way" >&2
      exit 1
    fi
    sleep "$POLL_SECONDS"
  done
}

connect() {
  local start
  start=$(now_us)
  case $way in
    direct) ;;
    wireguard) wg-quick up wg0 >/dev/null 2>&1 ;;
    openvpn)
      rm -f "$OPENVPN_LOG"
      openvpn --config /secrets/ovpn.conf --daemon --log "$OPENVPN_LOG"
      # It installs its routes at once but drops packets until the handshake
      # is done, so a page sent before that would wait for a TCP retry.
      wait_for grep -qs "Initialization Sequence Completed" "$OPENVPN_LOG"
      ;;
    ssh)
      ssh -i /root/ssh_key -f -N -D "$SOCKS_PORT" -p "$SSH_PORT" \
        -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
        "root@$SERVER_IP"
      ;;
  esac
  wait_for through_tunnel
}

disconnect() {
  case $way in
    wireguard) wg-quick down wg0 >/dev/null 2>&1 || true ;;
    openvpn | ssh)
      pkill -x "$way" || true
      while pgrep -x "$way" >/dev/null; do sleep "$POLL_SECONDS"; done
      ;;
  esac
}
trap disconnect EXIT

wire_bytes() {
  echo $(($(cat /sys/class/net/eth0/statistics/rx_bytes) + $(cat /sys/class/net/eth0/statistics/tx_bytes)))
}

case $what in
  setup)
    for ((i = 0; i < runs; i++)); do
      start=$(now_us)
      connect
      echo $((($(now_us) - start) / 1000))
      disconnect
    done
    ;;
  request)
    connect
    for ((i = 0; i < runs; i++)); do
      fetch -s -o /dev/null -w '%{time_total}\n' "$PAGE" | awk '{ printf "%.1f\n", $1 * 1000 }'
    done
    ;;
  download)
    connect
    for ((i = 0; i < runs; i++)); do
      before=$(wire_bytes)
      read -r speed size < <(fetch -s -o /dev/null -w '%{speed_download} %{size_download}\n' "$BIG_FILE")
      after=$(wire_bytes)
      if ((size != BENCH_FILE_KB * 1000)); then
        echo "the download through $way stopped after $size bytes" >&2
        exit 1
      fi
      echo "$speed $size $((after - before))" | awk '{ printf "%.0f %.4f\n", $1 * 8 / 1e6, $3 / $2 }'
    done
    ;;
  *)
    echo "unknown measurement: $what" >&2
    exit 2
    ;;
esac
