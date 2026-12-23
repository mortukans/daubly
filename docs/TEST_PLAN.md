# Daubly: test plan, round 1
Fill in Result (pass, fail, blocked) and Note. Copy the finished table into DEV_REPORT.md. "Demo" means launch with `-demoData -noAds -skipOnboarding`.

## A. Must pass before TestFlight
| # | Test | Expected | Result | Note |
|---|---|---|---|---|
| A1 | `swift test` in `ios/Core` | all green, no fixture edited | | |
| A2 | Fresh install, onboarding, own photo to first painted region | under 60 seconds, no paywall, no ad | | |
| A3 | Convert 10 real photos: 3 faces, 2 pets, landscape, building, night, group, 48 MP | recognisable, no crash; attach all results; note seconds and memory | | |
| A4 | Portrait, landscape, EXIF rotation, HEIC, screenshot, transparent PNG | never turned or squashed | | |
| A5 | Every region of one picture can be painted by tapping at normal zoom | yes, without a fight | | |
| A6 | One finger paints, two fingers move and zoom, 3 minutes of rough use | never paints while moving, never moves while painting | | |
| A7 | Drag quickly over 30 regions | all matching ones filled, no others | | |
| A8 | Finish a picture completely | the last region is always findable, celebration plays once | | |
| A9 | Hints | lead to an unpainted region of the colour, counted right | | |
| A10 | Paint 50 regions, kill the app, reopen | all 50 are there | | |
| A11 | Edges at 12× zoom | no gaps, no overlaps between neighbours | | |
| A12 | Time-lapse and picture export | plays in Photos and in a chat app, mark only in the free version | | |
| A13 | Cancel conversion and time-lapse in the middle | stops within 1 s, no leftovers | | |
| A14 | Print kit on A4, A3 and Letter; print one | tiles match, lines thin, numbers readable, legend complete | | |
| A15 | Free limits: fourth photo, 17 colours, print kit | friendly sheet, nothing lost | | |
| A16 | Buy yearly, monthly, lifetime with the StoreKit file; restore; expire; refund | Pro turns on and off, pictures above the limit stay usable | | |
| A17 | Paywall | price, trial length, renewal text, close button visible at once, Restore, Terms, Privacy work | | |
| A18 | Consent (EEA debug), tracking prompt, ads with test units | right order, never while painting | | |
| A19 | Own photo on the easel: hold the eye button, also zoomed in | photo lies exactly on the canvas, disappears on release | | |
| A20 | Print kit from the easel, from a finished picture, and back | same screen, painting unchanged | | |

## B. Quality
| # | Test | Expected | Result | Note |
|---|---|---|---|---|
| B1 | Every screen next to its design PNG, light and dark | no difference above 4 pt, right colours and fonts | | |
| B2 | Painting feel | paint starts under the finger within a blink, 60 fps with 2,000 regions; note the device | | |
| B3 | Pots | level and lid agree with the progress | | |
| B4 | Smallest iPhone, and text size XXL | nothing cut off, paint box usable | | |
| B5 | All languages | no cut words, plurals right | | |
| B6 | VoiceOver | choose a colour, hear how many are left, paint with the action "paint next" | | |
| B7 | Colour-blind patterns | two similar colours can be told apart | | |
| B8 | Reduce Motion, sound off, haptics off | respected | | |
| B9 | 20 pictures in the gallery | scrolls smoothly, memory stable | | |

## C. Recordings to return
1. Photo to first painted region. 2. Two minutes of painting with zoom. 3. Finishing and time-lapse. 4. Print kit. 5. Limit sheet, paywall, restore. 6. Ads flow.
