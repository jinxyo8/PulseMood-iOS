# ADR-0004: An on-device record, only after agreeing to it

[简体中文](ADR-0004-on-device-record.zh-CN.md)

- **Status:** accepted, December 2026. In the app. The Trends tab is made from it.

## Context

Baselines need to know what the app knew on a given day. Health only shows today's copy, which may have been revised since. The app therefore has to note for itself what it read and when, and that note grows into a year or more of health data on the iPhone.

## Decision

1. **Ask first.** The record starts only after the user agrees, before the first import. An update of the app doesn't start it, and reading a report without a record stays possible.
2. **First seen means first stored.** The first import covers up to 365 days, and all of it counts as first seen at that moment, never earlier. Reading something again doesn't change its time.
3. **Small steps, all or nothing.** Each batch is saved in one transaction with the position it reached. After an interruption the app continues from there. Updates run only while the app is active and the iPhone is unlocked. Leaving the app stops them, and coming back continues them.
4. **Kept until deleted.** Nothing expires. A deletion in Health removes the reading from the record and from the saved report. The record keeps a mark with the type, day, first-seen time and deletion time, without a value or identifier.
5. **A full comparison every seven days, for each type.** Health keeps its deletion notices only for a while, so the record is also compared with the full list. Seven days is provisional. Nothing is removed until the whole list has been read, and only for the period the app is sure it can see.
6. **Missing isn't deleted.** If nothing of a type can be read any more, or only its recent part, HealthKit doesn't say why. The records stay but are marked as not to be used, until they can be read again. Looking back leaves them out and calls the answer incomplete.
7. **Settings are noted too.** Changes of main watch, parameter version and time zone are added to a log with their dates.
   - The main watch has two notes: the one the user asked for, or "automatic", and the one really in use. They differ when the chosen watch has no data. A time without any watch is noted too.
   - A choice counts from the moment it is made and never changes earlier days. It stays until the user picks another watch or goes back to automatic. If it can't be saved, the app says so and tries again, keeping the time of each choice.
   - The time zone is saved in the same step that starts the record.
   - The end of the first import is noted once. Nothing is calculated from the record before that. For records from earlier versions, the last sync before the note counts.
8. **SwiftData, in its own package.** `PulseMoodStore` keeps the files encrypted while the iPhone is locked and out of backups. The rules stay in `PulseMoodCore`, so they are tested on Linux.

## Consequences

- Looking back is exact only from the day the record starts.
- A deletion may reach the record up to a week late if Health has already dropped its notice, and later if PulseMood isn't opened.
- If the app stops between cleaning the record and cleaning the report, a list of what is still to remove survives. The report isn't shown before that is done, and sharing is off while a deletion is being applied. A file that was already shared, or a share menu that is already open, can't be called back.
- **Delete saved data** first leaves a mark on disk. Until both the record and the report are gone, nothing is shown, shared, read or recorded. Opening the app, reading, or tapping it again tries once more.
- On iOS 27, a build that can't find out how much history is shared doesn't compare the earliest part it can read. A deletion there may go unnoticed.
- After a deletion, the store is written afresh so that the old bytes don't stay in its files. If that can't finish, the next update tries again. This isn't a promise about the storage chip.
- Records started before the last two points of 7 existed don't say who chose the watch, so it counts as automatic. Their time zone was noted a little later, so it is marked as uncertain and never replaced by the iPhone's zone of today.
- Two watches of the same model can look the same to the app, because Health gives only the model. It doesn't use anything more identifying.
- Reports are still read directly from Health, so their results haven't changed.
