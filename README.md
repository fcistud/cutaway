# Cutaway

**Put anything in your room.** A free iPhone app: film a room and add a dinosaur, a horse or the sofa you're about to buy, standing on your floor, moving with your camera and, on iPhone Pro, hiding behind your furniture. Then see what fits: every standard size of bed, sofa, TV or rug, compared in the same spot, with the space left on every side. It also measures rooms, draws floor plans, works out paint and flooring, and sends rooms to Blender at real size.

It's the consumer version of [blender-anything](https://github.com/TiElixir/blender-anything): the phone does the camera solve (ARKit) and the measuring (LiDAR or tapped corners), so there's no agent, no desktop and nothing to install. Every wall and object still carries blender-anything's honesty label: **measured**, **estimated** or **guess**, the example clip was made with its Blender toolkit, and the Blender export builds rooms with that same toolkit (`kit.py`).

Free means free: no ads, no subscriptions, no account, no servers, no tracking. It costs nothing to run. The 3D models are by [Quaternius](https://quaternius.com) (CC0).

Every earlier version is kept on its own branch: see [VERSIONS.md](VERSIONS.md).

## What's here

| folder | what it is |
|---|---|
| `ios/` | The iPhone app (SwiftUI, RoomPlan, ARKit, SceneKit, App Intents). iOS 17+, every iPhone. `project.yml` generates the Xcode project; `CutawayTests/` holds its unit tests. |
| `docs/` | The website, served free by GitHub Pages: landing page, the shared-room viewer with its furniture check (`docs/r/`), the paint and flooring calculator, privacy policy and help page. |
| `user-site/` | Two files for your `fcistud.github.io` repository: shared links that open straight in the app, and a `robots.txt` that points search engines at the sitemap. Optional. |
| `tools/` | The share-link and room format reference, the tracing maths reference, the tests for the Blender exports, the generator for the Swift test cases, the icon and screenshot scripts, the 3D library builder (`library/`), the example clip's Blender scripts (`example_clip/`) and the website clip maker (`web_clip.py`). |
| `.github/workflows/ios.yml` | Builds the app and runs its tests on GitHub's Macs, and uploads to TestFlight when you ask. |

## Features

- **Put things in your videos**: film a few seconds of a room and Cutaway records the camera's path, its lens and the room's light (and, on LiDAR iPhones, the room's surfaces). Add anything from the library, or a product from a shop, and make it stand, walk, run or roar; drag it on the floor, pinch to resize, twist to turn. Things cast shadows on your floor, take on the room's light and, on iPhone Pro, hide behind real furniture. Share the result as a 1080 x 1920 video with a one-second "Made with Cutaway" end card (it can be turned off). The example clip (a room filmed in Blender with blender-anything) lets anyone try it without filming.
- **A free 3D library**: 80 models by Quaternius, all CC0: furniture, kitchen and bathroom, lights, plants and rugs, a Christmas set, dinosaurs, farm and wild animals, sea life and robots, most of the creatures animated.
- **Will it fit?, every size**: 15 kinds of furniture and appliances with every standard size by country (beds UK, EU, US and Australia; sofas; wardrobes; drawers; shelves; desks; dining and coffee tables; TVs 32 to 98 inches; rugs in metres and feet; fridges, washers and cookers; pianos; fitness kit; Christmas trees), drawn to one scale. Tick up to five to compare them in the same spot, on the plan and in 3D.
- **How it fits**: the space left on every side, whether the door, the wardrobe doors, the drawers and appliance doors can open, room to get into bed on both sides, to pull out a desk chair and to sit at a table, sofa legroom, and how far you'll sit from a TV. New things land in the best spot along a wall.
- **Products from shops**: paste a link (the page is read in an in-app browser, on the phone) or a screenshot of a listing (read with on-device text recognition, its photo lifted from the background) for the name, size, price and photo. A shop's own 3D model is used when the page offers one.
- **Scan**: iPhone Pro with LiDAR uses Apple's RoomPlan (walls, doors, windows, furniture). Every other iPhone traces the room: tap each floor corner with a live tape-measure readout, and corners that are nearly square are squared up. Then aim at the top of a wall for the ceiling height, and at two opposite corners of each door and window.
- **Know how exact it is** (after blender-anything): every size carries a ± in centimetres, from RoomPlan's confidence on LiDAR phones and, when tracing, from how far away and how low each corner was tapped (far, shallow taps are flagged as weak, and corners are only taken while tracking is steady). Finish a trace at the first corner and Cutaway measures how far tracking drifted on the way round, then shares the drift out between the corners (the surveyor's compass rule). The ceiling can be read on several walls; the spread is its error.
- **Check it**: measure one wall with a tape and correct the whole room to match (a tape beats any scan); compare two measurements of the same room, with walls paired up and differences bigger than both errors marked; or lay a robot vacuum's map, or any floor plan picture, under the walls and line it up by hand. Will it fit? says when a gap is within the measuring error.
- **Fix it**: rename, retype or resize anything the scan got wrong, set the ceiling, add or edit doors and windows, and undo any change.
- **See it**: a 3D room with furniture drawn as models (tap to select, drag to move, add from the library), an architect-style floor plan with clearances, and every number with how sure it is.
- **Paint and flooring**: litres of paint, flooring with waste, skirting boards and wallpaper rolls, from the measured walls.
- **Share**: a 3D link that opens in any browser (the room lives inside the link, nothing is uploaded; furniture shows as the same models), where whoever opens it can try their own furniture and send the room back; a picture card with a QR code; a spinning vertical video; and AR models for Messages.
- **Export**: a two-page room report (PDF); a Blender folder that rebuilds the room with blender-anything's `kit.py` and the library models (real size, named objects, evidence table with ± errors); USDZ, OBJ, floor plan PDF, SVG, PNG, CSV, JSON.
- **Siri and Shortcuts**: "Scan a room with Cutaway", or the `cutaway://scan` link, opens the scanner.
- **Track a shot for Blender**: the same filmed clip also exports as a Blender scene, with your video behind it and a shadow-catching floor, so your own CG stays put in your footage.

## Two versions

The app has two first screens, built from one codebase, so you can try which one people download more:

- **Video first** (the default): the home screen opens on a looping example clip with a T. rex walking through it, and the main button is **Film a room**. Screenshots in `appstore/video`.
- **Room first**: the home screen opens on measuring a room and checking what fits, with the videos as a second row. Screenshots in `appstore/room`.

Pick one when you build by setting `CUTAWAY_LEAD` in `ios/project.yml` (`video` or `room`); anyone can also switch in Settings > First screen. Ship one app, not two: the App Store rejects near-identical apps (guideline 4.3). To test both, use App Store Connect's Product Page Optimization with the two screenshot sets.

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

The same run frames two sets of eight for the App Store (`tools/frame_screenshots.py`, with the captions in it), one per version, into the branch's `appstore/video` and `appstore/room` folders, at 1206 x 2622 (the size App Store Connect requires) and 1320 x 2868. Download them from GitHub: switch to the `screenshots` branch, open `appstore`, and use Download raw file on each.

The tests also make the example video end to end, as the Share button does (a T. rex walks into the example room and roars), and the workflow saves it to the branch's `videos` folder. The website's opening clip is that file.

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
python tools/test_blender_kit_export.py /tmp/out    # the Blender folder built on blender-anything's kit.py
python3 tools/dimension_ref.py                      # reading sizes from shop pages (the Swift tests use the same cases)
python tools/library/build_library.py               # rebuild the 3D library from the Quaternius packs (see the script)
```

The Swift unit tests (`ios/CutawayTests`) check the app against the same references: share links made by Python decode in Swift, and the geometry, tracing maths, fit check, calculators and every export agree. They also load every library model, check every standard size, the door-swing and clearance rules, reading sizes from shop pages, the shot camera maths and the video export. They run on an iPhone simulator in the GitHub workflow, or with Cmd-U in Xcode.

The tracing test runs 600 simulated rooms with 3 cm of tapping error: squaring up makes every corner exactly square and cuts the average wall error from 3.4 cm to 2.4 cm. It then walks 1,200 rooms with tracking that drifts 1 cm per metre: finishing at the first corner and sharing the drift out cuts the average wall error from 4.0 cm to 1.3 cm (at 0.5 cm per metre, from 2.5 cm to 1.3 cm). The shot test checks that a point seen by the phone lands on the same pixel in Blender, for all four ways of holding the phone (worst error 0.0004 px).

## Credits

Built on [blender-anything](https://github.com/TiElixir/blender-anything) (MIT), whose evidence labels and measure-first approach Cutaway carries over; its `kit.py` ships inside the app for the Blender export, and its toolkit made the example clip. 3D models by [Quaternius](https://quaternius.com) (CC0). The app loads them with [GLTFKit2](https://github.com/warrenm/GLTFKit2) (MIT). The website uses [three.js](https://threejs.org) (MIT) and the [Barlow](https://github.com/jpt/barlow) typeface (SIL Open Font License). See `THIRD_PARTY_NOTICES.md`.

Not affiliated with Apple or the Blender Foundation. Blender is a trademark of the Blender Foundation.

## License

MIT. See `LICENSE`.
