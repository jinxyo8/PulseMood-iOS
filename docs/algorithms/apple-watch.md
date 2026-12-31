# On the Apple Watch

[简体中文](apple-watch.zh-CN.md)

**Status: the app is built and runs on a simulated Watch, and the watch face is built. Neither has been tried on a real Watch yet.**

The Watch app shows the last [recovery result](overnight-recovery.md) of the iPhone. It calculates nothing, reads nothing from Health and sends nothing back. It also has the [breathing exercise](breathing-and-reminders.md#the-exercise), which needs no result and no iPhone.

## Turning it on

**Data > Apple Watch > Show on Apple Watch** on the iPhone. It is off at first, and until then nothing goes to the Watch. The iPhone sends the [snapshot](today-screen.md#the-snapshot): the result, which signals say so and its times, without any measured value. Mood notes, reports, reminders and sample data never go there.

## What it shows

| What the Watch has | What it shows |
| --- | --- |
| A result | Which night, the result in words, whether the data is limited, the character, a button for the reasons, and when Health was read |
| "There is no new night", from the same day | "No new night", and that opening the app on the iPhone looks again |
| Nothing, a deletion, or something too old | "No result here", and where to turn it on. It isn't known which of these it is, so it isn't guessed |
| Something that couldn't be compared with the last message of the iPhone | "Couldn't check", and to open the app on the iPhone. The result isn't shown, because a deletion may have been missed |
| Something from a newer version of PulseMood | "Update needed". What was there before is taken away, because it may be wrong by now |

- **The words come first.** The [character](character-and-tone.md) is small, repeats them, and can be turned off on the Watch, below the reasons. With the wrist down it stands still.
- The reasons are one tap away: the direction of each signal in words, never its value.
- After midnight the night is shown with its date. At noon of the next day it goes, also if the Watch is offline or the app stays open.
- If the Watch is set to hide sensitive content with the wrist down, every page about the result shows only "Hidden" and a gray character without eyes.
- What was saved on the Watch is shown only after the last message of the iPhone has been looked at. That takes a moment and needs no connection.
- A moving character means: the newest result that has arrived, about last night. It doesn't mean that the iPhone has just read Health. That time is always shown.

## The watch face

Others can see a watch face, so it has a switch of its own: **Watch face > Show on watch face** in PulseMood on the Watch, below the last result. It is off at first. PulseMood can be put on a watch face before that, and then shows only the gray character without eyes.

| Place | What it shows |
| --- | --- |
| Round | The character and one or two words, such as "Less". With limited data it is a question: "Less?" |
| Corner | The character, with the result around it. With limited data: "Less · limited data" |
| Wide | The character, which night, the result, and whether the data is limited |
| One line | The result, with limited data as in the corner |

- It gets a result only when the Watch app would show it, and never more: no signals, no reasons, no time. If the app says "Couldn't check", the result is taken off the watch face.
- From midnight, only the wide place still shows the result, with its date. The others have no room for a date, so they show nothing. At noon it goes everywhere. Both moments are planned in advance, so this needs neither the iPhone nor the app.
- Turned off, empty, too old and hidden look the same, so nobody can tell that there is something to hide.
- It never moves. If the character is turned off on the Watch, the watch face shows only words.
- The Watch app hands it these few words through the keychain of this Watch, because a free Apple account can't sign the usual shared folder. They never leave the Watch, and can be read while it is locked, after it was unlocked once since it started, because a watch face is drawn then too.
- PulseMood asks for the watch face to be drawn again when the result changes or is removed, also at the next start if it was ended in between. watchOS decides when that happens, so an earlier result may stay visible for a while. If the watch face couldn't read anything, it stays plain and looks again after 15 minutes.
- Sensitive content follows the privacy settings of the Watch. A result shouldn't be seen while the Watch is locked. Whether that holds, and how fast a deletion is seen, has to be checked on a real Watch before the watch face is released.

## Four separate promises

| | What holds |
| --- | --- |
| Showing | At noon of the next day a result isn't shown any more. That is decided each time something is drawn, so it needs no connection and no cleaning up |
| Keeping | The first time the app runs after that, the result is deleted from the Watch. "No new night" is deleted after 48 hours. watchOS decides when an app runs, so this has no exact time |
| Deleting | Everything that takes the result away on the iPhone asks the Watch to do the same: turning the switch off, **Delete saved data**, a deletion in Health, lost access, another main watch. The iPhone can't tell when the Watch has done it |
| Order | Something older never replaces something newer, also not after a deletion, a restart or a full disk |

## How

- Each message has the time its record began, a number that only goes up, the version of its content, and the content. The first three never change their form. So a Watch app that can't read the content still knows its order, and nothing older comes back.
- iOS keeps only the newest message and delivers it when it reaches the Watch, also while neither app is open.
- The Watch keeps the place of the newest message in a file of its own. That file says nothing about the user, stays readable while the Watch is locked, and is written first. A saved result is opened only if it belongs to that message. While the place can't be read, nothing is shown, and only the newest message is held until it can. If that file is damaged, nothing on the disk is trusted, and the last message of the iPhone decides.
- The iPhone stores a deletion before it sends it, and tries again after a restart, whether the switch is on or off.
- iOS uses one Watch at a time. For each one the iPhone notes whether it may still hold something. A Watch that comes back later gets the deletion it missed.
- **Delete saved data** also turns the switch off.
- There is no connection before the switch is turned on, and none once it is off and everything sent has expired.
- The Watch changes only after PulseMood was open on the iPhone. There is no update in the background.

On the Watch, the result is kept in a file that is encrypted while the Watch is locked and left out of backups. Only the few words for the watch face can be read then, if that is turned on.
