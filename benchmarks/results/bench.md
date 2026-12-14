# Benchmark: four ways to reach the site

Measured on 2026-12-06 in the Docker lab, downloading a file of 50000 KB.
Every run is in benchmarks/results/bench.csv.

Runs per way: 10 for setup to first page, 50 for one small request, 10 for download, 10 for extra bytes on the wire.

Mean ± standard deviation:

| Way | Setup to first page (ms) | One small request (ms) | Download (Mbit/s) | Extra bytes on the wire (%) |
|---|---|---|---|---|
| direct | 88 ± 2 | 84.2 ± 1.8 | 3415 ± 402 | 4.81 ± 0.08 |
| wireguard | 138 ± 2 | 84.9 ± 1.8 | 2578 ± 338 | 10.43 ± 0.41 |
| openvpn | 1550 ± 912 | 85.7 ± 2.9 | 887 ± 196 | 12.50 ± 0.22 |
| ssh | 641 ± 35 | 120.6 ± 3.0 | 1589 ± 126 | 5.08 ± 0.10 |

95% confidence interval of the mean:

| Way | Setup to first page (ms) | One small request (ms) | Download (Mbit/s) | Extra bytes on the wire (%) |
|---|---|---|---|---|
| direct | 86 to 90 | 83.7 to 84.7 | 3128 to 3703 | 4.76 to 4.87 |
| wireguard | 137 to 139 | 84.4 to 85.4 | 2336 to 2820 | 10.14 to 10.73 |
| openvpn | 898 to 2203 | 84.9 to 86.5 | 747 to 1028 | 12.34 to 12.66 |
| ssh | 616 to 666 | 119.8 to 121.5 | 1499 to 1679 | 5.00 to 5.15 |

Two-sided Mann-Whitney U test against wireguard, p-value:

| Way | Setup to first page (ms) | One small request (ms) | Download (Mbit/s) | Extra bytes on the wire (%) |
|---|---|---|---|---|
| direct | 0.00018 | 0.066 | 0.00077 | 0.00018 |
| wireguard | baseline | baseline | baseline | baseline |
| openvpn | 0.00018 | 0.15 | 0.00018 | 0.00018 |
| ssh | 0.00018 | 7e-18 | 0.00018 | 0.00015 |

- Setup and requests ran with the ISP adding 20 ms in each direction, as
  if the VPN server were abroad. Setup is the time from starting the tunnel
  to the first page arriving through it.
- Downloads ran without the added delay, so they show the cost of each
  tunnel's encryption and packet handling on this laptop.
- Extra bytes compares everything the laptop sent and received with the
  size of the file: each tunnel's wrapping plus TCP's own headers.
- OpenVPN runs with larger buffers (see scripts/up.sh). With the defaults
  it lost packets under load and downloaded far slower.
- Everything runs on one laptop, so compare the rows with each other. The
  absolute numbers depend on this machine.
