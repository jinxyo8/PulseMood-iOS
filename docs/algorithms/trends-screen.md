# The Trends screen

[简体中文](trends-screen.zh-CN.md)

**Status: tested with made-up data on a simulated iPhone, and tried on a real one.** These are rules for display. How the numbers are made is in [baselines and trends](baselines-and-trends.md).

## What it shows

Five signals: overnight HRV, sleeping heart rate, resting heart rate, sleep duration and sleep regularity. Each has its newest value, how that compares, the median of the 30 days before, data quality and confidence. A tap opens a chart of 30, 90 or 365 days with notes on gradual change, and another tap opens a single day.

There is no combined score, no daytime HRV and no notification. Every page says that the results are provisional and not medical advice.

| Trends | One signal | One day |
| --- | --- | --- |
| ![Trends screen](../images/trends.en.jpg) | ![Page of one signal](../images/trends-signal.en.jpg) | ![Page of one day](../images/trends-day.en.jpg) |

On the narrowest iPhone with large text, names and explanations wrap instead of being cut off:

![Trends and the page of one signal, 320 points wide with large text](../images/trends-large-text.en.jpg)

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
- Regularity covers 14 nights, so it says which 14 and how many of them were used, never "last night".
- The words change at noon and at midnight, also while the screen stays open.
- An older value never takes the place of a missing one without a word. Its date is in bold, with the reason why there is nothing newer.
- A day without a value can still show the 30-day median before it.

## The chart

- Each dot is a day. A hollow dot has low data quality, so this doesn't depend on colour.
- The line is the median of the 30 days before each day. It stops where that is unknown.
- Gaps stay gaps. Nothing is filled in or smoothed.
- A shorter period is always an exact part of a longer one.

## Today's data, or known that day

The chart is made from the data as it is today. A single day can also show **what was known that day**: only what PulseMood had read before that day ended. For a day that isn't over, that is until now.

The day ended at midnight, by the clock the record knew at that moment:

- The clock is the time zone of the last reading of Apple's that had ended and had been read by then. Without one, it is the zone noted at the start of the record.
- If a reading showed that the day was already over somewhere else, for example after a flight, the day ended when that reading arrived.
- What came at midnight belongs to the next day. This is the same for readings, settings, deletions and the first import.
- Later readings can't move the end of a day, and neither can the clock of the iPhone now.
- If the record can't say which time zone it was, the page says that the end is a guess and which clock was used.

A reading that was deleted since, or is of a type that can't be read now, can't give a time zone any more. The end of the day may then be another one than before, and so may the result. The page says so whenever that is possible:

- Of a deleted reading only the type, the day and two times are kept, so it may have named any zone. It counts unless it was gone before the day could end anywhere, was read after the day, or a newer reading had the last word.
- A reading that can't be read now is still in the record. It counts only if the day would have ended at another time with it. Its value isn't used.

This is careful on purpose, so the note can also appear where nothing has changed.

This works only if the record existed and its first import was complete by then. Otherwise the page says so. If something the day may depend on was deleted since, or can't be read now, a warning says that the result may have been different.

## Gradual change

A note gives both medians and leaves out causes, for example: "In the 30 days ending 12 March, your median resting heart rate was 58 bpm, compared with 54 bpm in the preceding 60 days." If the rules can't rule out another watch, a second sentence says that a change in recording device may have contributed. The date is the day of the note, not the day the change began.

If nothing was noted, the page adds that small or slow changes can go unnoticed. The [simulations](gradual-change.md) show how often.

## When something changes

Trends are kept in memory only and calculated again after each start. Every change to the record or its settings gets a new number. A calculation that began under an older number is stopped, and its result is never shown. While a deletion is being applied, no trends are shown at all.
