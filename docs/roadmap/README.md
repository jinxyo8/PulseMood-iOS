# Roadmap

[简体中文](README.zh-CN.md)

Only v0.1 and v0.1.1 exist, plus the first step of v0.2. Everything else is a plan, may change, and has no dates. A feature goes ahead only if the data audit shows that ordinary data can support it.

| Version | Goal | State |
| --- | --- | --- |
| v0.1 | Data audit: sampling, coverage, feasibility | Done |
| v0.1.1 | Explanations for every result, keeping the last good report, marking missing types | Done |
| v0.2 | Personal baselines and trends. The calibration summary comes first | Summary built, the rest is planned |
| v0.3 | First Apple Watch app: a small character, one line of status and the time of the data. It starts with overnight recovery and its reasons | Planned |
| v0.4 | Gentle reminders and a one-minute breathing exercise. They are off until the user turns them on, and are first tested silently | Planned |
| v0.5 | A character with finer movement and a choice of tone. The meaning of each state stays the same | Planned |
| v0.6 | Mood logging and a weekly look back. Feelings are kept apart from measurements, and no causes are claimed | Planned |
| v1.0 | A stable app for daily use: updates, changed permissions, deletion, offline use and battery all tested | Planned |

## What stays fixed

- Everything is calculated on the iPhone. Anything that would send data elsewhere must be optional, off by default and clearly explained.
- No diagnosis and no claim about anyone's mental state.
- No continuous stress monitoring. A watch doesn't record HRV often enough.
- Too little data gives "Unknown", not an estimate.

## Next

1. Build the on-device record: what was read, and when it was first seen.
2. Add daily values, then the baselines. The v0.2 parameters stay provisional until they are checked against real data. See [baselines and trends](../algorithms/baselines-and-trends.md).
3. Show the trends in the app, in both languages.
