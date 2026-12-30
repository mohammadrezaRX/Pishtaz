# Peugeot Pars LX — Asset handoff

## Deliverables
- `Models/Peugeot_Pars_LX.fbx`: visual vehicle geometry, armature hierarchy, mesh names, UVs and vertex groups.
- `Collision/Peugeot_Pars_LX_Collision.fbx`: collision meshes kept separate from visual geometry.
- `Textures/`: texture images with readable PNG format, extracted from the supplied Blender scene.
- `Source/Peugeot_LX_Source.blend`: untouched editable Blender source scene.
- `Documentation/asset_manifest.json`: machine-readable export report.

## Verified scene contents
- Blender used for export: 5.0.1
- Visual meshes: 46
- Visual geometry: 116,966 vertices / 148,742 polygons
- Collision meshes: 25
- Collision geometry: 601 vertices / 856 polygons
- Armatures: 1; total bones: 81
- Blender materials: 46
- Textures successfully written as PNG: 15
- Texture references without pixel data: 21

## Integration notes
1. The visual FBX excludes objects whose names end in `.col`; collision geometry is in the separate Collision FBX.
2. The FBX uses the conventional `-Z forward, Y up` axis conversion. Check vehicle length, origin, wheel pivots and scale in the target engine before assigning handling or physics.
3. The 81-bone GTA skeleton is preserved if present. No vehicle animations are baked; the integrator must map the relevant bones (doors, bonnet, boot, steering wheel, wheels, suspension and lights) to the receiving engine's vehicle system.
4. The Blender scene contains RAGE/Sollumz-specific shader node graphs. FBX does not preserve all GTA shader behavior. Use the supplied Blender source and texture files as the reference when rebuilding PBR materials.
5. The supplied scene has only the LOD mesh labels recorded in `lod_tokens_detected_in_mesh_datablocks`. Do not assume a complete distance-based LOD set; verify and create/assign additional LODs in the receiving engine if required.
6. PNG textures are exported from images with pixel data in the supplied .blend. References listed as unavailable require substitutes or extraction from the user's own licensed GTA V installation before final material setup.

## Missing or unavailable texture references
- `black`
- `blank_normal`
- `carbon_mesh_shader_spec`
- `plate01`
- `plate01_n`
- `vehicle_generic_alloy_silver_spec`
- `vehicle_generic_detail2`
- `vehicle_generic_detail2_normal`
- `vehicle_generic_detail_spec`
- `vehicle_generic_doorshut`
- `vehicle_generic_doorshut_normal`
- `vehicle_generic_glassdirt`
- `vehicle_generic_glasswindows2`
- `vehicle_generic_plate_font`
- `vehicle_generic_plate_font_n`
- `vehicle_generic_smallspecmap`
- `vehicle_generic_tyrewall_dirt`
- `vehicle_generic_tyrewall_normal`
- `vehicle_generic_tyrewall_spec`
- `vehicle_generic_tyrewallblack`
- `vehicle_genericmud_car`

## Important status
This package is a model/texture handoff, not a finished playable vehicle prefab. It does not contain game code, wheel physics, suspension tuning, sounds, input, camera logic or engine-specific vehicle configuration.


## Generated runtime wheel resource

- `Models/Peugeot_LX_Wheel.glb` is generated from the original `wheel_lf.child` mesh by the Sollumz 2.9.1 wheel-instance pipeline. The source Blender scene remains preserved separately and was not overwritten.
- The runtime GLB is a single, pivot-centred Mesh resource. The player visual instantiates that same Mesh resource four times; every tyre has its own suspension/steering/spin pivots.
- The source `hub_lf`, `hub_rf`, `hub_lr`, and `hub_rr` parts remain separate and are attached to their matching runtime wheel pivots.
- Right-side visual instances are flipped outward and use the mirrored spin sign. Runtime physics still computes four independent wheel states and suspension/tire forces.
- Exact source wheel-bone, collision-envelope, pivot, scale and Sollumz operator results are recorded in `Documentation/wheel_runtime_manifest.json`.
- The Android installation workflow keeps the full house/tree/world assets and all source texture maps. No texture/model pruning or APK-size optimization is performed in this build.
