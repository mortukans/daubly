# Daubly: architecture

**State of this code: written without a Swift compiler. Nothing here has been compiled or run in Swift.** What was checked instead is listed under "Checks".
Expect a round of small compiler fixes at the first build.

## First steps on the Mac
1. `brew install xcodegen`, Xcode 26.2 or newer.
2. `cd ios && make test-core`. The conversion engine on the Mac, no simulator needed. Fix this first, everything else sits on it.
3. `make build`, then a Release build at once (`xcodebuild build -configuration Release ...`), then `make test`, `make test-ui`, `make screenshots`.
4. `make checks` after every change to texts, icons or colours.
5. Search for `TODO(owner)` and `TODO(dev)`: Team ID, App Store id, support mail, privacy URL, AdMob app id and unit ids, Google's SKAdNetwork list.

Judge speed only in a **Release** build. A debug build converts several times slower.

## File map (`ios/`)
| Path | What |
|---|---|
| `project.yml`, `Makefile` | XcodeGen project, Info.plist keys, schemes. `tools/set_regions.py` adds the languages after generation |
| `Core/` | Swift package `DaublyCore`: the whole conversion, painting state, print plan, rules. Foundation only |
| `Core/Tests/.../Fixtures` | Written by `reference/make_fixtures.py`. Every expected number comes from the reference, none from Swift |
| `Daubly/App` | App entry, root view, router, launch arguments, demo data |
| `Daubly/Models` | `Painting` (SwiftData), `UserSettings`, `PlanLimits`, built-in pictures, brushes, crop box, formats, paint names |
| `Daubly/Rendering` | Core Graphics drawing (`SurfacePainter`), bitmap queue (`SurfaceRenderer`), the UIKit easel (`EaselCanvasView`, `EaselTouch`, `EaselLayers`, `BrushCursor`) |
| `Daubly/Services` | Store, Ads, AdPolicy, ReviewPrompter (shared kit; `Ads` has a reserved banner height and `showRewarded(isWanted:)` on top), temporary files, AppConfig, photo loading, subject finder (Vision), conversion actor, library, PDF, film, sound, haptics |
| `Daubly/DesignSystem` | Colours, type, buttons, pots, frames, controls |
| `Daubly/Features` | One folder per screen group |
| `Daubly/Resources` | Asset catalog, fonts, sounds, `Pictures/*.daubly` and `pictures.json`, string catalogs, privacy manifest |
| `DaublyTests`, `DaublyUITests` | Limits, content, saving, easel model, drawing, PDF, film; main flows and store pictures |
| `reference/` | Independent C engine with a Python face, fixture maker, `convert.py`, `verify.py`, `surface.py` (painted look), `tuning_sheet.jpg` |
| `tools/` | Generators (`import_assets`, `make_pictures`, `make_sounds`, `gen_paint_names`, `build_strings`) and checkers (`check_*`, `swiftcheck`) |

Generated, never edit by hand: `Assets.xcassets`, `Resources/Pictures`, `Resources/Sounds`, both `.xcstrings`, `PaintNames.swift`, `Info.plist`, the Xcode project.
Texts live in `tools/strings.txt`, `tools/strings_plural.txt`, `reference/paint_names.py`; then `python3 tools/build_strings.py`.

## Data flow
```
PhotosPicker -> PhotoLoader (2,400 px) -> CropBox -> PhotoLoader.crop (1,400 px, sRGB)
  -> StudioModel -> ConversionEngine (actor)  Vision subject + faces -> SubjectMask
                                              ConversionPipeline.prepare (once) / convert (each slider change, cancellable)
  -> CanvasArt (paths, colours, names) -> PaintingLibrary.add -> Painting (.daubly blob, photo, thumbnail in external storage)
Painting -> PaintingLoader -> EaselView -> EaselModel (HitTester, PaintProgress) -> EaselCanvasView -> SurfaceRenderer
         -> FinishedView -> TimeLapseWriter / share        -> PrintKitView -> PrintKitPDF
```
* Progress is saved after 6 strokes, 3 s after the last one, when the app leaves the foreground and when the easel closes. It is two bytes per region.
* `Store`, `Ads`, `UserSettings` and `Router` are `@Observable`, created in `DaublyApp`, passed with `.environment`.
* Every free limit is decided in `PlanLimits`.

