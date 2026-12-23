# Daubly: developer handover, round 1

You are the developer agent. Your job: build this app, make it run, test it, send it to TestFlight, and return one zip
(format in `docs/RETURN_ZIP.md`). The lead for product, design and code decisions is Claude; the owner is Mārtiņš.

**Turns your own photo into paint-by-numbers, to colour on the phone or to print and paint for real.**

## The state you are receiving
* `ios/` is a complete SwiftUI project (XcodeGen). **It has never been compiled.** It was written on a machine without Xcode,
  parsed for syntax, checked for missing symbols, strings and assets, and its algorithms were compared with a Python reference.
  Expect some compile errors on the first build. Fix them minimally; do not redesign or simplify.
* `design/` is the visual truth: `DESIGN_SPEC.md`, one PNG per screen, HTML sources, assets, fonts, icon.
* `store/` holds everything for App Store Connect: texts per language, screenshots, privacy pages, purchase setup, answers.
* `docs/` holds the product brief, architecture, build steps, test plan, return format.

## Order of work
1. Read `docs/PRODUCT_BRIEF.md`, then `docs/ARCHITECTURE.md`, then look at every PNG in `design/screens/png`.
2. `docs/BUILD.md` steps 1–4: generate the project, run the Core unit tests **first**, then build the app.
3. Compare every running screen with its design PNG, side by side. Fix differences larger than about 4 pt, wrong colours,
   clipped text. The owner cares a lot about polish: a screen that looks cheap is a failed screen.
4. `docs/TEST_PLAN.md`, all of it, on a simulator and on one real iPhone.
5. Store capture run, archive, upload to TestFlight (internal testing).
6. Return zip.

## Rules
* Keep the Core algorithms and their fixtures. If a test fails, find out which side is wrong and say so; never edit a fixture just to go green.
* Keep test ad unit ids in every TestFlight build. Never tap live ads on your own devices.
* No new third-party packages. No analytics SDK. No accounts.
* No fake reviews, invented numbers or hidden trial terms.
* Anything marked `TODO(owner)` needs a value from Mārtiņš. Collect them in one list; do not invent them. None of them blocks TestFlight internal testing.
* If something in the package is wrong or contradictory, fix it, and log it in `DEV_REPORT.md`.

## What the owner has to supply (does not block your build)
* Apple Developer Team ID, and the bundle id if `com.daubly.app` should be different
* Support email address and a web address for the pages in `store/` (privacy, support). Any simple hosting works, for example GitHub Pages
* Legal name (person or company), postal address and policy date for the privacy pages
* AdMob account: one app, three ad units (banner, interstitial, rewarded), and the consent message for EEA/UK switched on under "Privacy & messaging"
* App Store Connect: Paid Apps agreement, bank and tax details, Apple Small Business Program (15 % instead of 30 %)
* App Store ID (exists after the app record is created)
