# Pishtaz Vehicle Modeling Lab

This isolated Blender workspace is for authoring and validating original vehicle geometry. It is not part of the shipped Godot runtime.

## Peugeot Pars surface generator

The active generator is `generate_peugeot_pars.py`. It builds a Peugeot Pars / 405-derived four-door saloon from original Blender geometry and the editable metric profile in `sedan_profile.json`.

Run from the repository root:

```bash
blender --background --python Tools/blender/vehicle_modeling_lab/generate_peugeot_pars.py
```

Optional environment variables:

- `PISHTAZ_CAR_OUTPUT`: override the output `.blend` path.
- `PISHTAZ_RENDER_REVIEW=1`: produce the four photographic review views.
- `PISHTAZ_EXPORT_GLB=1`: export the vehicle-only GLB.

The longitudinal convention is explicit and validated: **front = -Y, rear = +Y**. The profile uses the manufacturer manual's metric envelope: 4.498 m overall length, 1.704 m body width, 1.410 m height, 2.669 m wheelbase, 0.911 m front overhang and 0.918 m rear overhang. Front and rear wheel centres are derived independently from those overhangs; this prevents a mirrored or reversed axle layout.

## Parameter groups

`sedan_profile.json` contains independent settings for:

- Vehicle envelope, tracks, wheel radius and tyre width.
- Longitudinal body cross-sections, side shoulder, beltline, deck and cabin floor transition.
- Bonnet and boot boundaries.
- Roof length, width, crown, windshield rake, glazing bulge, pillar sizes and seals.
- Front grille, headlamps, indicators, lower intake, fog lamps and bumper.
- Rear lamps, registration plate, reflectors and bumper.
- Door boundaries, handles, side moulding, sill and fuel-filler position.
- Wheel spoke count, rim proportions, hub and brake dimensions.
- Interior seat, dashboard, steering and floor placement.
- Paint/glass materials and render resolution/samples.

The body is a continuous longitudinal loft with a recessed cabin tub and Boolean-cut wheel openings. Hood and boot shut lines are projected onto the same shell rather than added as floating duplicate skins. Glazing and fascia inserts are separately generated curved surfaces fitted to the shell.

## Output

- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.blend`
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.png`
- Side, front and rear-three-quarter review PNGs.
- `Workspace/VehicleModeling/Output/Pishtaz_Sedan_Procedural_Prototype.glb` when GLB export is enabled.

## Quality gates

GitHub Actions compiles the Python generator, validates the JSON profile, runs Blender headlessly, renders four views, saves and reopens the Blender scene, checks expected geometry groups, validates PNG/GLB containers and reimports the GLB.

A passing CI run proves that the generator executed and the files are structurally usable. It does **not** by itself certify photorealistic likeness. The four Blender renders still require visual review against real Peugeot Pars photographs and the technical side/front/rear drawing before the sedan is accepted as complete. Do not start other vehicle body styles until this sedan passes that review.
