<!--
SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# App Store screenshots

(For the README images see `take_screenshots.sh` in the main [README](../../README.md#updating-the-screenshots).)

Generates App Store screenshots in English, German and French at the exact pixel sizes
App Store Connect expects: each screen in Apple's official device bezel on a warm, light
toasted-crust gradient, under a large serif headline with the key words in indigo italics and
a short subtitle (the `bakery` style). The first screenshot shows the app icon above the
headline, some show a second screen behind the first, and the last one shows the light and
dark appearance side by side. The iPad and the unfolded iPhone Duo are shown in landscape
split view. Other looks are the `cream` and the earlier `indigo` style, and `mode` `plain`
gives unframed full-screen captures like the old listing.

| Device key         | Display                               | Output size     | Simulator (first installed wins)        |
|--------------------|---------------------------------------|-----------------|-----------------------------------------|
| `iphone_6_3`       | iPhone 6.3" with Dynamic Island       | 1206 × 2622     | iPhone 17 Pro, iPhone 17, iPhone 16 Pro |
| `iphone_duo_outer` | iPhone Duo, outer display             | 1398 × 2034     | iPhone Duo, folded via duoctl (falls back to `iphone_6_3`) |
| `iphone_duo_inner` | iPhone Duo, inner display             | 2853 × 2007 (landscape) | iPhone Duo, unfolded via duoctl (falls back to `ipad_13`) |
| `ipad_13`          | iPad 13"                              | 2752 × 2064 (landscape) | iPad Pro 13-inch (M5/M4), iPad Air 13"  |

## Usage (macOS with Xcode)

```bash
scripts/screenshots/make_screenshots.sh
```

Only some devices:

```bash
scripts/screenshots/make_screenshots.sh iphone_6_3 ipad_13
```

Results end up in `build/appstore-screenshots/final/<lang>/<device>/<n>_<screen>.png`,
ready to drag into App Store Connect. They can also be generated on GitHub via
the **App Store Screenshots** workflow (Actions → Run workflow); the images are
uploaded as the `app-store-screenshots` artifact.

## Uploading to App Store Connect

`upload_screenshots.py` replaces the screenshots of the editable App Store version
(prepare for submission, or rejected) with the ones in `build/appstore-screenshots/final`,
per language and device, in file order:

```bash
build/appstore-screenshots/venv/bin/python scripts/screenshots/upload_screenshots.py --dry-run
build/appstore-screenshots/venv/bin/python scripts/screenshots/upload_screenshots.py [--version 1.4] [--devices iphone_6_3]
```

`--dry-run` checks the files, their sizes and the mapping without a key. The mapping is in
`config.json`: `app_store_locales` maps the languages to App Store Connect locales, and each
device's `app_store_display_type` is its screenshot display type in App Store Connect.
`app_store_sets` builds one display type from the screenshots of several devices: the iPhone Duo
has a single type, `APP_IPHONE_DUO`, for its outer and inner display, holding at most 10
screenshots, so the set picks the 6 most important ones of both. Locales the version doesn't
have are skipped, and so is a display type App Store Connect rejects. `--list-sets` (or the
workflow's **list_sets** option) prints the display types the version already has, e.g. to find
the type of a new device after uploading its screenshots once by hand.

It needs an App Store Connect API key (Users and Access → Integrations → App Store Connect API,
role App Manager), given as environment variables:

| Variable | Value |
|---|---|
| `ASC_KEY_ID` | the key ID |
| `ASC_ISSUER_ID` | the issuer ID |
| `ASC_PRIVATE_KEY` | the contents of the `.p8` file (or `ASC_PRIVATE_KEY_PATH` with its path) |

On GitHub the workflow takes them from the repository secrets `APPSTORE_KEY_ID`,
`APPSTORE_ISSUER_ID` and `APPSTORE_API_KEY` (the `.p8` as text or base64), the same key the
release workflow uses. Tick **upload** when running the **App Store Screenshots** workflow;
without the tick it only creates the artifact.

## iPhone Duo

Both Duo sizes are captured on the iPhone Duo simulator (Xcode 27.2+) with
[duoctl](https://github.com/skarol/duoctl), because `simctl` can neither fold the Duo
nor screenshot the display that is showing:

```bash
brew install skarol/tap/duoctl
```

- `iphone_duo_outer` runs `duoctl close` (cover display, 1398 × 2034),
  `iphone_duo_inner` runs `duoctl open` (inner display, landscape 2853 × 2007).
- The UI test can't tell which display is live, so for the Duo it asks `capture.sh` for
  each screenshot (a `<name>.request` file), which takes it with `duoctl screenshot`.
- Without duoctl the Duo is skipped and `compose.py` uses the fallback devices.
- duoctl relies on private simulator interfaces (verified with Xcode 27.1/27.2). If a
  future Xcode breaks it, swap in another tool via `pose_command` /
  `screenshot_command` in `config.json` (placeholders `{udid}`, `{pose}`, `{path}`).

After every capture the script warns if the screenshots don't have the aspect ratio of
the App Store size, e.g. when the Duo didn't switch displays.

## Apple product bezels

Every device is shown in Apple's official
[product bezel](https://developer.apple.com/design/resources/#product-bezels):

| Device key | Bezel |
|---|---|
| `iphone_6_3` | iPhone 17 Pro, Deep Blue, portrait |
| `iphone_duo_outer` | iPhone Duo, Night Sky, Outer Closed Portrait |
| `iphone_duo_inner` | iPhone Duo, Night Sky, Inner Open Landscape |
| `ipad_13` | iPad Pro (M5) 13", Space Black, landscape |

Their license only allows mock-ups of apps for Apple's platforms and forbids redistributing
them, so they are not in the repository: on first use `compose.py` downloads the disk images
listed in `bezel_downloads` (the iPhone ones are several hundred MB), extracts the PNGs the
devices need into `build/appstore-screenshots/bezels/` (with `hdiutil` on macOS, 7-Zip
elsewhere) and deletes the disk images. The workflow caches the PNGs. The screen goes into
the bezel's transparent cutout, which is exactly the App Store size. Another finish is just
another `file` in the device's `apple_bezel`. To fetch them ahead of time:

```bash
python3 scripts/screenshots/bezels.py
```

If a bezel can't be fetched, the device gets a drawn frame and `compose.py` prints a warning.

## How it works

1. `capture.sh` builds the app once, then for every device and language boots the
   simulator, sets a clean status bar (9:41, full battery) and runs
   `Back App iOSUITests/ReadmeScreenshots`. This is the same test that takes the README screenshots
   (`take_screenshots.sh`); the app is launched with `-screenshotMode`, which replaces the
   database with the bundled example recipes (`ExampleRecipeFiles/<lang>`) and marks the
   yeast braid as favourite.
   Raw screens go to `build/appstore-screenshots/raw/<device>/<lang>/`. The test captures the screens
   shown in both appearances a second time right away, after switching the simulator to dark
   mode (`SCREENSHOT_DARK_SCREENS`); they go to `…/<lang>/dark/`.
2. `compose.py` puts each raw screen into a device frame (metal edge, side buttons,
   Dynamic Island on the iPhone, running off the bottom edge) on the style's background
   under the headline (`framed`), or scales it to the exact target size (`plain`), and writes
   an RGB PNG without alpha channel. If a fallback device with a different aspect
   ratio was used, the bottom of the screen is cropped or padded so the status and
   navigation bars stay intact.

## Customising

Everything lives in `config.json`:

- `screens`: headline (`caption`) and `subtitle` per language. Wrap words in `*asterisks*`
  to highlight them. The `id` must match the names used in
  `Back App iOSUITests/ReadmeScreenshots.swift`.
- `screens[].icon`: show the app icon above the headline; `screens[].companion`: show
  another screen (`screen`) behind this one, on the `left` or `right` (`side`).
- `screens[].appearance`: show the captured screen `screen` in light and dark: `split`
  (one device, light left and dark right of a slanted line) or `pair` (light behind, dark in
  front). Only in `framed` mode; `capture.sh` takes the dark captures for these screens.
- `mode`: `framed` (default) or `plain`; try either with `compose.py --mode plain`.
- `style` names the look from `styles` (`bakery`, `cream`, `indigo`); try another with
  `compose.py --style indigo`. A style sets the `background` gradient stops (diagonal, or
  `background_direction` `vertical`), soft colour `glows` (position and radius relative to the
  canvas), paper `grain`, the headline and subtitle fonts (`caption_fonts`,
  `caption_highlight_fonts` for the highlighted words, `subtitle_fonts`, or one `fonts` list for all, each with a
  `…_weight` for variable fonts like New York and SF; the first installed font wins), colours
  and `text_sizes`, the `icon`, the device size (`device_width`, `device_width_landscape`),
  frame colours and thickness (`bezel_scale`, `edge_ratio`), the shadow and the two-device
  layout (`companion`: `shift`, `drop`, `scale`, `front_scale`).
- `devices.<key>.apple_bezel`: use Apple's product bezel (`download`: a key of
  `bezel_downloads`, `file`: the PNG in it, e.g. another finish like `Star White`).
- `devices.<key>` (drawn frame, if there's no `apple_bezel` or it can't be fetched): `dynamic_island`, side
  `buttons`, `bezel` and `screen_corner_radius`; `bleed` (how much of the device runs off
  the bottom edge) applies to both.
- `devices.<key>.orientation`: `portrait` (default) or `landscape`.
- `devices`: target sizes, simulator names and the `fallback` device used when no
  matching simulator is installed (e.g. until an iPhone Duo simulator ships with Xcode).

Adding a language: add example recipes for it (`ExampleRecipeFiles/<lang>/1<lang>…3<lang>`,
also added to the app's resources), add it to `languages`, add the example recipe texts to
`ReadmeScreenshots.texts` and translations of the captions.

To iterate on the layout without re-running the simulators:

```bash
python3 scripts/screenshots/compose.py [--style indigo] [--devices iphone_6_3] [--languages en] [--screens 2_recipeDetail]
```
