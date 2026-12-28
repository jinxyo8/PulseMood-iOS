# ADR-0003: A core without Apple frameworks, and deletion first

[简体中文](ADR-0003-platform-free-core.zh-CN.md)

- **Status:** accepted, December 2026. The core is in the app. The deletion rules are tested, but the storage that will use them isn't built yet.

## Context

The calculations are the part that most needs checking. If they depended on HealthKit or on Apple's storage, every test would need a Mac, and results could change with the system version.

Later versions will also keep a record of readings, so that earlier days can be looked at again. That conflicts with a person's right to delete their data.

## Decision

1. `PulseMoodCore` uses only Foundation. It takes a frozen snapshot and returns values. It doesn't read the clock, files or HealthKit.
2. Reading HealthKit is in `PulseMoodIngestion`. Storage for the planned record will also be a separate package.
3. When Health reports that a reading was deleted, the reading and everything calculated from it are removed, even if a past day can then no longer be reproduced. That day is marked `incomplete_replay`, without any health value.

## Consequences

- Anyone can check the calculations on Linux, without a Mac or real data.
- The same snapshot always gives the same report, so a test can compare every byte.
- Data has to be converted between HealthKit's types and the core's own.
- Some past results can't be reproduced after a deletion. That is intended.
