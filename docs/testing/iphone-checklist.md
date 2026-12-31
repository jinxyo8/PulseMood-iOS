# iPhone checklist

[简体中文](iphone-checklist.zh-CN.md)

For anyone who tests PulseMood on their own iPhone. Automated tests can't check real Health data, permissions or network silence.

## Before you share anything

| Fine to share | Keep on your own devices |
| --- | --- |
| Pass or fail, error messages, iPhone model, iOS and Xcode versions | Screenshots of real results |
| Screenshots that say "This is made-up sample data, not yours." | Shared reports, calibration summaries, Health screens and exports |

Never put a health value in an issue or pull request. Git keeps old versions, so deleting a file later doesn't remove it. If a layout problem shows up with real data, tap **Use sample data** and take the screenshot there.

## Set up

Follow "Run it" in the [README](../../README.md). Then:

- Before you first open the app, turn on **Settings > Privacy & Security > App Privacy Report**. It records only what happens afterwards.
- Once the app is installed, press Stop in Xcode and open PulseMood from its icon.
- Reports differ on whether a free Apple Account can sign an app that uses Health. If Xcode refuses, note its exact message.

## With made-up data

| ID | Do this | Expected |
| --- | --- | --- |
| B1 | Open the app and look at the four tabs and the pages in Data | Today and Trends say "No on-device record". Data > Overview offers **Read Health data**. Sampling, Coverage and Feasibility say "No audit yet" |
| B2 | Tap **Use sample data** | Results appear, every tab says the data is made up, and no Health permission is asked for |
| B3 | Scroll each tab to the end | Nothing is cut off, overlapping or hidden behind the tab bar |
| B4 | Repeat with 180 and 365 days | Both finish, and the dates get longer |
| B5 | Tap several rows and section titles | Each opens an explanation that matches the row |
| B6 | Use dark mode, then the largest ordinary text size | Everything stays readable |
| B7 | Switch the app to Chinese in **Settings > Apps > PulseMood > Language** | All screens, explanations and shared reports follow |
| B8 | In Feasibility, share each report to Files and open it | Each file opens and isn't empty |

## With your own Health data

Note only pass or fail.

| ID | Do this | Expected |
| --- | --- | --- |
| C1 | Choose 90 days and tap **Read Health data**. Read the permission screen first | It asks to **read** only |
| C2 | Allow all types, and all history if asked | Results appear and the made-up data notice goes away |
| C3 | Compare types, dates and devices with the Health app | They match what you know. Types you never recorded say that there is no readable data |
| C4 | Compare a recent night with Health | It counts once, even across midnight |
| C5 | Read 365 days | It finishes without a crash |
| C6 | Close the app fully and reopen it | The last report is there |
| C7 | Start reading 365 days, lock the iPhone at once, and unlock after 30 seconds | The read finishes or shows a clear message. **Read again** works |
| C8 | Turn off Heart Rate for PulseMood in the Health permissions, then read again | The report says that heart rate is no longer readable, lowers results that need it, and doesn't guess why |
| C9 | Turn off every type, then read again | The last report stays and is marked as old, also after reopening the app |
| C10 | Allow everything again and read again | The old and missing notices go away |
| C11 | If two watches are listed, tap the other one | It becomes the main watch, "chosen by you", and the results update |
| C12 | With an on-device record, close the app fully and reopen it. Then tap **Choose the main watch automatically** | The choice is still there. Then the label says "automatic" |

## Calibration summary

| ID | Do this | Expected |
| --- | --- | --- |
| S1 | In Feasibility, open **Calibration summary** | Every line is shown. No date, device name or health value appears |
| S2 | Compare the conclusions with the Feasibility tab | Each one shown is the same |
| S3 | Turn on "Include night-to-night HRV variation", then off again | Its lines appear, labelled as coming from health data, then go away |
| S4 | Open the share menu and cancel | Nothing is sent |

## On-device record

Start with a saved report from the version before, if you can.

| ID | Do this | Expected |
| --- | --- | --- |
| R1 | Install over the older version and open it | The old report is there. Overview shows no "On-device record" |
| R2 | Tap **Read again** and choose **Only read this report** | A new report, and still no record |
| R3 | Tap **Read again** and choose **Read and keep a record**. Note how long it takes | "Recording since" shows today, then "Last updated" appears |
| R4 | Close the app fully and reopen it | The update is clearly faster than the first |
| R5 | In Health, add a water entry dated yesterday. In PulseMood, tap **Read again** and note the number of days on the Dietary Water row | It is one higher than before, if yesterday had no water |
| R6 | Delete that entry in Health and reopen PulseMood without reading | The number goes back by itself |
| R7 | Tap **Delete saved data**, read and keep a record again, and lock the iPhone during the first update. Unlock after 30 seconds and reopen the app | It continues and ends with "Last updated". No crash |
| R8 | Turn off one type in the Health permissions and reopen PulseMood | The record says that this type can't be read now. Turn it on again and reopen: the note goes away |
| R9 | Repeat R5 and R6. While the record updates after the deletion, look at the share buttons in Feasibility | They are off or the report is already without the entry. This may be too quick to see. If so, note "too quick" |
| R10 | Tap **Delete saved data**, then close the app fully and reopen it, twice | No report, no "On-device record", and no update starts by itself |

