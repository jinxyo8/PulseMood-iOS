# Overnight recovery: the rule and its simulation

[简体中文](overnight-recovery.zh-CN.md)

**Status: a provisional rule, tested only on made-up nights, and not shown in the app yet, except to count past nights.** Why it is built this way is in [ADR-0005](../decisions/ADR-0005-overnight-recovery.md).

It compares the last night with the user's own recent nights, in words. It says nothing about being healthy, rested, stressed or ready for exercise. If the last month was a poor one, a poor night can count as usual.

## The rule

It uses the [daily values and baselines](baselines-and-trends.md) of v0.2 and changes none of them. Each signal is as far from the median of the last 30 nights as its standardised result (z) says, and the limit is **1.0**. Exactly 1.0 doesn't count.

| Signal | Votes "more" | Votes "less" |
| --- | --- | --- |
| Overnight HRV | Clearly higher | Clearly lower |
| Sleeping heart rate | Clearly lower | Clearly higher |
| Sleep duration | Never | Clearly shorter |

Longer sleep never votes, because it may be catching up on lost sleep. Resting heart rate and sleep regularity don't vote either: Apple may still change the first during the day, and the second describes 14 nights.

| Result | Code | When |
| --- | --- | --- |
| Not enough data | `not_enough_data` | HRV or sleeping heart rate can't be used. This is decided first |
| Signals disagree | `disagree` | Votes for both. No winner is picked |
| More than usual | `more` | HRV and heart rate both vote "more" |
| Less than usual | `less` | Two or three vote "less" |
| One signal changed | `one_signal` | Exactly one vote, however large the change |
| About usual | `usual` | No vote |

