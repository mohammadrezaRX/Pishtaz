# Pishtaz Vehicle Modeling Lab

This directory is the isolated Blender workspace for building and inspecting vehicle assets. It lives on the dedicated branch work/vehicle-modeling-lab-2026-12-27; it is not part of the shipped Godot runtime and is not merged into main.

## Reference vehicle

The initial reference is **Four-door saloon car, silver, with interior** from Innerscene:

- Source page: https://www.innerscene.com/tools/library/3d-parts/four-door-saloon-car-silver-with-interior-0ee4e4ad
- Source download: https://www.innerscene.com/api/library/four-door-saloon-car-silver-with-interior-0ee4e4ad/download
- Format: GLB 2.0
- Published size: 1.1 MB
- Published dimensions: 2130 × 4727 × 1460 mm (width × depth × height)
- License: CC0 public-domain dedication, as stated on the source page.

The model is stored only as a **reference asset** under Workspace/VehicleModeling/Reference/. It is not wired into the game or used as a production car. Keep the source and license metadata with it.

## Install the reference

On Windows PowerShell, from the repository root, run:

    ./Tools/blender/vehicle_modeling_lab/install_reference_model.ps1

A GitHub Actions workflow on this branch also runs that installer and commits the validated GLB and manifest back to this branch.

## Prepare the Blender workspace

With Blender 3.6+ (Blender 4.x recommended), run from the repository root:

    blender --background --python Tools/blender/vehicle_modeling_lab/prepare_reference_scene.py

The script imports the reference without changing its mesh, puts it in a dedicated collection, marks the source/license metadata on the objects, creates a neutral inspection studio, and saves:

- Workspace/VehicleModeling/Output/Saloon_Reference_Inspection.blend

Set PISHTAZ_RENDER_REVIEW=1 before running to also generate a PNG inspection render beside the .blend file.

## Working rules

1. Preserve the downloaded GLB as the untouched reference.
2. Do not edit the source reference in place. Build new geometry in separate collections/files.
3. Record measured dimensions and modeling assumptions before creating procedural geometry.
4. Keep source/reference assets separate from original Pishtaz production assets.
5. Do not merge this branch into main until the user explicitly approves the generated vehicle and its game integration.

The next development step is a separate, original procedural vehicle generator. This setup does not claim that a production-ready car generator has already been implemented.
