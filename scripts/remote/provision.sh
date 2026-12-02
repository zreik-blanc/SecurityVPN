#!/usr/bin/env bash
# Runs on the server as root. Safe to run again: every step overwrites or
# checks before it creates. Prints the server's WireGuard public key on
# stdout and everything else on stderr.
set -euo pipefail
exec 3>&1 1>&2

: "${CLIENT_PUBKEY:?}" "${WG_PORT:?}" "${SSH_ALT_PORT:?}"
: "${SERVER_WG_IP:?}" "${CLIENT_WG_IP:?}" "${WG_SUBNET:?}"

SERVER_KEY=/etc/wireguard/server.key
WG_CONF=/etc/wireguard/wg0.conf
SSHD_DROPIN=/etc/ssh/sshd_config.d/10-securityvpn.conf

# A fresh server is still installing its own updates and holds the package
# lock, so wait for first boot to finish and let apt wait for the lock.
APT_LOCK_WAIT_SECONDS=300
cloud-init status --wait >/dev/null || true
export DEBIAN_FRONTEND=noninteractive
apt_get() { apt-get -q -o "DPkg::Lock::Timeout=$APT_LOCK_WAIT_SECONDS" "$@"; }
apt_get update
apt_get install -y wireguard ufw iptables

umask 077
[[ -s $SERVER_KEY ]] || wg genkey >"$SERVER_KEY"

wan_if=$(ip -4 route show default | awk '{print $5; exit}')
[[ -n $wan_if ]] || { echo "Could not find the default network interface." >&2; exit 1; }

# NAT and forwarding live in PostUp/PostDown so they exist exactly while the
# tunnel does. -I puts the forward rules ahead of ufw's default drop.
cat >"$WG_CONF" <<CONF
[Interface]
Address = $SERVER_WG_IP/${WG_SUBNET#*/}
ListenPort = $WG_PORT
PrivateKey = $(cat "$SERVER_KEY")
PostUp = iptables -t nat -A POSTROUTING -s $WG_SUBNET -o $wan_if -j MASQUERADE
PostUp = iptables -I FORWARD -i %i -j ACCEPT
PostUp = iptables -I FORWARD -o %i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -s $WG_SUBNET -o $wan_if -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT
PostDown = iptables -D FORWARD -o %i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

[Peer]
PublicKey = $CLIENT_PUBKEY
AllowedIPs = $CLIENT_WG_IP/32
CONF

echo "net.ipv4.ip_forward=1" >/etc/sysctl.d/99-securityvpn.conf
sysctl -q --system

# sshd uses the first value it reads, and cloud-init ships a 50- file, so the
# 10- prefix makes these settings win.
umask 022
cat >"$SSHD_DROPIN" <<CONF
Port 22
Port $SSH_ALT_PORT
PasswordAuthentication no
CONF
# A broken sshd config locks everyone out, so validate before applying.
if ! sshd -t; then
  rm -f "$SSHD_DROPIN"
  echo "sshd rejected the new config. It was removed and nothing changed." >&2
  exit 1
fi
# Ubuntu 24.04 starts sshd from a socket unit that is generated from the config.
systemctl daemon-reload
systemctl restart ssh.socket

ufw allow 22/tcp
ufw allow "$SSH_ALT_PORT/tcp"
ufw allow "$WG_PORT/udp"
ufw default deny incoming
ufw --force enable

systemctl enable wg-quick@wg0
systemctl restart wg-quick@wg0

wg pubkey <"$SERVER_KEY" >&3
