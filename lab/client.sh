#!/usr/bin/env bash
# The laptop: all its traffic goes to the ISP, like a home connection.
set -euo pipefail

real-packets.sh

ip route replace default via "$CENSOR_HOME_IP"
install -m 600 /secrets/wg0.conf /etc/wireguard/wg0.conf
install -m 600 /secrets/ssh_key /root/ssh_key

# Lets a browser on the host send its traffic from here (scripts/browser.sh).
printf 'Port %s\nTimeout 10\nDisableViaHeader Yes\n' "$BROWSER_PROXY_PORT" >/etc/tinyproxy.conf
tinyproxy -d -c /etc/tinyproxy.conf >/dev/null 2>&1 &

echo "client ready"
exec sleep infinity