## Today

These need the on-device record. Note pass or fail, never the result itself.

| ID | Do this | Expected |
| --- | --- | --- |
| TD1 | In the morning, open **Today** after a night with the watch | "Last night" with a result, or "Not enough data" with the reason |
| TD2 | Tap each of the three signals | The page of that day opens and doesn't contradict the word on Today |
| TD3 | Close the app fully and reopen it | The same result is there at once |
| TD4 | Open it on a day after a night without the watch, before and after noon | Before noon, the night before with its date. After noon, "No new night" |
| TD5 | Tap **Delete saved data**, close the app fully and reopen it | "No on-device record". The result doesn't come back |
| TD6 | Open **Data > Recovery results** and look at 30, 90 and 365 days | Counts for four limits. Nothing can be shared |

## Breathing and the reminder

| ID | Do this | Expected |
| --- | --- | --- |
| BR1 | In **Today**, tap **Breathe for a minute**, then **Start** | A light tap at each change. It ends by itself after a minute |
| BR2 | Start again and lock the iPhone after 10 seconds. Unlock it | "Stopped". It doesn't go on by itself |
| BR3 | Turn on **Remind me**, allow notifications, and choose a time two minutes from now. Lock the iPhone | One quiet notification at that time, with nothing about you |
| BR4 | Tap the notification | The exercise is open but hasn't started |
| BR5 | Choose a time two minutes from now, then turn the reminder off and lock the iPhone | No notification |
| BR8 | Turn the reminder off and close the app fully at once. Open it again, then wait for the time | No notification |
| BR6 | Turn it on, then turn off notifications for PulseMood in Settings and go back | The app says that the iPhone doesn't let it |
| BR7 | Open **Data > Breathing suggestions** and look at 30, 90 and 365 days | Counts for two rules. No suggestion is ever shown |

## Tone and mood notes

| ID | Do this | Expected |
| --- | --- | --- |
| M1 | In **Data > Character and tone**, choose another tone and open **Today** in the morning. Then turn off **Show character** | One line below the result changes, nothing else. Beside a result with a date there is no such line, and the character stands still. Turned off, it is gone and the words stay |
| M2 | In **Mood**, write a note with a label and a text. Close the app fully and reopen it | The note is there |
| M3 | Open the app switcher from the list, an open note and the export | The page is covered each time |
| M4 | **Export notes**, save the file and open it in Files | It matches the preview, without your texts unless you turned them on |
| M5 | After a finished week with a missing night, open **Weekly look back** | Two separate parts. Nights with a result, without one and not calculated add up to 7. With fewer than 4 days or nights, a part only says so |
| M6 | Leave **Export notes** open, go to **Data > Overview** and tap **Delete saved data** | The question names the mood notes. Afterwards the Mood tab is empty and the export is closed |
| M7 | Write a note, lock the iPhone for a minute, unlock it and change the note | The change is saved. This doesn't check the encryption or the backup, which stay open |

## Trends

These need the on-device record, with its first update finished. Compare on the iPhone only and note pass or fail, never the numbers.

| ID | Do this | Expected |
| --- | --- | --- |
| T1 | Open **Trends**. Note how long it takes until the signals appear | Five signals, or a reason for each one without a value. Note only the seconds |
| T2 | Compare the newest resting heart rate and sleep duration with the same day in Health | Resting heart rate is the same. Sleep duration is about the same, without naps |
| T3 | Look at the date line of each signal | Nothing older than last night or today is presented as new |
| T4 | Open a signal and choose 30, 90 and 365 days | The chart changes, gaps stay gaps, and nothing freezes |
| T5 | Open a day from before you kept the record, and choose **Known that day** | It says that PulseMood had no complete record by then |
| T6 | Do the same for today | Results appear |
| T7 | In Health, delete a made-up entry you added for this test, then reopen PulseMood and look at Trends | Trends goes away or shows that it is calculating, then comes back |
| T8 | Lock the iPhone while Trends is calculating. Unlock after 30 seconds | It finishes by itself. No crash |
| T9 | Read all pages of one signal in Chinese, then with the largest ordinary text size | No English sentences left, and nothing cut off |

## No network use

| ID | Do this | Expected |
| --- | --- | --- |
| D1 | Open a website in Safari, then check **App Network Activity** in the App Privacy Report | Safari is listed, so the report is recording |
| D2 | Look for PulseMood in the full list | It isn't there. If it is, note each domain. That is a failure |
| D3 | Turn on Airplane Mode with Wi-Fi off, then read 90 days | Everything works the same |

## Deleting

| ID | Do this | Expected |
| --- | --- | --- |
| E1 | Tap **Delete saved data** and cancel | Nothing changes |
| E2 | Tap it again and confirm | All results and the on-device record are gone |
| E3 | Reopen the app, and check Health | PulseMood is still empty, and nothing in Health has changed |

Delete the files you saved during the test.

## Report the result

Open an issue with the commit you tested, iPhone model, iOS and Xcode versions, and pass, fail, blocked or skipped for each ID. For a failure, add the steps, what you expected and the exact words on the screen. Security problems go through [SECURITY.md](../../SECURITY.md) instead.
