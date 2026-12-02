#!/usr/bin/env bash
# Deletes everything in Azure so nothing keeps billing. Client keys are kept.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "$0")/config.sh"

# Its own statement, so a failed az call aborts here and is not read as "no".
exists=$(az group exists --name "$RESOURCE_GROUP")
if [[ $exists == true ]]; then
  echo "Deleting resource group $RESOURCE_GROUP. This takes a few minutes..."
  az group delete --name "$RESOURCE_GROUP" --yes
else
  echo "Nothing to delete in Azure."
fi

rm -f "$SERVER_IP_FILE" "$KNOWN_HOSTS" "$CLIENT_CONF"
echo "Done."
