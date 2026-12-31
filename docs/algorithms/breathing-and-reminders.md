# Breathing, reminders and the silent count

[简体中文](breathing-and-reminders.zh-CN.md)

Three things that don't depend on each other:

| | What it does | Uses Health |
| --- | --- | --- |
| Breathing exercise | One minute, started by the user | No |
| Reminder | A notification at a time the user chose. Off at first | No |
| Silent count | Says how often the app *would have* suggested the exercise. Nothing is suggested | Yes, only to count |

There is no reminder because of a measurement, and none about stress during the day. A suggestion that depends on data would need its own yes from the user, after they have seen the count.

## The exercise

- 4 seconds in, 6 seconds out, six rounds. The phases follow the time since the start, so a slow screen never stretches them. Setting the clock changes nothing.
- A light tap marks each change. With Reduce Motion the shape stays still, and the words and seconds are enough. VoiceOver says each phase.
- **Stop** works at once. On the iPhone, the exercise is over when the app leaves the screen or the iPhone locks. It never resumes by itself, and it never runs twice at once.
- **On the Watch**, **Breathe** is below the last result, and also there when there is none. Two different taps mark in and out, and a third one the end, so the wrist can stay down. For that the app uses Apple's [mindfulness session](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions), only during the exercise. Leaving the app ends it. If watchOS doesn't allow that session, the app asks to keep the wrist raised. If watchOS pauses the app for more than three seconds, the exercise is over too. A dimmed screen says "Follow the taps." and stands still. Nothing goes to the iPhone. How the taps feel and whether they keep time with the wrist down has to be checked on a real Watch.
- No score, no streak, no claim that it helps. PulseMood doesn't save that it was done and writes nothing to Health.

## The reminder

- The iPhone asks for permission only when the user turns the reminder on.
- The user chooses the time and the weekdays, and can leave out today.
- It counts by the clock on the wall: 15:00 stays 15:00 when the clocks change or the user travels.
- One notification for each chosen day, planned for the next 28 days and renewed whenever the app opens. A time that has passed isn't made up for. If the app isn't opened for four weeks, the reminders end.
- The text is always "A minute to breathe?". It has no sound, no number on the icon and nothing about the user. While PulseMood is open, none is shown.
- A tap opens the exercise. It doesn't start it.
- Turning it off, changing it or **Delete saved data** removes what is planned and what is already on the lock screen. PulseMood checks that they are gone, and does it again whenever it opens, in case it was ended in between. **Delete saved data** isn't done before that. If permission is taken away in Settings, the app says so.

## The silent count

**Data > Breathing suggestions** looks at past nights, up to yesterday, and counts. The proposed rule:

1. The night and the two before it, by date, all have a [recovery result](overnight-recovery.md). A gap is never bridged.
2. The last night is "less than usual", based on good data (High certainty).
3. At least one of the two nights before it is "less than usual" too.
4. After a suggestion, none for the next 6 days, and at most 4 in any 30 days.
5. Each night is looked at once. Data that arrives later never leads to a suggestion afterwards.

Next to it stands a stricter rule: all three nights have to be "less than usual". Both use the limit of the recovery rule as it is.

The page shows, for 30, 90 or 365 days:

- how many nights could be judged, of all nights;
- the suggestions before rule 4, those held back by the pause and by the limit, and those left;
- the most nights in a row without one;
- for the five newest suggestions left, whether the three nights already met rules 1 to 3 with what was known **by the end of that day**: met, not met, before the on-device record began, or can't be determined.

"Can't be determined" means that something was deleted since or can't be read now, on one of the three nights or among the 30 nights each is compared with, or that the end of that day is only a guess. "Met" leaves out the pause and the limit as they were then. It doesn't say that a suggestion could have been sent.

The rule always runs from the first calculated night on, and only then is the period picked out, so a night gets the same answer in every period. The counts use the data as it is today. So a night that would have led to a suggestion then, but doesn't any more, isn't counted. The first two nights ever calculated can't be judged. Nothing is saved, sent or shared.

**The number of suggestions says nothing about whether breathing helps.**

### On made-up nights

The shipped rule ran on the made-up nights of the [recovery simulation](overnight-recovery.md#how-it-was-tested), 200 histories for each case. The cases were fixed before the first run. There was no target. After the first results a mistake was corrected: a spell cut off by the end of the year had counted as a whole one. Only the shares of spells changed. Where the two seeds differ, a cell shows both.

| Case | Suggestions in 30 days, 2 of 3 | 3 of 3 |
| --- | --- | --- |
| Nothing changes, nights unrelated | 0.38, 0.40 | 0.03 |
| Nothing changes, nights linked by 0.3 | 0.52, 0.49 | 0.08 |
| Nothing changes, linked by 0.6 | 0.63 | 0.23, 0.24 |
| The same with 0.3 and no missing nights | 0.73, 0.72 | 0.15 |
| The same with 30% missing | 0.18, 0.19 | 0.04 |
| Occasional extreme nights | 0.54, 0.50 | 0.10, 0.09 |
| Seven worse nights in every 60, by 1.5 | 0.66 | 0.24, 0.23 |
| Seven worse nights in every 60, by 2.5 | 0.74, 0.77 | 0.42, 0.44 |
| Slowly worse by 1.5 over 60 days: during | 0.93, 0.90 | 0.24, 0.25 |
| The 60 days after that | 0.54, 0.53 | 0.13, 0.11 |

- **Chance alone brings a suggestion about every two months** with the proposed rule, and about once a year with the stricter one, if nights are linked by 0.3 and a tenth is missing.
- Of the spells of seven nights worse by 1.5, 66 to 67% led to a suggestion with the proposed rule and 35 to 38% with the stricter one, on one of the seven nights or the one after. For 2.5 it was 89% and 71 to 73%.
- About 62% of the nights could be judged when a tenth was missing, and only 19% when 30% were.

Real nights may be linked differently. That is why the count on the user's own nights comes first.

    swift run -c release --package-path Packages/PulseMoodCore pulsemood-simulation suggestions 1 > results.json

Everything, with 95% intervals: [seed 1](simulations/breathing-suggestions-seed-1.json) and [seed 2](simulations/breathing-suggestions-seed-2.json).

## Not checked yet

- The taps, the notifications and their time on a real iPhone, also after a restart of the iPhone.
- The count on real nights.
