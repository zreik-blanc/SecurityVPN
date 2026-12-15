#!/usr/bin/env bash
# The VPN server: a WireGuard endpoint, plus sshd for the fallback proxy.
set -euo pipefail

real-packets.sh

install -m 600 /secrets/wg0.conf /etc/wireguard/wg0.conf
wg-quick up wg0

# Tunnel traffic leaves under the server's own address.
iptables -t nat -A POSTROUTING -s "$WG_SUBNET" ! -d "$WG_SUBNET" -j MASQUERADE

install -d -m 700 /root/.ssh
install -m 600 /secrets/authorized_keys /root/.ssh/authorized_keys
ssh-keygen -A >/dev/null
echo "server ready: WireGuard on $WG_PORT/udp, SSH on $SSH_PORT/tcp"
# AllowTcpForwarding is what lets `ssh -D` act as a SOCKS proxy.
exec /usr/sbin/sshd -D -e -p "$SSH_PORT" \
  -o PasswordAuthentication=no -o AllowTcpForwarding=yes
