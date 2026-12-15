#!/usr/bin/env bash
# Builds and starts the simulated network. Generates keys on first run.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SECRETS=$REPO_ROOT/secrets
COMPOSE=(docker compose -f "$REPO_ROOT/docker/compose.yaml")
# shellcheck source=../docker/.env
source "$REPO_ROOT/docker/.env"

"${COMPOSE[@]}" build --quiet

# Run WireGuard's own tools from the image, so the host needs only Docker.
wg_tool() { docker run --rm -i securityvpn-lab wg "$@"; }

umask 077
mkdir -p "$SECRETS/server" "$SECRETS/client" "$SECRETS/site" "$REPO_ROOT/data"

# Each side's private key is mounted only into its own container.
[[ -s $SECRETS/server/wg.key ]] || wg_tool genkey >"$SECRETS/server/wg.key"
[[ -s $SECRETS/client/wg.key ]] || wg_tool genkey >"$SECRETS/client/wg.key"
[[ -s $SECRETS/client/ssh_key ]] ||
  ssh-keygen -q -t ed25519 -N '' -C securityvpn-lab -f "$SECRETS/client/ssh_key"
cp "$SECRETS/client/ssh_key.pub" "$SECRETS/server/authorized_keys"

CERT_DAYS=365
# self_signed <dir> <name> <common name>: a key and certificate, made once.
self_signed() {
  [[ -s $1/$2.crt ]] ||
    docker run --rm -v "$1:/out" securityvpn-lab openssl req -x509 \
      -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days "$CERT_DAYS" \
      -subj "/CN=$3" -keyout "/out/$2.key" -out "/out/$2.crt" 2>/dev/null
}
fingerprint() { docker run --rm -i securityvpn-lab openssl x509 -noout -fingerprint -sha256 <"$1" | cut -d= -f2; }

# So the lab's site also speaks HTTPS.
self_signed "$SECRETS/site" site "$ALLOWED_SITE"
# OpenVPN, for the benchmark. Each side trusts the other's certificate by its
# fingerprint, so no certificate authority is needed.
self_signed "$SECRETS/server" ovpn server
self_signed "$SECRETS/client" ovpn client

server_pub=$(wg_tool pubkey <"$SECRETS/server/wg.key")
client_pub=$(wg_tool pubkey <"$SECRETS/client/wg.key")
prefix=${WG_SUBNET#*/}

cat >"$SECRETS/server/wg0.conf" <<CONF
[Interface]
PrivateKey = $(cat "$SECRETS/server/wg.key")
Address = $SERVER_WG_IP/$prefix
ListenPort = $WG_PORT

[Peer]
PublicKey = $client_pub
AllowedIPs = $CLIENT_WG_IP/32
CONF

# AllowedIPs 0.0.0.0/0 sends everything into the tunnel. Table = off because
# wg-quick's automatic routing needs a kernel setting containers cannot
# change, so the two routes are set by hand: the server itself stays
# reachable through the ISP, and everything else goes through the tunnel.
cat >"$SECRETS/client/wg0.conf" <<CONF
[Interface]
PrivateKey = $(cat "$SECRETS/client/wg.key")
Address = $CLIENT_WG_IP/$prefix
MTU = $WG_MTU
Table = off
PostUp = ip route add $SERVER_IP/32 via $CENSOR_HOME_IP
PostUp = ip route replace default dev %i
PostDown = ip route replace default via $CENSOR_HOME_IP
PostDown = ip route del $SERVER_IP/32

[Peer]
PublicKey = $server_pub
Endpoint = $SERVER_IP:$WG_PORT
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = $KEEPALIVE
CONF

# OpenVPN reads every packet in one user-space thread. With the system's
# default buffers, bursts overflowed the client's UDP buffer and the server's
# tunnel queue during the benchmark, and each loss slowed TCP down.
OVPN_TUNING="sndbuf 4194304
rcvbuf 4194304
txqueuelen 4000"

cat >"$SECRETS/server/ovpn.conf" <<CONF
dev tun
proto udp
port $OVPN_PORT
ifconfig $OVPN_SERVER_IP $OVPN_CLIENT_IP
tls-server
dh none
cert /secrets/ovpn.crt
key /secrets/ovpn.key
peer-fingerprint $(fingerprint "$SECRETS/client/ovpn.crt")
$OVPN_TUNING
CONF

# redirect-gateway sends everything into the tunnel, except the server itself.
cat >"$SECRETS/client/ovpn.conf" <<CONF
dev tun
proto udp
remote $SERVER_IP $OVPN_PORT
nobind
ifconfig $OVPN_CLIENT_IP $OVPN_SERVER_IP
tls-client
cert /secrets/ovpn.crt
key /secrets/ovpn.key
peer-fingerprint $(fingerprint "$SECRETS/server/ovpn.crt")
redirect-gateway def1
$OVPN_TUNING
CONF

# Recreate so every run starts from a clean network with the current keys.
"${COMPOSE[@]}" up --detach --force-recreate --wait

# The web server's image has no network tools, so apply the same packet
# settings to it from a helper that joins its network.
docker run --rm --cap-add NET_ADMIN --network "container:$("${COMPOSE[@]}" ps -q site)" \
  securityvpn-lab real-packets.sh
echo "Lab is up. Next: tests/demo.sh"
