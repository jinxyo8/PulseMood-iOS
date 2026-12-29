# ADR-0001: Baselines and trends

[简体中文](ADR-0001-baselines-and-trends.zh-CN.md)

- **Status:** accepted, December 2026. Steps 1 to 4 below are built, and none of it is on screen yet apart from the calibration summary.
- **Full rules:** [baselines and trends](../algorithms/baselines-and-trends.md)

## Context

v0.2 adds personal baselines and trends. The first defaults were chosen without real data, and a trend that looks precise but rests on thin data would mislead people.

## Decisions

| # | Question | Decision |
| --- | --- | --- |
| 1 | Fix the parameters before showing real trends? | Yes. The [calibration summary](../algorithms/calibration-summary.md) comes first. Until the parameters are fixed, trends on real data are marked provisional |
| 2 | Should that summary hold the variation in HRV? | Only as a separate extra, off by default and shown in the preview |
| 3 | When is overnight data recent? | Being valid and being recent are separate. A night is current on the day of waking, and history once the next night should have ended |
| 4 | How is sleep regularity defined? | The median distance from the usual middle of sleep, in minutes. No score |
| 5 | Show trends in daytime HRV? | No. Only maturity, sampling and data quality. Daytime readings are too irregular |
| 6 | What if other signals hardly vary? | Below 0.5 beats per minute or 5 minutes of sleep, no standardised result |
| 7 | Keep a baseline after its readings are deleted? | No. Everything calculated from them goes too |
| 8 | What about a change of watch? | It is marked and lowers confidence. Past values are never adjusted |
| 9 | How is confidence shown? | High, Medium, Low or Unknown with reasons, never as a number |
| 10 | Is a gradual change a warning? | No. It is a neutral note inside the app, never a notification |

## Order of work

1. Calibration summary (done)
2. An on-device record of what was read, with deletions
3. One value per night and day
4. Baselines and maturity
5. Data quality and confidence
6. Looking back, and notes on gradual change
7. The Trends screen, in both languages

The record comes early because looking back at what was known on a day works only from when it began.

## Consequences

- From step 2 the app stores more readings, so encryption, no backups and "Delete saved data" must cover them in the same step.
- Deleting data can leave gaps in past results. That is accepted.
- Changing a fixed parameter needs a new parameter version.
