# Baselines and trends

[简体中文](baselines-and-trends.zh-CN.md)

**Status: one value per night or day (`DailyValues`), its baselines (`Baselines`), their quality and confidence (`Assessments`), and notes on gradual change (`GradualChanges`) are calculated and shown on the [Trends screen](trends-screen.md).** Every number here is provisional until it has been checked against real data. The decisions behind it are in [ADR-0001](../decisions/ADR-0001-baselines-and-trends.md).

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

Regularity works on a 24-hour circle, so 23:55 and 00:05 are 10 minutes apart. The centre is the middle of sleep with the smallest total distance to the others, and the result is the median distance to it. It isn't turned into a score. The value for a day uses that night and the 13 before it. Missing nights don't pull in older ones.

Values come only from the on-device record, once its first import is complete. They are calculated again each time and never stored. Each one says how many readings were used and left out, their sources, the main watch, the time zone and whether it is certain. The result as a whole says which versions of the rules made it, and what was known by when.

### Which sleep is the night

Grouping, the 3 hours and the window from 03:00 to 15:00 are the same as in the [data audit](data-audit.md). In addition:

- If two sleeps qualify for one date, the one with more time asleep counts, then the later one.
- Overlapping pieces count once. Gaps don't count. Time awake doesn't count either, unless a better source says asleep.
- The middle of sleep is halfway between falling asleep and finally waking up, in elapsed time. It is read on the clock of the place of waking up.
- A sleep that ends at 22:30 or later, so 90 minutes or less before midnight, may go on. It isn't judged on that day.

### Which readings count

- **HRV:** 5 to 300 ms, not within 90 minutes after a workout and not during a mindful session. A reading is also left out if its Z-score is above 3.5 against the usable overnight readings of the 90 days before, unless the heart rate in the 15 minutes before it is at or below its median on those nights. This needs 30 readings from 14 nights and some spread. Otherwise only the fixed limits apply. That heart rate is taken as it was at that moment: nothing recorded later counts for or against the reading, also not by making another watch the main one.
- **HRV while awake:** the whole night counts, from falling asleep to finally waking up, also short times awake in between. The audit does the same. Calibration will compare this with sleep only, and any change will get a new version.
- **Main watch:** the one the user had chosen when the night ended, if it recorded anything in the 90 days before. Otherwise the watch with the newest heart rate, HRV or sleep at that moment. For resting heart rate, the end of the day takes the place of the end of the night. The other sources still fill in where the main watch has nothing.
- **When sources disagree about the end of the night:** the earliest end decides which watch was the main one, so a choice made after waking up never counts. If a later end would have given another watch, the value is marked as ambiguous.
- **Resting heart rate:** the best source for that day, then its newest version. That is the one that covers more of the day, whatever arrived first.
- **Time zone:** the one of the last system record that had ended by then, or else the one saved when the record started. That one is marked as uncertain for nights before the record, and when it was noted late. Regularity is only certain if all its nights are.

### Why there is no value

| Code | Meaning |
| --- | --- |
| `no_sleep` | No sleep ended that day |
| `sleep_too_short` | There was sleep, but less than 3 hours |
| `sleep_outside_window` | Long enough, but it ended outside 03:00 to 15:00 |
| `no_sleep_stages` | A night without core, deep or REM sleep |
| `no_overnight_hrv` | A night without a usable HRV reading |
| `no_sleeping_heart_rate` | Sleep stages, but no heart rate during them |
| `no_resting_heart_rate` | Apple gave no value for that day |
| `metric_missing` | A needed type can't be read for that day, or had nothing recorded by then |
| `sparse_window` | Fewer than 10 valid nights for regularity |

A value, or a missing one, can also be marked `incomplete_replay`: something it may depend on was deleted since, or can't be read now.

| Value | What it may depend on |
| --- | --- |
| Overnight HRV | All its types for that night and the 90 days before |
| Sleeping heart rate, sleep duration | Their types for that night |
| Resting heart rate | That day's value |
| Regularity | All 14 nights |

Each one also depends on what picked the main watch. That is nothing if the chosen watch was in use, readings since the newest one of the watch in use if it was picked automatically, and all 90 days if the chosen watch had no data. Losing access to a type only counts here if more than one watch is known by that day. For this question alone, the sources of readings of the signals' types that can't be used now count too, but never their values. Effects of effects aren't followed further, such as the nights that judged the nights before.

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

Below these, the result is Unknown. Missing days are never filled in, and a long history never makes up for a thin window.

- **Maturity** counts the valid values before that day: L1 from 7, L2 from 14, L3 from 30 and L4 from 60. It is the lower of all values so far and those in the last 90 days, for each signal alone.
- **HRV** medians are taken as ln and turned back into milliseconds. Its Z-score stays on the ln scale.
- **Quantiles** use linear interpolation (type 7). The percentile of a day is the share of the last 30 days at or below it. The 5th percentile is something else: a value in the signal's own unit.
- **Regularity** only has medians. Neighbouring values share 13 of their 14 nights, so they say little about spread.
- **A missing day** keeps its baseline, and a short history keeps the day's value. Too little spread takes away the comparison, not the medians.
- **Incomplete values** (`incomplete_replay`) don't count in what was known that day, and such a day isn't compared. Rebuilt history uses them. Both say how many there are.

