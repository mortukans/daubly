# Review R0: independent read of the uncompiled code

23 December 2026. All 63 app files, 24 Core files (of the generated `PaintNames.swift` only the code, not every name) and 8 test files were read in full, together with the C and Python reference, `project.yml`, the StoreKit file, the tools and the store texts.
**No compiler, no simulator, no device.** Everything below comes from reading. "Fixed" means changed in the source, not proven by a build.

## Fixed

### Blocker
| # | File | Problem | Fix |
|---|---|---|---|
| B1 | `Rendering/EaselLayers.swift` (`FlowLayer`) | A stored property called `duration` in a `CALayer` subclass. `CALayer` already has `duration`, so this does not compile | Renamed to `flowTime` |

### High
| # | File | Problem | Fix |
|---|---|---|---|
| H1 | `Features/Finished/FinishedView.swift`, `Features/Easel/EaselView.swift` | "Start over" directly after finishing did nothing on screen: the path was already the easel. Worse, the old easel still held the finished progress and wrote it back when the painter left | The easel hands over `restart`: new model, new canvas view. Unit test added |
| H2 | `Rendering/EaselCanvasView.swift` | Changing the brush while a drawing was running (two quick taps) kept the old look on the sharp bitmap. The renderer had dropped its own copy, so every area painted afterwards vanished when its paint was dry, until the next zoom | A flag marks the look as outdated until a drawing with the new look was started |
| H3 | `Rendering/SurfaceRenderer.swift`, `EaselCanvasView.swift` | `renderSharp` returned without calling back when the bitmap could not be made. The easel then waited for ever and stayed blurred | The callback always runs, with nil in that case. The next movement asks again |
| H4 | `Services/TimeLapseWriter.swift` | After a failed writer (for example the app went to the background) the code called `markAsFinished()`. That can raise an Objective-C exception, which Swift cannot catch | Only `cancelWriting()` |
| H5 | `Features/Paywall/LimitSheet.swift`, `Services/Ads.swift` | A rewarded ad that was still loading opened even when the sheet had been closed, so in the middle of painting. The store text promises no full-screen ad there | `showRewarded(isWanted:)` asks again right before the ad opens. The ad is kept for the next time. This differs from the shared kit |

### Medium
| # | File | Problem | Fix |
|---|---|---|---|
| M1 | `Rendering/CanvasArt.swift`, `Core/Tests/.../Support.swift` | Apple's Darwin module has an old `Point` too. With `Foundation` and `DaublyCore` imported, `Point` may be ambiguous | One `typealias Point = DaublyCore.Point` per target |
| M2 | `EaselCanvasView.swift` | `allowsZoom = false` ran before the pinch recogniser existed, so the onboarding picture could be zoomed | Without zoom the largest scale equals the smallest |
| M3 | `LimitSheet.swift` | An ad that had to load first and was then closed early said "No ad available, check your connection" | The message appears only when there was no ad |
| M4 | `Features/Studio/StudioModel.swift` | For 0.26 s after a slider moved, "Start painting" was active and saved the canvas of the old settings | Marked as working at once |
| M5 | `Services/PhotoLoader.swift` | Small cut-outs were enlarged by repeating pixels inside the converter: stairs in the outline | Enlarged softly to 1,000 px first. The engine and its fixtures are untouched |
| M6 | `TimeLapseWriter.swift` | No colour space in the film, players had to guess. The background was drawn in extended colour on newer phones | Rec. 709 tags, standard range |
| M7 | `TimeLapseSheet.swift`, `PrintKitPDF.swift`, new `Services/TemporaryFiles.swift` | Films and PDFs stayed in the temporary folder | The old film goes when a new one is made, the rest at the next launch |
| M8 | `Core/.../ContourTracer`, `CanvasCoding`, `CurveFitter`, `PaletteBuilder`, `Support.swift`; `TimeLapseWriter`, `PrintKitPDF`, `PrintKitView` | Long expressions with many literals or with `Double` and `CGFloat` mixed: "unable to type-check in reasonable time" | Split, same arithmetic in the same order |

