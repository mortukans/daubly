# What to send back

One zip named `Daubly_return_r1.zip`. Claude reviews it and answers with a fix package. The more complete it is, the fewer rounds we need.

```
Daubly_return_r1/
  DEV_REPORT.md            the filled-in template below
  source/                  the full project as it builds now (no DerivedData, no .build, no secrets)
  changes.diff             git diff against the handover (make the first commit before touching anything)
  screenshots/light/       every screen, iPhone Dynamic Island medium or large, same file names as design/screens/png
  screenshots/dark/
  screenshots/small/       main screens on the smallest iPhone available (SE class)
  screenshots/xxl_text/    main screens at accessibility text size XXL
  screenshots/languages/   home + paywall in every shipped language
  recordings/              the flows listed in docs/TEST_PLAN.md, 30 to 60 s each, mp4, one flow per file
  tests/                   xcresult summary as text: passed, failed, skipped, with names
  logs/                    build warnings, any crash log
```

## DEV_REPORT.md template
1. TestFlight build number, version, date, iPhone models and iOS versions tested.
2. Compile errors fixed: file, cause, fix (one line each).
3. Test plan results: number, pass or fail, note. Copy the table from `TEST_PLAN.md`.
4. Differences from the design that remain, with screenshot names.
5. Bugs open: steps, expected, actual, how often, severity (blocker, major, minor).
6. Decisions you made that the package did not cover.
7. App size, cold launch time, memory in the heaviest screen.
8. Open `TODO(owner)` values.
Be blunt. A bug you hide costs a round; a bug you report costs an hour.