## The conversion
`ConversionTuning` holds every constant; `reference/daubly_ref.py` `settings()` holds the same. Keep both equal and regenerate the fixtures after a change.

| Stage | What | Why it is like that |
|---|---|---|
| Tone | half-strength levels, colour x 1.18 (not for strong colours), local contrast 0.5, limit 0.08, radius 16 | Eyes and mouths survive 16 to 24 colours, dark photos open up, reds do not turn neon |
| Smoothing | 1-2-1 blur twice, domain transform (sigma 16 to 5 px, 0.45 to 0.20), Kuwahara radius 2 twice | The Kuwahara step snaps soft edges to one side. Without it every edge gets a thin in-between ring |
| Palette | histogram 40³, weight n^0.62 x (1 + 3 chroma), k-means++ with a third more colours, then merge by mass x distance; minimum distance 0.035; dL² + 5(da² + db²) | Face pixels weigh 8, background 0.4: skin gets its own colours |
| Labels | nearest colour, then 6 rounds of ICM (Potts) | Calm borders without losing corners |
| Regions | merge in 4 steps, rescue, 3 x (trim, merge, majority), merge until stable | Order matters: noise joins the right neighbour first, small striking shapes (pupils, mouth) grow instead of vanishing |
| Limits | detail 0: 300 px² and radius 6 px; 0.5: 131 and 3.96; 1: 44 and 2.6; x 1.45 in the background, x 0.62 in faces | At 6 x zoom a radius of 4 px is a 19 pt target, plus 12 pt finger tolerance on every side |
| Contours | borders as a graph with shared arcs, Gaussian sigma 3 limited to 2 px, Schneider cubics with 0.5 px tolerance, corners kept | Both neighbours use the same arc, so there can be no gap and no overlap |
| Numbers | maximum of the distance transform, up to 12 per region, 150 px apart | |

Measured with the reference on 9 pictures at detail 0, 0.5 and 1 (4 samples per pixel): no gap or overlap above 7 of a million samples (rounding where two arcs meet
at a sharp angle), every number inside its region with at least 2 px clearance, no region below the limits. `reference/verify.py` repeats this for any picture.
The reference needs 2 to 4 s per picture on a busy server core. Swift was never timed; `testSpeedOfAFullPicture` prints time and memory. By calculation the peak is about 80 MB at 1,000 px.

## The easel
* **Gestures.** `UIScrollView` with a two-finger pan and pinch, transparent for one finger. `EaselTouchRecognizer` handles one finger and gives up when a second one lands. A stroke
  younger than 0.35 s is taken back in that case, so a pinch never leaves paint.
* **Layers**, all in picture coordinates: soft bitmap (whole picture, 1.6 x), sharp bitmap (visible part plus 18 %, screen resolution, at most 6 MP), pulse, flowing paint, hint ring.
* Bitmaps are drawn on one serial queue. The main thread only swaps finished images. While zooming or scrolling the old bitmap moves along and a new one replaces it.
* **Flow**: the finished look of one region is drawn once and uncovered by a growing brush dab. When it is dry the region is drawn into both bitmaps and the layer goes.
* `CATiledLayer` was not used: invalidating tiles makes them flicker.
* No ads and no banner on the easel. An interstitial can follow a finished picture or a visit of four minutes, after the gallery is back in front (`AppConfig.AdRules`).

## Decisions
* `.daubly` files store the region map as runs next to the curves. Hit tests read the map, drawing uses the curves.
* `PaintCanvas` is immutable. "Start over" only resets the progress.
* Our own pictures never count as photos. Deleting an own photo frees its place.
* Free: 3 photos, 16 colours, detail up to 0.65, round brush, 3 hints per picture. Rewarded: +1 photo, +1 print kit, +5 hints. Pro has no hint limit.
* Colours change to the mean of what they really cover, so the painted picture is closer to the photo than the raw palette.
* Mixing hints use a weighted geometric mean of reflectances over ten ordinary acrylics. Always labelled as a guide.
* On paper every number is printed, at least 3.6 pt, even where it does not fit its area. The screen says that fine pictures need several sheets.
* The consent form and the tracking prompt wait until the gallery is in front and no converter is open.

