#!/bin/sh
# Runs when the web server starts. Creates files of several sizes, so that
# browsing in the lab produces downloads of varied length, plus one large
# file for the benchmark.
set -eu
mkdir -p /srv/blob
for kb in 1 5 20 100 400 "$BENCH_FILE_KB"; do
  [ -s "/srv/blob/$kb" ] || head -c "${kb}000" /dev/urandom >"/srv/blob/$kb"
done
