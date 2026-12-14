#!/usr/bin/env bash
# The ISP: forwards the home network to the internet and censors by name.
set -euo pipefail

real-packets.sh

# Customers share the ISP's address on the internet.
iptables -t nat -A POSTROUTING -s "$HOME_SUBNET" ! -d "$HOME_SUBNET" -j MASQUERADE

# Deep packet inspection: reset any connection that mentions the blocked name.
# It matches the Host header here, the same way real censors match the site
# name in an HTTPS handshake. It cannot match what it cannot read.
iptables -A FORWARD -p tcp -m string --string "$BLOCKED_SITE" --algo bm \
  -j REJECT --reject-with tcp-reset

echo "censor ready: blocking $BLOCKED_SITE"
exec sleep infinity