### Low
| # | File | Fix |
|---|---|---|
| L1 | `PrintKitView.swift` | Mixing hints and names wrap over several lines, the amount never shrinks or wraps. The PDF has room for two lines: the longest hint has 62 characters (Polish), about 47 fit on one line |
| L2 | `EaselModel.swift` | A stroke over many areas rebuilt the glow once per area. Now once per touch sample |
| L3 | `GalleryView.swift` | The button's lower edge hangs 4 pt below its frame, so the banner was only 20 pt away. Now 24 |
| L4 | `FinishedView.swift` | The rating prompt no longer opens over the film, the share sheet or the "Start over" question |
| L5 | `FilmPlayer.swift` | The film goes on after the paywall was closed. Before, it stood still with the button saying "Pause" |
| L6 | `EaselView.swift` | The screen may sleep again on the finished picture |
| L7 | `CanvasArt.swift`, `PaintTextures.swift`, `EaselCanvasView.swift` | `Self` inside closures before `init` is done, and implicit `self` inside the `guard` that unwraps it: written out |
| L8 | `App/RootView.swift` | The storage alert belongs to the launch and is not shown again if `.task` runs twice |
| L9 | `ARCHITECTURE.md`, `Models/Painting.swift`, `tools/known_types.txt` | `Ads` is no longer called unchanged. `photoData` is stored but no screen reads it: comment corrected |
| L10 | `Resources` | Pictures imported again: 15 canvases (tulip field and red barn are new) plus the demo portrait |

## Swift engine against the C reference
Compared function by function: resample, tone, blur, smooth, crisp, palette, assign, components, both distance transforms, stats, neighbours, merge, rescue, trim, majority, tracing, curves, number spots, final palette.
**No difference found that changes a result.** Checked in detail:
* Sums in `Double`, pixels in `Float`, as in C. Keys: C packs two 32-bit halves, Swift uses `a * count + b`, the order is the same.
* Neighbour order, tie rules (`<` against `<=`), rounds and limits are equal. Restarts 6, minimum distance 0.035, spacing 150, seed 2026.
* Tracing: turn order right, straight, left. The start edge counts as seen only when walked eastwards. Closed arcs, single-junction rings and arcs on the picture edge behave as in C.
* Buffer sizes: distance envelope (`w + 2` parabolas), stacks and queues of one entry per pixel, 8 neighbours. No read past the end found.
* `UInt16` for region numbers holds: at least about 17 px per region gives at most 59,000 in 1,000 x 1,000.
* Small wanted differences: merging two colours uses rounded shares, and the sort is a radix sort. Both stay within the tolerances of the tests.
* Cancellation: checked between all stages and in every merge round. The longest stretches without a check are palette, curve fitting and number spots.
* Fixtures: a copy of `make_fixtures.py` gives byte-identical files. They were not changed.

## Easel
* One finger against two: a second finger within 0.35 s takes the stroke back, later it ends the stroke and the paint stays. Two fingers at once never paint. Reads correct.
* Hits: touches are converted through the zoomed content view, the tolerance is 12 pt divided by the zoom. Correct at every zoom.
* Layers and masks: each flow layer leaves after it has dried, also when the app goes to the background or the area is taken back.
* Memory at 12x: sharp bitmap at most 24 MB, two to three copies for a moment, soft bitmap about 10 MB, cut-outs up to 10 MB each. Calculated, not measured.
* Saving: after 6 areas, 3 s after the last one, when the app is no longer active, and on leaving. A failed save is tried again with the next one.

## Promises compared with the code
True: 3 photos, 16 and 40 colours, detail limit, 3 hints plus 5 per ad, mark only in the free film, 12x zoom, four frames, A4, A3 and Letter, no ad while painting (after H5), photos never leave the phone, add-only Photos access, system picker without library permission, Vision only on the device, no ad request with Pro, 15 pictures. Product ids are equal in `AppConfig`, `Products.storekit` and `store/iap.md`. Font files and PostScript names match.

**Text corrections needed.** The store files were being written during this review, so they were not touched. Source: `store/metadata_source.py`, then run it again.
1. All seven languages, painting section: "Hints, undo, quiet brush sounds and vibration, each can be switched off". Hints and undo cannot be switched off. Suggested: "Hints and undo when you need them. Brush sounds and vibration can be switched off".
2. All seven languages, first section: "compare with the photo at any time". Only possible in the studio, not on the easel. Suggested: "compare with the photo before you start".
3. "Ten calm minutes": our own pictures are estimated at 5 to 25 minutes. Fine for a small picture, but "a calm break" would be true for all.

