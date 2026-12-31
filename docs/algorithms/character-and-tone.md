# Character and tone

[简体中文](character-and-tone.zh-CN.md)

**Status: built for the iPhone. Not seen on a real iPhone or Apple Watch yet.**

The character repeats the [recovery result](overnight-recovery.md) and never says more than it. The words stay the main thing, and the character can be turned off.

## What it shows

| Result | Mood | Drawing |
| --- | --- | --- |
| More than usual | Doing well | Tall and green, with open eyes |
| About usual | Calm | Round and blue |
| Less than usual | Resting | Low and violet, with half-closed eyes |
| One signal changed, signals disagree, not enough data | Attentive | Small and gray, with narrow eyes |
| No new night | Waiting | The same as attentive. The words tell them apart |
| Nothing saved, everything deleted, or turned off | Generic: nothing about the user | Gray without eyes, so that it doesn't look like "about usual" |

- There is no sad, ill or worried mood. "Less than usual" is resting, not failing.
- **An older result never looks new.** With yesterday's night, or one saved before the app was opened, the character stands still beside the date.
- It moves only while it is on screen, the app is active, Low Power Mode is off and Reduce Motion is off. On a watch face it never moves.
- The movement is only animation: a slow swell, a blink, a small spring after a tap, and 1.5 seconds from one mood to the next. It stands for no breathing and no measurement. The gray ones don't swell or blink.
- Colour is never the only sign: the shape, the eyes and above all the words differ too. VoiceOver reads only the words.
- **Data > Character and tone > Show character** turns it off. It is on at first.

The shapes are in `PulseBlob.swift` and are tested against points of the approved drawings.

## The tone

**Data > Character and tone** also changes one line below the result on Today. The line is the same for every result, so it can't praise or worry.

| Tone | Line |
| --- | --- |
| Plain, used at first | Your overnight readings are ready. |
| Gentle | Take a moment to see how you feel. |
| Playful | A little morning check-in. |

It is shown only for last night's result, once that has been calculated since the app opened, and not when there isn't enough data. The result, its reasons, its time and the reminders never change with the tone. The choice is a setting without anything about health, so **Delete saved data** leaves it.
