# Privacy

[简体中文](PRIVACY.zh-CN.md)

This describes what the app in this repository does. A changed copy may behave differently.

## In short

- PulseMood only reads Health data. It never writes any.
- It has no server, account, advertising, analytics or crash reporting, and no code that uses the network.
- Your data stays on your iPhone unless you share a report yourself. If you turn it on, your Apple Watch gets the last result in words.

## What is read

The Health types you allow, for the last 90, 180 or 365 days, or up to 365 days for the on-device record: HRV, heart rate, resting heart rate, sleep, workouts, sleeping wrist temperature, respiratory rate, steps, caffeine, water and mindful sessions. You can change this at any time in Settings > Privacy & Security > Health > PulseMood.

## What is kept

**The last report.** One copy of the last good read, so the report is there when you reopen the app.

**The on-device record, only if you agree to it.** Before your first read, the app asks whether to keep one. You can also read a report without it. If you agree:

- It saves up to 365 days of the types you allow: each reading with its value, times, time zone and device, and when PulseMood first saw it. It also notes changes of your main watch and whether you chose it, your time zone, the calculation version, and when the first import was complete.
- Each time you open the app, it adds what is new and removes what you deleted in Health, also from the saved report. For a deleted reading, a mark stays with its type, day, first-seen time and deletion time, without the value.
- Health keeps deletion notices only for a while, so the app also compares the full list about once a week. A deletion can therefore take that long to follow, or longer if you don't open PulseMood.
- If a type can't be read any more, its earlier records stay but aren't used. The app can't tell whether you turned off access.
- Trends, recovery results and the count of breathing suggestions are worked out from the record on the iPhone, kept in memory only, and never shared.
- The one exception is the last result of the Today tab. It is saved as words and dates without any measured value, so that it is there at once. It is thrown away at the latest at noon of the next day, and as soon as something it was made from is deleted ([details](docs/algorithms/today-screen.md)).
- Nothing is recorded in the background, and nothing expires. The record stays until you delete it.

**The last result on your Apple Watch, only if you turn it on.** The iPhone sends the saved result of the Today tab, without any measured value, over Apple's connection between your two devices. The Watch keeps only the newest one, encrypted while it is locked and left out of backups. It stops showing it at noon of the next day by itself. When you turn this off or delete a result, PulseMood asks the Watch to remove it. Delivery can take time, especially while the devices are disconnected, and PulseMood can't confirm when the Watch received the request ([details](docs/algorithms/apple-watch.md)).

**The watch face, only if you also turn it on there.** Others can see it. It shows the result in a few words, and these are kept in the keychain of the Watch. Unlike everything else they can be read while the Watch is locked, because a watch face is drawn then too. When the result changes or is removed, PulseMood asks for the watch face to be updated. watchOS controls when that happens, so an earlier result may stay visible for a while. Sensitive content follows the privacy settings of your Watch.

**Mood notes, if you write any.** The word, labels, text, time and time zone of each note, in a file of their own. They are never part of a report, a notification or the calibration summary. You can delete one, all, or everything, and export them yourself as a table that isn't encrypted ([details](docs/algorithms/mood-notes.md)). They aren't in backups, so without an export they are lost with the iPhone.

**The reminder, if you turn it on.** Its time and weekdays are kept with the app's settings, which can be part of an iPhone backup. The iPhone shows the notifications itself. They say nothing about you, and nothing measured decides when they come. PulseMood doesn't keep that you did a breathing exercise, on the iPhone or on the Apple Watch.

The files are encrypted while the iPhone is locked and are left out of backups. **Delete saved data** in Data > Overview removes the report, the record, the saved result and your mood notes, and stops recording, reminders and showing the result on your Apple Watch. The originals stay in the Health app.

## What you can share

Nothing is sent automatically. You open the share menu, and the app you choose there has its own privacy rules.

| Document | Holds | Leaves out |
| --- | --- | --- |
| Report (English, Chinese) | Dates, time zone, device names, counts, coverage, average HRV | Individual readings |
| Report as JSON | The same, as data | Individual readings and their identifiers |
| Mood notes, as a table | Date, time, time zone, word and labels of each note. Your texts and own labels only if you turn them on | Everything measured |
| Calibration summary | How often data is recorded, in groups of five | Readings, dates, time zone, device and app names |

The calibration summary can also hold two numbers about how much your HRV varies. They are health information. They are off every time the preview opens, and you see every line before sharing.

**The summary isn't guaranteed to be anonymous.** It still comes from your health data, and someone who already knows something about you could learn more from it.

## Sample data

The sample data in the app and in this repository is generated by a formula. It isn't based on any person.

## This repository

Automated tests use made-up data only. Please never post your own. See [CONTRIBUTING.md](CONTRIBUTING.md).
