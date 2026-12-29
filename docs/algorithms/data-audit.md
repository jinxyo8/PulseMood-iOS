# Data audit

[简体中文](data-audit.zh-CN.md)

**Status: implemented.** All thresholds are in `AuditParameters`. They are reasoned defaults, not clinically validated values.

## Cleaning

### Overlapping devices

Sources are ranked: the main Apple Watch, then other Apple Watches, then phones, accessories and third-party apps. The main watch is the one that recorded last, unless the user picks another. If the picked one has no data in the period, the report says so and uses the one that recorded last. With an on-device record, the choice survives a restart.

| Kind | A lower-ranked record is dropped when |
| --- | --- |
| A reading at one moment | A better source has one within 15 seconds |
| A record that covers a period | More than half of it is already covered |
| Resting heart rate | The day already has one. The best source wins, then the latest revision |

### Nights

- Pieces of sleep up to 90 minutes apart count as one night.
- A main night has at least 3 hours asleep and ends between 03:00 and 15:00 local time. It belongs to the date of waking up, so a night across midnight counts once.
- Time in bed isn't sleep.

### HRV readings that are left out

| Flag | Rule |
| --- | --- |
| `post_workout_window` | Within 90 minutes after a workout |
| `mindful_session_overlap` | During a mindful session. HealthKit doesn't say whether it was paced breathing, which raises HRV |
| `active_breathing_artifact` | During confirmed paced breathing |
| `artifact_suspect` | Below 5 ms, above 300 ms, or a robust Z-score above 3.5 without a low heart rate to support it |

### Situations

Overnight sleep, the first 60 minutes after waking, resting in the morning, afternoon (from 12:00) and evening (from 17:00), and after a workout. "Resting" means at most 30 steps in 15 minutes, no workout in the last 60 minutes, and at least two heart rate readings in those 15 minutes.

## Statistics

HRV is analysed as ln(SDNN), because its values are skewed. The centre is the median, and the spread is the median absolute deviation (MAD):

    z = (ln x − median) / (1.4826 × MAD)

If the MAD is below 0.01, IQR / 1.349 is used. If that is zero too, there is no result: `zero_dispersion`. See [ADR-0002](../decisions/ADR-0002-low-spread.md).

## What is measured

| Measure | How |
| --- | --- |
| Availability | Days covered per type, from the first record. Days the user hasn't shared are counted apart from empty ones |
| Sampling | Readings per day and night, and the time between readings: 50th, 75th, 90th and 95th percentile |
| Chance per hour | Share of days with a valid reading in each hour |
| After workouts | Median change from rest, and a fitted recovery curve. Suggests a cut-off between 60 and 90 minutes |
| Time reference | Local clock time, time since waking and time since falling asleep. Clock time stays unless another cuts the variance by at least 5% |
| Coverage | Share of waking time that falls within τ minutes after a reading |

Coverage merges overlapping periods, so time is never counted twice:

    Coverage(τ) = |W ∩ ⋃ [tᵢ, tᵢ + τ)| / |W|

W is waking time on days with clear sleep on both sides. Other days are reported separately. It is given for τ of 15, 30, 60, 120 and 180 minutes, for all readings and for usable ones.

## Maturity

How much history stands behind a situation. The lower of the two tiers counts.

| Tier | Nights or days | Daytime readings | Allows |
| --- | --- | --- | --- |
| L0 | Under 7 | Under 10 | Raw readings |
| L1 | 7 | 10 | Simple trends |
| L2 | 14 | 30 | A rough comparison with the usual |
| L3 | 30 | 60 | Finding unusual readings |
| L4 | 60 | 120 | Judging rare readings |

For sleep, one night is one value whatever its number of readings, and the last 90 days must reach the tier as well.

## What the data can support

| Possible feature | Needs | Below that |
| --- | --- | --- |
| Overnight recovery | HRV on 70% of nights | Defer |
| Long-term trend | 60 valid nights in the last 90 | Defer |
| Overnight multi-signal | HRV, heart rate and temperature or breathing on 60% of nights | Partial with HRV and heart rate alone |
| Daytime load | 40% of waking time within 120 minutes of a usable reading | Defer |
| Continuous stress | Ruled out. A watch doesn't record HRV often enough | |

These say whether the data would be enough. **None of these features exists yet.** Main types are HRV, heart rate, resting heart rate, sleep and steps. If a needed type is missing, the result is Defer. If a supporting one has disappeared, it is Partial at best.

## Freshness

A daytime reading is fresh up to 30 minutes, fairly fresh up to 90, old up to 180, and then Unknown with `data_stale`.
