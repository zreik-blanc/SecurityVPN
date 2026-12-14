#!/usr/bin/env bash
# Runs in the client. Produces browsing sessions of one kind, so the censor
# can record what each kind looks like on the wire.
#   generate.sh <web|wireguard|ssh> <sessions>
# Every kind fetches from the same mix of pages and sizes. The only thing
# that differs between kinds is how the traffic is carried.
set -euo pipefail

label=$1
sessions=$2
FETCH_TIMEOUT=${FETCH_TIMEOUT:-6}
MAX_FETCHES=4
BLOB_SIZES_KB=(1 5 20 100 400)
SOCKS_WAIT_TRIES=25

random_urls() {
  local count=$((RANDOM % MAX_FETCHES + 1)) scheme size
  for ((i = 0; i < count; i++)); do
    if ((RANDOM % 2)); then scheme=http; else scheme=https; fi
    size=${BLOB_SIZES_KB[RANDOM % ${#BLOB_SIZES_KB[@]}]}
    echo "$scheme://$ALLOWED_SITE/blob/$size"
  done
}

# -k: the lab's site uses a self-signed certificate.
fetch() {
  local urls
  mapfile -t urls < <(random_urls)
  curl -sk --max-time "$FETCH_TIMEOUT" "$@" "${urls[@]}" >/dev/null || true
}

for ((n = 0; n < sessions; n++)); do
  case $label in
    web)
      fetch
      ;;
    wireguard)
      wg-quick up wg0 2>/dev/null
      fetch
      wg-quick down wg0 2>/dev/null
      ;;
    ssh)
      # ConnectTimeout only covers the TCP connect. If the censor drops the
      # connection mid-handshake, ssh would wait forever without timeout.
      # SIGINT, because bash prints "Terminated" for a child ended by SIGTERM.
      timeout -s INT "$FETCH_TIMEOUT" ssh -i /root/ssh_key -f -N -D "$SOCKS_PORT" -p "$SSH_PORT" \
        -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
        -o ConnectTimeout="$FETCH_TIMEOUT" "root@$SERVER_IP" 2>/dev/null || continue
      for ((i = 0; i < SOCKS_WAIT_TRIES; i++)); do
        nc -z localhost "$SOCKS_PORT" 2>/dev/null && break
        sleep 0.2
      done
      fetch --socks5-hostname "localhost:$SOCKS_PORT"
      pkill -x ssh || true
      ;;
    *)
      echo "unknown kind: $label" >&2
      exit 2
      ;;
  esac
done
