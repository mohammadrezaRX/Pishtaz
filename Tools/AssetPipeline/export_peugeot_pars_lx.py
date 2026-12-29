#!/usr/bin/env python3
"""Export the imported Peugeot Pars LX Blender scene as a portable FBX asset package.

Run with Blender 5.0.1:
  blender -b Peugeot_LX.blend --python export_peugeot_pars_lx.py -- --out ./Build/Peugeot_Pars_LX_Asset
"""
from __future__ import annotations

import bpy
import json
import os
import re
import shutil
import sys
import traceback
from collections import Counter
from pathlib import Path

def parse_output_dir() -> Path:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--out" in args:
        return Path(args[args.index("--out") + 1]).resolve()
    return (Path.cwd() / "Build" / "Peugeot_Pars_LX_Asset").resolve()

def safe_name(value: str) -> str:
    value = Path(value).stem
    value = re.sub(r"[^A-Za-z0-9._-]+", "_", value).strip("._")
    return value or "texture"

def select_export_objects(objects, active):
    # Explicitly unhide only the objects that belong to this export.
    for obj in bpy.context.view_layer.objects:
        try:
            obj.select_set(False)
        except Exception:
            pass
    for obj in objects:
        try:
            obj.hide_set(False)
            obj.hide_viewport = False
            obj.select_set(True)
        except Exception:
            pass
    bpy.context.view_layer.objects.active = active

def ancestors_for(objects):
    result = set()
    for obj in objects:
        parent = obj.parent
        while parent is not None:
            if parent.type in {"EMPTY", "ARMATURE"}:
                result.add(parent)
            parent = parent.parent
    return result

def export_fbx(objects, active, target: Path):
    target.parent.mkdir(parents=True, exist_ok=True)
    select_export_objects(objects, active)
    result = bpy.ops.export_scene.fbx(
        filepath=str(target),
        check_existing=False,
        use_selection=True,
        object_types={"EMPTY", "MESH", "ARMATURE"},
        use_custom_props=True,
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_ALL",
        bake_space_transform=False,
        axis_forward="-Z",
        axis_up="Y",
        use_mesh_modifiers=False,
        mesh_smooth_type="FACE",
        use_tspace=True,
        add_leaf_bones=False,
        use_armature_deform_only=False,
        bake_anim=False,
        path_mode="COPY",
        embed_textures=True,
    )
    if "FINISHED" not in result or not target.exists() or target.stat().st_size == 0:
        raise RuntimeError(f"FBX export failed for {target}: {result}")
    return {"operator_result": sorted(result), "size_bytes": target.stat().st_size}

