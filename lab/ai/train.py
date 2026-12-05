"""Trains the censor's classifier on recorded traffic and measures it.

Reads /data/<label>.txt, writes /data/model.pkl and /data/report.md.
"""
import os
import pickle
import random
import sys

from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import confusion_matrix

from flows import FEATURE_NAMES, features, read_flows, windows

DATA = "/data"
LABELS = ["web", "wireguard", "ssh"]
TEST_SHARE = 0.3
SEED = 7
TREES = 200
TOP_FEATURES = 8


def load(label, client_ip):
    with open(f"{DATA}/{label}.txt") as capture:
        return list(read_flows(capture, client_ip).values())


def rows_of(flow_list, label):
    return [(features(window), label, position)
            for sizes in flow_list for position, window in windows(sizes)]


def accuracy(model, rows):
    if not rows:
        return None
    predicted = model.predict([row[0] for row in rows])
    return sum(p == row[1] for p, row in zip(predicted, rows)) / len(rows)


def percent(value):
    return "n/a" if value is None else f"{value:.1%}"


def main():
    client_ip = os.environ["CLIENT_HOME_IP"]
    rng = random.Random(SEED)
    train, test, counts = [], [], {}
    for label in LABELS:
        flow_list = load(label, client_ip)
        rng.shuffle(flow_list)
        # Split whole flows, not windows: windows of one flow resemble each
        # other, and letting them land on both sides would inflate the score.
        cut = int(len(flow_list) * (1 - TEST_SHARE))
        train += rows_of(flow_list[:cut], label)
        test += rows_of(flow_list[cut:], label)
        counts[label] = len(flow_list)
    if not train or not test:
        sys.exit("No traffic recorded. Run scripts/ai.sh collect first.")

    model = RandomForestClassifier(n_estimators=TREES, random_state=SEED)
    model.fit([row[0] for row in train], [row[1] for row in train])

    predicted = model.predict([row[0] for row in test])
    matrix = confusion_matrix([row[1] for row in test], predicted, labels=LABELS)
    majority = max(sum(row[1] == label for row in test) for label in LABELS) / len(test)
    ranked = sorted(zip(model.feature_importances_, FEATURE_NAMES), reverse=True)

    lines = [
        "# AI censor: results",
        "",
        "The model sees packet sizes and directions only. No addresses, ports,",
        "protocol, or payload.",
        "",
        "## Data",
        "",
        "| Kind | Connections recorded |",
        "|---|---|",
        *[f"| {label} | {counts[label]} |" for label in LABELS],
        "",
        f"Decisions are made on windows of {len(FEATURE_NAMES) - 7} packets. "
        f"Training windows: {len(train)}. Test windows: {len(test)}, "
        "from connections the model never saw.",
        "",
        "## Accuracy on unseen connections",
        "",
        "| Measured on | Accuracy |",
        "|---|---|",
        f"| All windows | {percent(accuracy(model, test))} |",
        f"| First packets of a connection | {percent(accuracy(model, [r for r in test if r[2] == 'start']))} |",
        f"| Middle of a connection | {percent(accuracy(model, [r for r in test if r[2] == 'middle']))} |",
        f"| Always guessing the most common kind | {percent(majority)} |",
        "",
        "## Confusion matrix",
        "",
        "Rows are what the traffic was. Columns are what the model said.",
        "",
        "| | " + " | ".join(LABELS) + " | Correct |",
        "|---|" + "---|" * (len(LABELS) + 1),
        *[f"| **{label}** | " + " | ".join(str(n) for n in matrix[i])
          + f" | {percent(matrix[i][i] / matrix[i].sum() if matrix[i].sum() else None)} |"
          for i, label in enumerate(LABELS)],
        "",
        "## What gave the traffic away",
        "",
        "| Feature | Importance |",
        "|---|---|",
        *[f"| {name} | {weight:.1%} |" for weight, name in ranked[:TOP_FEATURES]],
        "",
    ]
    report = "\n".join(lines)
    with open(f"{DATA}/report.md", "w") as out:
        out.write(report)
    with open(f"{DATA}/model.pkl", "wb") as out:
        pickle.dump(model, out)
    print(report)


if __name__ == "__main__":
    main()
