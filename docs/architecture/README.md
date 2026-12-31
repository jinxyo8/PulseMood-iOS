# Architecture

[简体中文](README.zh-CN.md)

## Principles

- **Local only.** All reading, calculation and storage happens on the iPhone. There is no server and no network code.
- **Read-only.** The app asks HealthKit for read access and nothing else.
- **Same input, same output.** The calculations use no clock, no randomness and no files. A report states the parameters that made it.
- **No guessing.** Missing data is reported as missing. Gaps are never filled in, and the app never claims to know why something is missing.
- **No third-party code.** Only Swift and Apple's frameworks.

## Parts

| Part | Depends on | Role |
| --- | --- | --- |
| `PulseMoodCore` | Foundation | Data types, cleaning, statistics, the audit, the calibration summary, reports and explanations |
| `pulsemood-audit` | `PulseMoodCore` | Command-line tool. Prints a report from made-up data or from a snapshot file |
| `pulsemood-simulation` | `PulseMoodCore` | Command-line tool. Tests the rules for [gradual change](../algorithms/gradual-change.md) and [overnight recovery](../algorithms/overnight-recovery.md) on made-up histories |
| `PulseMoodIngestion` | HealthKit, `PulseMoodCore` | Turns Health data into a snapshot |
| `PulseMoodStore` | SwiftData, `PulseMoodCore` | Keeps the on-device record |
| `PulseMood` | SwiftUI, Charts, the packages above | The iPhone app |
| `PulseMoodUITests` | XCTest | Button tests on a simulated iPhone |

The core has no Apple-only frameworks, so its tests run on Linux in about a minute. [ADR-0003](../decisions/ADR-0003-platform-free-core.md) explains why.

## From Health data to a report

1. **Read.** `HealthKitReader` reads whole local days, up to the last midnight, in 30-day pieces. The result is a `HealthSnapshot`: a frozen copy that never changes.
2. **Prepare.** `PreparedData` removes duplicates between devices, finds each night, works out the time zone at each moment, and marks each HRV reading with its situation and any reason to leave it out.
3. **Audit.** `AuditEngine` turns that into an `AuditReport`, which holds totals only.
4. **Summarise.** `AuditEngine.calibration` makes the small summary that may be shared.
5. **Show.** The app shows the report, its explanations and the share menu.

The rules for steps 2 and 3 are in [data audit](../algorithms/data-audit.md), and those for step 4 in [calibration summary](../algorithms/calibration-summary.md).

## The on-device record

The record notes what was read and when it was first seen. It exists only after the user agrees to it. The Trends tab is made from it alone. `RecordSync` in the core decides what to do, one type at a time:

1. **Continue.** It asks `HealthKitReader` for what was added or deleted since the saved position, and stores each batch together with its new position.
2. **Check access.** If nothing of the type can be read any more, its records are kept but marked as not to be used.
3. **Compare.** Every seven days, it looks for records that Health no longer has.
4. **Clean the report.** What was deleted also leaves the saved report, before that is shown again.

`DailyValues` calculates one value per night or day from the record, or the reason there is none ([rules](../algorithms/baselines-and-trends.md)). It reads the record once and works through the days in order. `Baselines` then says what is usual for each signal before a day, and how the day compares. `Assessments` rates the value and the comparison, with reasons. `GradualChanges` notes signals whose last month was higher or lower than the two before. `Trends` picks the words for the screen, and `TrendsKeeper` calculates away from the main thread and drops any result that a later change has made out of date ([display rules](../algorithms/trends-screen.md)). None of this is stored.

The core sees Health and the storage only through two protocols, so the tests can stop a sync at every step without a Mac. The reasons are in [ADR-0004](../decisions/ADR-0004-on-device-record.md).

## What is stored

`LocalStore` keeps one `SavedAudit`: the snapshot, when it was read, and whether a later read failed. The file uses complete file protection, so it can't be read while the iPhone is locked, and it is left out of backups.

| A new read | Effect |
| --- | --- |
| Works | Replaces the snapshot as a whole. Old and new readings are never mixed |
| Returns nothing, or fails | The last report stays, marked as old on every screen, also after a restart |
| Lacks types that earlier reads had | Replaces the report, names the missing types, and lowers the results that need them |

`RecordStore` keeps the record in a folder of its own with the same protection: readings, deletion marks, the position of each type and the log of settings. **Delete saved data** removes both. If that is interrupted, it is finished before anything else is opened.

Sample data is never written to disk and can't be shared as a calibration summary.

## Languages

The app follows the language set for it in the iPhone's Settings. `Localizable.xcstrings` holds the interface text. `PulseMoodCore` holds the text of reports and explanations in both languages.

## Planned, not built

This shapes the design, but no code for it runs in the app today:

- **Widgets on the iPhone.** The [Apple Watch app](../algorithms/apple-watch.md) and its watch face are built, and only show what the iPhone sends.