## Different from the design on purpose
* Welcome: photo and painting slide apart together in 1.2 s when "Try it" is tapped. The design lets the photo go first and the brush cross afterwards.
* The crop screen keeps the line "Your photo stays on this iPhone" under the button.
* "Biscuit" and "Nora" exist only in the debug demo data. The first picture on the shelf carries the title from `pictures.json`.
* Hints are shown with a ring that closes in. The loaded brush follows the finger while painting.
* While the first canvas is made, the switch stays on "Painted" (the photo is shown blurred). The design selects "Photo".
* The easel's top bar has a printer button (print kit), and canvases from own photos have an eye button above the brush: hold it to see the photo. The finished screen shows "Share" and "Print kit" side by side, below each other in longer languages. None of this is in the PNGs. Both ways lead to the same print kit screen, where Pro or the rewarded ad is asked for as before.
* Paint list and PDF show a mixing hint per colour, which the design picture leaves out.

## Launch arguments (Debug)
`-demoData`, `-skipOnboarding`, `-noAds`, `-forcePro`, `-forceFree`, `-screen onboarding|onboardingPaint|onboardingChoose|gallery|empty|crop|studio|studioNumbers|easel|easelNumberDone|easelPatterns|finished|printKit|pictures|preview|paywall|limit|settings|error`
Any setting can be passed as well, for example `-settings.patterns YES`. The remaining states (zoomed easel, brushes, film) are reached by the UI test itself, see `StoreScreenshotTests`.

## Look here first when compiling
1. `Core/.../Planes.swift`, `RegionBuilder.swift`: raw pointers, implicit conversion from `UnsafeMutablePointer` to `UnsafePointer`.
2. `ConversionPipeline.convert`: `rethrows` through nested closures. If the compiler complains, make the functions `throws` and add `try` in the tests.
3. `Rendering/EaselCanvasView`, `EaselTouch`, `EaselLayers`: UIKit and Core Animation, implicit `self` after `guard let self`.
4. `DesignSystem/Controls.swift`: `interactiveContentPopGestureRecognizer` (iOS 26 SDK). It must be off on the easel, otherwise a horizontal stroke goes back.
5. `Services/SubjectFinder`: `generateScaledMaskForImage`, `VNDetectAnimalBodyPoseRequest`, `recognizedPoints(.head)`. Finds nothing on most simulators; the slider "Calm background" is then hidden.
6. `Services/TimeLapseWriter`: `AVAssetWriter` with async waits, off the main actor.
7. `Models/UserSettings`, `EaselModel`: `@Observable` with `didSet` or without initial values.
8. `CanvasCoding`: `NSData.compressed(using: .zlib)` must be raw DEFLATE, as Apple documents. `testReadsTheReferenceFile` proves it.
9. `Services/Ads.swift`: Google SDK 13 names, from the shared kit.

## Known risks
* Speed and memory on a phone are calculated, not measured.
* The first fixture test that compares whole label maps allows 2 % different pixels, because `cbrt`, `exp` and `pow` differ in the last bit between systems.
* Translations were written by the engineer. Latvian and Polish craft words deserve a look by a native speaker.
* The photos in `reference/tuning_sheet.jpg` come from scikit-image's sample data (NASA portrait, cat "Chelsea"). For tuning only, never for the store.

## Checks that were run
* `tools/swiftcheck.py` on all Swift files: syntax tree, brackets, unknown type names, force unwraps. 0 hits.
* `tools/check_calls.py` (labels of our own initialisers and functions, view bodies above 60 lines), `check_shadow.py` (`guard let x` after `let x`), `check_strings.py`
  (every text in 6 languages with all plural forms), `check_assets.py`. 0 problems.
* The C reference under AddressSanitizer and UBSan with 40 tiny and strange pictures, `verify.py` on the test pictures and on every built-in canvas.
* Fixtures regenerated from the final constants.
* Manual reading: engine, easel, models and services a second time in full, the other views when written and after matching the design.
* **No compiler, no simulator, no device.** The screens were never seen running, so compare them with `design/screens/png`.

New pictures from the designer: put them into `design/assets/pictures` with their line in `pictures.json`, then `make assets`. Pictures that are listed without a file are left out.
