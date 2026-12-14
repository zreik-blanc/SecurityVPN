# AI censor: results

The model sees packet sizes and directions only. No addresses, ports,
protocol, or payload.

## Data

| Kind | Connections recorded |
|---|---|
| web | 137 |
| wireguard | 100 |
| ssh | 101 |

Decisions are made on windows of 16 packets. Training windows: 3153. Test windows: 1450, from connections the model never saw.

## Accuracy on unseen connections

| Measured on | Accuracy |
|---|---|
| All windows | 91.4% |
| First packets of a connection | 100.0% |
| Middle of a connection | 90.7% |
| Always guessing the most common kind | 41.4% |

## Confusion matrix

Rows are what the traffic was. Columns are what the model said.

| | web | wireguard | ssh | Correct |
|---|---|---|---|---|
| **web** | 259 | 0 | 90 | 74.2% |
| **wireguard** | 0 | 600 | 0 | 100.0% |
| **ssh** | 35 | 0 | 466 | 93.0% |

| Kind | Precision | Recall | F1 |
|---|---|---|---|
| web | 88.1% | 74.2% | 80.6% |
| wireguard | 100.0% | 100.0% | 100.0% |
| ssh | 83.8% | 93.0% | 88.2% |

## Over 10 random splits

The flows were split again with seeds 0 to 9, and a new model trained on each.

| Measured on | Mean ± standard deviation | Lowest |
|---|---|---|
| All windows | 91.6% ± 2.2% | 86.9% |
| First packets of a connection | 99.2% ± 1.0% | 97.1% |
| Macro F1, all windows | 90.8% ± 2.2% | 87.1% |

## What gave the traffic away

| Feature | Importance |
|---|---|
| largest received | 10.8% |
| mean size received | 10.2% |
| share of empty packets | 9.9% |
| packet 11 size | 9.6% |
| packet 10 size | 4.9% |
| packet 8 size | 4.8% |
| packet 6 size | 4.7% |
| packet 12 size | 4.7% |
