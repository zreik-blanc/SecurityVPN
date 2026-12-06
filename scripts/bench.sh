#!/usr/bin/env bash
# Benchmark: the same site reached four ways, directly, through WireGuard,
# through OpenVPN and through the SSH proxy. Prints a table and saves it to
# data/bench.md.
# Setup and small requests are measured with the ISP adding delay, because
# they are about round trips. Downloads are measured without it: with the
# delay, a download ends before TCP reaches full speed, so it would measure
# TCP's start-up instead of the tunnel.
#   scripts/bench.sh
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMPOSE=(docker compose -f "$REPO_ROOT/lab/compose.yaml")
# shellcheck source=../lab/.env
source "$REPO_ROOT/lab/.env"

WAYS=(direct wireguard openvpn ssh)
SETUP_ROUNDS=5
REQUEST_ROUNDS=4
REQUESTS_PER_ROUND=5
DOWNLOAD_ROUNDS=5
RESULTS=$REPO_ROOT/data/bench.md
# netem's default queue of 1000 packets overflows at full speed with this
# much delay, and the drops would be measured as the tunnel's fault.
NETEM_LIMIT=100000

client() { "${COMPOSE[@]}" exec -T client "$@"; }
server() { "${COMPOSE[@]}" exec -T server "$@"; }
censor() { "${COMPOSE[@]}" exec -T censor "$@"; }

if ! censor true 2>/dev/null; then
  echo "The lab is not running. Run scripts/up.sh first." >&2
  exit 1
fi

# The ISP delays traffic on both of its interfaces, so each direction is
# delayed once, as if the VPN server were in another country.
# shellcheck disable=SC2016 # expanded by the censor's shell, not here
delay_on() {
  censor sh -c 'for dev in /sys/class/net/eth*; do
    tc qdisc replace dev "${dev##*/}" root netem delay "${BENCH_DELAY_MS}ms" limit '"$NETEM_LIMIT"'
  done'
}
# shellcheck disable=SC2016
delay_off() {
  censor sh -c 'for dev in /sys/class/net/eth*; do tc qdisc del dev "${dev##*/}" root 2>/dev/null || true; done'
}

# The OpenVPN server runs only during the benchmark. Its tunnel traffic leaves
# under the server's address, like WireGuard's.
NAT=(POSTROUTING -t nat -s "$OVPN_CLIENT_IP" -j MASQUERADE)
openvpn_on() {
  server iptables -C "${NAT[@]}" 2>/dev/null || server iptables -A "${NAT[@]}"
  server openvpn --config /secrets/ovpn.conf --daemon --log /tmp/openvpn.log
}
openvpn_off() {
  server pkill -x openvpn 2>/dev/null || true
  server iptables -D "${NAT[@]}" 2>/dev/null || true
}

cleanup() {
  delay_off
  openvpn_off
}
trap cleanup EXIT

raw=$(mktemp -d)

# rounds <count> <setup|request|download> <runs per call>: each round measures
# every way once, so a change in the laptop's load hits all of them alike.
rounds() {
  for ((round = 1; round <= $1; round++)); do
    for way in "${WAYS[@]}"; do
      client /bench/measure.sh "$way" "$2" "$3" >>"$raw/$way.$2"
    done
  done
}

# spread <file> [column]: "median (lowest–highest)", rounded.
spread() {
  cut -d' ' -f"${2:-1}" "$1" | sort -n | awk '{ v[NR] = $1 } END {
    m = (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2
    printf "%.0f (%.0f–%.0f)", m, v[1], v[NR] }'
}

cleanup
openvpn_on
delay_on
echo "Connection setup and small requests, with ${BENCH_DELAY_MS} ms added each way..."
rounds "$SETUP_ROUNDS" setup 1
rounds "$REQUEST_ROUNDS" request "$REQUESTS_PER_ROUND"
delay_off
echo "Downloads, without added delay..."
rounds "$DOWNLOAD_ROUNDS" download 1

rows=()
for way in "${WAYS[@]}"; do
  overhead=$(cut -d' ' -f2 "$raw/$way.download" | sort -n |
    awk '{ v[NR] = $1 } END { printf "%.1f", (v[int((NR + 1) / 2)] - 1) * 100 }')
  rows+=("| $way | $(spread "$raw/$way.setup") | $(spread "$raw/$way.request") | $(spread "$raw/$way.download") | $overhead% |")
done
rm -r "$raw"

{
  echo "# Benchmark: four ways to reach the site"
  echo
  echo "Measured on $(date +%Y-%m-%d) in the Docker lab. Each cell is the median, with"
  echo "the lowest and highest run in brackets, from $SETUP_ROUNDS setups, $((REQUEST_ROUNDS * REQUESTS_PER_ROUND)) small"
  echo "requests or $DOWNLOAD_ROUNDS downloads of ${BENCH_FILE_KB} KB per way."
  echo
  echo "| Way | Setup to first page (ms) | One small request (ms) | Download speed (Mbit/s) | Extra bytes on the wire |"
  echo "|---|---|---|---|---|"
  printf '%s\n' "${rows[@]}"
  echo
  echo "- Setup and requests ran with the ISP adding ${BENCH_DELAY_MS} ms in each direction, as"
  echo "  if the VPN server were abroad. Setup is the time from starting the tunnel"
  echo "  to the first page arriving through it."
  echo "- Downloads ran without the added delay, so they show the cost of each"
  echo "  tunnel's encryption and packet handling on this laptop."
  echo "- Extra bytes compares everything the laptop sent and received with the"
  echo "  size of the file: each tunnel's wrapping plus TCP's own headers."
  echo "- OpenVPN runs with larger buffers (see scripts/up.sh). With the defaults"
  echo "  it lost packets under load and downloaded far slower."
  echo "- Everything runs on one laptop, so compare the rows with each other. The"
  echo "  absolute numbers depend on this machine."
} >"$RESULTS"

echo
cat "$RESULTS"