## Suspected, needs the compiler or a device
Paths below `ios/Daubly`.
| Where | What may happen | Try |
|---|---|---|
| `Rendering/SurfacePainter.swift:129` | Every painted area draws four large tiled images. With 800 areas the first drawing and every zoom may take over a second | Measure in Release. If slow: compose the relief for the whole picture once per direction and clip that |
| `Services/TimeLapseWriter.swift:204` | With many areas a hundred or more are flowing in the same frame, each drawn anew: 20 s or longer | Shorter `flow` in `TimeLapsePlan` for more than 500 areas |
| `Core/.../ConversionPipeline.swift` | `rethrows` through nested closures | Make them `throws`, add `try` in the tests |
| `Features/Easel/EaselView.swift:45` | `ignoresSafeArea` inside `GeometryReader`: the canvas may start below the status bar | Compare with `10_easel.png`, otherwise move `ignoresSafeArea` to the reader |
| `App/RootView.swift:80` | Converter opens while the photo picker is closing | If it does not open, wait 400 ms in `PhotoPickerButton` |
| `DesignSystem/Controls.swift:190` | iOS 26 swipe back from the middle of the screen must be off on the easel | Horizontal strokes from the left edge and from the middle |
| `Rendering/EaselLayers.swift` | Glow outlines may look soft at high zoom | Set `contentsScale = 3` on both shape layers |
| `Services/SubjectFinder.swift:35, 73` | Vision names, and no result on most simulators | Follow the fix-it, test on a phone |
| `Models/UserSettings.swift`, `StudioModel.swift` | `@Observable` with `didSet` and no first value | Give a default value |
| `project.yml` | Unit tests do not link against the app's copy of Core | `ENABLE_DEBUG_DYLIB: NO` for Debug, otherwise remove `link: false` |

Product remark, not changed: the print kit is a main reason to buy Pro, but an unfinished canvas reaches it only by pressing and holding the picture on the wall. A visible way on the easel would sell more.

## Test first
1. `make test-core`, `make build`, then **a Release build at once**.
2. Easel: tap two brushes quickly, paint ten areas, wait. All ten must stay visible.
3. Finish a picture, "Start over" on the finished screen, paint three areas, leave, come back. Three areas, not a finished picture.
4. Three minutes of pinching and painting in turns, slow and hasty. No paint from a pinch, no move from a stroke.
5. No hints left, "Watch an ad" in a slow network, close the sheet at once, go on painting. No ad may appear.
6. Time-lapse: go to the home screen in the middle, come back. A message or a film, no crash. Then compare the colours of film and picture.
7. Harbour, bicycle and tulip field on the oldest phone: time to the first sharp picture, zoom to 12x, memory.
8. Crop a very small part of a photo: smooth outlines.
9. Print kit in Polish, French and Latvian at the largest text size: hints wrap, amounts complete. Print one A4 sheet and measure the 5 cm line.
10. Gallery with test ads: 24 pt between button and banner, nothing moves when the ad arrives.

## Checks run after the changes
* `swiftcheck.py`: 96 files, 0 syntax hits, 0 unknown names. `check_calls.py`: 1,474 calls, 0 problems. `check_shadow.py`: 0. `check_strings.py`: 0 problems in 6 languages. `check_assets.py`: OK.
* `import_assets.py`, `make_pictures.py` and `build_strings.py` were run once at the end. Every canvas passed `verify.py`.
* Tools read for Python 3.9: no newer syntax found.

## Settled after the review
Changed in the source after the review, read again, not compiled.
* **Print kit is visible:** printer button in the easel's top bar, "Print kit" next to "Share" on the finished screen. Press and hold on the wall still works. Still gated by Pro or one rewarded ad. New UI test `testPrintKitOpensFromTheEasel`.
* **Photo on the easel:** hold the eye button to see the photo over the canvas (`EaselCanvasView.showPhoto`). Only for own photos, our pictures have none stored. Painting is ignored meanwhile. `photoData` is therefore read now, about 8 MB in memory while the easel is open.
* **Store texts, all seven listings:** hints and undo are no longer called switchable; comparing with the photo is promised in the studio and while painting; "ten calm minutes" is gone. The range of about 5 to 25 minutes stands only with our own pictures, where it is the app's estimate. BRIEF.md and the support page follow.
* **"Harbor at dusk"** is the US title in the string catalog.
* **Design comparison:** name plate, white inner line of the button and the three welcome bands were already in the code.
* **Not done:** the store frames still use the design PNGs, without the printer and eye buttons. Real captures replace them, see `store/SCREENSHOTS.md`.

Test as well: hold the eye button while zoomed in, slide the finger off it, and take a call while holding. The photo must go away and lie exactly on the canvas.
