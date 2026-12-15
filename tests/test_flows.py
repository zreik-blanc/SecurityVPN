"""Unit tests for the AI censor's packet parsing and features (src/ai/flows.py)."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src" / "ai"))

from flows import FEATURE_NAMES, WINDOW, features, read_flows, windows  # noqa: E402

CLIENT = "10.77.1.10"


class FlowsTest(unittest.TestCase):
    def test_groups_packets_by_connection_with_direction(self):
        lines = [
            "1.0 eth1  In  IP 10.77.1.10.35119 > 10.77.2.20.51820: UDP, length 148",
            "1.1 eth1  Out IP 10.77.2.20.51820 > 10.77.1.10.35119: UDP, length 92",
            "1.2 IP 10.77.1.10.44210 > 10.77.2.30.443: tcp 517",
            "1.3 IP 10.77.2.30.443 > 10.77.1.10.44210: tcp 0",
            "1.4 ARP, Request who-has 10.77.1.2 tell 10.77.1.10, length 28",
            "1.5 IP 10.99.0.1.5 > 10.99.0.2.6: tcp 10",
        ]
        self.assertEqual(read_flows(lines, CLIENT), {
            ("udp", "35119", "10.77.2.20", "51820"): [148, -92],
            ("tcp", "44210", "10.77.2.30", "443"): [517, 0],
        })

    def test_features_pad_the_window_and_summarise_it(self):
        row = features([148, -92] + [0] * 6)
        self.assertEqual(len(row), len(FEATURE_NAMES))
        self.assertEqual(row[:2], [148, -92])
        self.assertEqual(row[WINDOW], 1 / 8)

    def test_windows_skip_short_tails(self):
        self.assertEqual([pos for pos, _ in windows(list(range(1, 41)))], ["start", "middle", "middle"])
        self.assertEqual(list(windows([1] * 7)), [])


if __name__ == "__main__":
    unittest.main()
