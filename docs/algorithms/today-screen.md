# The Today screen and the recovery snapshot

[简体中文](today-screen.zh-CN.md)

**Status: in the app on this branch, with a provisional rule.** How the result is worked out is in [overnight recovery](overnight-recovery.md). This page is about which night is shown, for how long, and what is saved.

## Which night

| Time | What Today shows |
| --- | --- |
| A main sleep ended today | That night, as "Last night" |
| None today, before noon | Yesterday's night, with its date |
| None today, from noon on | "No new night", with the reason. The result goes |

Today, noon and midnight are those of the place where the night ended. After a flight, the night doesn't stay longer than it would have at home.

It never goes further back. Older nights are in Trends. A night with sleep but without usable HRV or heart rate is shown as "Not enough data", with the reasons, and an older night doesn't take its place.

## What it says

- The result in words, what it means, and each of the three signals with its direction: clearly higher, clearly lower, close to usual, or can't be used. No numbers and no colours, because neither direction is good or bad by itself.
- "Based on limited data" if any signal used is Medium, or if the sleep duration can't be used. This is about the data, not about how someone really is.
- Always below the result: "Recovery varies from night to night. A single change may not mean much." and "Compared with your own recent nights. This reflects overnight measurements and may differ from how you feel."
- Resting heart rate and sleep regularity stand apart as background and don't change the result.
- When Health was last read, and whether the app is still looking for something newer. If that fails, it says that this is the previous result and offers to try again.

## The snapshot

Today is shown from a small snapshot. It holds codes and times, and **no measured value**:

| Field | What it is |
| --- | --- |
| `schema`, `rules` | The versions of the format and of the rules |
| `record`, `number` | When the record began, and a number that only goes up |
| `kind` | `result`, `unavailable` (no new night) or `cleared` (take away what is there) |
| `night` | The day of waking up. The time of waking up isn't included |
| `state`, `certainty`, `readings`, `causes` | The result, how good the data is, the direction of each signal, and why there is no result |
| `healthReadAt`, `madeAt` | When Health was read and when this was made |
| `datedFrom`, `validUntil` | Midnight after the night and noon after that, by the clock of the place where the night ended. They follow from the night alone: travelling, reading Health again or a later delivery changes nothing |
| `expiresAt` | Midnight after that, so never more than 48 hours after the night ended. Not used after that, whatever happened. Without a night: 48 hours after it was made |

A snapshot replaces another only if it comes from a later record, or from the same one with a higher number. So a late one can't bring back a deleted result. One in a later format is never guessed at.

It is still health information. The [Apple Watch](apple-watch.md) gets the same snapshot, but only after you turn that on.

## What is saved

The last result is saved on the iPhone, so that Today opens with it while the record is being read. The file is encrypted while the iPhone is locked and left out of backups. It is thrown away **before** the change that makes it wrong is stored. If the file can't be removed, it is emptied, and if that fails too, the change waits. So a restart in between can't bring it back. It goes:

- with **Delete saved data**. The deletion isn't finished before this file is gone too
- with a deletion made in Health
- when sleep, heart rate, HRV, workouts or mindful sessions can't be read any more or can be again, also if only their older history is concerned
- when another main watch is chosen
- when a rule has another version
- at noon of the next day
- when there is no new night

Sample data is never saved.
