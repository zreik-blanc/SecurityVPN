#!/usr/bin/env bash
# Creates the Azure server and opens the ports the VPN and the proxy use.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "$0")/config.sh"

if [[ -s $SERVER_IP_FILE ]]; then
  echo "Server already exists at $(cat "$SERVER_IP_FILE"). Run scripts/teardown.sh to remove it."
  exit 0
fi

NSG_NAME=${VM_NAME}NSG

mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"

# A failed attempt leaves a half-built resource group that blocks a retry.
trap 'echo "Creation failed. Run scripts/teardown.sh before trying again." >&2' ERR

# Reuse an existing key if there is one, otherwise let az create one.
ssh_key_args=(--generate-ssh-keys)
for key in ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub; do
  if [[ -s $key ]]; then
    ssh_key_args=(--ssh-key-values "$key")
    break
  fi
done

echo "Creating resource group $RESOURCE_GROUP in $LOCATION..."
az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --output none

echo "Creating server $VM_NAME ($VM_SIZE). This takes about a minute..."
ip=$(az vm create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --image "$VM_IMAGE" \
  --size "$VM_SIZE" \
  --admin-username "$ADMIN_USER" \
  "${ssh_key_args[@]}" \
  --public-ip-sku Standard \
  --nsg "$NSG_NAME" \
  --query publicIpAddress \
  --output tsv)

# az vm create opens 22/tcp. Azure blocks everything else until told otherwise.
open_port() { # <rule name> <priority> <Tcp|Udp> <port>
  az network nsg rule create \
    --resource-group "$RESOURCE_GROUP" \
    --nsg-name "$NSG_NAME" \
    --name "$1" \
    --priority "$2" \
    --protocol "$3" \
    --destination-port-ranges "$4" \
    --access Allow \
    --direction Inbound \
    --output none
}
echo "$ip" >"$SERVER_IP_FILE"

open_port allow-ssh-alt 1010 Tcp "$SSH_ALT_PORT"
open_port allow-wireguard 1020 Udp "$WG_PORT"

echo "Server ready at $ip. Next: scripts/setup-server.sh"
