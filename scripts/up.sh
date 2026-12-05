#!/usr/bin/env bash
# Builds and starts the simulated network. Generates keys on first run.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SECRETS=$REPO_ROOT/secrets
COMPOSE=(docker compose -f "$REPO_ROOT/lab/compose.yaml")
# shellcheck source=../lab/.env
source "$REPO_ROOT/lab/.env"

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

# A self-signed certificate, so the lab's site also speaks HTTPS.
CERT_DAYS=365
[[ -s $SECRETS/site/site.crt ]] ||
  docker run --rm -v "$SECRETS/site:/out" securityvpn-lab openssl req -x509 \
    -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days "$CERT_DAYS" \
    -subj "/CN=$ALLOWED_SITE" -keyout /out/site.key -out /out/site.crt 2>/dev/null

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

# Recreate so every run starts from a clean network with the current keys.
"${COMPOSE[@]}" up --detach --force-recreate --wait

# The web server's image has no network tools, so apply the same packet
# settings to it from a helper that joins its network.
docker run --rm --cap-add NET_ADMIN --network "container:$("${COMPOSE[@]}" ps -q site)" \
  securityvpn-lab real-packets.sh
echo "Lab is up. Next: scripts/demo.sh"
