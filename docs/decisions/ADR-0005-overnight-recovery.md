# ADR-0005: Overnight recovery in words, from three votes

[简体中文](ADR-0005-overnight-recovery.zh-CN.md)

- **Status:** accepted, December 2026. The rule is built and tested with made-up nights. The app doesn't show it yet, and the limit is provisional.
- **Full rule and simulation:** [overnight recovery](../algorithms/overnight-recovery.md)

## Context

v0.3 should say in one line how the last night compares with the usual, on the iPhone and later on the Apple Watch. The first specification had a score from 0 to 100, with weights of 50, 30 and 20% for HRV, resting heart rate and sleep. Those weights were never checked. A score also looks more exact than a few readings a night allow, and one strong signal can hide another.

## Decision

1. **Words, no number.** There are six results: more than usual, less than usual, about usual, one signal changed, signals disagree, and not enough data.
2. **Three votes.** Overnight HRV, sleeping heart rate and sleep duration each vote when they are clearly away from the user's last 30 nights. "More" and "less" need two that agree and none against them.
3. **Longer sleep never votes "more".** It may be catching up on lost sleep.
4. **One signal alone has its own result.** Calling it "about usual" could reassure wrongly, and calling it "less" would claim too much. An extreme value doesn't get stronger words.
5. **HRV and heart rate are both needed.** What can't be relied on never votes and is never told as usual. Without a sleep duration the other two decide, and the result is less certain.
6. **Result, certainty and age are kept apart.** Each is shown on its own.
7. **It sits on top of v0.2.** Daily values, baselines and Trends don't change. The rule has a version of its own.
8. **The limit of 1.0 is provisional.** It is decided after the results have been counted on the user's own past nights, on the iPhone only. It isn't tuned to make the results look good.

## Consequences

- Every result can be explained in one sentence that names the signals.
- With 1.0, a single changed signal is about as common as a usual night, even if nothing happened, and most mornings bring another result than the day before. The words must stay calm, and the app must not suggest that each change means something.
- A slow change is hardly noticed, because the usual moves along. The note on [gradual change](../algorithms/gradual-change.md) covers that.
- Trends and this rule can word a small change differently, because one uses ranks and the other spreads. They never say the opposite.
- Three small changes in the same direction stay unnoticed.
- The result is still personal health information, even without a number. It is treated like the record: it goes when the record goes.
