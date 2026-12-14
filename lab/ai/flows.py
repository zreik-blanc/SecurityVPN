"""Turns tcpdump text into flows, and flows into the numbers the model sees.

The model is given packet sizes and directions only. It never sees an
address, a port, the transport protocol, or a byte of payload, so whatever it
learns is about the shape of the traffic.
"""
import re

WINDOW = 16          # packets the model looks at per decision
MIN_PACKETS = 8      # shorter flows carry too little shape to judge
FULL_SIZE = 1200     # payload bytes; at or above this a packet is "full"

# tcpdump -tt -n -q, with or without the interface columns of "-i any":
#   1796195017.123456 eth1  In  IP 10.77.1.10.35119 > 10.77.2.20.51820: UDP, length 96
#   1796195017.123456 IP 10.77.1.10.44210 > 10.77.2.30.443: tcp 517
LINE = re.compile(
    r"IP (\d+\.\d+\.\d+\.\d+)\.(\d+) > (\d+\.\d+\.\d+\.\d+)\.(\d+): (?:tcp|UDP, length) (\d+)"
)


def parse_line(line, client_ip):
    """Returns (flow_key, signed_size) or None. Positive means sent by the client."""
    match = LINE.search(line)
    if not match:
        return None
    src, sport, dst, dport, size = match.groups()
    transport = "udp" if "UDP" in line else "tcp"
    if src == client_ip:
        return (transport, sport, dst, dport), int(size)
    if dst == client_ip:
        return (transport, dport, src, sport), -int(size)
    return None


def read_flows(lines, client_ip):
    """Groups packets by connection. Returns {flow_key: [signed sizes in order]}."""
    flows = {}
    for line in lines:
        parsed = parse_line(line, client_ip)
        if parsed:
            flows.setdefault(parsed[0], []).append(parsed[1])
    return flows


def features(window):
    """One row for the model: the padded size sequence, then summary numbers."""
    up = [size for size in window if size > 0]
    down = [-size for size in window if size < 0]
    count = len(window)
    padded = list(window) + [0] * (WINDOW - count)
    return padded + [
        len(up) / count,
        sum(up) / len(up) if up else 0,
        max(up, default=0),
        sum(down) / len(down) if down else 0,
        max(down, default=0),
        sum(1 for size in window if size == 0) / count,
        sum(1 for size in window if abs(size) >= FULL_SIZE) / count,
    ]


FEATURE_NAMES = [f"packet {i + 1} size" for i in range(WINDOW)] + [
    "share sent by client",
    "mean size sent",
    "largest sent",
    "mean size received",
    "largest received",
    "share of empty packets",
    "share of full packets",
]


def windows(sizes):
    """Yields (position, window): "start" for the first packets, "middle" after."""
    for offset in range(0, len(sizes), WINDOW):
        window = sizes[offset:offset + WINDOW]
        if len(window) >= MIN_PACKETS:
            yield ("start" if offset == 0 else "middle"), window


if __name__ == "__main__":
    client = "10.77.1.10"
    sample = [
        "1.0 eth1  In  IP 10.77.1.10.35119 > 10.77.2.20.51820: UDP, length 148",
        "1.1 eth1  Out IP 10.77.2.20.51820 > 10.77.1.10.35119: UDP, length 92",
        "1.2 IP 10.77.1.10.44210 > 10.77.2.30.443: tcp 517",
        "1.3 IP 10.77.2.30.443 > 10.77.1.10.44210: tcp 0",
        "1.4 ARP, Request who-has 10.77.1.2 tell 10.77.1.10, length 28",
        "1.5 IP 10.99.0.1.5 > 10.99.0.2.6: tcp 10",
    ]
    flows = read_flows(sample, client)
    assert flows == {
        ("udp", "35119", "10.77.2.20", "51820"): [148, -92],
        ("tcp", "44210", "10.77.2.30", "443"): [517, 0],
    }, flows
    row = features([148, -92] + [0] * 6)
    assert len(row) == len(FEATURE_NAMES)
    assert row[:2] == [148, -92] and row[WINDOW] == 1 / 8
    assert [pos for pos, _ in windows(list(range(1, 41)))] == ["start", "middle", "middle"]
    assert list(windows([1] * 7)) == []
    print("flows self-check passed")
