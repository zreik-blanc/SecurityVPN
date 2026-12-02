#!/usr/bin/env bash
# Generates the client keys, provisions the server, and writes the client config.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "$0")/config.sh"

ip=$(server_ip)
target=$ADMIN_USER@$ip
REMOTE_SCRIPT=/tmp/provision.sh

mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"
umask 077

# The client private key is created here and never leaves this machine.
[[ -s $CLIENT_KEY_FILE ]] || wg genkey >"$CLIENT_KEY_FILE"
client_pubkey=$(wg pubkey <"$CLIENT_KEY_FILE")

echo "Provisioning $ip..."
scp -q "${SSH_OPTS[@]}" "$(dirname "$0")/remote/provision.sh" "$target:$REMOTE_SCRIPT"
# The variables are expanded here on purpose and sent to the server.
# shellcheck disable=SC2029
server_pubkey=$(ssh "${SSH_OPTS[@]}" "$target" \
  "sudo CLIENT_PUBKEY='$client_pubkey' WG_PORT=$WG_PORT SSH_ALT_PORT=$SSH_ALT_PORT \
   SERVER_WG_IP=$SERVER_WG_IP CLIENT_WG_IP=$CLIENT_WG_IP WG_SUBNET=$WG_SUBNET \
   bash $REMOTE_SCRIPT")

# WireGuard keys are 32 bytes in base64: 43 characters and one '='.
if [[ ! $server_pubkey =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
  echo "Provisioning did not return a server public key." >&2
  exit 1
fi

render_client_conf "$(cat "$CLIENT_KEY_FILE")" "$server_pubkey" "$ip" >"$CLIENT_CONF"
echo "Client config written to $CLIENT_CONF. Next: scripts/demo.sh <blocked-https-url>"
