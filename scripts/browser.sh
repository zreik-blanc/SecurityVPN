#!/usr/bin/env bash
# Opens Chrome so that it browses from inside the lab's client: its traffic
# passes the censor, and follows the VPN when the tunnel is up.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../docker/.env
source "$REPO_ROOT/docker/.env"

if ! nc -z localhost "$BROWSER_PROXY_PORT" 2>/dev/null; then
  echo "The lab is not running. Run scripts/up.sh first." >&2
  exit 1
fi

# A throwaway profile keeps the proxy out of your normal Chrome. The proxy
# looks the site names up inside the lab, where they resolve.
PROFILE=$(mktemp -d)
open -na "Google Chrome" --args \
  --user-data-dir="$PROFILE" \
  --proxy-server="http://localhost:$BROWSER_PROXY_PORT" \
  --no-first-run --no-default-browser-check \
  "http://$ALLOWED_SITE/" "http://$BLOCKED_SITE/"
