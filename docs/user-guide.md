# User guide

## Requirements

- Docker with Compose v2. Nothing else is installed on the host. The
  published results come from Docker Desktop on macOS.
- Bash. The scripts also run on the Bash 3.2 that ships with macOS.
- For `scripts/browser.sh` only: macOS with Google Chrome.

## Start the lab

```
scripts/up.sh
```

The first run builds the image and writes keys and certificates to
`secrets/`, which is never committed. Later runs reuse the keys and recreate
the containers, so every run starts from a clean network. Delete `secrets/`
to get new keys.

## Run the demo

```
tests/demo.sh
```

It runs the seven steps listed in the README and waits for Enter between
them. Each step checks its own outcome and the script exits non-zero if one
does not behave as described, so an unattended run is the project's
end-to-end test:

```
DEMO_NO_PAUSE=1 tests/demo.sh
```

The demo resets the lab before it starts and when it exits, even when it is
interrupted, so it can be run again straight away.

## Browse from inside the lab

```
scripts/browser.sh
```

Opens Chrome with a throwaway profile whose traffic leaves from the lab's
client. Reload `blocked.test` during the demo to see the same block and
bypass as the terminal.

## The AI censor

```
scripts/ai.sh collect   # record 100 sessions each of web, WireGuard and SSH traffic
scripts/ai.sh train     # train and test, write benchmarks/results/ai-censor.md
scripts/ai.sh demo      # the live censor: allows browsing, blocks both tunnels
scripts/ai.sh watch     # leave it running and try things yourself
```

`collect` overwrites the recording in `data/`.
`demo` and `watch` need a trained model, so run `train` first. While they
run, http://localhost:8090 shows each connection's packets and the censor's
verdict.

## Reproduce the published results

| Result | Command | Output |
|---|---|---|
| Benchmark tables and chart | `benchmarks/bench.sh` | `benchmarks/results/bench.md`, `bench.csv`, `bench.svg` |
| AI censor evaluation | `scripts/ai.sh train` | `benchmarks/results/ai-censor.md` |
| Unit tests | `python3 -m unittest discover -s tests` | test report |

Start the lab first for the first two. `train` on the recording in `data/`
reproduces the published report exactly, so `git diff` shows no change. The
benchmark measures this machine, so its numbers differ from the published
ones; `git diff benchmarks/results` shows by how much, and
`git checkout benchmarks/results` brings the published files back.

## Stop

```
docker compose -f docker/compose.yaml down
```

## Troubleshooting

- **"The lab is not running. Run scripts/up.sh first."** The containers are
  stopped. Run `scripts/up.sh`.
- **"No trained model."** Run `scripts/ai.sh train`.
- **A port is already in use when the lab starts.** The lab publishes ports
  1081 (browser proxy) and 8090 (AI censor page) on 127.0.0.1. Change
  `BROWSER_PROXY_PORT` or `INSPECTOR_PORT` in `docker/.env`.
