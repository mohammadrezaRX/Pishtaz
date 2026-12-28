# Pishtaz Vehicle Modeling Lab

This isolated Blender workspace authors original vehicle geometry. It is not part of the shipped Godot runtime.

## Peugeot Pars generator

The active script is `generate_peugeot_pars.py` (current iteration 3.2); all metric dimensions and fine controls are read from `sedan_profile.json`.

```bash
blender --background --python Tools/blender/vehicle_modeling_lab/generate_peugeot_pars.py
```

Optional environment variables:

- `PISHTAZ_CAR_OUTPUT`: override the output `.blend` path.
- `PISHTAZ_RENDER_REVIEW=1`: produce the four photographic review views.
- `PISHTAZ_EXPORT_GLB=1`: export the vehicle-only GLB.
- `PISHTAZ_BODY_ONLY=1`: remove the cabin/interior objects from the saved model and render only the exterior body, glazing, wheels and exterior fittings. The cabin profile remains available for full-cabin builds.

The longitudinal convention is explicit and validated: front = `-Y`, rear = `+Y`. The current metric envelope is 4.498 m long, 1.704 m wide, 1.410 m high, with a 2.669 m wheelbase, 0.911 m front overhang and 0.918 m rear overhang.

## Parameter architecture

The JSON profile is divided by physical subsystem. The exterior includes longitudinal body stations, hood/boot boundaries, shoulder/belt lines, cabin and roof shaping, wheel dimensions, fascia lamps, intake, grille, bumpers, panel seams, handles and paint.

The cabin is now split into 16 major groups. Iteration 3.1 corrected the dashboard/centre-stack position relative to the windscreen and lowered the rear parcel shelf into the interior envelope. Iteration 3.2 adds a body-only review mode for judging the exterior silhouette independently:

- Palette and interior material response.
- Floor pan, tunnel, carpets and footwell mats.
- Dashboard upper/lower skins, glovebox, airbag seam and defroster slots.
- Instrument binnacle, gauge count, bezels, graduations, needles and displays.
- Steering wheel, hub, spokes, buttons, column and stalks.
- Centre stack: wood surround, vents and louvres, hazard switch, radio, keys, HVAC controls and storage.
- Centre console, manual gear lever, gaiter, handbrake, armrest and cupholders.
- Front bucket seat geometry, bolsters, woven inserts, stitching, rails and head restraints.
- Rear three-place bench, three head restraints, inserts, stitching, folding armrest and trunk pass-through.
- Four inner door cards, upper pads, wood trim, pulls, releases, window switches, speakers and map pockets.
- Front/rear restraint straps and buckles.
- Headliner, visors, mirror, dome lamp and grab handles.
- Rear parcel shelf and speaker modules.
- Trunk carpet, side liners, bulkhead, spare wheel and tool cover.
- Detail scale controls for buttons, seams, switches and fasteners.

Every group is represented by explicit editable values in the profile. Geometry creation is data-driven; changing seat spacing, upholstery width, instrument size, centre stack layout, door-card location, wheel details or trunk dimensions does not require editing the geometry-building code.

## Output and quality gates

- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.blend`
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.png`
- Side, front, rear-three-quarter and dedicated cabin review PNGs.
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.glb` when GLB export is enabled.

GitHub Actions compiles the script, validates the JSON profile, runs Blender headlessly in body-only mode, renders four exterior views, reopens the editable scene, confirms interior objects are absent, validates image/GLB containers and reimports the GLB.

A passing CI run proves execution and file integrity, not a finished production model. Human visual review against real Peugeot Pars exterior and interior references is still required. Do not start another vehicle body style until this sedan is accepted.
