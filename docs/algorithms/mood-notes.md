# Mood notes and the weekly look back

[简体中文](mood-notes.zh-CN.md)

What the user writes about how they feel, and what the watch measured. **PulseMood keeps the two apart and never looks for a link between them.** Notes change no result, and no result changes a note.

## A note

- One of five words: calm, focused, anxious, drained, wired. They have no order, no score and no colours. None is better than another.
- If wanted: labels (work, exercise, caffeine, social, travel, physical discomfort, late night, or the user's own) and a text of up to 500 characters.
- Any number a day, and none is fine too. The app never asks why a day has no note, and nothing reminds of it.
- Each note keeps the time the user gives, never in the future, the time zone and the day there, and when it was written down. More than an hour later, it says "Added later". A flight afterwards doesn't move it to another day.
- Notes can be changed and deleted one by one. A label taken off the list stays on older notes.

## Where notes are

- In a file of their own on the iPhone, encrypted while it is locked and left out of backups. **A lost or new iPhone therefore means lost notes, unless they were exported.**
- A text or label that is too long isn't saved and never cut. The page says how much is too much.
- A change is on screen only once it is on disk. A file that can't be read, or comes from a newer version, is never overwritten.
- They are never in a report, the calibration summary, a notification or a log, and never go to the Watch. The page is covered when the app isn't in use, so the app switcher doesn't show it.
- **Delete all notes** removes the notes and the user's own labels. **Delete saved data** removes them with everything else, also if the app is ended halfway: the next start finishes it. Everything open on the Mood tab starts again then, also what was typed.

## The export

**Mood > Export notes** makes a table (CSV) of all notes, apart from every other report. The page shows every row first. The user's own words, which are the texts and the names of their own labels, are left out unless a switch is turned on, and that is off every time the page opens, also after another tab.

The iPhone writes the file straight to the place the user picks. PulseMood makes no temporary file and keeps no copy. The file isn't encrypted, and deleting in PulseMood doesn't reach it. A text that begins like a formula is marked, so that a spreadsheet doesn't run it.

## The weekly look back

It covers finished weeks from Monday to Sunday, in two parts:

| What you noted | What your watch measured |
| --- | --- |
| Days with and without a note | Nights with and without a [result](overnight-recovery.md), and the reasons, which can overlap |
| For each word, on how many days it appears | How often each result appears |
| The same for each label | For HRV, sleeping heart rate and sleep duration: on how many of the nights with a result it could be compared, and on how many it was higher, lower or close to usual |

- **Each part needs at least 4 days or nights of its own.** With fewer it only says so. One part never stands in for the other.
- Days outside the calculated history are counted as not calculated, never as nights without sleep.
- With sample data on screen, the user's own notes aren't shown.
- Days are counted, not notes. A day with several notes can count for several words, so the numbers can add up to more than 7. The page says so.
- A note belongs to the day it had where it was made, a night to the day of waking up. Weeks with a clock change or a flight follow from that.
- Below both stands one line: "These are shown next to each other. PulseMood doesn't know whether one has to do with the other." There is no chart that combines them, no correlation, no reason and no advice.

## Not checked yet

- On a real iPhone: the encryption, the backup, the cover in the app switcher, and saving the file.
