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
| `PulseMoodIngestion` | HealthKit, `PulseMoodCore` | Turns Health data into a snapshot |
| `PulseMood` | SwiftUI, Charts, both packages | The iPhone app |
| `PulseMoodUITests` | XCTest | Button tests on a simulated iPhone |

The core has no Apple-only frameworks, so its tests run on Linux in about a minute. [ADR-0003](../decisions/ADR-0003-platform-free-core.md) explains why.

## From Health data to a report

1. **Read.** `HealthKitReader` reads whole local days, up to the last midnight, in 30-day pieces. The result is a `HealthSnapshot`: a frozen copy that never changes.
2. **Prepare.** `PreparedData` removes duplicates between devices, finds each night, works out the time zone at each moment, and marks each HRV reading with its situation and any reason to leave it out.
3. **Audit.** `AuditEngine` turns that into an `AuditReport`, which holds totals only.
4. **Summarise.** `AuditEngine.calibration` makes the small summary that may be shared.
5. **Show.** The app shows the report, its explanations and the share menu.

The rules for steps 2 and 3 are in [data audit](../algorithms/data-audit.md), and those for step 4 in [calibration summary](../algorithms/calibration-summary.md).

## What is stored

`LocalStore` keeps one `SavedAudit`: the snapshot, when it was read, and whether a later read failed. The file uses complete file protection, so it can't be read while the iPhone is locked, and it is left out of backups.

| A new read | Effect |
| --- | --- |
| Works | Replaces the snapshot as a whole. Old and new readings are never mixed |
| Returns nothing, or fails | The last report stays, marked as old on every screen, also after a restart |
| Lacks types that earlier reads had | Replaces the report, names the missing types, and lowers the results that need them |

Sample data is never written to disk and can't be shared as a calibration summary.

## Languages

The app follows the language set for it in the iPhone's Settings. `Localizable.xcstrings` holds the interface text. `PulseMoodCore` holds the text of reports and explanations in both languages.

## Planned, not built

These shape the design, but no code for them runs in the app today:

- **An on-device record** of what was read and when, updated in small steps. `SampleLedger` already holds and tests the rules for inserts, deletions and looking back at an earlier moment, without any storage behind it.
- **Baselines and trends**, described in [baselines and trends](../algorithms/baselines-and-trends.md).
- **Apple Watch app and widgets.** The packages already compile for watchOS, but there is no watch app.
