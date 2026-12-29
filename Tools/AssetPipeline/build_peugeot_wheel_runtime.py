#!/usr/bin/env python3
"""Build a Godot-ready, single-mesh wheel resource from the original GTA V wheel.

The source .blend is only read. Sollumz's official wheel preview operator is
executed against a temporary Sollumz hierarchy in memory, then a wheel mesh
centred on the wheel_lf bone pivot is exported once as GLB. Runtime shares this
one mesh resource across four independently animated MeshInstance3D nodes.
"""
from __future__ import annotations

import importlib
import json
import math
import os
import sys
import traceback
from pathlib import Path

import bpy
from mathutils import Vector


BONES = ("wheel_lf", "wheel_rf", "wheel_lr", "wheel_rr")
COLLISIONS = tuple(f"{name}.col" for name in BONES)
SOURCE_MESH = "wheel_lf.child"
ARMATURE_NAME = "oracle2"
DRAWABLE_NAME = "oracle2.mesh"


def cli_args() -> dict[str, object]:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    values = {}
    i = 0
    while i < len(args):
        if args[i].startswith("--") and i + 1 < len(args):
            key = args[i][2:]
            values[key] = float(args[i + 1]) if key == "runtime-wheel-radius" else Path(args[i + 1]).resolve()
            i += 2
        else:
            raise RuntimeError(f"Unexpected argument: {args[i]}")
    for key in ("output-glb", "output-report", "preview-blend", "runtime-wheel-radius"):
        if key not in values:
            raise RuntimeError(f"Missing --{key}")
    return values


def install_and_register_sollumz():
    addon_dir = Path(os.environ["SOLLUMZ_ADDON_DIR"]).resolve()
    if not (addon_dir / "__init__.py").is_file():
        raise RuntimeError(f"Sollumz addon directory is invalid: {addon_dir}")
    sys.path.insert(0, str(addon_dir.parent))
    # Use Blender's supported add-on activation path so its preferences record
    # exists before Sollumz registers its preference classes.
    enable_result = bpy.ops.preferences.addon_enable(module=addon_dir.name)
    if "FINISHED" not in enable_result:
        raise RuntimeError(f"Blender could not enable Sollumz add-on {addon_dir.name}: {enable_result}")
    addon = importlib.import_module(addon_dir.name)
    if not hasattr(bpy.types.Object, "sollumz_is_physics_child_mesh"):
        raise RuntimeError("Sollumz did not register the Is Wheel Mesh property.")
    if not hasattr(bpy.ops, "sollumz") or not hasattr(bpy.ops.sollumz, "generate_wheel_instances"):
        raise RuntimeError("Sollumz did not register Generate Wheel Instances.")
    return addon


def bounds_of_mesh_local(mesh):
    if not mesh.vertices:
        raise RuntimeError("Wheel mesh has no vertices.")
    mins = [min(float(v.co[k]) for v in mesh.vertices) for k in range(3)]
    maxs = [max(float(v.co[k]) for v in mesh.vertices) for k in range(3)]
    center = [(mins[k] + maxs[k]) * 0.5 for k in range(3)]
    size = [maxs[k] - mins[k] for k in range(3)]
    return mins, maxs, center, size


