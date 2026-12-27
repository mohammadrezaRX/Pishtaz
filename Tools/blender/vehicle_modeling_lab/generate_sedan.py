"""Parametric, original sedan generator for the Pishtaz Blender vehicle lab.

Run:
  blender --background --python Tools/blender/vehicle_modeling_lab/generate_sedan.py
Optional environment:
  PISHTAZ_CAR_OUTPUT=Workspace/VehicleModeling/Output/Pishtaz_Sedan_Prototype.blend
  PISHTAZ_EXPORT_GLB=1
"""
from pathlib import Path
import json
import math
import os

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[3]  # repository root
OUT_DIR = ROOT / "Workspace" / "VehicleModeling" / "Output"
BLEND_OUT = Path(os.environ.get(
    "PISHTAZ_CAR_OUTPUT",
    str(OUT_DIR / "Pishtaz_Sedan_Procedural_Prototype.blend")
))
GLB_OUT = BLEND_OUT.with_suffix(".glb")
RENDER_OUT = BLEND_OUT.with_suffix(".png")

# All dimensions are metres. This is an original generic sedan baseline,
# not a traced or copied production vehicle.
CFG = {
    "length": 4.65, "width": 1.82, "height": 1.48,
    "wheelbase": 2.72, "track": 1.54,
    "wheel_radius": 0.345, "wheel_width": 0.225,
    "subdivision": 2, "body_color": (0.32, 0.42, 0.52, 1.0),
}
PROFILE_PATH = Path(__file__).with_name("sedan_profile.json")
if PROFILE_PATH.is_file():
    profile = json.loads(PROFILE_PATH.read_text(encoding="utf-8"))
    CFG.update(profile.get("dimensions", {}))
    CFG["subdivision"] = profile.get("subdivision", CFG["subdivision"])
    if "body_color_rgba" in profile:
        CFG["body_color"] = tuple(profile["body_color_rgba"])


def material(name, color, metallic=0.0, roughness=0.4):
    m = bpy.data.materials.new(name)
    m.diffuse_color = color
    m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    if p:
        p.inputs["Base Color"].default_value = color
        p.inputs["Metallic"].default_value = metallic
        p.inputs["Roughness"].default_value = roughness
    return m


def move_to_collection(obj, collection):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def loft_mesh(name, sections, collection, mat, subdivision=0):
    """Loft closed X/Z cross-section rings along Y."""
    verts, faces = [], []
    ring_size = len(sections[0]["profile"])
    for sec in sections:
        y = sec["y"]
        for x, z in sec["profile"]:
            verts.append((x, y, z))
    for j in range(len(sections) - 1):
        a0, b0 = j * ring_size, (j + 1) * ring_size
        for k in range(ring_size):
            kn = (k + 1) % ring_size
            faces.append((a0 + k, a0 + kn, b0 + kn, b0 + k))
    faces.append(tuple(range(ring_size - 1, -1, -1)))
    last = (len(sections) - 1) * ring_size
    faces.append(tuple(last + k for k in range(ring_size)))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    for poly in mesh.polygons:
        poly.use_smooth = True
    if subdivision:
        mod = obj.modifiers.new("Body surface refinement", "SUBSURF")
        mod.subdivision_type = "CATMULL_CLARK"
        mod.levels = subdivision
        mod.render_levels = subdivision
    return obj


def body_profile(half_width, z_bottom, z_belt, z_shoulder, z_top):
    w = half_width
    return [
        (-w * 0.90, z_bottom),
        (-w * 1.00, z_bottom + 0.12),
        (-w * 1.02, z_belt),
        (-w * 0.99, z_shoulder),
        (-w * 0.82, z_top - 0.045),
        (-w * 0.48, z_top),
        (0.0, z_top + 0.012),
        (w * 0.48, z_top),
        (w * 0.82, z_top - 0.045),
        (w * 0.99, z_shoulder),
        (w * 1.02, z_belt),
        (w * 1.00, z_bottom + 0.12),
        (w * 0.90, z_bottom),
    ]


def cabin_profile(half_width, bottom_z, roof_z, roof_half_width):
    return [
        (-half_width, bottom_z),
        (-half_width * 0.98, bottom_z + 0.17),
        (-roof_half_width * 1.02, roof_z - 0.08),
        (-roof_half_width * 0.72, roof_z),
        (0.0, roof_z + 0.012),
        (roof_half_width * 0.72, roof_z),
        (roof_half_width * 1.02, roof_z - 0.08),
        (half_width * 0.98, bottom_z + 0.17),
        (half_width, bottom_z),
    ]


