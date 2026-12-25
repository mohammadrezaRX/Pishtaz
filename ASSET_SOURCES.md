# Pishtaz asset sources

The Godot project uses source assets from the former WorldEngine `Pishtaz` branch, but does not import the old C++ engine or renderer.

- 17 Kenney racing-kit GLB models for the car and track environment.
- 6 generic Mint CC0 GLB cars for placeholder traffic/parked vehicles. These are not exact Iranian production-car models.
- 6 ambientCG 1K PBR texture packs for asphalt, road markings, grass, plaster, concrete, and painted metal.

All imported assets are downloaded and validated by `Tools/install-assets.ps1`, then committed using Git LFS for GLB files. Their licenses and source pages are recorded in `Assets/Imported/LICENSES.txt`.

The asset import workflow runs automatically when its installer or source manifest changes. Once import completes, it starts the Android APK workflow.

Import workflow: `.github/workflows/import-assets.yml` downloads and validates the source files, stores GLB binaries with Git LFS, and starts the Godot Android build after import.
