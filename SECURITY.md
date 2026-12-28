# Security

[简体中文](SECURITY.zh-CN.md)

## Report a problem

Please report privately: on this repository's **Security** tab, choose **Report a vulnerability**. Don't open a public issue for it.

Describe the steps and what could happen. Use made-up data only. Never send real health data, even privately.

This is a personal project, so there is no promised response time.

## What matters most

- Health data leaving the iPhone without the user sharing it.
- Saved data that can be read while the iPhone is locked, or that ends up in a backup.
- A calibration summary that reveals a reading, a date, a device or a small count.
- Data that survives "Delete saved data".
- A workflow in this repository that could leak a token or run untrusted code with extra rights.

## Versions

Only the newest version on `main` gets fixes.
