# Pishtaz Vehicle Modeling Lab

This is an isolated Blender workspace for building and validating original vehicle assets. It lives on the dedicated branch `work/vehicle-modeling-lab-2026-12-27`; it is not part of the shipped Godot runtime.

## Procedural sedan generator (v0.2)

Run from the repository root:

```powershell
blender --background --python Tools/blender/vehicle_modeling_lab/generate_sedan.py
```

The generator reads `sedan_profile.json` in metres. It builds an original generic four-door sedan with a sculpted lower body, Boolean wheel openings, separate hood and trunk surfaces, an open cabin made from fitted glazing and structural pillars, a crowned roof, four tyre/rim/spoke/brake assemblies, exterior lights and trim, door seams, mirrors, and a visible interior blockout.

The geometry is authored independently. The reference GLB is never imported into the generated sedan and is not copied or traced.

Outputs:

- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.blend`
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.png`
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.glb` (when `PISHTAZ_EXPORT_GLB=1`)

The Blender workflow builds the files, reopens both editable scenes, checks expected geometry groups and object counts, validates PNG/GLB headers and uploads the assets as a GitHub Actions artifact.

## Profile parameters

The profile exposes body length, width, height, wheelbase, track, wheel radius, wheel width, subdivision level, render sample count and paint colour. Geometry uses the metric profile and validates physically impossible dimension combinations before building.

## Reference asset status

The currently stored Innerscene GLB and its source/license manifest remain untouched in `Workspace/VehicleModeling/Reference`. The current import inspection produced only one small text-like mesh with world dimensions around `0.1900 × 0.0026 × 0.0380 m`, rather than the published saloon dimensions. Therefore, it is retained only as a provenance/inspection record and is **not** treated as a usable car-shape reference or used by the generator. A verified vehicle reference can be added later without changing the procedural geometry.

## Quality gates and next work

A successful CI run proves that Blender generated, saved, reopened and exported the files; it does not by itself certify production quality. Human visual review is still required for body surfacing, panel fit, glazing, interior visibility, wheel-arch transitions, material response and game-engine import. Do not merge this branch into the game or label a vehicle production-ready until those reviews pass.
