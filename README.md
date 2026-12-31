# PulseMood

[简体中文](README.zh-CN.md)

A privacy-first iPhone app that works out what your own Apple Health history can and can't tell you. Everything is calculated on the phone.

> **Not a medical device.** PulseMood doesn't diagnose, treat or monitor any condition. If you're worried about your health, talk to a doctor.

| Overview | Trends | Coverage | Feasibility | Calibration summary |
| --- | --- | --- | --- | --- |
| ![Overview screen](docs/images/overview.en.jpg) | ![Trends screen](docs/images/trends.en.jpg) | ![Coverage screen](docs/images/coverage.en.jpg) | ![Feasibility screen](docs/images/feasibility.en.jpg) | ![Calibration summary](docs/images/calibration.en.jpg) |

All screenshots show made-up data.

## Why

An Apple Watch records heart rate variability (HRV) only now and then. Many apps turn those few readings into a confident daily score. PulseMood starts one step earlier: how often is your data really recorded, how much of it is usable, and what could it honestly support? Later features are built only on what that check allows.

## Where it is now

The current release is a **data audit and calibration tool**. It doesn't score recovery, detect stress or send alerts.

| | Status |
| --- | --- |
| Reads 90, 180 or 365 days of Health history, read-only | Works |
| Reports sampling, gaps, coverage and what they could support | Works |
| Explains every row and section when tapped | Works |
| Marks old and incomplete reports, and keeps the last good one | Works |
| Previews a small calibration summary you can choose to share | Works |
| Keeps an on-device record of what it read, if you agree | Works |
| English and Simplified Chinese | Works |
| Shows personal baselines and trends from that record | Works. The rules are provisional |
| Recovery results, breathing, reminders, mood notes, Apple Watch app with watch face | Built and tested on simulated devices. Not tried on real ones yet |
| Daytime load, widgets | Planned later |

"Works" means that automated tests pass on a simulated iPhone and that it was tried on one real iPhone. What is still open is in the [roadmap](docs/roadmap/README.md#next).

## What it reads

HRV (SDNN), heart rate, resting heart rate, sleep, workouts, sleeping wrist temperature, respiratory rate, steps, caffeine, water and mindful sessions. You choose which types to allow, and the app never asks to write. HealthKit doesn't tell apps whether you refused access, so PulseMood says "no readable data" and never guesses why.

## Run it

You need a Mac with Apple silicon and Xcode 27, and an iPhone with iOS 18 or later.

1. Clone the repository and open `PulseMood.xcodeproj`.
2. To try it without an iPhone, choose a simulator, run, and tap **Use sample data**. The simulator has no health history.
3. To use your own iPhone, select the PulseMood target, open **Signing & Capabilities** and choose your team. Change the bundle identifier to one of your own, because the one in the project belongs to its owner.
4. Run, then tap **Read Health data**.

With a free Apple Account, the app stops opening after 7 days and has to be installed again. Xcode writes your team into the project file, so leave that change out of your commits.

The calculations also run on Linux with Swift 6:

    swift test --package-path Packages/PulseMoodCore
    swift run --package-path Packages/PulseMoodCore pulsemood-audit --days 365

The second command prints a report from made-up data. Add `--format zh` for Chinese or `json` for data, and `--summary plain` for the calibration summary.

## How it's built

| Part | What it does |
| --- | --- |
| `Packages/PulseMoodCore` | All calculations, in plain Swift. No Apple frameworks, so it's tested on Linux. |
| `Packages/PulseMoodIngestion` | Reads HealthKit, as a frozen snapshot or in small steps. |
| `Packages/PulseMoodStore` | Keeps the on-device record with SwiftData. |
| `App/PulseMood` | The SwiftUI app: Today, Trends, Mood and Data. |
| `App/PulseMoodWatch` | The Apple Watch app. It shows the last result, if you turn that on. `App/Shared` holds what both apps use. |
| `App/PulseMoodFace` | Its watch face, off until you turn it on there. `App/WatchShared` holds what the Watch app hands to it. |

There are no third-party libraries. More in [architecture](docs/architecture/README.md).

## Open about its methods

Every rule and threshold is written down: the [data audit](docs/algorithms/data-audit.md), the [calibration summary](docs/algorithms/calibration-summary.md), [baselines and trends](docs/algorithms/baselines-and-trends.md), the [Trends screen](docs/algorithms/trends-screen.md) , [overnight recovery](docs/algorithms/overnight-recovery.md), which is still being tried out, the [Today screen](docs/algorithms/today-screen.md), [breathing and reminders](docs/algorithms/breathing-and-reminders.md), [character and tone](docs/algorithms/character-and-tone.md), and [mood notes](docs/algorithms/mood-notes.md). The reasons behind the main choices are in [decisions](docs/decisions/README.md). The same input always gives the same report.

## Privacy

The app has no server, account, analytics or network code. Your data stays on the iPhone, encrypted while it's locked and left out of backups. Nothing leaves unless you share a report yourself or show the last result on your Apple Watch. See [PRIVACY.md](PRIVACY.md).

## Limits

- It describes how much data you have, not whether your readings are good or bad.
- HRV from a watch is recorded irregularly, so continuous stress monitoring is ruled out for good.
- Thresholds are reasoned defaults, not clinically validated ones.
- Older watches record no sleep stages, which leaves gaps in older nights.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Never post real health data, in code, issues or screenshots. Report security problems as described in [SECURITY.md](SECURITY.md).

## License

Copyright 2026 jinxyo8. Licensed under the [Apache License 2.0](LICENSE): you may use, change and share the code if you keep the notices and say what you changed. It comes without any warranty.
