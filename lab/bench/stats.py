"""Summarises the benchmark's raw runs as markdown: mean and standard
deviation, the 95% confidence interval of the mean, and a Mann-Whitney U test
of WireGuard against each other way. Reads "way,metric,value" lines on stdin.
"""
import csv
import statistics
import sys

from scipy import stats

BASELINE = "wireguard"
CONFIDENCE = 0.95
# metric: (column title, decimals shown)
METRICS = {
    "setup_ms": ("Setup to first page (ms)", 0),
    "request_ms": ("One small request (ms)", 1),
    "download_mbps": ("Download (Mbit/s)", 0),
    "overhead_pct": ("Extra bytes on the wire (%)", 2),
}

runs = {}
for way, metric, value in csv.reader(sys.stdin):
    runs.setdefault((way, metric), []).append(float(value))
ways = list(dict.fromkeys(way for way, _ in runs))


def interval(values):
    mean = statistics.mean(values)
    half = stats.t.ppf((1 + CONFIDENCE) / 2, len(values) - 1) * stats.sem(values)
    return mean - half, mean + half


def table(cell):
    print("| Way | " + " | ".join(title for title, _ in METRICS.values()) + " |")
    print("|---" * (len(METRICS) + 1) + "|")
    for way in ways:
        print(f"| {way} | " + " | ".join(
            cell(way, metric, decimals) for metric, (_, decimals) in METRICS.items()) + " |")
    print()


def mean_sd(way, metric, decimals):
    values = runs[way, metric]
    return f"{statistics.mean(values):.{decimals}f} ± {statistics.stdev(values):.{decimals}f}"


def ci(way, metric, decimals):
    low, high = interval(runs[way, metric])
    return f"{low:.{decimals}f} to {high:.{decimals}f}"


def p_value(way, metric, _):
    if way == BASELINE:
        return "baseline"
    return f"{stats.mannwhitneyu(runs[way, metric], runs[BASELINE, metric]).pvalue:.2g}"


print("Runs per way: " + ", ".join(
    f"{len(runs[ways[0], metric])} for {title.split(' (')[0].lower()}"
    for metric, (title, _) in METRICS.items()) + ".\n")
print("Mean ± standard deviation:\n")
table(mean_sd)
print(f"{CONFIDENCE:.0%} confidence interval of the mean:\n")
table(ci)
print(f"Two-sided Mann-Whitney U test against {BASELINE}, p-value:\n")
table(p_value)