- **A signal can be used** when its [quality and confidence](baselines-and-trends.md#quality-and-confidence) are both High or Medium. Low or Unknown never votes and never becomes "about usual". The reasons are kept.
- **Certainty** is High or Medium, by the weakest signal used, and Medium at most without a sleep duration. It is apart from the result. So is the age of the night.
- **Trends chooses its words by rank**, from the 20th and 80th percentile. The two can differ for a small change: one may say nothing where the other does. They never say the opposite, and a test checks that. Here the words are "clearly higher" and "clearly lower".

## How it was tested

The shipped code, from the daily values on, ran on 200 made-up histories of a year for each case. The first 90 nights only warm up. Unless a table says otherwise, a good HRV goes with a good heart rate (correlation 0.5), sleep goes with both a little (0.2), one night resembles the one before (0.3), 10% of the nights are missing and 5% have too few HRV readings. Sizes are in true spreads of a single night.

The cases and the limits 0.67, 1.0 and 1.5 were fixed before the runs. **1.25 was added after their results had been seen**, and judges the same nights. An earlier trial run, stopped before its end, only checked the program and its speed. There was **no target and no choice**: these numbers can't say which limit is right, only what each one leads to. Seeds 1 and 2 differ by at most 4 points. Where they do, a cell shows both.

## When nothing changes

Chance alone gives these results. The range covers nine cases: HRV and heart rate linked by 0, 0.5 or 0.7, and nights by 0, 0.3 or 0.6.

| Of the nights that can be judged | 0.67 | 1.0 | 1.25 | 1.5 |
| --- | --- | --- | --- | --- |
| About usual | 15 to 20% | 32 to 39% | 46 to 54% | 59 to 66% |
| One signal changed | 35 to 43% | 35 to 45% | 31 to 41% | 25 to 34% |
| Less than usual | 16 to 23% | 9 to 14% | 5 to 9% | 3 to 6% |
| More than usual | 6 to 14% | 3 to 9% | 2 to 6% | 1 to 4% |
| Signals disagree | 9 to 21% | 3 to 10% | 2 to 5% | 1 to 3% |
| Another result than the night before | 61 to 76% | 58 to 69% | 51 to 60% | 42 to 50% |

**With 1.0, "one signal changed" is about as common as "about usual", and most mornings bring another result than the day before, although nothing happened.** With 1.5 it is still almost every second morning. That is how much single nights vary, and no wording should suggest that each change means something.

## When something changes

| Change of HRV and heart rate | 0.67 | 1.0 | 1.25 | 1.5 |
| --- | --- | --- | --- | --- |
| Worse by 1: "less" | 54, 51% | 39, 38% | 29, 28% | 21, 20% |
| Worse by 2: "less" | 84% | 73, 72% | 62% | 50% |
| Worse by 3: "less" | 97% | 94, 93% | 89, 88% | 82% |
| Worse by 2, but "about usual" | 3, 2% | 7% | 12% | 19% |
| Better by 2: "more" | 62, 61% | 60, 57% | 54, 51% | 46, 44% |
| Only HRV lower by 2, but "about usual" | 3, 4% | 10% | 17, 18% | 26, 27% |

A higher limit is calmer and misses more. "More" is rarer than "less" because a short night can only count against it.

All results with 1.0, in percent of the nights that can be judged:

| Case | Usual | One signal | Less | More | Disagree |
| --- | --- | --- | --- | --- | --- |
| HRV and heart rate worse by 1 | 25, 24 | 35, 36 | 39, 38 | 0, 1 | 1 |
| Worse by 2 | 7 | 20, 21 | 73, 72 | 0 | 0 |
| Worse by 3 | 1 | 6 | 94, 93 | 0 | 0 |
| Worse by 2, and short sleep | 2, 3 | 11 | 86 | 0 | 0 |
| Better by 2 | 6, 5 | 18, 22 | 0 | 60, 57 | 16 |
| Only HRV lower, by 2 | 10 | 52, 51 | 27, 29 | 0 | 11, 10 |
| Only heart rate higher, by 2 | 10, 11 | 50, 51 | 28, 27 | 0 | 12, 11 |
| Only sleep shorter, by 2 | 7, 8 | 44 | 24, 25 | 3, 2 | 22, 20 |
| Only sleep longer, by 2 | 44, 45 | 40, 39 | 7, 8 | 7 | 1 |
| HRV and heart rate both lower, by 2 | 1 | 32, 30 | 5 | 0 | 62, 64 |
| Seven nights in a row, worse by 1.5 | 16 | 31 | 52 | 0 | 1 |
| Slowly worse by 1.5 over 60 days: during | 36, 35 | 39, 40 | 18 | 3, 4 | 3 |
| The 60 days after that | 36 | 40 | 14 | 6 | 5, 4 |

**A slow change is hardly noticed**, because the last 30 nights move along with it. That is what the [note on gradual change](gradual-change.md) is for.

## Missing nights and a new watch

- With 30% of the nights missing, 95% of the others can still be judged, but 42% are less certain. The results hardly differ.
- Missing nights are left out before these shares are taken. With 30% missing, about 66% of all nights by the calendar have a result.
- If a third of the nights have too few HRV readings, only 67% can be judged. The rest say so.
- In the first 30 days with a new watch, 46% of the nights can be judged, because the new watch first needs 14 nights of its own. Nearly all of those are less certain. A watch that reads HRV higher by 1 causes hardly more false results than one that reads the same.
- Occasional extreme nights (Student's t with 5 degrees of freedom) change the results by at most 3 points when nothing else happens.

## Counting past nights

In the app, **Trends > Recovery results** counts what the rule would have said about the user's own nights, with the limits 0.67, 1.0, 1.25 and 1.5. It is for choosing the limit, and only counts: nothing is chosen, saved or shared.

- It covers the last 30, 90 or 365 nights up to yesterday, from the Health data as it is today. The period never changes the result of a night.
- **Two shares** say how many nights have a result: of all nights by the calendar, and of the nights with a main sleep.
- **A night without a result is never skipped.** It ends a run, and the nights before and after it aren't compared. "More", no result, "less" is no change from one night to the next.
- For two limits, it lists which results become which, for example how many "less than usual" would become "about usual".
- A night without a result can have several reasons, and each is counted.

| Nights with a result | What they are enough for |
| --- | --- |
| Fewer than 30 | Not for choosing a limit |
| 30 to 59 | A first look |
| 60 to 89 | A first choice |
| 90 or more | Choosing the limit |

These steps are a rule of thumb, not statistics. With fewer than 60 nights, the limit stays 1.0 and provisional.

## Limits of this test

- How strongly real signals and nights are linked isn't known yet. Counting the user's own past nights comes first, and the limit is decided after that.
- The made-up nights are better recorded than real ones may be: 60 readings a night (2 on the thin ones), the whole night covered, and always a known watch. So the shares of nights with a result, and of certain results, are likely too high. This test shows how the rule behaves, not how often it can be used.
- Missing nights are random here. Real ones may depend on how someone is.
- It shows how often a result appears by chance and how often a change is seen. Whether the result matches how someone feels can't be tested with made-up nights.
- No result is a medical finding.

## Run it again

    swift run -c release --package-path Packages/PulseMoodCore pulsemood-simulation recovery 1 > results.json

It takes about a minute, and the same seed gives the same numbers. Every case and limit, with 95% intervals, is in [seed 1](simulations/overnight-recovery-seed-1.json) and [seed 2](simulations/overnight-recovery-seed-2.json). For the added limit, put 1.25 after the seed: [seed 1](simulations/overnight-recovery-added-limit-seed-1.json) and [seed 2](simulations/overnight-recovery-added-limit-seed-2.json).
