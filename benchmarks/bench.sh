#!/usr/bin/env bash
# Benchmark: the same site reached four ways, directly, through WireGuard,
# through OpenVPN and through the SSH proxy. Prints the tables and saves
# them, every run and a chart to benchmarks/results/.
# Setup and small requests are measured with the ISP adding delay, because
# they are about round trips. Downloads are measured without it: with the
# delay, a download ends before TCP reaches full speed, so it would measure
# TCP's start-up instead of the tunnel.
#   benchmarks/bench.sh
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
COMPOSE=(docker compose -f "$REPO_ROOT/docker/compose.yaml")
# shellcheck source=../docker/.env
source "$REPO_ROOT/docker/.env"

WAYS=(direct wireguard openvpn ssh)
SETUP_ROUNDS=10
REQUEST_ROUNDS=10
REQUESTS_PER_ROUND=5
DOWNLOAD_ROUNDS=10
RESULTS=$REPO_ROOT/benchmarks/results/bench.md
# Every run as "way,metric,value", for anyone redoing the statistics.
RAW_RESULTS=$REPO_ROOT/benchmarks/results/bench.csv
CHART=$REPO_ROOT/benchmarks/results/bench.svg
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

# warm_up <setup|download>: one discarded run of every way, so the first
# measured round does not pay for a cold start. The first direct download
# after the delay is removed measured a fifth of the speed of the rest.
warm_up() { for way in "${WAYS[@]}"; do client /bench/measure.sh "$way" "$1" 1 >/dev/null; done; }

cleanup
openvpn_on
delay_on
echo "Connection setup and small requests, with ${BENCH_DELAY_MS} ms added each way..."
warm_up setup
rounds "$SETUP_ROUNDS" setup 1
rounds "$REQUEST_ROUNDS" request "$REQUESTS_PER_ROUND"
delay_off
echo "Downloads, without added delay..."
warm_up download
rounds "$DOWNLOAD_ROUNDS" download 1

for way in "${WAYS[@]}"; do
  awk -v w="$way" '{ print w ",setup_ms," $1 }' "$raw/$way.setup"
  awk -v w="$way" '{ print w ",request_ms," $1 }' "$raw/$way.request"
  awk -v w="$way" '{ print w ",download_mbps," $1; print w ",overhead_pct," ($2 - 1) * 100 }' "$raw/$way.download"
done >"$RAW_RESULTS"
rm -r "$raw"

{
  echo "# Benchmark: four ways to reach the site"
  echo
  echo "Measured on $(date +%Y-%m-%d) in the Docker lab, downloading a file of ${BENCH_FILE_KB} KB."
  echo "Every run is in benchmarks/results/bench.csv."
  echo
  client python3 /bench/stats.py <"$RAW_RESULTS"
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
client python3 /bench/plot.py <"$RAW_RESULTS" >"$CHART"

echo
cat "$RESULTS"