def cube_part(name, location, scale, collection, mat, bevel=0.04):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    move_to_collection(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("Soft manufactured edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        # Blender 4.0's Weighted Normal modifier requires Auto Smooth.
        if hasattr(obj.data, "use_auto_smooth"):
            obj.data.use_auto_smooth = True
            obj.data.auto_smooth_angle = math.radians(30)
        obj.modifiers.new("Weighted corner normals", "WEIGHTED_NORMAL")
    return obj


def cylinder_part(name, location, radius, depth, collection, mat, axis_x=False, vertices=48):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=location
    )
    obj = bpy.context.object
    obj.name = name
    if axis_x:
        obj.rotation_euler[1] = math.radians(90)
    move_to_collection(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    bevel = obj.modifiers.new("Edge chamfer", "BEVEL")
    bevel.width = min(0.018, radius * 0.08)
    bevel.segments = 2
    if hasattr(obj.data, "use_auto_smooth"):
        obj.data.use_auto_smooth = True
        obj.data.auto_smooth_angle = math.radians(30)
    obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    return obj


def torus_part(name, location, major, minor, collection, mat):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=48, minor_segments=12, location=location
    )
    obj = bpy.context.object
    obj.name = name
    obj.rotation_euler[1] = math.radians(90)
    move_to_collection(obj, collection)
    obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def panel(name, points, collection, mat, thickness=0.008):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(points, [], [(0, 1, 2, 3)])
    mesh.materials.append(mat)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    solid = obj.modifiers.new("Glass thickness", "SOLIDIFY")
    solid.thickness = thickness
    bevel = obj.modifiers.new("Glass edge softness", "BEVEL")
    bevel.width = 0.012
    bevel.segments = 2
    return obj


def make_studio(scene, collection, target, span):
    floor_mat = material("Studio | graphite", (0.055, 0.065, 0.08, 1), roughness=0.82)
    bpy.ops.mesh.primitive_plane_add(size=span * 5, location=(0, 0, 0.015))
    floor = bpy.context.object
    floor.name = "STUDIO_ONLY_Floor"
    floor.data.materials.append(floor_mat)
    move_to_collection(floor, collection)
    floor["not_vehicle_geometry"] = True

    world = bpy.data.worlds.new("Pishtaz | soft studio")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.22, 0.25, 0.30, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.42
    scene.world = world

    for name, loc, power, size in [
        ("Key", (5, -5, 6), 1800, 5),
        ("Fill", (-5, -1, 3.8), 1200, 4),
        ("Rim", (0, 6, 5), 2100, 3),
    ]:
        data = bpy.data.lights.new("Studio_" + name, "AREA")
        data.energy = power
        data.shape = "DISK"
        data.size = size
        obj = bpy.data.objects.new("STUDIO_ONLY_" + name, data)
        collection.objects.link(obj)
        obj.location = loc
        obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()
        obj["not_vehicle_geometry"] = True

    cam_data = bpy.data.cameras.new("Pishtaz_Prototype_Camera")
    cam = bpy.data.objects.new("STUDIO_ONLY_Camera", cam_data)
    collection.objects.link(cam)
    cam.location = (6.2, -7.0, 4.0)
    cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam_data.lens = 52
    scene.camera = cam


def build_vehicle():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except (TypeError, ValueError):
        scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 1000
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False

    root = bpy.data.collections.new("PISHTAZ | Original Procedural Sedan")
    scene.collection.children.link(root)
    body_col = bpy.data.collections.new("01 | Body and panels")
    cabin_col = bpy.data.collections.new("02 | Cabin and glazing")
    wheel_col = bpy.data.collections.new("03 | Wheels and brakes")
    detail_col = bpy.data.collections.new("04 | Lights and trim")
    studio_col = bpy.data.collections.new("STUDIO | Preview only")
    for c in (body_col, cabin_col, wheel_col, detail_col, studio_col):
        root.children.link(c)

    paint = material("Paint | metallic blue", CFG["body_color"], metallic=0.62, roughness=0.27)
    glass = material("Glass | dark neutral", (0.018, 0.035, 0.052, 1), metallic=0.28, roughness=0.16)
    rubber = material("Rubber | satin", (0.012, 0.014, 0.017, 1), roughness=0.88)
    alloy = material("Alloy | brushed", (0.48, 0.52, 0.56, 1), metallic=0.82, roughness=0.24)
    black = material("Trim | black", (0.025, 0.03, 0.035, 1), metallic=0.15, roughness=0.4)
    lamp = material("Headlamp | clear", (0.72, 0.84, 0.95, 1), metallic=0.22, roughness=0.12)
    red = material("Tail lamp | red", (0.48, 0.018, 0.025, 1), metallic=0.12, roughness=0.22)

    L, W = CFG["length"], CFG["width"]
    # Front is -Y. Dense support stations preserve hood, shoulder, and trunk transitions.
    stations = [
        (-L/2, 0.66, 0.38, 0.76, 0.91, 0.98),
        (-2.22, 0.78, 0.36, 0.78, 0.99, 1.04),
        (-1.92, 0.87, 0.35, 0.80, 1.04, 1.08),
        (-1.42, 0.90, 0.35, 0.81, 1.08, 1.12),
        (0.00, 0.91, 0.35, 0.82, 1.08, 1.12),
        (1.42, 0.89, 0.35, 0.80, 1.04, 1.08),
        (1.98, 0.82, 0.36, 0.78, 0.99, 1.04),
        (2.22, 0.73, 0.38, 0.75, 0.93, 0.98),
        (L/2, 0.62, 0.40, 0.72, 0.87, 0.93),
    ]
    body_sections = [
        {"y": y, "profile": body_profile(w, zb, belt, shoulder, top)}
        for y, w, zb, belt, shoulder, top in stations
    ]
    body = loft_mesh("BODY | Main outer shell", body_sections, body_col, paint, CFG["subdivision"])
    body["generator"] = "Pishtaz procedural sedan v0.1"
    body["design_note"] = "Original generic sedan proportions; not traced from the reference."

    # Cut wheel wells before subdivision so the body shell has real arch openings.
    for axle_y in (-CFG["wheelbase"]/2, CFG["wheelbase"]/2):
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=64, radius=CFG["wheel_radius"] + 0.105, depth=3.0,
            location=(0, axle_y, CFG["wheel_radius"] + 0.035)
        )
        cutter = bpy.context.object
        cutter.name = "TEMP_WheelArchCutter"
        cutter.rotation_euler[1] = math.radians(90)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        boolean = body.modifiers.new("Wheel arch opening", "BOOLEAN")
        boolean.operation = "DIFFERENCE"
        boolean.solver = "EXACT"
        boolean.object = cutter
        bpy.context.view_layer.objects.active = body
        body.modifiers.move(body.modifiers.find(boolean.name), 0)
        bpy.ops.object.select_all(action="DESELECT")
        body.select_set(True)
        bpy.context.view_layer.objects.active = body
        with bpy.context.temp_override(
            object=body, active_object=body,
            selected_objects=[body], selected_editable_objects=[body]
        ):
            bpy.ops.object.modifier_apply(modifier=boolean.name)
        bpy.data.objects.remove(cutter, do_unlink=True)

    # Cabin shell: a tapered fastback-like greenhouse, separate from the body shell.
    cabin_stations = [
        {"y": -1.42, "profile": cabin_profile(0.79, 0.99, 1.43, 0.59)},
        {"y": -1.28, "profile": cabin_profile(0.77, 1.02, 1.46, 0.60)},
        {"y": -0.78, "profile": cabin_profile(0.70, 1.06, 1.48, 0.61)},
        {"y": 0.66, "profile": cabin_profile(0.70, 1.06, 1.48, 0.61)},
        {"y": 1.38, "profile": cabin_profile(0.79, 1.00, 1.43, 0.59)},
    ]
    cabin = loft_mesh("CABIN | Structural greenhouse", cabin_stations, cabin_col, paint, 1)
    cabin["generator"] = "Pishtaz procedural sedan v0.1"

    # Dark side glazing panels, left and right.
    for side in (-1, 1):
        x = side * 0.716
        panel("GLASS | Front side window " + str(side), [
            (x, -1.18, 1.10), (x * 0.86, -0.70, 1.405),
            (x * 0.86, -0.04, 1.405), (x, 0.03, 1.10)
        ], cabin_col, glass)
        panel("GLASS | Rear side window " + str(side), [
            (x, 0.12, 1.10), (x * 0.86, 0.73, 1.405),
            (x * 0.94, 1.25, 1.12), (x, 1.30, 1.08)
        ], cabin_col, glass)

    # Front and rear windshields.
    panel("GLASS | Windscreen", [
        (-0.64, -1.34, 1.08), (0.64, -1.34, 1.08),
        (0.53, -0.77, 1.425), (-0.53, -0.77, 1.425)
    ], cabin_col, glass)
    panel("GLASS | Rear screen", [
        (-0.53, 0.80, 1.425), (0.53, 0.80, 1.425),
        (0.66, 1.42, 1.08), (-0.66, 1.42, 1.08)
    ], cabin_col, glass)

    # Four wheels, tyres, rims, hubs, and simplified brake discs.
    wheel_y = (-CFG["wheelbase"]/2, CFG["wheelbase"]/2)
    for side in (-1, 1):
        x = side * CFG["track"] / 2
        for axle, y in enumerate(wheel_y):
            label = ("Front" if axle == 0 else "Rear") + ("_L" if side < 0 else "_R")
            z = CFG["wheel_radius"] + 0.035
            torus_part("TYRE | " + label, (x, y, z), 0.255, 0.09, wheel_col, rubber)
            cylinder_part("RIM | " + label, (x, y, z), 0.245, 0.16, wheel_col, alloy, True)
            cylinder_part("HUB | " + label, (x + side*0.095, y, z), 0.065, 0.035, wheel_col, black, True, 32)
            cylinder_part("BRAKE | " + label, (x + side*0.055, y, z), 0.17, 0.025, wheel_col, alloy, True)
            # Five visible lug details around the hub.
            for k in range(5):
                a = 2 * math.pi * k / 5
                cylinder_part(
                    "LUG | " + label + "_" + str(k),
                    (x + side*0.105, y + math.cos(a)*0.105, z + math.sin(a)*0.105),
                    0.014, 0.012, wheel_col, black, True, 16
                )

    # Bumpers, grille, lamps, mirrors, handles, and lower trim.
    cube_part("BUMPER | Front", (0, -2.28, 0.53), (1.56, 0.16, 0.20), detail_col, black, 0.07)
    cube_part("BUMPER | Rear", (0, 2.27, 0.54), (1.55, 0.16, 0.19), detail_col, black, 0.07)
    cube_part("GRILLE | Main", (0, -2.30, 0.77), (0.68, 0.035, 0.18), detail_col, black, 0.035)
    for side in (-1, 1):
        cube_part("HEADLAMP | " + str(side), (side*0.61, -2.245, 0.88), (0.40, 0.045, 0.15), detail_col, lamp, 0.055)
        cube_part("TAIL_LAMP | " + str(side), (side*0.61, 2.235, 0.83), (0.32, 0.045, 0.13), detail_col, red, 0.045)
        cube_part("MIRROR | " + str(side), (side*0.91, -0.91, 1.13), (0.16, 0.22, 0.12), detail_col, paint, 0.045)
        for door_y in (-0.55, 0.68):
            cube_part("HANDLE | " + str(side) + "_" + str(door_y),
                      (side*0.91, door_y, 0.91), (0.035, 0.16, 0.035), detail_col, alloy, 0.012)
        cube_part("SILL | " + str(side), (side*0.86, 0.0, 0.43), (0.07, 2.35, 0.10), detail_col, black, 0.025)

    # Simple interior mass and dashboard are deliberately separate, ready for detail passes.
    cabin_dark = material("Interior | charcoal", (0.035, 0.042, 0.05, 1), roughness=0.75)
    cube_part("INTERIOR | Floor", (0, 0, 0.83), (1.25, 2.45, 0.10), cabin_col, cabin_dark, 0.035)
    cube_part("INTERIOR | Dashboard", (0, -1.03, 1.02), (1.35, 0.22, 0.22), cabin_col, cabin_dark, 0.045)
    for row_y in (-0.55, 0.55):
        for side in (-1, 1):
            cube_part("INTERIOR | Seat", (side*0.34, row_y, 1.02), (0.48, 0.48, 0.48), cabin_col, cabin_dark, 0.10)

    make_studio(scene, studio_col, (0, 0, 0.75), 5.2)
    scene.render.filepath = str(RENDER_OUT)
    scene.render.resolution_percentage = 100
    scene["vehicle_generator"] = "Pishtaz procedural sedan v0.1"
    scene["vehicle_dimensions_m"] = json.dumps({
        "length": CFG["length"], "width": CFG["width"], "height": CFG["height"],
        "wheelbase": CFG["wheelbase"], "track": CFG["track"]
    }, sort_keys=True)

    # Select only the generated vehicle collection, not the studio rig.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in root.all_objects:
        if not obj.get("not_vehicle_geometry"):
            obj.select_set(True)
    bpy.context.view_layer.objects.active = body

    BLEND_OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    print("SAVED_BLEND:", BLEND_OUT)
    print("VEHICLE_OBJECTS:", len([o for o in root.all_objects if not o.get("not_vehicle_geometry")]))

    if os.environ.get("PISHTAZ_RENDER_REVIEW", "1") == "1":
        bpy.ops.render.render(write_still=True)
        print("SAVED_RENDER:", RENDER_OUT)

    if os.environ.get("PISHTAZ_EXPORT_GLB", "0") == "1":
        bpy.ops.object.select_all(action="DESELECT")
        for obj in root.all_objects:
            if not obj.get("not_vehicle_geometry"):
                obj.select_set(True)
        bpy.ops.export_scene.gltf(
            filepath=str(GLB_OUT), export_format="GLB",
            use_selection=True, export_apply=True
        )
        print("SAVED_GLB:", GLB_OUT)


if __name__ == "__main__":
    build_vehicle()
