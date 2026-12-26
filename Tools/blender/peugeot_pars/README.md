# PISHTAZ — Peugeot Pars Sport Blender Asset

A procedural, editable game-asset generator for an original sporty sedan inspired
by the Peugeot Pars. It is not an OEM-accurate or manufacturer-authorized
replica. The asset is built in meters, faces +X, and is intended for inspection
and integration in Godot after the checks below.

## Requirements

- Blender 4.x.
- The Blender glTF 2.0 exporter.
- No third-party Python packages are needed by the asset generator itself.

## Generate the asset

Open Blender, switch to **Scripting**, open `build_peugeot_pars.py`, and run it.

Or run:

```bash
blender --background --python build_peugeot_pars.py
```

The generated files are written to the adjacent `output/` folder:

- `Pishtaz_Peugeot_Pars_Sport.blend` — editable Blender source scene.
- `Pishtaz_Peugeot_Pars_Sport.glb` — glTF 2.0 binary for Godot.
- `Pishtaz_Peugeot_Pars_Manifest.json` — scene/export validation report.
- `Pishtaz_Peugeot_Pars_Preview.png` — optional studio render when
  `PISHTAZ_RENDER_PREVIEW=1` is set in the environment.

The .blend is saved before export-only conversion. Curves such as trim lines,
window seals, lamp accents, wheel-arch lips and tire tread remain editable in
Blender. A temporary export pass converts them to mesh geometry so they are
preserved in the GLB.

## Model structure

All game objects are parented beneath `PARS_SPORT_ROOT`. Preview camera,
studio lights and ground are outside the root and are omitted from GLB export.

Four separate wheel pivots are provided. Each pivot owns its own tire mesh,
tread detail, rim barrel, rim face, hub, five spokes, lug hardware, brake disc,
caliper and sidewall bead. Front pivots expose separate steering-axis metadata
and all pivots expose the local spin axis, wheel radius and tire width.

The body uses a lofted shell with a welded center seam and a shaped outer
wheel-arch edge, leaving the central underbody lower and level. The cabin is
built from distinct pillars and rails with independent side windows,
windshield, rear screen, seals and rear-window defroster lines.

Major parts have `customization_slot` metadata for future paint, wheel, lamp,
bumper and accessory customization.

## Automotive PBR materials

Materials are separated by physical role:

- Metallic basecoat and clearcoat for the painted body panels.
- Different laminated, smoked and privacy-tinted glazing materials.
- Reflective optical surfaces for the mirror glass.
- Polycarbonate lamp lenses, metallic reflectors and emissive LED elements.
- Machined aluminum, graphite alloy, chrome and iron brake materials.
- High-roughness tire rubber and separate interior soft-touch/fabric materials.

The GLB exports standard metallic/roughness values and glTF material
extensions where supported by the Blender exporter, including clearcoat,
transmission, IOR and emissive strength. The appearance of transmission,
refraction and clearcoat still depends on the Godot version and renderer.
Check those material settings after the first Godot import instead of assuming
the Blender preview and game renderer are identical.

## Validation

The generator performs scene checks before export and validates the GLB
container after export. The independent validator checks the binary container,
scene/node references, required wheel/cabin/glass/mirror nodes, mesh accessors,
buffer views, and core PBR material fields.

Run the standalone validator from the repository root:

```bash
python Tools/blender/peugeot_pars/validate_glb.py
```

A GitHub Actions workflow on this feature branch installs Blender and its
headless graphics dependencies, generates the files, runs both validators,
reopens the .blend file, and uploads the outputs as a downloadable workflow
artifact.

## Current status and remaining review

The Blender batch build and GLB structure have been exercised in GitHub Actions.
That automated check does not prove that the vehicle is OEM-accurate, that every
panel intersection is visually perfect, or that its materials look identical
in Godot. Before production integration, inspect the saved .blend from front,
rear, side and three-quarter views, and verify the imported GLB in the target
Godot renderer and project scale.
