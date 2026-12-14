"""Draws the benchmark chart (grayscale, horizontal bars, mean ± sd) as an
SVG on stdout. Reads "way,metric,value" lines on stdin."""
import csv
import math
import statistics
import sys

WAYS = [("direct", "No tunnel"), ("wireguard", "WireGuard"), ("openvpn", "OpenVPN"), ("ssh", "SSH proxy")]
FILLS = {"direct": "#fff", "wireguard": "#4d4d4d", "openvpn": "url(#hatch)", "ssh": "url(#dots)"}
PANELS = [("setup_ms", "(a) Setup to first page, ms (n = 10 per way, 40 ms round trip)", 500),
          ("download_mbps", "(b) Download throughput, Mbit/s (n = 10 per way, 50 MB file)", 1000)]
LEFT, WIDTH, BAR, GAP = 150, 470, 30, 14

runs = {}
for way, metric, value in csv.reader(sys.stdin):
    runs.setdefault((way, metric), []).append(float(value))

out = ['<svg xmlns="http://www.w3.org/2000/svg" width="760" height="{H}" viewBox="0 0 760 {H}" '
       'font-family="Arial, Helvetica, sans-serif" font-size="16" fill="#000">',
       '<defs><pattern id="hatch" patternUnits="userSpaceOnUse" width="8" height="8" patternTransform="rotate(45)">'
       '<rect width="8" height="8" fill="#fff"/><line x1="0" y1="0" x2="0" y2="8" stroke="#000" stroke-width="2.5"/></pattern>'
       '<pattern id="dots" patternUnits="userSpaceOnUse" width="7" height="7"><rect width="7" height="7" fill="#d9d9d9"/>'
       '<circle cx="3.5" cy="3.5" r="1.4" fill="#000"/></pattern></defs>',
       '<rect width="760" height="{H}" fill="#fff"/>']
y0 = 0
for metric, title, step in PANELS:
    stats = [(way, name, statistics.mean(runs[way, metric]), statistics.stdev(runs[way, metric])) for way, name in WAYS]
    top = math.ceil(max(m + s for _, _, m, s in stats) / step) * step
    x = lambda v: LEFT + v / top * WIDTH
    out.append(f'<text x="20" y="{y0 + 24}" font-weight="bold">{title}</text>')
    for i, (way, name, mean, sd) in enumerate(stats):
        y = y0 + 44 + i * (BAR + GAP)
        mid = y + BAR / 2
        out.append(f'<text x="{LEFT - 12}" y="{mid + 6}" text-anchor="end">{name}</text>')
        out.append(f'<rect x="{LEFT}" y="{y}" width="{x(mean) - LEFT:.1f}" height="{BAR}" fill="{FILLS[way]}" stroke="#000" stroke-width="1.2"/>')
        low, high = x(max(mean - sd, 0)), x(mean + sd)
        out.append(f'<path d="M{low:.1f} {mid} H{high:.1f} M{low:.1f} {mid - 7} V{mid + 7} M{high:.1f} {mid - 7} V{mid + 7}" '
                   'stroke="#000" stroke-width="1.5" fill="none"/>')
        out.append(f'<text x="{high + 8:.1f}" y="{mid + 6}">{mean:.0f} ± {sd:.0f}</text>')
    axis = y0 + 44 + len(stats) * (BAR + GAP) - GAP + 8
    out.append(f'<path d="M{LEFT} {y0 + 36} V{axis} H{LEFT + WIDTH}" stroke="#000" stroke-width="1.2" fill="none"/>')
    for v in range(0, top + 1, step):
        out.append(f'<path d="M{x(v):.1f} {axis} V{axis + 5}" stroke="#000" stroke-width="1.2"/>')
        out.append(f'<text x="{x(v):.1f}" y="{axis + 22}" text-anchor="middle" fill="#333">{v}</text>')
    y0 = axis + 44
out.append('</svg>')
print("\n".join(out).replace("{H}", str(y0 - 10)))
