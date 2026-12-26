# Blender Procedural Vehicle — Peugeot Pars Sport

Procedural Blender Python generator for an original sporty sedan inspired by the
Peugeot Pars. This is a game-oriented interpretation, not an OEM-accurate replica.

## Requirements
- Blender 4.x with the bundled glTF 2.0 exporter enabled.
- No external Python packages.

## Run
Open Blender, switch to Scripting, open build_peugeot_pars.py and press Run Script.
Alternatively run this from a terminal:
blender --background --python build_peugeot_pars.py

The script writes two files into the output folder:
- Pishtaz_Peugeot_Pars_Sport.blend
- Pishtaz_Peugeot_Pars_Sport.glb

## Scene structure
All game-asset objects are parented to PARS_SPORT_ROOT. Preview camera, lights and
ground are separate and excluded from GLB export.

Each wheel has its own pivot empty, tire, rim barrel, rim face, hub, spokes, brake
disc and caliper. Front wheel pivots are tagged steerable. Tire and rim are distinct.
Important parts have customization_slot custom properties such as body_paint, hood,
front_bumper, rear_bumper, headlight, taillight, tire and rim.

## Review before game integration
This is a procedural first pass. Inspect body silhouette, panel intersections,
wheel-arch clearance, glazing fit, normals, shading, wheel pivots and GLB import in
the target Godot version before treating it as a production-ready game asset.
