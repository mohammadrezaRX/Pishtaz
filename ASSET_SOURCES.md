# Pishtaz asset sources

The Godot prototype reuses selected assets from the former WorldEngine `Pishtaz` asset collection; it does not import the old C++ engine or renderer.

- Six Mint CC0 GLB vehicle models are used for the player car and parked traffic. These are generic designs, not exact Iranian production-car models.
- Six ambientCG 1K PBR texture packs provide asphalt, road markings, grass, plaster, concrete, and painted-metal maps.
- The current Android-compatible scene uses native Godot meshes for roadside trees, lamps, and fence structures; unsupported compressed Kenney GLBs are excluded from this Godot build.

The asset installer validates model files and PBR archives before committing them. GLB files are stored using Git LFS. Licenses and source pages are recorded in `Assets/Imported/LICENSES.txt`.

The asset import workflow runs when its installer or source manifest changes. After import, it starts the Android APK workflow.
