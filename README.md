# SecurityVPN

A self-hosted WireGuard VPN on a rented Azure server, with an SSH SOCKS5 proxy
on port 443 as a fallback. Built for a class presentation: it shows a website
that is blocked on the local connection loading through a tunnel we deployed.

The cryptography is WireGuard's and OpenSSH's. This project is the deployment:
the scripts, the configuration, and a repeatable demo.

## Prerequisites

- macOS with Homebrew
- An Azure subscription (Azure for Students works)

```
brew install azure-cli wireguard-tools wireguard-go
az login
```

## Run order

```
scripts/create-server.sh             # make the server, about a minute
scripts/setup-server.sh              # install WireGuard, write secrets/vpn0.conf
scripts/demo.sh https://blocked.example   # the presentation run
scripts/teardown.sh                  # delete the server
```

`demo.sh` asks for your Mac password, because raising a tunnel changes the
system's routes. It waits for Enter between steps.

Run `teardown.sh` after every session. The server costs money while it exists.

To use the VPN outside the demo:

```
sudo wg-quick up secrets/vpn0.conf
scripts/check.sh
sudo wg-quick down secrets/vpn0.conf
```

## What the demo shows

1. Your public IP address
2. The blocked site failing
3. The tunnel coming up
4. Your public IP address, now the server's
5. The site loading through the VPN
6. The tunnel going down
7. The same site loading through the SSH proxy, for networks that block WireGuard

Pick a site that is blocked on your connection on the day, and give its
`https://` address. The demo stops early if the site turns out to be reachable.

## Troubleshooting

- **Pages stall or load partly.** Lower `CLIENT_MTU` to `1280` in
  `scripts/config.sh` and run `scripts/setup-server.sh` again.
- **Server creation fails with a size or region error.** Student subscriptions
  restrict some of them. Run `scripts/teardown.sh`, then try another:
  `LOCATION=germanywestcentral VM_SIZE=Standard_B2ats_v2 scripts/create-server.sh`
- **Presenting over a video call.** Join the call from a second device. Raising
  the tunnel on the Mac that carries the call will drop it.
- **IPv6-only sites fail while connected.** IPv6 is sent into the tunnel and
  dropped so that it cannot leak around the VPN.

## Layout

```
scripts/config.sh            shared settings
scripts/create-server.sh     Azure server and firewall rules
scripts/setup-server.sh      keys, provisioning, client config
scripts/remote/provision.sh  runs on the server
scripts/check.sh             verifies a running tunnel
scripts/demo.sh              the presentation run
scripts/teardown.sh          deletes the server
tests/test_config.sh         local tests, no server needed
secrets/                     generated keys and configs, never committed
```
