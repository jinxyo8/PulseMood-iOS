# The Trends screen

[简体中文](trends-screen.zh-CN.md)

**Status: tested with made-up data on a simulated iPhone only.** These are rules for display. How the numbers are made is in [baselines and trends](baselines-and-trends.md).

## What it shows

Five signals: overnight HRV, sleeping heart rate, resting heart rate, sleep duration and sleep regularity. Each has its newest value, how that compares, the median of the 30 days before, data quality and confidence. A tap opens a chart of 30, 90 or 365 days with notes on gradual change, and another tap opens a single day.

There is no combined score, no daytime HRV and no notification. Every page says that the results are provisional and not medical advice.

| Trends | One signal | One day |
| --- | --- | --- |
| ![Trends screen](../images/trends.en.jpg) | ![Page of one signal](../images/trends-signal.en.jpg) | ![Page of one day](../images/trends-day.en.jpg) |

All screenshots show made-up data.

Trends come only from the on-device record. Three cases without results are told apart: there is no record, its first import isn't finished, or it couldn't be read. Types that can't be read now are named.

## Words for a comparison

The words compare a value with the 30 calendar days before it, never with the day itself.

| Rank among those days | Words |
| --- | --- |
| 80th percentile or above | Higher than usual |
| 20th percentile or below | Lower than usual |
| Between | Within your usual range |
| No comparison | The reason |

- Both limits are provisional. They only choose the words and say nothing about health.
- A direction needs at least Medium data quality **and** Medium confidence. Below that the numbers stay, with an explanation instead of the words.
- A value equal to the median is never called higher or lower, however many days are tied with it.
- Regularity is never ranked. It is shown as a spread in minutes beside its median.

## How old a value is

- A night belongs to the day of waking. Yesterday's night is called the latest night until noon. After that it is shown with its date, as not from last night.
- Resting heart rate belongs to its calendar day. Today's says that Apple may still revise it.
- An older value never takes the place of a missing one without a word. Its date is in bold, with the reason why there is nothing newer.
- A day without a value can still show what was usual before it.

## The chart

- Each dot is a day. A hollow dot has low data quality, so this doesn't depend on colour.
- The line is the median of the 30 days before each day. It stops where that is unknown.
- Gaps stay gaps. Nothing is filled in or smoothed.
- A shorter period is always an exact part of a longer one.

## Today's data, or known that day

The chart is made from the data as it is today. A single day can also show **what was known that day**: only what PulseMood had read by the end of that day, on that day's clock. If its time zone isn't certain, the clock of the iPhone now is used. For today, that is until now.

This works only if the record existed and its first import was complete by then. Otherwise the page says so. If something the day may depend on was deleted since, or can't be read now, a warning says that the result may have been different.

## Gradual change

A note gives both medians and leaves out causes, for example: "In the 30 days ending 12 March, your median resting heart rate was 58 bpm, compared with 54 bpm in the preceding 60 days." If the rules can't rule out another watch, a second sentence says that a change in recording device may have contributed. The date is the day of the note, not the day the change began.

If nothing was noted, the page adds that small or slow changes can go unnoticed. The [simulations](gradual-change.md) show how often.

## When something changes

Trends are kept in memory only and calculated again after each start. Every change to the record or its settings gets a new number. A calculation that began under an older number is stopped, and its result is never shown. While a deletion is being applied, no trends are shown at all.
