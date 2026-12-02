#!/usr/bin/env bash
# The laptop: all its traffic goes to the ISP, like a home connection.
set -euo pipefail

ip route replace default via "$CENSOR_HOME_IP"
install -m 600 /secrets/wg0.conf /etc/wireguard/wg0.conf
install -m 600 /secrets/ssh_key /root/ssh_key

echo "client ready"
exec sleep infinity
