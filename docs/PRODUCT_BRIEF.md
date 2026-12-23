# Daubly — product brief
**One line.** Your own photo as paint-by-numbers: colour it on the phone in calm breaks (our pictures take about five to twenty-five minutes), or print the canvas and paint it for real.
**Store name:** `Daubly: Paint Your Photos` (backups: Brushling, Numberly Art). Bundle id `com.daubly.app`. Primary **Entertainment**, secondary **Graphics & Design**.

## Why (evidence 23 Dec 2026)
* Colour-by-number is one of the biggest ad-funded shelves: Paint.ly 150K US ratings, Paint by Number: Coloring Game 98K, Anima 46K.
* The "your own photo" corner is weak: Make Coloring Book 186 ratings, Paint By Number Creator 172 and 135, SnapPaint 13, PaintMe 2 (3.0★), Custom Paint by Number 1. One stronger rival: Colorscape 7.6K.
* Complaints: "too pixelated or blurry to see what it is", hard to tap areas, too few colours, tiny lost regions, auto-complete that takes the fun away. In the big apps: ads and prices up to $16.99/month.
Positioning: the best conversion on the store, real curves instead of pixels, no unreachable specks, and a print kit for real paint.

## Free vs Pro
Free with ads: 3 own photos, up to 16 colours, 15 built-in pictures, full painting experience, share the time-lapse with a small mark.
Pro `$3.99/mo`, `$24.99/yr` with 7-day free trial, `$49.99` lifetime: unlimited photos, up to 40 colours and fine detail, print kit PDF, all brushes, no ads, no mark.
Ads: no banner while painting. Banner in the Gallery. Interstitial after finishing a picture or leaving the easel after 4 minutes (AdRules). Rewarded: hints (3 free per picture, then +5 per ad), one more photo, one print kit.

## Core logic (package `DaublyCore`, pure Foundation, tested)
Start from PicknitCore's OKLab, seeded generator, resampler and quantiser ideas (copy and adapt, do not depend on it).
1. Prepare: long edge about 1,000 px working size, linear light, edge-preserving smoothing (bilateral or guided filter), optional subject emphasis mask (Vision in the app layer): more detail inside the subject, calmer background.
2. Palette: weighted k-means in OKLab, 8–40 colours, minimum distance so neighbouring numbers are visibly different, ordered light to dark; paint names of our own.
3. Regions: label map, connected components (4-neighbour), merge small and thin regions into the best neighbour (colour distance and shared border), so that every region has at least a minimum area AND a minimum inscribed circle radius that fits a finger or a number. Iterate until stable. Detail slider controls the minima.
4. Contours: boundary graph with shared arcs between regions (junctions fixed), smoothing + Bézier fitting so that neighbours never leave gaps or overlaps; one arc is used by both sides.
5. Label placement: pole of inaccessibility per region, font size from the radius; several labels in long shapes.
6. Hit test with finger tolerance: nearest unpainted region of the selected colour within 12 pt.
7. Painting state: painted set, progress per colour, hints (largest or nearest left), undo, time-lapse order, statistics.
8. Print kit: A4, A3 or Letter tiles with overlap, thin grey lines and numbers, legend with paint swatches, millilitres per colour estimate, mixing hint as nearest basic paints (labelled as a guide), reference picture.
9. Serialisation: compact, versioned, round-trips. Performance target: 1,000 px, 24 colours, under 3 s on a recent iPhone; flat arrays, cancellable, progress callback.
Python + C reference, looked at with many kinds of pictures (portrait, pet, landscape, building, dark, screenshot); tune until portraits stay recognisable at 24 colours.

## Painting experience (the heart)
Tap a number in the paint box, matching regions pulse softly; tap or drag over regions: paint flows in from the finger with a wet brush edge, canvas texture and brush-stroke relief, light haptic, quiet paint sound (synthesised). Drag painting over many regions feels great. Colour finished: its pot closes with a tick. Pinch zoom 1–12×, two-finger pan, numbers appear according to zoom. Finished: varnish sweep, frame, time-lapse video (AVAssetWriter, 1080×1920, about 10 s, 9:16 with frame) and picture export.
Rendering: Core Graphics/Metal-free first: tiled layer or cached bitmaps at zoom levels; painted regions composited with a canvas and stroke texture. Must stay smooth with 2,000 regions.

## Built-in pictures
15 original pictures made by us (final set: see `design/assets/pictures/pictures.json`) as code-rendered art (Blender `bpy` 5.3 is installed, Cycles about 7 s per 512 px frame; or painted procedurally), run through our own converter: strawberry bowl, harbour at dusk, red barn in snow, fox, two teacups, balloon over hills, koi pond, lemon branch, night café, lighthouse, hummingbird, tulip field, bicycle by a wall, bakery window, mountain lake, cactus shelf, sleeping dog, umbrella street, sailboat, birch wood. No known artworks, no known characters. Quality matters more than number: 12 excellent ones beat 20 weak ones, then say so in the texts.

## Screens
Onboarding (a photo turns into numbers and is painted, interactive, first region painted by the user) · Gallery (studio wall with framed works in progress, built-in shelf, New from photo) · Crop and subject · Studio (preview, Colours, Detail, Subject focus, compare with photo; region count and estimated painting time) · Easel (painting) · Finished (frame, time-lapse, share) · Print kit · Paywall · Settings (left-handed, haptics, sound, number size, colour-blind helper patterns, privacy choices) · limit, empty and error states.

## Design: "sunlit studio table"
Paint, linen canvas, wooden easel, enamel paint pots with real glossy paint, crisp and modern, not a craft scrapbook. The paint box at the bottom is the signature: pots with wet paint, level sinks as the colour gets used, lid closes when done.
Tokens: cobalt #2446D8, cobaltDeep #14277F, vermilion #F0462B, cadmium #FFB81C, viridian #0F8B6D, linen #F3EFE7 for the canvas only, wall #E9EEF6, ink #161A2B, surface #FFFFFF, line #D6DDEA. Dark mode: studio at night, wall #131726, surface #1D2236.
Type: an expressive OFL display face (for instance **Gloock**, **Young Serif**, **Unbounded** or **Syne**; get TTFs from npm `@expo-google-fonts/<name>`; check Latvian glyphs; pick what fits paint tins), SF for the rest.
Languages: en, de, fr, es, lv, pl.
