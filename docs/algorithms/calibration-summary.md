# Calibration summary

[简体中文](calibration-summary.zh-CN.md)

**Status: implemented. Checked in a simulator, not yet on a real iPhone.**

A small text or JSON summary that helps choose better defaults without showing anyone's readings. The app previews every line first, and sends nothing by itself.

## What it holds

| Included | Left out |
| --- | --- |
| Median number of HRV readings per day and per night, and the time between them (50th, 75th, 90th, 95th percentile) | Any HRV, heart rate, temperature or breathing value, medians included |
| Coverage at 15, 30, 60, 120 and 180 minutes, raw and usable | Dates, clock times and time zones |
| Usable values and maturity per situation | Watch and iPhone models, system versions, app names |
| Share of nights that are valid, have HRV, have a sleeping heart rate, or have both | The chart by hour, which could show a routine |
| Feasibility results, share of HRV readings with a resting heart rate nearby, share left out | Sleep and wake times, workouts and how many there were |
| Period: 90, 180 or 365 days, and the format version | Anything that could point to one particular day |

An automated test fails if another field appears, or if the text holds a date or a device model.

## Small counts are hidden

An exact small count could point to a single night, so none is shown.

- Counts of nights and readings are shown in fives, such as 75–79. One to four reads "fewer than 5", and the same holds when one to four nights are missing from the total.
- The total number of nights is a multiple of five. Up to four of the oldest nights are left out for this.
- Shares of readings are in steps of 5%.
- Coverage is shown only with 10 days of reliable data.
- The time between readings needs at least 20 gaps, and shares of readings need 30 readings. Both must come from at least 10 different days or nights.

## Conclusions match the full report

Feasibility and maturity are copied from the full report, never worked out again from the groups. If the groups shown can't confirm a result for every history that fits them, that result is hidden.

- Trend and overnight maturity look at the last 90 nights only, so they are often hidden when 180 or 365 days are chosen.
- The multi-signal result is hidden when enough nights have HRV and heart rate, because it then depends on a third signal that the summary doesn't show.
- Daytime maturity and daytime load are the two exceptions. They depend on things the summary doesn't show either, but they stay, because they reveal no small count.

An automated test tries every split of nights that fits a summary and checks that no hidden count can be worked out.

## Optional extra: HRV variation

Off by default, and labelled as coming from health data. It adds the spread of ln(HRV) and how much one night resembles the next, both to two decimals. It needs 30 valid nights and 20 pairs of nights in a row.

## It isn't anonymous

The summary says little, but it can't be promised to be anonymous. The test covers the counts inside one summary. It doesn't cover comparing two summaries, or a reader who already knows something about certain nights. Don't post your own summary in a public issue.
