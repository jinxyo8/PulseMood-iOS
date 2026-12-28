# Acceptance cases

[简体中文](acceptance-cases.zh-CN.md)

Each case is an automated test in `AcceptanceTests.swift` and uses made-up data only.

| Case | What must hold |
| --- | --- |
| TC-01 | No readable data is reported neutrally and never crashes. Days that weren't shared don't count as missing |
| TC-02 | Overlapping sources collapse to the main watch. Two trackers on one night count once |
| TC-03 | A night across midnight belongs to one day, the day of waking |
| TC-04 | One resting heart rate per day after import. Inserting, repeating, deleting and replacing readings all work |
| TC-05 | Daylight saving and travel never give a negative time between readings |
| TC-06 | The same input gives exactly the same output, byte for byte |
| TC-07 | The report holds no identifiers. That the app sends nothing has to be checked on an iPhone |
| TC-08 | Ninety nights reach the top maturity tier without 120 readings |
| TC-09 | No spread in the data never causes a division by zero |
| TC-10 | Overlapping coverage periods merge |
| TC-11 | After a ten-hour gap the result is Unknown, and the gap is never filled in |
| TC-12 | A workout that arrives late still marks the HRV readings after it |
| TC-13 | Importing history sends no notifications |
| TC-14 | A deleted reading takes everything calculated from it along |
| TC-15 | A new watch model or system version is marked |

Other tests cover the calibration summary, the explanations, missing types and the command-line tool. Button tests run on a simulated iPhone. What only a person can check is in the [iPhone checklist](iphone-checklist.md).
