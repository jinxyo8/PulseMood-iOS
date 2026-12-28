# Baselines and trends

[简体中文](baselines-and-trends.zh-CN.md)

**Status: planned for v0.2. Not implemented.** Every number here is provisional until it has been checked against real data. The decisions behind it are in [ADR-0001](../decisions/ADR-0001-baselines-and-trends.md).

## Scope

**In:** baselines over 7, 30 and 90 days; trends in overnight HRV, sleeping heart rate, resting heart rate, sleep duration and regularity; notes on gradual change; data quality and confidence; looking back at earlier days.

**Not in:** notifications, medical predictions, a combined score, external AI, a watch app, widgets or mood logging.

## One value per night or day

| Signal | One value for | Rule |
| --- | --- | --- |
| Overnight HRV | A main night | Median of the usable SDNN readings, analysed as ln |
| Sleeping heart rate | A main night | Median during core, deep and REM sleep. No sleep stages, no value |
| Resting heart rate | A day | Apple's daily value, which may be revised later |
| Sleep duration | A main night | Time asleep, without naps |
| Sleep regularity | 14 nights | Spread of the middle of sleep, in minutes. At least 10 valid nights |
| Daytime HRV | A situation | Only maturity, sampling and data quality are shown, not a trend |

Regularity works on a 24-hour circle, so 23:55 and 00:05 are 10 minutes apart. The centre is the middle of sleep with the smallest total distance to the others, and the result is the median distance to it. It isn't turned into a score.

## Calculation

For day D, a window of N days uses D−N to D−1. **Day D itself is never included**, so a value is never compared with itself.

- HRV follows the low-spread rule in [ADR-0002](../decisions/ADR-0002-low-spread.md).
- Other signals use 1.4826 × MAD, then IQR / 1.349 if that is below the signal's minimum. If both are below it, there is no Z-score, percentile or note, and the code is `low_dispersion`. The minimum is never used as the spread.
- Minimums: 0.5 beats per minute for heart rate, 5 minutes for sleep.

| Result | Valid values needed |
| --- | --- |
| 7-day median | 4 of 7 |
| 30-day Z-score and percentile | 14 of 30, and L2 |
| 90-day median | 30 of 90 |
| 5th percentile | 60 of 90, and L4 |
| Gradual change | 20 of the last 30, and 30 of the 60 before |

Below these, the result is Unknown with `sparse_window`. Missing days are never filled in, and a long history never makes up for a thin window.

## How recent a night is

A night is current on the day of waking. Without a newer one, it is shown as the latest night with its date until noon the next day, and as history after that. An old night is never shown as today's.

## No look-ahead

A result for a day may use only what was known on that day. The audit looks at a whole period at once, so three things have to change before baselines use its parts:

| Audit | Baselines |
| --- | --- |
| Judges a suspiciously high reading against the whole period | Uses only the 90 days before it |
| Picks the watch used last as the main one | Stores the choice with a start date |
| Fits the workout cut-off on the whole period | Uses a fixed value, stored with its version |

The test: cut the history at day D and calculate, then add later data and calculate again. Both results must be identical.

## Gradual change

The last 30 days are compared with the 60 days before them. A note appears when the medians differ by at least 0.75 of the earlier spread on 14 nights within 21 days.

- Rises and falls are counted separately. A valid night below the limit resets the count.
- Up to three missing nights in a row pause the count, and the fourth resets it.
- One change gives one note.
- The 14 nights share most of their data. They show that a change lasts, and aren't 14 separate confirmations.

This rule is an experiment. Its false notes and missed changes will be measured in simulations, published with the code that implements it. Wording stays neutral, such as "lower than in the two months before", never "worse". If the watch or its system changed between the two periods, the note says that this may explain it.

## Quality and confidence

Two separate results, never merged into one number, each High, Medium, Low or Unknown with reasons:

- **Data quality:** enough readings, sleep stages, main watch, no missing types.
- **Confidence:** maturity, valid values in the window, changes of watch or time zone, usable spread.

Planned reason codes, besides those in the [data audit](data-audit.md): `insufficient_baseline`, `sparse_window`, `low_dispersion`, `no_overnight_hrv`, `no_sleep_stages`, `no_sleep`, `metric_missing`, `device_change`, `time_zone_change`, `incomplete_replay`.

## Looking back

| | Rebuilt history | What was known that day |
| --- | --- | --- |
| Uses | Today's copy of past Health data | The app's own record of what it had read |
| Reaches back | Up to 365 days | Only to when that record began |
| Limits | Apple may have revised or removed values | Marked `incomplete_replay` if data was deleted since |

The two are always labelled. When Health reports a deletion, the reading and everything calculated from it are removed too. See [ADR-0003](../decisions/ADR-0003-platform-free-core.md).
