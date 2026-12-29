# Contributing

[简体中文](CONTRIBUTING.zh-CN.md)

Thanks for looking. Bug reports, questions and corrections to the methods are welcome as issues.

The project uses the [Apache License 2.0](LICENSE). Unless you say otherwise, anything you submit for inclusion is under the same license. For a larger change, please open an issue first.

## Never post health data

Git and GitHub keep old versions, so deleting something later doesn't remove it.

- No real readings, reports, calibration summaries, Health exports or screenshots of your own results. This covers code, issues, pull requests and logs.
- Use made-up data. In the app, tap **Use sample data**. In code, use `SyntheticData`.
- Every screenshot must show "This is made-up sample data, not yours." or come from the automated tests.
- No signing teams, certificates, provisioning profiles, keys or `.env` files.

`.gitignore` and a small check in the Core workflow catch the most likely accidents. They don't replace looking at your own changes.

## Branches

| Branch | For |
| --- | --- |
| `main` | Always builds and passes the tests. Changed only through pull requests |
| `feature/*` | New work |
| `fix/*` | Bug fixes |
| `spec/*` | Algorithm and design documents |
| `qa/*` | Test plans and tests, with made-up data only |

Keep each pull request to one thing that can be reviewed alone. The owner decides what is merged.

## Tests

    swift test --package-path Packages/PulseMoodCore
    swift test --package-path Packages/PulseMoodStore   # Mac only

| Check | Runs on | When |
| --- | --- | --- |
| Core result | `ubuntu-24.04` | `Packages/PulseMoodCore` or its workflow changed |
| App result | `macos-26` and `macos-15` | Button tests and storage tests. App code, package sources, the project or its workflow changed |
| Build with Xcode 27 | `xcode-27` | The same. Not required, because these machines are often all taken |

The first two start on every pull request and pass quickly when their part didn't change. The button tests use Xcode 26 and iOS 26 for now, because of [a problem with GitHub's Xcode 27 machines](https://github.com/actions/runner-images/issues/15553). If GitHub has no Mac free, run the job again later. New rules need a test, including one on each side of any threshold. To see what a change does to the speed and memory of reading the on-device record, start the workflow "Measure reading" on your branch by hand. What needs a real iPhone is listed in the [iPhone checklist](docs/testing/iphone-checklist.md).

## Changing a method

Thresholds and formulas are documented in `docs/algorithms`. Change the document in the same pull request as the code. A larger change needs a decision record in `docs/decisions`.

Wording in the app stays neutral: it describes data and never diagnoses. All text exists in English and Simplified Chinese.
