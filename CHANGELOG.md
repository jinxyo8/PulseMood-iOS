# Changelog

[简体中文](CHANGELOG.zh-CN.md)

The history of this repository starts with the version below. Earlier development happened in private.

## Unreleased

### Added
- Data audit of 90, 180 or 365 days of Health history, on four screens: Overview, Sampling, Coverage and Feasibility.
- Reports to share in English, Chinese and JSON.
- Explanations for every row and section, in both languages.
- The app's language can be chosen in the iPhone's Settings.
- Calibration summary: a preview of how often data is recorded, with counts in groups of five.
- On-device record: if you agree, the app keeps what it read and when it first saw it, and follows deletions in Health ([ADR-0004](docs/decisions/ADR-0004-on-device-record.md)).
- The main watch says whether you chose it or the app did. With an on-device record, your choice survives a restart, and you can go back to automatic.
- One value per night or day for overnight HRV, sleeping and resting heart rate, sleep duration and sleep regularity, or the reason there is none ([rules](docs/algorithms/baselines-and-trends.md)). Calculated from the on-device record and tested with made-up data.
- Personal baselines for those values: medians over 7, 30 and 90 days, how a day compares with the last 30, and how mature each baseline is. Never judged by later days.
- How reliable each value and each comparison is: High, Medium, Low or Unknown, always with the reasons and never as a number.
- Notes on gradual change: when one signal was higher or lower for a month than in the two months before. The limit was chosen on thousands of made-up histories, and the [results](docs/algorithms/gradual-change.md) include what it misses. Not checked on real data.
- Trends tab: these values with a chart of 30, 90 or 365 days, and a page for each day with today's data or what was known then ([rules](docs/algorithms/trends-screen.md)). It needs the on-device record.
- The rule for overnight recovery: six results in words, from HRV, sleeping heart rate and sleep duration ([ADR-0005](docs/decisions/ADR-0005-overnight-recovery.md)). The [simulation](docs/algorithms/overnight-recovery.md) says how often chance alone gives each result.
- Today tab: last night's result, the signals behind it and how old it is ([rules](docs/algorithms/today-screen.md)). It opens at once with the last result, which is saved on the iPhone without any measured value.
- **Data > Recovery results** counts the results on your past nights with four limits, to help choose one.
- One minute of breathing, from the Today tab or on the Apple Watch with taps on the wrist, and a reminder at a time you choose ([rules](docs/algorithms/breathing-and-reminders.md)). The reminder is off at first and doesn't depend on any measurement.
- **Data > Breathing suggestions** counts how often the app would have suggested a minute of breathing because of your nights. It never does.
- A small character on Today repeats the result. It moves only for a new one, and **Data > Character and tone** turns it off.
- **Data > Character and tone**: plain, gentle or playful, for one line below last night's result. It never changes the result ([rules](docs/algorithms/character-and-tone.md)).
- Mood tab: notes with one of five words, labels and a text, in a file of their own, with an export you start yourself. A weekly look back shows notes and nights next to each other and never links them ([rules](docs/algorithms/mood-notes.md)).
- Apple Watch app: the last result in words, its reasons one tap away, and the small character. It is off until you turn on **Data > Apple Watch**, and gets no measured value ([rules](docs/algorithms/apple-watch.md)).
- Watch face: the last result in a few words. It has a switch of its own in PulseMood on the Watch, off at first, and empties itself at noon ([rules](docs/algorithms/apple-watch.md#the-watch-face)).
- A command-line tool that prints a report from made-up data.

### Behaviour worth knowing
- There are four tabs now: Today, Trends, Mood and Data. Overview, Sampling, Coverage and Feasibility are in Data.
- A read that brings nothing back keeps the last report and marks it as old.
- A read that lost some data types says which, and lowers the results that need them.
- When a baseline has almost no spread, the interquartile range is tried before the result becomes Unknown ([ADR-0002](docs/decisions/ADR-0002-low-spread.md)).
- A reading deleted in Health also leaves the saved report, if the on-device record is on. Before, it stayed until the next read.
- If the main watch you chose has no data in a report, the report says so and uses the watch that recorded last. Before, no watch was the main one then. The algorithm version is now 0.1.2. Other results are the same.

### Tests
- 278 tests of the calculations and rules, 16 of the storage, and 20 button tests on a simulated iPhone.
- One session on a real iPhone with 22 checks: 18 passed, none failed, 3 were skipped because they weren't timed, and 1 didn't apply. What is still open is in the [roadmap](docs/roadmap/README.md#next).
