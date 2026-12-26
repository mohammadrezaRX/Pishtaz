# Pishtaz asset sources

The Godot prototype reuses selected environment textures from the former WorldEngine `Pishtaz` asset collection; it does not import the old C++ engine or renderer.

- Vehicle GLB assets have been removed from this branch. The player vehicle now uses temporary procedural geometry with four independent visual wheel assemblies; parked vehicles are temporary cubes.
- Six ambientCG 1K PBR texture packs provide asphalt, road markings, grass, plaster, concrete, and painted-metal maps.
- The current Android-compatible scene uses native Godot meshes for roadside trees, lamps, fences, and temporary vehicle placeholders.

The asset installer now imports environment texture packs only. Texture licenses and source pages are recorded in `Assets/Imported/LICENSES.txt`.

The asset import workflow runs when its installer or source manifest changes. After import, it starts the Android APK workflow.
