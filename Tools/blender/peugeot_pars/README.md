# Blender Procedural Vehicle — Peugeot Pars Sport

Procedural Blender Python generator for an original sporty sedan inspired by the
Peugeot Pars. This is a game-oriented interpretation, not an OEM-accurate replica.

## Requirements

- Blender 4.x with the bundled glTF 2.0 exporter enabled.
- No external Python packages.

## Run

Open Blender, switch to **Scripting**, open `build_peugeot_pars.py` and press
**Run Script**. Alternatively, run this from a terminal:

```bash
blender --background --python build_peugeot_pars.py
```

The script writes two files into the `output` folder:

- `Pishtaz_Peugeot_Pars_Sport.blend`
- `Pishtaz_Peugeot_Pars_Sport.glb`

## Asset structure

All game-asset objects are parented to `PARS_SPORT_ROOT`. Preview camera,
studio lights and ground are separate and excluded from GLB export. The root
contains asset metadata, uses meters, and faces +X.

Each wheel has its own pivot Empty, tire, rim barrel, rim face, hub, spokes,
brake disc, caliper, lug hardware and sidewall bead. Front wheel pivots are
tagged `steerable`. Tire and rim are distinct, independently replaceable parts.

Body panels, door seams, handles, side sill trim, four independent wheel-arch
lips, mirrors, lighting clusters, glass panels, seats and cockpit elements are
separate objects. The loft includes denser stations around the wheel openings;
the lower sill profile is shaped to clear the tyre crown. Important parts
carry `customization_slot` metadata for later customization tooling.

## Automotive PBR material library

The material library is split by physical/optical role rather than using one
generic material:

- **Paint:** metallic basecoat with a strong, low-roughness clearcoat layer.
- **Glass:** separate laminated windshield, side glazing and darker rear glass,
  using transmission, alpha, IOR and a small Solidify thickness.
- **Mirrors:** independent reflective optical surfaces inside painted housings.
- **Lighting:** clear polycarbonate lenses, polished reflectors, projector/DRL
  emitters, amber indicators, red brake emitters and reverse-light emitters.
- **Wheels/brakes:** machined aluminum, graphite alloy, chrome hardware and a
  dedicated iron brake-rotor material.
- **Tires/interior:** high-roughness rubber and separate soft-touch/fabric
  materials.

Materials are built around Principled BSDF properties chosen to map cleanly to
glTF metallic-roughness PBR. Blender-only procedural shader effects are
intentionally avoided so the exported GLB does not silently lose important
appearance when imported into Godot.

## Godot import notes

Import the generated GLB as a 3D scene. Keep material overrides disabled on the
first import so the authored PBR materials are preserved. In the Godot material
inspector, inspect the transparent glass surfaces and verify the project's
transparency/refraction settings on the target renderer. Clearcoat, transmission
and alpha support can vary by engine version and renderer; the Blender material
preview is not a substitute for checking the actual Godot import.

## Development notes\n\nThe wheel-opening profile was corrected in the 0.3.x pass after review found\nthe original arch-height function was inverted. Asset metadata is written before\nthe editable BLEND is saved, so both BLEND and GLB carry the version, scale,\nforward-axis and material-profile tags.\n\n## Validation status

This is an improved procedural development pass, not yet a production-approved
vehicle asset. The script has been updated on the feature branch, but the
Blender generation/export and Godot import still need to be run and visually
inspected. Review silhouette and dimensions, panel intersections, glass
thickness and normals, mirror placement, wheel-arch clearance, pivot orientation,
material appearance, and GLB import before integrating it into Pishtaz.