def world_bounds_center(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    lo = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    hi = Vector((max(v.x for v in corners), max(v.y for v in corners), max(v.z for v in corners)))
    return (lo + hi) * 0.5


def make_gltf_material(source_material):
    material = bpy.data.materials.new(name=f"{source_material.name}_RuntimePBR")
    material.diffuse_color = source_material.diffuse_color
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    shader = nodes.new("ShaderNodeBsdfPrincipled")
    links.new(shader.outputs["BSDF"], output.inputs["Surface"])

    base_color = tuple(float(v) for v in source_material.diffuse_color)
    roughness = 0.86
    metallic = 0.0
    source_image = None
    if source_material.use_nodes and source_material.node_tree:
        original_shader = next((n for n in source_material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if original_shader:
            color_input = original_shader.inputs.get("Base Color")
            if color_input:
                if color_input.is_linked:
                    for link in color_input.links:
                        if link.from_node.type == "TEX_IMAGE" and link.from_node.image:
                            candidate = link.from_node.image
                            if candidate.has_data and candidate.size[0] > 0 and candidate.size[1] > 0:
                                source_image = candidate
                                break
                else:
                    base_color = tuple(float(v) for v in color_input.default_value)
            if original_shader.inputs.get("Roughness"):
                roughness = float(original_shader.inputs["Roughness"].default_value)
            if original_shader.inputs.get("Metallic"):
                metallic = float(original_shader.inputs["Metallic"].default_value)

    # A missing DDS image must not turn a tyre into a white default material.
    # The original RAGE material remains intact in the source/preview .blend.
    if source_image is None and "tyrewallblack" in source_material.name.lower():
        base_color = (0.035, 0.038, 0.041, 1.0)
        roughness = max(roughness, 0.82)
        metallic = 0.0

    shader.inputs["Base Color"].default_value = base_color
    shader.inputs["Roughness"].default_value = max(0.05, min(1.0, roughness))
    shader.inputs["Metallic"].default_value = max(0.0, min(1.0, metallic))
    if source_image is not None:
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = source_image
        links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    return material, source_image is not None, base_color, roughness, metallic


def main():
    args = cli_args()
    source_blend = Path(bpy.data.filepath).resolve()
    if not source_blend.is_file():
        raise RuntimeError(f"Source .blend not found: {source_blend}")

    addon = install_and_register_sollumz()
    from Sollumz.sollumz_properties import SollumType

    wheel = bpy.data.objects.get(SOURCE_MESH)
    armature = bpy.data.objects.get(ARMATURE_NAME)
    drawable = bpy.data.objects.get(DRAWABLE_NAME)
    if wheel is None or wheel.type != "MESH":
        raise RuntimeError(f"Missing visual source wheel mesh: {SOURCE_MESH}")
    if armature is None or armature.type != "ARMATURE":
        raise RuntimeError(f"Missing vehicle armature: {ARMATURE_NAME}")
    if drawable is None:
        raise RuntimeError(f"Missing drawable parent: {DRAWABLE_NAME}")

    missing_bones = [name for name in BONES if name not in armature.data.bones]
    if missing_bones:
        raise RuntimeError(f"Required wheel bones are missing: {missing_bones}")
    missing_collisions = [name for name in COLLISIONS if (bpy.data.objects.get(name) is None)]
    if missing_collisions:
        raise RuntimeError(f"Required independent wheel collisions are missing: {missing_collisions}")

    # The contemporary Sollumz flag is exposed in the Fragment child-object
    # properties. No geometry is duplicated or separated into loose parts.
    armature.sollum_type = SollumType.FRAGMENT
    drawable.sollum_type = SollumType.DRAWABLE
    wheel.sollum_type = SollumType.DRAWABLE_MODEL
    wheel.sollumz_is_physics_child_mesh = True

    constraints = [
        c for c in wheel.constraints
        if c.type == "COPY_TRANSFORMS" and c.target == armature and c.subtarget == "wheel_lf"
    ]
    if len(constraints) != 1:
        raise RuntimeError(
            "Expected exactly one Copy Transforms constraint targeting oracle2/wheel_lf; "
            "the source hierarchy was not silently rewritten."
        )
    constraint = constraints[0]
    # Sollumz 2.9.1 uses COPY_TRANSFORMS with these spaces. CHILD_OF is not
    # substituted because that is not the current Sollumz implementation.
    constraint.mix_mode = "BEFORE_FULL"
    constraint.target_space = "POSE"
    constraint.owner_space = "LOCAL"

    # Remove only a stale preview collection from a prior generated preview.
    old_preview = bpy.data.objects.get(f"{ARMATURE_NAME}.wheel_previews")
    if old_preview:
        for obj in list(old_preview.children):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.objects.remove(old_preview, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    wheel.select_set(True)
    bpy.context.view_layer.objects.active = wheel
    if not bpy.ops.sollumz.generate_wheel_instances.poll():
        raise RuntimeError("Sollumz Generate Wheel Instances poll failed for this fragment hierarchy.")
    operator_result = bpy.ops.sollumz.generate_wheel_instances()
    if "FINISHED" not in operator_result:
        raise RuntimeError(f"Sollumz Generate Wheel Instances failed: {operator_result}")

    preview_root = bpy.data.objects.get(f"{ARMATURE_NAME}.wheel_previews")
    if preview_root is None:
        raise RuntimeError("Sollumz reported success but did not create its wheel preview parent.")
    preview_map = {obj.name: obj for obj in preview_root.children}
    expected_preview_names = {f"{name}.preview" for name in BONES if name != "wheel_lf"}
    if not expected_preview_names.issubset(preview_map):
        raise RuntimeError(
            f"Sollumz preview is incomplete: expected {sorted(expected_preview_names)}, "
            f"got {sorted(preview_map)}"
        )
    for bone_name in BONES:
        if bone_name == "wheel_lf":
            continue
        instance = preview_map[f"{bone_name}.preview"]
        if instance.data != wheel.data:
            raise RuntimeError(f"{bone_name} preview copied geometry instead of sharing the source mesh.")
        instance_constraints = [
            c for c in instance.constraints
            if c.type == "COPY_TRANSFORMS" and c.target == armature and c.subtarget == bone_name
        ]
        if len(instance_constraints) != 1:
            raise RuntimeError(f"{bone_name} preview is not attached to its own wheel bone.")

    # Confirm that every collision is centred on its corresponding bone and
    # that the model's wheel radius agrees with the collision envelope.
    depsgraph = bpy.context.evaluated_depsgraph_get()
    bpy.context.view_layer.update()
    collision_records = []
    collision_radii = []
    for bone_name, collision_name in zip(BONES, COLLISIONS):
        collision = bpy.data.objects[collision_name]
        pose_bone = armature.pose.bones[bone_name]
        bone_center = armature.matrix_world @ pose_bone.head
        collision_center = world_bounds_center(collision)
        center_error = float((collision_center - bone_center).length)
        collision_radius = max(float(collision.dimensions.y), float(collision.dimensions.z)) * 0.5
        collision_radii.append(collision_radius)
        collision_records.append({
            "bone": bone_name,
            "collision_object": collision_name,
            "vertices": len(collision.data.vertices),
            "polygons": len(collision.data.polygons),
            "world_dimensions": [round(float(v), 6) for v in collision.dimensions],
            "bone_to_collision_center_error_m": round(center_error, 6),
            "collision_radius_m": round(collision_radius, 6),
        })
        if center_error > 0.03:
            raise RuntimeError(
                f"{collision_name} is {center_error:.4f} m away from {bone_name}; "
                "wheel collision alignment is outside the 3 cm acceptance tolerance."
            )

    # Evaluate the one source tyre mesh and all four weighted hub meshes.
    # Hub visuals are real source geometry (737 vertices / 1,046 polygons each),
    # and are part of the final rim appearance; do not silently omit them.
    evaluated_wheel = wheel.evaluated_get(depsgraph)
    evaluated_wheel_mesh = evaluated_wheel.to_mesh(preserve_all_data_layers=True, depsgraph=depsgraph)
    if evaluated_wheel_mesh is None or len(evaluated_wheel_mesh.vertices) != 15489 or len(evaluated_wheel_mesh.polygons) != 21429:
        raise RuntimeError("Evaluated source wheel topology does not match the inspected 15,489 / 21,429 mesh.")
    tire_mesh_copy = evaluated_wheel_mesh.copy()
    tire_world = evaluated_wheel.matrix_world.copy()
    evaluated_wheel.to_mesh_clear()

    hub_objects = {}
    hub_mesh_copies = {}
    hub_world_matrices = {}
    hub_alignment_records = []
    reference_hub_dimensions = None
    for wheel_bone in BONES:
        side = wheel_bone.removeprefix("wheel_")
        hub_name = f"hub_{side}"
        hub_obj = bpy.data.objects.get(hub_name)
        if hub_obj is None or hub_obj.type != "MESH":
            raise RuntimeError(f"Missing original rim/hub mesh object: {hub_name}")
        if len(hub_obj.data.vertices) != 737 or len(hub_obj.data.polygons) != 1046:
            raise RuntimeError(f"{hub_name} topology differs from the inspected 737 / 1,046 source mesh.")
        if hub_obj.vertex_groups.get(hub_name) is None:
            raise RuntimeError(f"{hub_name} is missing its expected weighted vertex group.")
        armature_modifiers = [m for m in hub_obj.modifiers if m.type == "ARMATURE" and m.object == armature]
        if len(armature_modifiers) != 1:
            raise RuntimeError(f"{hub_name} is not driven by the original oracle2 armature.")

        evaluated_hub = hub_obj.evaluated_get(depsgraph)
        evaluated_hub_mesh = evaluated_hub.to_mesh(preserve_all_data_layers=True, depsgraph=depsgraph)
        if evaluated_hub_mesh is None:
            raise RuntimeError(f"Could not evaluate original rim/hub mesh: {hub_name}")
        hub_world = evaluated_hub.matrix_world.copy()
        hub_mesh_copies[hub_name] = evaluated_hub_mesh.copy()
        hub_world_matrices[hub_name] = hub_world
        evaluated_hub.to_mesh_clear()
        hub_objects[hub_name] = hub_obj

        target_bone = armature.pose.bones[wheel_bone]
        target_bone_world = armature.matrix_world @ target_bone.matrix
        hub_to_bone = target_bone_world.inverted_safe() @ hub_world
        transformed_hub_verts = [hub_to_bone @ vertex.co for vertex in hub_mesh_copies[hub_name].vertices]
        hub_mins = [min(float(v[k]) for v in transformed_hub_verts) for k in range(3)]
        hub_maxs = [max(float(v[k]) for v in transformed_hub_verts) for k in range(3)]
        hub_center = [(hub_mins[k] + hub_maxs[k]) * 0.5 for k in range(3)]
        hub_dimensions = [hub_maxs[k] - hub_mins[k] for k in range(3)]
        # The hub/rim is intentionally mounted on the outside wheel face.
        # Its axial X offset is part of the source model, while its radial Y/Z
        # centre must align with the corresponding wheel rotation axis.
        radial_center_error = math.sqrt(hub_center[1] ** 2 + hub_center[2] ** 2)
        if radial_center_error > 0.03:
            raise RuntimeError(
                f"{hub_name} radial centre is offset by {radial_center_error:.4f} m from {wheel_bone}."
            )
        if reference_hub_dimensions is None:
            reference_hub_dimensions = hub_dimensions
        elif any(abs(hub_dimensions[k] - reference_hub_dimensions[k]) > 0.015 for k in range(3)):
            raise RuntimeError(f"{hub_name} dimensions do not match the other original rim/hub meshes.")
        hub_alignment_records.append({
            "hub_object": hub_name,
            "target_wheel_bone": wheel_bone,
            "vertices": len(hub_mesh_copies[hub_name].vertices),
            "polygons": len(hub_mesh_copies[hub_name].polygons),
            "bone_local_dimensions": [round(v, 6) for v in hub_dimensions],
            "bone_local_center": [round(v, 6) for v in hub_center],
            "bone_to_hub_radial_center_error_m": round(radial_center_error, 6),
            "hub_axial_x_offset_m": round(hub_center[0], 6),
            "vertex_group": hub_name,
            "armature_modifier_target": armature.name,
        })

    # The source hub variants must occupy matching local positions. They are
    # then represented by the same shared mesh and mirrored for the opposite side.
    hub_reference = hub_mesh_copies["hub_lf"]
    hub_reference_dims = reference_hub_dimensions
    # Join the actual evaluated tyre and left-front hub geometry without
    # applying destructive edits to the source objects or their mesh datablocks.
    temp_collection = bpy.data.collections.new("PeugeotWheelGeometryJoin_TEMP")
    bpy.context.scene.collection.children.link(temp_collection)
    tire_temp_obj = bpy.data.objects.new("PeugeotWheel_Tire_TEMP", tire_mesh_copy)
    temp_collection.objects.link(tire_temp_obj)
    tire_temp_obj.matrix_world = tire_world
    hub_temp_obj = bpy.data.objects.new("PeugeotWheel_Hub_TEMP", hub_reference.copy())
    temp_collection.objects.link(hub_temp_obj)
    hub_temp_obj.matrix_world = hub_world_matrices["hub_lf"]

    bpy.ops.object.select_all(action="DESELECT")
    tire_temp_obj.select_set(True)
    hub_temp_obj.select_set(True)
    bpy.context.view_layer.objects.active = tire_temp_obj
    join_result = bpy.ops.object.join()
    if "FINISHED" not in join_result:
        raise RuntimeError(f"Could not combine original tyre and hub geometry: {join_result}")
    mesh = tire_temp_obj.data.copy()
    joined_world = tire_temp_obj.matrix_world.copy()
    pose_bone = armature.pose.bones["wheel_lf"]
    bone_world = armature.matrix_world @ pose_bone.matrix
    world_to_bone = bone_world.inverted_safe()
    for vertex in mesh.vertices:
        vertex.co = world_to_bone @ joined_world @ vertex.co
    mesh.update()

    bpy.data.objects.remove(tire_temp_obj, do_unlink=True)
    for obj in list(temp_collection.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.collections.remove(temp_collection)
    for copied_mesh in (tire_mesh_copy, *hub_mesh_copies.values()):
        if copied_mesh.users == 0:
            bpy.data.meshes.remove(copied_mesh)

    mins, maxs, local_center, dimensions = bounds_of_mesh_local(mesh)
    mesh_center_error = math.sqrt(sum(v * v for v in local_center))
    visual_radius = max(
        math.sqrt(float(v.co.y) ** 2 + float(v.co.z) ** 2) for v in mesh.vertices
    )
    if len(mesh.vertices) != 16226 or len(mesh.polygons) != 22475:
        raise RuntimeError(
            f"Combined tyre + rim geometry should have 16,226 vertices / 22,475 polygons; "
            f"got {len(mesh.vertices)} / {len(mesh.polygons)}."
        )
    if mesh_center_error > 0.03:
        raise RuntimeError(
            f"Wheel mesh pivot is offset by {mesh_center_error:.4f} m from wheel_lf; "
            "refusing to silently shift the geometry."
        )
    collision_radius_mean = sum(collision_radii) / len(collision_radii)
    if abs(visual_radius - collision_radius_mean) > 0.02:
        raise RuntimeError(
            f"Visual wheel radius {visual_radius:.4f} m differs from collision radius "
            f"{collision_radius_mean:.4f} m by more than 2 cm."
        )

    source_visual_radius = visual_radius
    target_runtime_radius = float(args["runtime-wheel-radius"])
    if target_runtime_radius <= 0.0:
        raise RuntimeError("Runtime wheel radius must be positive.")
    runtime_scale = target_runtime_radius / source_visual_radius
    for vertex in mesh.vertices:
        vertex.co *= runtime_scale
    mesh.update()
    runtime_visual_radius = source_visual_radius * runtime_scale
    runtime_mins, runtime_maxs, runtime_center, runtime_dimensions = bounds_of_mesh_local(mesh)

    source_materials = list(mesh.materials)
    pbr_records = []
    for index, source_material in enumerate(source_materials):
        if source_material is None:
            fallback = bpy.data.materials.new("PeugeotWheel_DefaultRubber")
            fallback.diffuse_color = (0.035, 0.038, 0.041, 1.0)
            fallback.use_nodes = True
            mesh.materials[index] = fallback
            pbr_records.append({"source": None, "runtime": fallback.name, "texture_loaded": False})
            continue
        runtime_material, texture_loaded, base_color, roughness, metallic = make_gltf_material(source_material)
        mesh.materials[index] = runtime_material
        pbr_records.append({
            "source": source_material.name,
            "runtime": runtime_material.name,
            "texture_loaded": texture_loaded,
            "base_color": [round(float(v), 5) for v in base_color],
            "roughness": round(float(roughness), 5),
            "metallic": round(float(metallic), 5),
        })

    export_collection = bpy.data.collections.new("PeugeotWheelRuntimeExport_TEMP")
    bpy.context.scene.collection.children.link(export_collection)
    export_object = bpy.data.objects.new("Peugeot_LX_Wheel", mesh)
    export_collection.objects.link(export_object)
    export_object.location = (0.0, 0.0, 0.0)
    export_object.rotation_euler = (0.0, 0.0, 0.0)
    export_object.scale = (1.0, 1.0, 1.0)
    bpy.ops.object.select_all(action="DESELECT")
    export_object.select_set(True)
    bpy.context.view_layer.objects.active = export_object

    args["output-glb"].parent.mkdir(parents=True, exist_ok=True)
    export_result = bpy.ops.export_scene.gltf(
        filepath=str(args["output-glb"]),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_animations=False,
    )
    if "FINISHED" not in export_result or not args["output-glb"].is_file() or args["output-glb"].stat().st_size < 10000:
        raise RuntimeError(f"GLB export failed or produced an invalid file: {export_result}")

    # Save a separate, inspectable preview .blend. The original source file is
    # never saved over or modified by this pipeline.
    args["preview-blend"].parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    wheel.select_set(True)
    bpy.context.view_layer.objects.active = wheel
    bpy.ops.wm.save_as_mainfile(filepath=str(args["preview-blend"]))

    report = {
        "asset": "Peugeot Pars LX 2007",
        "source_blend": "Assets/ThirdParty/PeugeotParsLX2007/Peugeot_LX.blend",
        "source_mesh": SOURCE_MESH,
        "source_tyre_vertex_count": 15489,
        "source_tyre_polygon_count": 21429,
        "source_hub_alignment": hub_alignment_records,
        "combined_tyre_and_rim_vertex_count": len(mesh.vertices),
        "combined_tyre_and_rim_polygon_count": len(mesh.polygons),
        "source_connected_components_note": "Loose components are retained; they are not split into separate wheel objects.",
        "blender_version": bpy.app.version_string,
        "sollumz_version": ".".join(str(v) for v in addon.bl_info.get("version", ())),
        "sollumz_is_wheel_mesh": bool(wheel.sollumz_is_physics_child_mesh),
        "constraint": {
            "type": constraint.type,
            "target": constraint.target.name,
            "subtarget": constraint.subtarget,
            "mix_mode": constraint.mix_mode,
            "target_space": constraint.target_space,
            "owner_space": constraint.owner_space,
        },
        "official_generate_wheel_instances_operator": {
            "operator_id": "sollumz.generate_wheel_instances",
            "result": sorted(operator_result),
            "preview_instances": sorted(expected_preview_names),
            "instances_share_source_mesh_data": True,
            "operator_is_preview_only": True,
        },
        "wheel_bones": list(BONES),
        "collision_meshes": collision_records,
        "collision_radius_mean_m": round(collision_radius_mean, 6),
        "visual_mesh_local_bounds_min": [round(v, 6) for v in mins],
        "visual_mesh_local_bounds_max": [round(v, 6) for v in maxs],
        "visual_mesh_local_center": [round(v, 6) for v in local_center],
        "source_visual_mesh_dimensions": [round(v, 6) for v in dimensions],
        "runtime_mesh_local_bounds_min": [round(v, 6) for v in runtime_mins],
        "runtime_mesh_local_bounds_max": [round(v, 6) for v in runtime_maxs],
        "runtime_mesh_local_center": [round(v, 6) for v in runtime_center],
        "runtime_mesh_dimensions": [round(v, 6) for v in runtime_dimensions],
        "source_visual_wheel_radius_m": round(source_visual_radius, 6),
        "collision_radius_mean_m": round(collision_radius_mean, 6),
        "runtime_target_wheel_radius_m": round(target_runtime_radius, 6),
        "runtime_uniform_geometry_scale": round(runtime_scale, 6),
        "runtime_visual_wheel_radius_m": round(runtime_visual_radius, 6),
        "mesh_pivot_error_m": round(mesh_center_error, 6),
        "source_materials": pbr_records,
        "runtime_material_caveat": (
            "GLB uses PBR-compatible materials derived from the source material. Any RAGE DDS texture "
            "that was not pixel-loaded from the source scene cannot be reproduced in GLB; the unchanged "
            ".blend retains the original RAGE material setup for future texture-dictionary linking."
        ),
        "runtime_mesh": "Assets/ThirdParty/PeugeotParsLX2007/Peugeot_LX_Wheel.glb",
        "runtime_mesh_bytes": args["output-glb"].stat().st_size,
        "runtime_mesh_geometry_includes_original_tyre_and_hub": True,
        "runtime_mesh_geometry_is_single_shared_resource": True,
        "source_blend_was_not_overwritten": True,
    }
    args["output-report"].parent.mkdir(parents=True, exist_ok=True)
    args["output-report"].write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("PEUGEOT_WHEEL_RUNTIME_REPORT", json.dumps(report, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        traceback.print_exc()
        raise
