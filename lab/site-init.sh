#!/bin/sh
# Runs when the web server starts. Creates files of several sizes, so that
# browsing in the lab produces downloads of varied length.
set -eu
mkdir -p /srv/blob
for kb in 1 5 20 100 400; do
  [ -s "/srv/blob/$kb" ] || head -c "${kb}000" /dev/urandom >"/srv/blob/$kb"
done
