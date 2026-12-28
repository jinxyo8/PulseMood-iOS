# Roadmap

[简体中文](README.zh-CN.md)

Only v0.1 and v0.1.1 exist, plus the first step of v0.2. Everything else is a plan, may change, and has no dates. A feature goes ahead only if the data audit shows that ordinary data can support it.

| Version | Goal | State |
| --- | --- | --- |
| v0.1 | Data audit: sampling, coverage, feasibility | Done |
| v0.1.1 | Explanations for every result, keeping the last good report, marking missing types | Done |
| v0.2 | Personal baselines and trends. The calibration summary comes first | Summary built, the rest is planned |
| v0.3 | Daily recovery, with its reasons | Planned |
| v0.4 | Mood logging, and comparing it with the data | Planned |
| v0.5 | Daytime load. Alerts are first tested silently | Planned |
| v0.6 | Apple Watch app and widgets | Planned |
| v0.7 | Links between habits and signals | Planned |
| v0.8 | Small personal experiments | Planned |
| v0.9 | Optional AI summaries and automation | Planned |
| v1.0 | All of it as one finished app | Planned |

## What stays fixed

- Everything is calculated on the iPhone. Anything that would send data elsewhere must be optional, off by default and clearly explained.
- No diagnosis and no claim about anyone's mental state.
- No continuous stress monitoring. A watch doesn't record HRV often enough.
- Too little data gives "Unknown", not an estimate.

## Next

1. Check the calibration summary on a real iPhone.
2. Fix the v0.2 parameters.
3. Build the on-device record, then the baselines. See [baselines and trends](../algorithms/baselines-and-trends.md).
