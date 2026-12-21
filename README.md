# Cutaway

**Measure a room by walking around it.** A free iPhone app: scan a room and get a floor plan, a 3D model and every measurement, then check furniture fits, work out paint and flooring, send the room as a 3D link anyone can open, or take it into Blender at real size.

It's the consumer version of [blender-anything](https://github.com/TiElixir/blender-anything): the phone does the camera solve (ARKit) and the measuring (LiDAR or tapped corners), so there's no agent, no desktop and nothing to install. Every wall and object still carries blender-anything's honesty label: **measured**, **estimated** or **guess**.

Free means free: no ads, no subscriptions, no account, no servers, no tracking. It costs nothing to run.

Every earlier version is kept on its own branch: see [VERSIONS.md](VERSIONS.md).

## What's here

| folder | what it is |
|---|---|
| `ios/` | The iPhone app (SwiftUI, RoomPlan, ARKit, SceneKit, App Intents). iOS 17+, every iPhone. `project.yml` generates the Xcode project; `CutawayTests/` holds its unit tests. |
| `docs/` | The website, served free by GitHub Pages: landing page, the shared-room viewer with its furniture check (`docs/r/`), the paint and flooring calculator, privacy policy and help page. |
| `user-site/` | Two files for your `fcistud.github.io` repository: shared links that open straight in the app, and a `robots.txt` that points search engines at the sitemap. Optional. |
| `tools/` | The share-link and room format reference, the tracing maths reference, the tests for the Blender exports, the generator for the Swift test cases, and the icon and screenshot scripts. |
| `.github/workflows/ios.yml` | Builds the app and runs its tests on GitHub's Macs, and uploads to TestFlight when you ask. |

## Features

