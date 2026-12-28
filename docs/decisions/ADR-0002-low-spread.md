# ADR-0002: When readings hardly vary

[简体中文](ADR-0002-low-spread.zh-CN.md)

- **Status:** accepted, December 2026. In the app since 0.1.

## Context

A reading is compared with the usual by dividing by the spread. When many readings are the same, the median absolute deviation (MAD) can be zero or nearly so. Dividing by it would turn a tiny difference into a huge score, or fail.

A fixed minimum would avoid that, but it would invent a spread that the data doesn't show.

## Decision

For HRV, analysed as ln(SDNN):

1. If the MAD is at least 0.01, use 1.4826 × MAD.
2. Otherwise, if the interquartile range (IQR) is above zero, use IQR / 1.349.
3. Otherwise the result is Unknown, with the code `zero_dispersion`.

Both factors make the measure equal to the standard deviation for normally distributed data. No made-up value is ever used.

## Consequences

- Some people with very steady readings get no result. That is better than a wrong one.
- The IQR sees the middle half of the data, so it can still work when the MAD is zero.
- Sleep and heart rate will use their own limits. See [ADR-0001](ADR-0001-baselines-and-trends.md).