| Code | Meaning |
| --- | --- |
| `insufficient_baseline` | Fewer valid values than needed so far |
| `sparse_window` | There were enough once, but too few in this window |
| `low_dispersion`, `zero_dispersion` | The values hardly differ. The second is for HRV |
| `no_value` | The day itself has no value |
| `incomplete_replay` | The day's value may have been different |

Each window also lists its sources, the main watches and time zones in order, and how many values were missing or uncertain. Nothing of this is stored.

## How recent a night is

A night is current on the day of waking. Without a newer one, it is shown as the latest night with its date until noon the next day, and as history after that. An old night is never shown as today's.

## No look-ahead

A result for a day may use only what was known on that day. The audit looks at a whole period at once, so three things work differently here:

| Audit | Baselines |
| --- | --- |
| Judges a suspiciously high reading against the whole period | Uses only the 90 days before it |
| Picks the watch used last as the main one | Picks it for each night, and a choice counts from the moment it is made |
| Fits the workout cut-off on the whole period | Uses a fixed value, stored with its version |

The test: cut the history at day D and calculate, then add later data and calculate again. Both results must be identical.

## Gradual change

The last 30 days are compared with the 60 days before them. A note appears when the medians differ by at least 0.9 of the earlier spread on 14 nights within 21 days.

- Rises and falls are counted separately. A valid night below the limit resets the count.
- Up to three missing nights in a row pause the count, and the fourth resets it. A change that was already noted stays noted.
- One change normally gives one note. If a night dips below the limit, the same change can be noted again.
- Regularity gets no notes. Its neighbouring values share 13 of their 14 nights.
- The 14 nights share most of their data. They aren't 14 separate confirmations, and three unusual weeks can also give a note.

The limit was chosen in [simulations](gradual-change.md), which also show what the rule misses and where it is wrong. It hasn't been checked on real data. Wording stays neutral, such as "lower than in the two months before", never "worse". If more than one watch made the values, or it isn't sure that the main one did, the note says that this may explain it. A new watchOS version isn't noticed.

## Quality and confidence

Two separate results, never merged and never a number. They don't affect each other.

- **Data quality:** is the value of this day reliable?
- **Confidence:** is its comparison with the last 30 days reliable? Regularity has no comparison, so it is about the median of those days.

Each starts at High, and the most serious reason decides the level. All reasons are kept, the most serious first. Without a value or a comparison, the level is Unknown, with the codes above.

### Data quality

| Code | Low | Medium |
| --- | --- | --- |
| `incomplete_replay` | Always | |
| `few_hrv_readings` | 1 or 2 | 3 or 4 |
| `few_sleeping_hr_readings` | Under 10 | 10 to 29 |
| `limited_sleeping_hr_coverage` | Readings in 1 of 4 equal parts of the time in sleep stages | In 2 of 4 |
| `many_hrv_exclusions` | | More HRV readings left out than used |
| `no_sleep_stages` | | Overnight HRV or sleep duration from a night without stages |
| `limited_regular_nights` | | 10 to 12 of 14 nights |
| `watch_fallback` | | The chosen watch had no data |
| `watch_ambiguous` | | Sources disagree about the end of the night, which changes the main watch |
| `source_uncertain` | | None of the readings used came from the main watch, or there is none |
| `time_zone_uncertain` | | The time zone is a guess |

For regularity, the nights it is made of are judged together: stages and watches count if a third or more of them have the weakness.

### Confidence

| Code | Low | Medium |
| --- | --- | --- |
| `device_change` | Another watch in the 30 days, and fewer than 14 values made by today's | Another watch, and 14 or more made by today's |
| `incomplete_reference` | A third or more of the values are incomplete or gone | Fewer |
| `early_baseline` | | Maturity is only L2: fewer than 30 values in the last 90 days, in a new or an old record |
| `limited_reference` | | 14 to 20 values in the 30 days |
| `iqr_fallback` | | The spread comes from the middle half of the values |
| `time_zone_change` | | A step of two hours or more between one value and the next, or to today |
| `watch_ambiguous`, `time_zone_uncertain` | | A third or more of the values |
| `source_uncertain` | | Today's value, or a third or more of the others, didn't come from the main watch |

- A watch counts only if it made the readings. Being the main one isn't enough. A history without any watch is uncertain, but not a change.
- Time zones are compared by their distance from UTC when each value was made. A new name or a one-hour clock change doesn't count. Missing days don't hide a step, and uncertain zones are left out of it.
- The share of incomplete values is taken from the values used and those that are gone. For what was known that day, the ones left out count as well.
- For regularity, watches and time zones are those of the nights that really made the values in the median, each counted once. The newest of them takes the place of today.

## Looking back

| | Rebuilt history | What was known that day |
| --- | --- | --- |
| Uses | Today's copy of past Health data | The app's own record of what it had read |
| Reaches back | Up to 365 days | Only to when that record began |
| Limits | Apple may have revised or removed values | Marked `incomplete_replay` if data was deleted since |

The two are always labelled. A reading from Monday that arrived on Wednesday belongs to rebuilt history, but never to what was known on Monday. When Health reports a deletion, the reading and everything calculated from it are removed too. See [ADR-0003](../decisions/ADR-0003-platform-free-core.md).