def main():
    source_blend = Path(bpy.data.filepath).resolve()
    if not source_blend.is_file():
        raise FileNotFoundError(f"Expected a saved Blender file; got {source_blend}")

    out = parse_output_dir()
    model_dir = out / "Models"
    collision_dir = out / "Collision"
    texture_dir = out / "Textures"
    source_dir = out / "Source"
    docs_dir = out / "Documentation"
    for folder in (model_dir, collision_dir, texture_dir, source_dir, docs_dir):
        folder.mkdir(parents=True, exist_ok=True)

    # Keep an untouched editable copy of the user's Blender scene.
    source_copy = source_dir / "Peugeot_LX_Source.blend"
    shutil.copy2(source_blend, source_copy)

    mesh_objects = [o for o in bpy.data.objects if o.type == "MESH"]
    model_meshes = [o for o in mesh_objects if not o.name.lower().endswith(".col")]
    collision_meshes = [o for o in mesh_objects if o.name.lower().endswith(".col")]
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    if not model_meshes:
        raise RuntimeError("No non-collision vehicle meshes found in the Blender scene.")
    armature = bpy.data.objects.get("oracle2") if bpy.data.objects.get("oracle2") and bpy.data.objects["oracle2"].type == "ARMATURE" else (armatures[0] if armatures else None)

    model_objects = set(model_meshes) | ancestors_for(model_meshes)
    if armature:
        model_objects.add(armature)
    model_objects = sorted(model_objects, key=lambda x: (x.type, x.name))
    model_active = armature or model_meshes[0]

    collision_objects = set(collision_meshes) | ancestors_for(collision_meshes)
    if armature:
        collision_objects.add(armature)
    collision_objects = sorted(collision_objects, key=lambda x: (x.type, x.name))

    # Export every available packed or resolvable texture to PNG.
    texture_records = []
    missing_textures = []
    used_names = set()
    for image in bpy.data.images:
        if image.source != "FILE" or image.name == "Render Result":
            continue
        if not image.size or int(image.size[0]) <= 0 or int(image.size[1]) <= 0:
            missing_textures.append({
                "name": image.name,
                "reference": image.filepath,
                "reason": "Image datablock has no loaded pixel data in the supplied .blend.",
            })
            continue

        base = safe_name(image.name)
        filename = base + ".png"
        index = 1
        while filename.lower() in used_names:
            filename = f"{base}_{index}.png"
            index += 1
        used_names.add(filename.lower())
        destination = texture_dir / filename

        try:
            original_path = image.filepath
            if image.packed_file or image.has_data:
                image.filepath_raw = str(destination)
                image.file_format = "PNG"
                image.save()
                if not destination.exists() or destination.stat().st_size == 0:
                    raise RuntimeError("Blender did not write the PNG file.")
                texture_records.append({
                    "source_name": image.name,
                    "output": f"Textures/{filename}",
                    "width": int(image.size[0]),
                    "height": int(image.size[1]),
                    "channels": int(image.channels),
                    "was_packed": bool(image.packed_file),
                    "source_reference": original_path,
                })
            else:
                missing_textures.append({
                    "name": image.name,
                    "reference": original_path,
                    "reason": "Image datablock has no accessible pixel data.",
                })
        except Exception as exc:
            missing_textures.append({
                "name": image.name,
                "reference": image.filepath,
                "reason": f"Texture export failed: {exc}",
            })

    model_fbx = model_dir / "Peugeot_Pars_LX.fbx"
    model_export = export_fbx(model_objects, model_active, model_fbx)

    collision_export = None
    if collision_meshes:
        collision_fbx = collision_dir / "Peugeot_Pars_LX_Collision.fbx"
        collision_active = armature or collision_meshes[0]
        collision_export = export_fbx(collision_objects, collision_active, collision_fbx)

    # Count geometry and describe the actual content of this imported scene.
    def geometry_stats(items):
        return {
            "mesh_objects": len(items),
            "vertices": sum(len(o.data.vertices) for o in items),
            "polygons": sum(len(o.data.polygons) for o in items),
            "names": [o.name for o in sorted(items, key=lambda x: x.name)],
        }

    model_stats = geometry_stats(model_meshes)
    collision_stats = geometry_stats(collision_meshes)
    bone_count = sum(len(o.data.bones) for o in armatures)
    material_count = len(bpy.data.materials)
    lod_tokens = sorted({
        token for o in model_meshes
        for token in re.findall(r"_(very_high|high|medium|low|very_low)$", o.data.name.lower())
    })
    unit = bpy.context.scene.unit_settings
    report = {
        "asset": "Peugeot Pars LX",
        "source_blend": source_blend.name,
        "blender_version": bpy.app.version_string,
        "scene_units": {
            "system": unit.system,
            "scale_length": float(unit.scale_length),
            "length_unit": unit.length_unit,
        },
        "model": model_stats,
        "collision": collision_stats,
        "armatures": [{"name": o.name, "bones": len(o.data.bones)} for o in armatures],
        "total_bones": bone_count,
        "materials": material_count,
        "texture_exports": texture_records,
        "missing_or_unavailable_texture_references": missing_textures,
        "lod_tokens_detected_in_mesh_datablocks": lod_tokens,
        "fbx": {
            "model": {"path": "Models/Peugeot_Pars_LX.fbx", **model_export},
            "collision": (
                {"path": "Collision/Peugeot_Pars_LX_Collision.fbx", **collision_export}
                if collision_export else None
            ),
            "axis_forward": "-Z",
            "axis_up": "Y",
            "embedded_media_requested": True,
            "animations_baked": False,
            "leaf_bones_added": False,
        },
    }
    (docs_dir / "asset_manifest.json").write_text(json.dumps(report, indent=2), encoding="utf-8")

    missing_names = sorted({item["name"] for item in missing_textures})
    notes = f"""# Peugeot Pars LX — Asset handoff

## Deliverables
- `Models/Peugeot_Pars_LX.fbx`: visual vehicle geometry, armature hierarchy, mesh names, UVs and vertex groups.
- `Collision/Peugeot_Pars_LX_Collision.fbx`: collision meshes kept separate from visual geometry.
- `Textures/`: texture images with readable PNG format, extracted from the supplied Blender scene.
- `Source/Peugeot_LX_Source.blend`: untouched editable Blender source scene.
- `Documentation/asset_manifest.json`: machine-readable export report.

## Verified scene contents
- Blender used for export: {bpy.app.version_string}
- Visual meshes: {model_stats['mesh_objects']}
- Visual geometry: {model_stats['vertices']:,} vertices / {model_stats['polygons']:,} polygons
- Collision meshes: {collision_stats['mesh_objects']}
- Collision geometry: {collision_stats['vertices']:,} vertices / {collision_stats['polygons']:,} polygons
- Armatures: {len(armatures)}; total bones: {bone_count}
- Blender materials: {material_count}
- Textures successfully written as PNG: {len(texture_records)}
- Texture references without pixel data: {len(missing_textures)}

## Integration notes
1. The visual FBX excludes objects whose names end in `.col`; collision geometry is in the separate Collision FBX.
2. The FBX uses the conventional `-Z forward, Y up` axis conversion. Check vehicle length, origin, wheel pivots and scale in the target engine before assigning handling or physics.
3. The 81-bone GTA skeleton is preserved if present. No vehicle animations are baked; the integrator must map the relevant bones (doors, bonnet, boot, steering wheel, wheels, suspension and lights) to the receiving engine's vehicle system.
4. The Blender scene contains RAGE/Sollumz-specific shader node graphs. FBX does not preserve all GTA shader behavior. Use the supplied Blender source and texture files as the reference when rebuilding PBR materials.
5. The supplied scene has only the LOD mesh labels recorded in `lod_tokens_detected_in_mesh_datablocks`. Do not assume a complete distance-based LOD set; verify and create/assign additional LODs in the receiving engine if required.
6. PNG textures are exported from images with pixel data in the supplied .blend. References listed as unavailable require substitutes or extraction from the user's own licensed GTA V installation before final material setup.

## Missing or unavailable texture references
""" + ("\n".join(f"- `{name}`" for name in missing_names) if missing_names else "- None detected.") + """

## Important status
This package is a model/texture handoff, not a finished playable vehicle prefab. It does not contain game code, wheel physics, suspension tuning, sounds, input, camera logic or engine-specific vehicle configuration.
"""
    (out / "ASSET_NOTES.md").write_text(notes, encoding="utf-8")

    # Copy a short README beside all deliverables.
    (out / "README.txt").write_text(
        "Peugeot Pars LX asset handoff. Start with ASSET_NOTES.md. "
        "Use Models/Peugeot_Pars_LX.fbx for the visual model and "
        "Collision/Peugeot_Pars_LX_Collision.fbx for separate collision geometry. "
        "Textures and original editable scene are included.\n",
        encoding="utf-8"
    )
    print("ASSET_EXPORT_REPORT", json.dumps({
        "model_meshes": model_stats["mesh_objects"],
        "model_vertices": model_stats["vertices"],
        "model_polygons": model_stats["polygons"],
        "collision_meshes": collision_stats["mesh_objects"],
        "bones": bone_count,
        "materials": material_count,
        "textures_written": len(texture_records),
        "missing_texture_refs": len(missing_textures),
        "fbx_size": model_export["size_bytes"],
    }, sort_keys=True))

if __name__ == "__main__":
    try:
        main()
    except Exception:
        traceback.print_exc()
        raise
