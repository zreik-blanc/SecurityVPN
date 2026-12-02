#!/usr/bin/env bash
# Shared settings and helpers. Sourced by every script, never run directly.
# shellcheck disable=SC2034  # variables are used by the scripts that source this

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# Azure. Student subscriptions restrict some regions and sizes, so these two
# can be overridden: LOCATION=germanywestcentral scripts/create-server.sh
RESOURCE_GROUP=securityvpn-rg
VM_NAME=securityvpn
LOCATION=${LOCATION:-westeurope}
VM_SIZE=${VM_SIZE:-Standard_B1s}
# Full name, not the Ubuntu2404 alias: az resolves aliases by downloading a
# list from GitHub, which fails on networks that block it.
VM_IMAGE=Canonical:ubuntu-24_04-lts:server:latest
ADMIN_USER=azureuser

# Tunnel
WG_PORT=51820
WG_SUBNET=10.8.0.0/24
SERVER_WG_IP=10.8.0.1
CLIENT_WG_IP=10.8.0.2
CLIENT_DNS=1.1.1.1
# 1420 = 1500 minus WireGuard, UDP and IPv6 headers. Lower to 1280 if pages stall.
CLIENT_MTU=1420
KEEPALIVE=25

# SSH fallback proxy
SSH_ALT_PORT=443
SOCKS_PORT=1080

# Local state, gitignored
SECRETS_DIR=${SECRETS_DIR:-$REPO_ROOT/secrets}
CLIENT_KEY_FILE=$SECRETS_DIR/client.key
CLIENT_CONF=$SECRETS_DIR/vpn0.conf
SERVER_IP_FILE=$SECRETS_DIR/server-ip
KNOWN_HOSTS=$SECRETS_DIR/known_hosts

IP_ECHO_URL=https://api.ipify.org
REQUEST_TIMEOUT=10

# A project-local known_hosts lets teardown forget the host key, so a
# recreated server does not trip ssh's changed-key check.
SSH_OPTS=(-o "UserKnownHostsFile=$KNOWN_HOSTS" -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=15)

server_ip() {
  if [[ ! -s $SERVER_IP_FILE ]]; then
    echo "No server yet. Run scripts/create-server.sh first." >&2
    return 1
  fi
  cat "$SERVER_IP_FILE"
}

# render_client_conf <client_private_key> <server_public_key> <server_ip>
render_client_conf() {
  cat <<CONF
[Interface]
PrivateKey = $1
Address = $CLIENT_WG_IP/${WG_SUBNET#*/}
DNS = $CLIENT_DNS
MTU = $CLIENT_MTU

[Peer]
PublicKey = $2
Endpoint = $3:$WG_PORT
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = $KEEPALIVE
CONF
}

# public_ip [extra curl args]: the address the internet sees us as.
public_ip() {
  curl -4 -sS --max-time "$REQUEST_TIMEOUT" "$@" "$IP_ECHO_URL"
}
