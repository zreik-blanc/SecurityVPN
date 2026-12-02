# SecurityVPN

A censorship lab in Docker. A simulated ISP blocks a website by name, and a
WireGuard VPN we deploy ourselves gets past the block. When the ISP blocks
WireGuard too, a SOCKS proxy over SSH on port 443 still gets through.

Built for a class presentation. The cryptography is WireGuard's and OpenSSH's.
This project is the deployment around them: the network, the configuration,
and a repeatable demo. It runs on one machine and needs no cloud account.

## The network

```
 home network                    internet
 ┌────────┐     ┌────────┐     ┌────────────┐
 │ client ├─────┤ censor ├──┬──┤ VPN server │
 └────────┘     │ (ISP)  │  │  └────────────┘
                └────────┘  │  ┌────────────┐
                            └──┤ web server │  allowed.test, blocked.test
                               └────────────┘
```

- **client** is the laptop at home. All its traffic goes through the ISP.
- **censor** is the ISP. It forwards traffic and resets any connection that
  mentions `blocked.test`, the way real censors match the site name in an
  HTTPS handshake.
- **server** is our VPN server abroad. It runs WireGuard and sshd.
- **site** is one web server answering for both names. Blocking is by name,
  not by address.

## Run it

Needs Docker only.

```
scripts/up.sh       # build, generate keys, start the network
scripts/demo.sh     # the presentation run, press Enter between steps
scripts/browser.sh  # optional: Chrome browsing from inside the lab
docker compose -f lab/compose.yaml down    # stop
```

`browser.sh` opens Chrome with `allowed.test` and `blocked.test`. Its traffic
leaves from the lab's client, so reloading a tab during the demo shows the
same block and the same bypass as the terminal. In step 6 the tab stays
blocked, because the SSH proxy only carries the one program pointed at it.
Step 7 points the browser at the proxy, and the tab loads.

## What the demo shows

1. An ordinary site loads, and the ISP can read its name on the wire.
2. The blocked site is cut off.
3. The WireGuard tunnel comes up.
4. The blocked site loads through the VPN. The request now comes from the
   server's address, and the ISP sees only encrypted UDP.
5. The ISP blocks WireGuard, and the VPN stops working.
6. The site loads through the SSH proxy instead.
7. The browser is pointed at the proxy, and the site loads there too.

Every step checks its own outcome. `DEMO_NO_PAUSE=1 scripts/demo.sh` runs
without pauses and exits non-zero if any step did not behave as described.

## What is simplified

- Sites use plain HTTP, so the censor matches the `Host` header. Real censors
  match the same name in the TLS handshake of an HTTPS connection.
- The censor blocks WireGuard by its port. Real ones recognise the shape of
  its packets, which works on any port.
- The lab's SSH proxy would also be recognisable to a real censor. Tools that
  disguise traffic as ordinary HTTPS exist for that case.
- Name lookup is a fixed hosts entry. Real censors also tamper with DNS.

## Layout

```
lab/.env           every address and port, defined once
lab/compose.yaml   the four containers and two networks
lab/censor.sh      the ISP's forwarding and blocking rules
lab/server.sh      WireGuard and sshd on the VPN server
lab/client.sh      the client's route through the ISP, and the browser proxy
lab/site.conf      the web server
scripts/up.sh      keys, configs, start
scripts/demo.sh    the presentation run
scripts/browser.sh Chrome, browsing as the lab's client
secrets/           generated keys and configs, never committed
```
