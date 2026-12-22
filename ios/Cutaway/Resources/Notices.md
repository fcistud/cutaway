# Third-party notices

## blender-anything (MIT)

Cutaway adapts ideas from blender-anything: the measured / estimated / guessed evidence labels, the evidence table and the sRGB colour helper in the Blender export. Its `kit.py` ships unchanged inside the app (`ios/Cutaway/Resources/kit.py`, with its licence beside it) and is copied into every Blender export, and its toolkit rendered the example clip. https://github.com/TiElixir/blender-anything

```
MIT License

Copyright (c) 2026 BLENDER-ANYTHING contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Quaternius 3D models (CC0 1.0), used by the app and the website

The 111 models in `ios/Cutaway/Resources/Library` and `docs/models`, their stickers in `ios/CutawayStickers`, and the creatures in `docs/ar/files` are by Quaternius (https://quaternius.com), released under CC0 1.0 Universal (public domain dedication): no attribution is required, but Cutaway credits them anyway. Some were converted from .blend to .glb, joined, recoloured or given a voice by the scripts in `tools/library` and `tools/web_ar`. Sources: the Ultimate House Interior, Furniture (2019), Holiday (2016), Animated Dinosaur, Ultimate Animated Animal, Animated Cute Fish, Animated Fish, Animated Mech, Ultimate Space, Easy Enemy and Platformer packs.

## Sounds (CC0 1.0), used by the app and the creature pages

Every recording is CC0 (public domain): animal calls from the collection at https://github.com/AntumMT/mod-sounds (only the files it marks CC0), and footsteps and knocks by Kenney (https://kenney.nl). The dinosaurs' voices are those recordings slowed down and layered; the tunes, the bubbles, the wind and the beeps were made for Cutaway by `tools/sounds/build_sounds.py`. No attribution is required, but these are the recordings used and who made them:

- balloon inflate: d.n.audio.uk
- bear 01: U.S. Fish & Wildlife Service
- bear 02: U.S. Fish & Wildlife Service
- bee: DrDufus
- bird 01: Jc Guan
- bird 02: Jc Guan
- bird 03: Jc Guan
- camel 01: craigsmith
- cicada 03: beau_rl
- cobra 01: author not named by the collection
- cow moo 01: JosephSardin
- cow moo 02: JosephSardin
- cricket: GB01
- dog bark: ivolipa
- elephant trumpet: vataaa
- frog: kayceemixer
- gorilla roar: J0ck0
- horse neigh 02: foxen10
- horse snort 01: madklown
- lamb: swiftoid
- lion bellow: felix.blume
- mouse: AntumDeluge
- peacock 02: MediaCollege.com
- puppy bark: moffet
- robot 02: Loge the 60th
- rooster: poorenglishjuggler
- skeleton bones: AntumDeluge
- tiger snarl 02: schots
- tiger snarl 04: schots
- toy squeak 01: LamaMakesMusic
- vulture: AntumDeluge
- wolf howl: killyourpepe

## GLTFKit2 (MIT), used by the app to load the 3D models

```
MIT License

Copyright (c) 2021 Warren Moore

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

GLTFKit2's framework includes cgltf (MIT, Copyright (c) 2018-2021 Johannes Kuhlmann; same terms as above) and KTX-Software's libktx (Apache License 2.0, Copyright 2013-2020 Mark Callow and The Khronos Group Inc.; full text at https://www.apache.org/licenses/LICENSE-2.0).

## three.js (MIT), used by the website

```
The MIT License

Copyright © 2010-2024 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

## model-viewer (Apache License 2.0), used by the creature pages on the website

Copyright Google LLC. https://github.com/google/model-viewer. The full licence is in `docs/assets/vendor/model-viewer-LICENSE.txt`; the file also contains three.js (MIT, above) and Lit (BSD 3-Clause, Copyright Google LLC), whose notices are kept inside it.

## Barlow typeface (SIL Open Font License 1.1), used by the app and the website

Copyright 2017 The Barlow Project Authors (https://github.com/jpt/barlow). Full licence: ios/Cutaway/Resources/Fonts/OFL.txt
