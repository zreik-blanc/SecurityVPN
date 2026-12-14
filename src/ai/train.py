"""Trains the censor's classifier on recorded traffic and measures it.

Reads /data/<label>.txt, writes /data/model.pkl and /results/ai-censor.md.
"""
import os
import pickle
import random
import statistics
import sys

from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import confusion_matrix, precision_recall_fscore_support

from flows import FEATURE_NAMES, features, read_flows, windows

DATA = "/data"
REPORT = "/results/ai-censor.md"
LABELS = ["web", "wireguard", "ssh"]
TEST_SHARE = 0.3
SEED = 7
TREES = 200
TOP_FEATURES = 8
# Further random splits, to show the score does not depend on one lucky split.
REPEATS = 10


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


def split(flows, seed):
    """Splits whole flows, not windows: windows of one flow resemble each
    other, and letting them land on both sides would inflate the score."""
    rng = random.Random(seed)
    train, test = [], []
    for label in LABELS:
        flow_list = flows[label][:]
        rng.shuffle(flow_list)
        cut = int(len(flow_list) * (1 - TEST_SHARE))
        train += rows_of(flow_list[:cut], label)
        test += rows_of(flow_list[cut:], label)
    return train, test


def fit(train, seed):
    model = RandomForestClassifier(n_estimators=TREES, random_state=seed)
    model.fit([row[0] for row in train], [row[1] for row in train])
    return model


def macro_f1(model, rows):
    predicted = model.predict([row[0] for row in rows])
    return precision_recall_fscore_support(
        [row[1] for row in rows], predicted, labels=LABELS, average="macro", zero_division=0)[2]


def mean_sd(values):
    return f"{statistics.mean(values):.1%} ± {statistics.stdev(values):.1%}"


def main():
    client_ip = os.environ["CLIENT_HOME_IP"]
    flows = {label: load(label, client_ip) for label in LABELS}
    counts = {label: len(flows[label]) for label in LABELS}
    train, test = split(flows, SEED)
    if not train or not test:
        sys.exit("No traffic recorded. Run scripts/ai.sh collect first.")

    model = fit(train, SEED)

    predicted = model.predict([row[0] for row in test])
    matrix = confusion_matrix([row[1] for row in test], predicted, labels=LABELS)
    precision, recall, f1, _ = precision_recall_fscore_support(
        [row[1] for row in test], predicted, labels=LABELS, zero_division=0)

    repeats = {"all": [], "start": [], "f1": []}
    for seed in range(REPEATS):
        train_r, test_r = split(flows, seed)
        model_r = fit(train_r, seed)
        repeats["all"].append(accuracy(model_r, test_r))
        repeats["start"].append(accuracy(model_r, [r for r in test_r if r[2] == "start"]))
        repeats["f1"].append(macro_f1(model_r, test_r))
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
        "| Kind | Precision | Recall | F1 |",
        "|---|---|---|---|",
        *[f"| {label} | {percent(precision[i])} | {percent(recall[i])} | {percent(f1[i])} |"
          for i, label in enumerate(LABELS)],
        "",
        f"## Over {REPEATS} random splits",
        "",
        f"The flows were split again with seeds 0 to {REPEATS - 1}, and a new model trained on each.",
        "",
        "| Measured on | Mean ± standard deviation | Lowest |",
        "|---|---|---|",
        f"| All windows | {mean_sd(repeats['all'])} | {percent(min(repeats['all']))} |",
        f"| First packets of a connection | {mean_sd(repeats['start'])} | {percent(min(repeats['start']))} |",
        f"| Macro F1, all windows | {mean_sd(repeats['f1'])} | {percent(min(repeats['f1']))} |",
        "",
        "## What gave the traffic away",
        "",
        "| Feature | Importance |",
        "|---|---|",
        *[f"| {name} | {weight:.1%} |" for weight, name in ranked[:TOP_FEATURES]],
        "",
    ]
    report = "\n".join(lines)
    with open(REPORT, "w") as out:
        out.write(report)
    with open(f"{DATA}/model.pkl", "wb") as out:
        pickle.dump(model, out)
    print(report)


if __name__ == "__main__":
    main()
