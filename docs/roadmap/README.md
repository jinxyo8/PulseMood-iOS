# Roadmap

[简体中文](README.zh-CN.md)

v0.1, v0.1.1 and v0.2 are done. Everything else is a plan, may change, and has no dates. A feature goes ahead only if the data audit shows that ordinary data can support it.

| Version | Goal | State |
| --- | --- | --- |
| v0.1 | Data audit: sampling, coverage, feasibility | Done |
| v0.1.1 | Explanations for every result, keeping the last good report, marking missing types | Done |
| v0.2 | Personal baselines and trends. The calibration summary comes first | Done. The parameters are provisional |
| v0.3 | First Apple Watch app: a small character, one line of status and the time of the data. It starts with overnight recovery and its reasons | Started. The [rule](../algorithms/overnight-recovery.md) the Today tab and the [watch app](../algorithms/apple-watch.md) with its watch face are built, and still to be tried on real devices |
| v0.4 | Gentle reminders and a one-minute breathing exercise. They are off until the user turns them on, and are first tested silently | Started. The exercise, a reminder at a chosen time and the [silent count](../algorithms/breathing-and-reminders.md) are built for the iPhone |
| v0.5 | A character with finer movement and a choice of tone. The meaning of each state stays the same | Started. The [character and the tone](../algorithms/character-and-tone.md) are built for the iPhone |
| v0.6 | Mood logging and a weekly look back. Feelings are kept apart from measurements, and no causes are claimed | Started. The [notes, their export and the weekly look back](../algorithms/mood-notes.md) are built for the iPhone |
| v1.0 | A stable app for daily use: updates, changed permissions, deletion, offline use and battery all tested | Planned |

## What stays fixed

- Everything is calculated on the iPhone. Anything that would send data elsewhere must be optional, off by default and clearly explained.
- No diagnosis and no claim about anyone's mental state.
- No continuous stress monitoring. A watch doesn't record HRV often enough.
- Too little data gives "Unknown", not an estimate.

## Next

1. Finish what the real iPhone session of v0.2 left open ([checklist](../testing/iphone-checklist.md)):
   - how long the first import takes, and a lock of 30 seconds during it (R3, R7)
   - a lock of 30 seconds while Trends is calculating (T8)
   - whether the saved files are encrypted while the iPhone is locked, and left out of backups
   - how often a day says that its end is a guess, once there are ten days of record
2. Make the first result in Trends appear sooner. After a fresh start it took about 7 seconds.
3. Check the v0.2 parameters against real data. They stay provisional until then. See [baselines and trends](../algorithms/baselines-and-trends.md).
