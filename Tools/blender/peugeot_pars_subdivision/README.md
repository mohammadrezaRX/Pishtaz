# Peugeot Pars — Subdivision Surface Builder

This folder contains a Blender Python builder for an editable Peugeot Pars scene.

## Requirements

- Blender 3.6 LTS or newer (Blender 4.x recommended)
- Blender's bundled Python modules: `bpy`, `bmesh`, and `mathutils`
- The glTF 2.0 exporter enabled for GLB export

## Run from Blender

1. Open Blender.
2. Switch to the Scripting workspace.
3. Open `build_peugeot_pars_subdivision.py`.
4. Run the script.

The script creates the vehicle, validates key dimensions and wheel placement, and saves:

- `output/Peugeot_Pars_Subdivision.blend` — editable Blender project
- `output/Peugeot_Pars_Subdivision.glb` — vehicle export, if the glTF exporter is available

## Six-view inspection renders

To create the six 1920×1080 review images, set the environment variable
`PISHTAZ_RENDER_REVIEW=1` before launching Blender. The renders are written to
`output/review/`:

- front three-quarter
- left side profile
- rear three-quarter
- front
- rear
- right side profile

For a custom output location, set `PISHTAZ_OUTPUT_DIR` to an absolute directory.

### Windows PowerShell example

```powershell
$env:PISHTAZ_RENDER_REVIEW = "1"
$env:PISHTAZ_OUTPUT_DIR = "D:\Pishtaz\PeugeotParsOutput"
& "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe" --python "build_peugeot_pars_subdivision.py"
```

Adjust the Blender executable path to match the installed version.

## Modelling notes

- The lower body is an editable quad-strip control cage.
- The wheel arches are integrated into the cage boundary; the body does not use Boolean wheel-arch cutters.
- Catmull-Clark Subdivision Surface is retained as a live modifier (level 2).
- Longitudinal support stations preserve the ends and wheel-arch transitions.
- The roof is a separate quad surface with a live Subdivision modifier.
- Doors, glazing, lamps, bumpers, trim, mirrors, and wheels are separate editable objects.

## Validation status

The script includes structural checks for body quad faces, the body Subdivision modifier,
overall body length, bumper span, and wheel/pivot alignment. A successful GitHub commit
does not by itself prove Blender execution or visual similarity. Run the builder and
inspect the six-view renders before treating the model as approved.
