# Peugeot Pars LX 2007 — GTA V source asset

## Source and attribution
- Original author credited by the source listing: **GTArman**
- Listing/uploader: **slavaska**
- Source page: https://www.gtaall.com/gta-5/cars/168940-peugeot-pars-lx-2007add-on.html
- In-game model name: `parslx`
- Original source files retained in this folder: `Peugeot_LX.blend`, `oracle2.yft`, `oracle2_hi.yft`, and `oracle2.ytd`.

## Wheel source structure
The Blender 5.0.1 inspection identified one visual wheel mesh, `wheel_lf.child`, with 15,489 vertices and 21,429 polygons. The three other visual wheel placements are Sollumz/GTA V instances attached to the existing `oracle2` armature bones; they are not missing source meshes. Its 343 disconnected mesh components belong to the same wheel object and must not be separated by loose parts.

The four wheel bones are `wheel_lf`, `wheel_rf`, `wheel_lr`, and `wheel_rr`. The source has four separate collision meshes: `wheel_lf.col`, `wheel_rf.col`, `wheel_lr.col`, and `wheel_rr.col`.

The source wheel's existing `Copy Transforms` constraint targets `oracle2/wheel_lf`. Current Sollumz uses `COPY_TRANSFORMS` with target space `POSE` and owner space `LOCAL`; do not replace it with a legacy `CHILD_OF` constraint.

## Generated game runtime asset
- `Peugeot_LX_Wheel.glb` is generated from the source wheel mesh for Godot.
- The GLB contains one pivot-centred mesh resource. The game creates four independent visual instances, each with its own steering/suspension pivot and spin pivot.
- The game vehicle profile uses a 0.3075 m wheel radius. The generated runtime mesh is uniformly scaled to that measured profile radius; the original Blender source and collision data remain at their source dimensions.
- `wheel_runtime_manifest.json` records the generated geometry, Sollumz preview operator result, bone mapping, collision alignment and scale.
- The original `.blend` is never overwritten by the pipeline. A separate generated preview copy is included in the asset package.

## Materials and redistribution
The original Sollumz/RAGE material graph and texture dictionary are retained in the source files. A GLB runtime material is derived from image data available to the Blender scene. Missing/unloaded DDS texture pixels cannot be assumed to have been reproduced exactly in the GLB; the source `.blend` and `.ytd` remain the reference for later material refinement.

This repository preserves the source attribution and source files supplied to the project. This README does not claim that the third-party model is independently licensed for redistribution; follow the source author's terms when distributing the model outside the project.
