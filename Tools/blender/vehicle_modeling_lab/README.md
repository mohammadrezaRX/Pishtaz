# Pishtaz Vehicle Modeling Lab

This isolated Blender workspace authors original vehicle geometry. It is not part of the shipped Godot runtime.

## Peugeot Pars exterior — V4 sculpted surface pass

The active V4 exterior generator is generate_peugeot_pars_v4.py.

    blender --background --python Tools/blender/vehicle_modeling_lab/generate_peugeot_pars_v4.py

V4 replaces the block-like V3.2 silhouette with a dense longitudinal loft, cubic Hermite station interpolation, a Catmull–Clark-smoothed stamped shell, formed wheel openings, crowned roof, curved glazing, sculpted A/B/C pillars, real panel gaps and individually surfaced fascia optics. The body shell is a continuous mesh; cubes are not used to form the exterior body.

The longitudinal profile deliberately separates the longer bonnet from the shorter boot lid (1.13 m versus 0.79 m in the current surface profile). The roof, windscreen, side glazing, backlight, quarter glass, door lines and fender edges are laid out around this shell.

## Technical dimensions

The generator reads metric dimensions from sedan_profile.json and checks them before building:

- Overall length: 4,498 mm
- Overall width: 1,704 mm
- Overall height: 1,410 mm
- Wheelbase: 2,669 mm
- Front overhang: 911 mm
- Rear overhang: 918 mm

The axle positions and envelope are validated independently before output. These are manufacturer/manual envelope values, not a claim that every cosmetic surface coordinate is an OEM CAD measurement.

## Outputs

- Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.blend
- Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.png
- Side, front and rear three-quarter review PNGs.
- Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.glb

GitHub Actions runs Blender headlessly, saves the editable scene, renders four views, reopens the scene, checks body mesh density and panel groups, exports GLB, reimports the GLB and validates the model envelope.

A passing CI run verifies that the asset is generated and structurally valid. It does not by itself certify a production-ready match; visual comparison against the real Pars side, front and rear references remains part of acceptance.
