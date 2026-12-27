"""Prepare a non-destructive Blender inspection scene for the CC0 saloon reference.

Run from the repository root:
    blender --background --python Tools/blender/vehicle_modeling_lab/prepare_reference_scene.py

The source GLB is imported without changing its mesh geometry. All review-only
objects are kept in a separate collection and are not exported with the model.
"""
from pathlib import Path
import json
import os

import bpy
from mathutils import Vector

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
REFERENCE_DIR = REPO_ROOT / "Workspace" / "VehicleModeling" / "Reference"
OUTPUT_DIR = REPO_ROOT / "Workspace" / "VehicleModeling" / "Output"
MODEL_PATH = REFERENCE_DIR / "four-door-saloon-car-silver-with-interior.glb"
MANIFEST_PATH = REFERENCE_DIR / "reference_manifest.json"
BLEND_PATH = OUTPUT_DIR / "Saloon_Reference_Inspection.blend"
RENDER_PATH = OUTPUT_DIR / "Saloon_Reference_ThreeQuarter.png"


def require_inputs():
    if not MODEL_PATH.is_file():
        raise FileNotFoundError(
            f"Reference GLB is missing: {MODEL_PATH}\n"
            "Run install_reference_model.ps1 first."
        )
    if not MANIFEST_PATH.is_file():
        raise FileNotFoundError(
            f"Reference manifest is missing: {MANIFEST_PATH}\n"
            "Run install_reference_model.ps1 first."
        )


def make_material(name, color, roughness=0.7, metallic=0.0):
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*color, 1.0)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    if shader:
        shader.inputs["Base Color"].default_value = (*color, 1.0)
        shader.inputs["Roughness"].default_value = roughness
        shader.inputs["Metallic"].default_value = metallic
    return material


def add_area_light(collection, name, location, energy, size, target):
    data = bpy.data.lights.new(name, type="AREA")
    data.energy = energy
    data.shape = "DISK"
    data.size = size
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    obj.location = location
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
    return obj


def world_bounds(objects):
    points = []
    for obj in objects:
        if obj.type != "MESH":
            continue
        for corner in obj.bound_box:
            points.append(obj.matrix_world @ Vector(corner))
    if not points:
        raise RuntimeError("The imported reference contains no mesh objects.")
    minimum = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
    maximum = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
    return minimum, maximum


def configure_camera(collection, name, location, target, ortho_scale):
    data = bpy.data.cameras.new(name)
    data.type = "ORTHO"
    data.ortho_scale = ortho_scale
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    obj.location = location
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
    return obj


def main():
    require_inputs()
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    metadata = json.loads(MANIFEST_PATH.read_text(encoding="utf-8-sig"))

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.resolution_x = 1920
    scene.render.resolution_y = 1080
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False

    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(MODEL_PATH))
    imported = list(set(bpy.data.objects) - before)
    if not imported:
        raise RuntimeError("Blender imported the GLB but produced no objects.")

    reference_collection = bpy.data.collections.new("REFERENCE | Untouched CC0 Saloon")
    scene.collection.children.link(reference_collection)
    for obj in imported:
        for old_collection in list(obj.users_collection):
            old_collection.objects.unlink(obj)
        reference_collection.objects.link(obj)
        obj["asset_role"] = "reference_only"
        obj["source_license"] = "CC0 1.0 Universal"
        obj["source_page"] = metadata["source_page"]

    minimum, maximum = world_bounds(imported)
    center = (minimum + maximum) * 0.5
    dimensions = maximum - minimum
    actual = sorted((dimensions.x, dimensions.y, dimensions.z))
    declared = metadata.get("dimensions_mm", {})
    expected = sorted(float(declared[k]) / 1000.0 for k in ("width", "depth", "height"))
    ratios = [a / e for a, e in zip(actual, expected)]
    if not ratios or min(ratios) <= 0 or max(ratios) / min(ratios) > 2.0:
        raise RuntimeError(
            "The downloaded reference is not a usable car mesh. "
            f"Imported world dimensions are {dimensions.x:.4f} × {dimensions.y:.4f} × {dimensions.z:.4f} m; "
            f"the source declares {expected[0]:.3f} × {expected[1]:.3f} × {expected[2]:.3f} m. "
            "Do not use this object as a vehicle shape reference."
        )
    scale = max(dimensions.x, dimensions.y, dimensions.z, 1.0)

    lab_collection = bpy.data.collections.new("LAB | Review Studio (not vehicle geometry)")
    scene.collection.children.link(lab_collection)

    ground_material = make_material("LAB | neutral matte ground", (0.105, 0.115, 0.13), 0.82)
    bpy.ops.mesh.primitive_plane_add(
        size=scale * 5.0,
        location=(center.x, center.y, minimum.z - 0.012),
    )
    ground = bpy.context.object
    ground.name = "LAB_Ground_PreviewOnly"
    ground.data.materials.append(ground_material)
    for old_collection in list(ground.users_collection):
        old_collection.objects.unlink(ground)
    lab_collection.objects.link(ground)
    ground["review_only"] = True

    target = (center.x, center.y, center.z)
    add_area_light(lab_collection, "LAB_Key", (center.x + scale * 1.1, center.y - scale * 1.2, center.z + scale * 1.5), 1700, scale * 1.1, target)
    add_area_light(lab_collection, "LAB_Fill", (center.x - scale * 1.2, center.y - scale * 0.3, center.z + scale * 0.8), 900, scale * 1.4, target)
    add_area_light(lab_collection, "LAB_Rim", (center.x - scale * 0.3, center.y + scale * 1.4, center.z + scale * 1.2), 1300, scale * 0.9, target)

    camera = configure_camera(
        lab_collection,
        "LAB_Camera_ThreeQuarter",
        (center.x + scale * 1.35, center.y - scale * 1.55, center.z + scale * 0.9),
        target,
        scale * 1.45,
    )
    scene.camera = camera

    world = bpy.data.worlds.new("LAB | soft studio world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.24, 0.27, 0.31, 1.0)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.35
    scene.world = world

    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except (TypeError, ValueError):
        try:
            scene.render.engine = "BLENDER_EEVEE"
        except (TypeError, ValueError):
            scene.render.engine = "BLENDER_WORKBENCH"

    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = str(RENDER_PATH)
    scene["vehicle_modeling_lab"] = True
    scene["reference_model"] = metadata["name"]
    scene["reference_license"] = metadata["license"]
    scene["reference_dimensions_mm"] = json.dumps(metadata["dimensions_mm"], sort_keys=True)

    bpy.ops.object.select_all(action="DESELECT")
    for obj in imported:
        obj.select_set(True)
    if imported:
        bpy.context.view_layer.objects.active = next((o for o in imported if o.type == "MESH"), imported[0])

    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH))
    print(f"Saved inspection scene: {BLEND_PATH}")
    print(f"Imported objects: {len(imported)}")
    print(f"World dimensions (m): {dimensions.x:.4f} × {dimensions.y:.4f} × {dimensions.z:.4f}")

    if os.environ.get("PISHTAZ_RENDER_REVIEW") == "1":
        bpy.ops.render.render(write_still=True)
        print(f"Saved review render: {RENDER_PATH}")


if __name__ == "__main__":
    main()
