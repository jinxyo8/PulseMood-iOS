# Gradual change: the rule and its simulation

[简体中文](gradual-change.zh-CN.md)

**Status: a provisional rule, tested only on made-up numbers.** Real nights may behave differently. The place of this rule among the others is in [baselines and trends](baselines-and-trends.md#gradual-change).

## The rule

A note appears when the median of the last 30 days differs from the median of the 60 days before them by at least **0.9** of the earlier spread, on 14 nights within 21 days. Both sides need enough values: 20 of 30, and 30 of 60. HRV is compared as ln.

- A valid night below the limit, or a change in the other direction, starts the count again and ends the change.
- Up to three missing nights in a row pause the count. The fourth starts it again, but a change that was already noted stays noted, so a gap doesn't tell it twice. The price: a new change in the same direction after a long gap can stay unnoticed.
- Regularity gets no notes, because neighbouring values share 13 of their 14 nights.
- If more than one watch made the values of those 90 days, or it isn't sure that the main one did, the note says that this may explain it.
- Counting starts with the first record. The days someone looks at never change when a note was made. Days before the record count as missing.

## How it was tested

The shipped code ran on 2,000 made-up histories of 455 days for each case. The first 90 days only warm up, and the next 365 are scored. Each night is a random number that depends on the night before. How strongly is the correlation: 0, 0.3 or 0.6. Sizes are in true spreads of a single night.

The targets, the three candidate limits (0.75, 0.9 and 1.0) and the way to choose were fixed before the run that counts:

- Choose the **smallest limit that meets every target**, with seed 1. If none does, report that and don't relax a target.
- Repeat with seed 2, which played no part in the choice.
- One earlier run, with seed 99, only checked the speed and the program. Its results were seen, but they changed nothing in the protocol.

Brackets hold 95% intervals. They cover chance in the simulation only, not how well it matches real nights.

## Targets and results

For each limit: seed 1, then seed 2. Bold misses the target.

| Target | 0.75 | 0.9 | 1.0 |
| --- | --- | --- | --- |
| False notes a year, correlation 0, complete: at most 0.15 | 0.04, 0.05 | 0.01, 0.01 | 0.00, 0.00 |
| Same, 10% of nights missing | 0.05, 0.06 | 0.01, 0.01 | 0.00, 0.00 |
| Correlation 0.3, complete: at most 0.25 | 0.22, 0.22 | 0.07, 0.07 | 0.03, 0.03 |
| Same, 10% missing | 0.23, 0.21 | 0.09, 0.07 | 0.04, 0.03 |
| Correlation 0.6, complete: at most 0.75 | **1.18, 1.11** | 0.60, 0.59 | 0.36, 0.38 |
| Same, 10% missing | **1.04, 1.05** | 0.53, 0.54 | 0.31, 0.34 |
| Slow change of 1.5 found: at least 65% | 85%, 85% | 66%, 67% | **51%, 52%** |
| Sudden change of 2 found: at least 85% | 100%, 100% | 99%, 99% | 98%, 98% |
| Median delay of that: at most 45 days | 27, 27 | 28, 28 | 29, 29 |

False notes are per signal. The last three rows use correlation 0.3 and 10% missing, and count a note in the right direction within 120 days of the start.

**0.9 was chosen, and seed 2 agrees.** It passes the slow change only just: 66% (64 to 68) and 67% (65 to 69) against 65%.

## What it finds and misses

Limit 0.9, correlation 0.3, 10% missing, seed 1. Seed 2 differs by at most 2 points, and by at most 6 days in the delays.

| Change | Found within 120 days | Median delay | 9 in 10 of those found by |
| --- | --- | --- | --- |
| Sudden, 0.5 | 9% (8 to 10) | 37 days | 65 days |
| Sudden, 1 | 44% (42 to 46) | 34 | 51 |
| Sudden, 1.5 | 87% (85 to 88) | 31 | 39 |
| Sudden, 2 | 99% (99 to 100) | 28 | 35 |
| Slow, 0.5 | 7% (6 to 8) | 71 | 97 |
| Slow, 1 | 28% (26 to 30) | 68 | 90 |
| Slow, 1.5 | 66% (64 to 68) | 66 | 85 |
| Slow, 2 | 93% (92 to 94) | 59 | 79 |

A slow change takes 60 days to reach its size. Its delay counts from the start, so take off 60 for the delay after it was complete: a median of 6 days for 1.5, and 1 day before completion for 2. Delays only cover changes that were found.

**So the absence of a note doesn't mean that nothing changed.** Most changes of one spread or less stay unnoticed.

### Things that aren't lasting changes

| Case, limit 0.9 | Correlation 0 | 0.3 | 0.6 |
| --- | --- | --- | --- |
| 7 nights at 2 spreads: noted | 2% | 3% | 11% |
| 14 nights | 32% | 33% | 40% |
| 21 nights | 84% | 83% | 80% |
| 21 nights: also noted the other way later | 1% | 5% | 23% |
| Two nights a week 1 spread higher: notes a year | 0.01 | 0.03 | 0.35 |

**Three weeks away from the usual are often told as a change**, for example during a long illness. That is a weakness of comparing 30 days. The app only says that the last month was higher or lower than the two before, never that a change is lasting or permanent.

### A new watch

A watch that reads 1 spread higher is noted in 44% of histories within 120 days, and one that reads 1.5 higher in 87% (correlation 0.3). In 99% or more of these notes, the 90 days reach back to before the change of watch, so the note can point it out. This was checked by date only, as made-up numbers have no source. Without any difference between the watches, 3% are noted, in one direction or the other.

### Missing nights

| Limit 0.9, correlation 0.3 | None missing | 10% | 30% | 7 days in a row each month |
| --- | --- | --- | --- | --- |
| Days that can be judged | 100% | 90% | 54% | 70% |
| False notes a year | 0.07 | 0.09 | 0.05 | 0.06 |
| Sudden change of 2 found | 100% | 99% | 68% | 78% |
| Slow change of 1.5 found | 70% | 66% | 38% | 46% |

Missing nights hide changes more than they invent them. A night without a value can't be judged, so fewer notes doesn't mean a better rule.

Two other ways to treat gaps ran on the same numbers:

| 10% missing, correlation 0.3 | Any gap starts again | **Up to three pause** | No gap starts again |
| --- | --- | --- | --- |
| False notes a year | 0.04 | 0.09 | 0.09 |
| Slow change of 1.5 found | 38% | 66% | 66% |
| Same, 7 days in a row missing each month | 46% | 46% | 56% |

### Other numbers

- **Occasional extreme nights** (Student's t with 5 degrees of freedom) hardly change the false notes: 0.07 instead of 0.09. More changes are found, because the robust spread of such nights is smaller.
- **The same change noted twice** within 120 days: 2% for a sudden change of 2, 3% for a slow change of 1.5, and 7% for both at correlation 0.6. This happens when one night dips below the limit.

### Four signals together

A person sees several signals. Notes at most 14 days apart count as one episode here. No target was set for this in advance.

| Episodes a year, limit 0.9 | Correlation 0.3 | 0.6 |
| --- | --- | --- |
| Nothing changes, signals independent | 0.26 (0.24 to 0.29) | 1.99 (1.93 to 2.05) |
| Nothing changes, half of the variation shared | 0.27 (0.25 to 0.30) | 1.77 (1.71 to 1.82) |
| Half shared, one disturbance of 14 nights | 1.02 (0.99 to 1.05) | 2.34 (2.28 to 2.39) |

**If real nights are as strongly linked as 0.6, someone could see about two false episodes a year.** The strength in real data isn't known yet.

## Limits of this test

- Real correlation, spread, gaps and seasons may differ. The correlation here only links one night to the next, without slower cycles.
- Missing nights are random or in blocks. Real ones may depend on how someone is, for example leaving the watch off when ill.
- The rule doesn't know why something changed. Another watch is pointed out, but a new watchOS version isn't.
- No note is a medical finding.

## Run it again

    swift run -c release --package-path Packages/PulseMoodCore pulsemood-simulation 1 > results.json

The same seed gives the same numbers. All cases, limits, ways to treat gaps and intervals are in [seed 1](simulations/gradual-change-seed-1.json) and [seed 2](simulations/gradual-change-seed-2.json).
