# On the Apple Watch

[简体中文](apple-watch.zh-CN.md)

**Status: the app is built and runs on a simulated Watch. Not tried on a real one yet. The watch face comes later.**

The Watch app shows the last [recovery result](overnight-recovery.md) of the iPhone. It calculates nothing, reads nothing from Health and sends nothing back.

## Turning it on

**Data > Apple Watch > Show on Apple Watch** on the iPhone. It is off at first, and until then nothing goes to the Watch. The iPhone sends the [snapshot](today-screen.md#the-snapshot): the result, which signals say so and its times, without any measured value. Mood notes, reports, reminders and sample data never go there.

## What it shows

| What the Watch has | What it shows |
| --- | --- |
| A result | Which night, the result in words, whether the data is limited, the character, a button for the reasons, and when Health was read |
| "There is no new night", from the same day | "No new night", and that opening the app on the iPhone looks again |
| Nothing, a deletion, or something too old | "No result here", and where to turn it on. It isn't known which of these it is, so it isn't guessed |
| Something from a newer version of PulseMood | "Update needed". What was there before is taken away, because it may be wrong by now |

- **The words come first.** The [character](character-and-tone.md) is small, repeats them, and can be turned off on the Watch, below the reasons. With the wrist down it stands still.
- The reasons are one tap away: the direction of each signal in words, never its value.
- After midnight the night is shown with its date. At noon of the next day it goes, also if the Watch is offline or the app stays open.
- If the Watch is set to hide sensitive content with the wrist down, the words are hidden and the character says nothing either.

## Order and deletion

- iOS keeps only the newest message and delivers it when it reaches the Watch, also while neither app is open.
- A snapshot replaces another only if it is newer, so a late one can't bring back something deleted.
- Everything that takes the result away on the iPhone takes it away on the Watch too: turning the switch off, **Delete saved data**, a deletion in Health, or a change of the main watch. The iPhone remembers that something must go until iOS has taken the message, also through a restart.
- **Delete saved data** also turns the switch off.
- While the Watch can't be reached, the old result can stay there, at the longest until noon of the next day. The iPhone doesn't know when the Watch has removed it.
- The Watch changes only after PulseMood was open on the iPhone. There is no update in the background.

On the Watch, the result is kept in a file that is encrypted while the Watch is locked and left out of backups.
