#!/usr/bin/env bash
# Docker's virtual network cards merge TCP packets into chunks of up to 64 KB,
# which no real link carries. Switching that off makes every packet on the
# wire at most one MTU, as on a real network. The AI censor learns from packet
# sizes, so without this it would learn about Docker and not about protocols.
set -euo pipefail

for dev in /sys/class/net/eth*; do
  ethtool -K "${dev##*/}" tso off gso off gro off >/dev/null
done
