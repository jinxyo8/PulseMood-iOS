# Changelog

[简体中文](CHANGELOG.zh-CN.md)

The history of this repository starts with the version below. Earlier development happened in private.

## Unreleased

### Added
- Data audit of 90, 180 or 365 days of Health history, on four screens: Overview, Sampling, Coverage and Feasibility.
- Reports to share in English, Chinese and JSON.
- Explanations for every row and section, in both languages.
- The app's language can be chosen in the iPhone's Settings.
- Calibration summary: a preview of how often data is recorded, with counts in groups of five. Not yet checked on a real iPhone.
- A command-line tool that prints a report from made-up data.

### Behaviour worth knowing
- A read that brings nothing back keeps the last report and marks it as old.
- A read that lost some data types says which, and lowers the results that need them.
- When a baseline has almost no spread, the interquartile range is tried before the result becomes Unknown ([ADR-0002](docs/decisions/ADR-0002-low-spread.md)).

### Tests
- 69 tests of the calculations and 7 button tests on a simulated iPhone.