- **Scan**: iPhone Pro with LiDAR uses Apple's RoomPlan (walls, doors, windows, furniture). Every other iPhone traces the room: tap each floor corner with a live tape-measure readout, and corners that are nearly square are squared up. Then aim at the top of a wall for the ceiling height, and at two opposite corners of each door and window.
- **Know how exact it is** (after blender-anything): every size carries a ± in centimetres, from RoomPlan's confidence on LiDAR phones and, when tracing, from how far away and how low each corner was tapped (far, shallow taps are flagged as weak, and corners are only taken while tracking is steady). Finish a trace at the first corner and Cutaway measures how far tracking drifted on the way round, then shares the drift out between the corners (the surveyor's compass rule). The ceiling can be read on several walls; the spread is its error.
- **Check it**: measure one wall with a tape and correct the whole room to match (a tape beats any scan); compare two measurements of the same room, with walls paired up and differences bigger than both errors marked; or lay a robot vacuum's map, or any floor plan picture, under the walls and line it up by hand. Will it fit? says when a gap is within the measuring error.
- **Fix it**: rename, retype or resize anything the scan got wrong, set the ceiling, add or edit doors and windows, and undo any change.
- **See it**: a 3D cutaway where the walls in your way fade out, an architect-style floor plan, and every number with how sure it is.
- **Will it fit?**: drop in a sofa, bed or wardrobe (common sizes, your own, or furniture from your other rooms when you're moving house). It lands where it fits best; drag and turn it, and see straight away whether it fits and how much space is left.
- **Paint and flooring**: litres of paint, flooring with waste, skirting boards and wallpaper rolls, from the measured walls.
- **Share**: a 3D link that opens in any browser (the room lives inside the link, nothing is uploaded), where whoever opens it can try their own furniture and send the room back; a picture card with a QR code; a spinning vertical video for Reels and TikTok; and AR models for Messages.
- **Export**: a two-page room report (PDF), Blender script (real size, named objects, evidence table with ± errors), USDZ, OBJ, floor plan PDF, SVG, PNG, CSV, JSON. The report, Blender script, CSV and JSON carry the errors and the tape check.
- **Siri and Shortcuts**: "Scan a room with Cutaway", or the `cutaway://scan` link, opens the scanner.
- **Track a shot**: film a few seconds and get the camera path in Blender with your video behind it and a shadow-catching floor, so CG stays put in your footage.

## Make it yours (5 minutes)

1. Search the code for `fcistud` and replace it with your GitHub user name: `ios/project.yml`, `ios/Cutaway/App/AppConfig.swift`, the `og:image` lines in `docs/`, and `docs/support.html`.
2. In `ios/project.yml`, set `PRODUCT_BUNDLE_IDENTIFIER` (for example `io.github.yourname.cutaway`) and `DEVELOPMENT_TEAM` (your Team ID).
3. If you rename the app, also change `CFBundleDisplayName` and the text in `docs/`.

## Turn on the website (free)

1. Push this folder to a **public** GitHub repository named `cutaway`.
2. Repository Settings > Pages > Build and deployment: Deploy from a branch, branch `main`, folder `/docs`.
3. A minute later the site is at `https://<you>.github.io/cutaway/` and shared rooms open at `/cutaway/r/`.
4. When the app is live, put its Apple ID (the number in its App Store address) in `APP_STORE_ID` in `docs/assets/config.js`. After the first downloads, make one campaign link in App Store Connect (App Analytics) and put its `pt=` number in `PROVIDER_TOKEN`; every download button then tells App Analytics where it was clicked (`website`, `sharedroom`, `calculator`, `card`, `friend`, or any `?from=` name you add to a link). Uncomment the `apple-itunes-app` lines in `docs/index.html` and `docs/r/index.html` with the same two values. Do the same in `ios/Cutaway/App/AppConfig.swift` (`appStoreID`, `providerToken`).
5. Optional: add the site to Google Search Console and submit `https://<you>.github.io/cutaway/sitemap.xml`. Copy `user-site/robots.txt` into your `<you>.github.io` repository.

## Build the app

**With a Mac** (Xcode 16 or later):

```
brew install xcodegen
cd ios && xcodegen generate && open Cutaway.xcodeproj
```

Pick your team under Signing & Capabilities, plug in your iPhone and press Run. A free Apple ID is enough to run it on your own phone; publishing needs the paid Apple Developer Program ($99 a year).

**Without a Mac**: push to GitHub. The `iPhone app` workflow builds it on GitHub's Macs on every push, which is free for public repositories. To get it on your phone, join the Apple Developer Program, create the app in App Store Connect, add the four secrets listed at the top of `.github/workflows/ios.yml`, then run the workflow by hand with **Also upload to TestFlight** ticked. Install TestFlight on your iPhone to test it.

The example flat (Home > Look around the example flat) lets you try every feature without scanning, which is also what App Review will use.

## Screenshots

Every push also photographs each main screen in the iPhone Simulator, in light and dark mode, and saves the pictures to the `screenshots` branch (`tools/screenshots.sh`). The app opens a screen directly when launched with `-screenshots <screen>` (`home`, `plan`, `fit`, ...): it resets itself and fills in the example flat and a bedroom (see `ios/Cutaway/App/ScreenshotMode.swift`).

The same run frames eight of them for the App Store (`tools/frame_screenshots.py`, with the captions in it) into the branch's `appstore` folder, at 1206 x 2622 (the size App Store Connect requires) and 1320 x 2868. Download them from GitHub: switch to the `screenshots` branch, open `appstore`, and use Download raw file on each.

## Shared links that open in the app (optional)

1. Copy `user-site/.well-known/apple-app-site-association` into the root of your `<you>.github.io` repository, replacing `YOURTEAMID` with your Team ID. Add an empty `.nojekyll` file there too.
2. In `ios/project.yml`, uncomment the `entitlements` block and regenerate the project.

Without this, links still work: they open the website, whose **Open in Cutaway** button opens the app.

## Checking the work

```
python3 tools/cutaway_ref.py                        # share-link format, sample room
python3 tools/test_trace_math.py                    # squaring up traced rooms, aiming at walls, doors and windows
python3 tools/make_swift_tests.py                   # regenerate ios/CutawayTests/Vectors.swift from the references
pip install bpy==5.3.1                              # Blender as a Python module
python tools/test_blender_room.py /tmp/out --render # the Blender room export, in real Blender
python tools/test_blender_shot.py /tmp/out          # camera tracking: reprojection against ARKit's maths
```

The Swift unit tests (`ios/CutawayTests`) check the app against the same references: share links made by Python decode in Swift, and the geometry, tracing maths, fit check, calculators and every export agree. They run on an iPhone simulator in the GitHub workflow, or with Cmd-U in Xcode.

The tracing test runs 600 simulated rooms with 3 cm of tapping error: squaring up makes every corner exactly square and cuts the average wall error from 3.4 cm to 2.4 cm. It then walks 1,200 rooms with tracking that drifts 1 cm per metre: finishing at the first corner and sharing the drift out cuts the average wall error from 4.0 cm to 1.3 cm (at 0.5 cm per metre, from 2.5 cm to 1.3 cm). The shot test checks that a point seen by the phone lands on the same pixel in Blender, for all four ways of holding the phone (worst error 0.0004 px).

## Credits

Inspired by [blender-anything](https://github.com/TiElixir/blender-anything) (MIT), whose evidence labels and measure-first approach Cutaway carries over. The website uses [three.js](https://threejs.org) (MIT) and the [Barlow](https://github.com/jpt/barlow) typeface (SIL Open Font License). See `THIRD_PARTY_NOTICES.md`.

Not affiliated with Apple or the Blender Foundation. Blender is a trademark of the Blender Foundation.

## License

MIT. See `LICENSE`.
