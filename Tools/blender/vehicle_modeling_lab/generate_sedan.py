"""Original, parameter-driven sedan generator for the Pishtaz Blender vehicle lab.

Run from the repository root:
    blender --background --python Tools/blender/vehicle_modeling_lab/generate_sedan.py

Optional environment:
    PISHTAZ_CAR_OUTPUT=Workspace/VehicleModeling/Output/Custom.blend
    PISHTAZ_RENDER_REVIEW=1
    PISHTAZ_EXPORT_GLB=1

The generator creates original geometry from a metric profile. The reference asset is
not imported, traced, or copied into this vehicle.
"""
from pathlib import Path
import json
import math
import os

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[3]
OUT_DIR = ROOT / "Workspace" / "VehicleModeling" / "Output"
BLEND_OUT = Path(os.environ.get(
    "PISHTAZ_CAR_OUTPUT",
    str(OUT_DIR / "Pishtaz_Sedan_Procedural_Prototype.blend")
))
GLB_OUT = BLEND_OUT.with_suffix(".glb")
RENDER_OUT = BLEND_OUT.with_suffix(".png")
PROFILE_PATH = Path(__file__).with_name("sedan_profile.json")
GENERATOR_VERSION = "0.4.0"

CFG = {
    "length": 4.65,
    "width": 1.82,
    "height": 1.48,
    "wheelbase": 2.72,
    "track": 1.54,
    "wheel_radius": 0.345,
    "wheel_width": 0.225,
    "subdivision": 1,
    "body_color": (0.055, 0.20, 0.34, 1.0),
    "render_samples": 64,
}
if PROFILE_PATH.is_file():
    profile = json.loads(PROFILE_PATH.read_text(encoding="utf-8"))
    CFG.update(profile.get("dimensions", {}))
    CFG["subdivision"] = profile.get("subdivision", CFG["subdivision"])
    CFG["render_samples"] = profile.get("render_samples", CFG["render_samples"])
    if "body_color_rgba" in profile:
        CFG["body_color"] = tuple(profile["body_color_rgba"])


def validate_config():
    for key in ("length", "width", "height", "wheelbase", "track", "wheel_radius", "wheel_width"):
        value = float(CFG[key])
        if not math.isfinite(value) or value <= 0:
            raise ValueError(f"Invalid positive metric dimension: {key}={value}")
    if CFG["wheelbase"] >= CFG["length"] - 0.45:
        raise ValueError("Wheelbase leaves insufficient front/rear overhang.")
    if CFG["track"] >= CFG["width"]:
        raise ValueError("Track must be narrower than the vehicle body.")
    if CFG["wheel_radius"] * 2 >= CFG["height"]:
        raise ValueError("Wheel diameter must be smaller than vehicle height.")


def material(name, color, metallic=0.0, roughness=0.4):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = color
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    if shader:
        shader.inputs["Base Color"].default_value = color
        shader.inputs["Metallic"].default_value = metallic
        shader.inputs["Roughness"].default_value = roughness
        if "Coat Weight" in shader.inputs:
            shader.inputs["Coat Weight"].default_value = 0.14 if metallic > 0.4 else 0.035
        if "Coat Roughness" in shader.inputs:
            shader.inputs["Coat Roughness"].default_value = 0.22
        if "Specular IOR Level" in shader.inputs:
            shader.inputs["Specular IOR Level"].default_value = 0.22
        elif "Specular" in shader.inputs:
            shader.inputs["Specular"].default_value = 0.22
    return mat


def move_to_collection(obj, collection):
    for old_collection in list(obj.users_collection):
        old_collection.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def set_smooth(mesh, angle_degrees=45):
    for poly in mesh.polygons:
        poly.use_smooth = True
    if hasattr(mesh, "use_auto_smooth"):
        mesh.use_auto_smooth = True
        mesh.auto_smooth_angle = math.radians(angle_degrees)


def add_weighted_normals(obj):
    if hasattr(obj.data, "use_auto_smooth"):
        obj.data.use_auto_smooth = True
        obj.data.auto_smooth_angle = math.radians(35)
    mod = obj.modifiers.new("Weighted corner normals", "WEIGHTED_NORMAL")
    mod.keep_sharp = True
    return mod


def loft_mesh(name, sections, collection, mat, subdivision=0):
    """Create a closed loft from matching X/Z rings along the vehicle Y axis."""
    verts, faces = [], []
    ring_size = len(sections[0]["profile"])
    for sec in sections:
        for x, z in sec["profile"]:
            verts.append((x, sec["y"], z))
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
    set_smooth(mesh)
    if subdivision:
        sub = obj.modifiers.new("Body surface refinement", "SUBSURF")
        sub.subdivision_type = "CATMULL_CLARK"
        sub.levels = subdivision
        sub.render_levels = min(2, subdivision + 1)
    return obj


def body_profile(half_width, z_bottom, z_belt, z_shoulder, z_top):
    """Rounded lower-body cross section; cabin glazing is built separately."""
    w = half_width
    return [
        (-w * 0.88, z_bottom),
        (-w * 0.99, z_bottom + 0.10),
        (-w * 1.025, z_belt),
        (-w * 0.99, z_shoulder),
        (-w * 0.80, z_top - 0.045),
        (-w * 0.46, z_top),
        (0.0, z_top + 0.012),
        (w * 0.46, z_top),
        (w * 0.80, z_top - 0.045),
        (w * 0.99, z_shoulder),
        (w * 1.025, z_belt),
        (w * 0.99, z_bottom + 0.10),
        (w * 0.88, z_bottom),
    ]


def cabin_roof_profile(half_width, z_roof, crown=0.025):
    return [
        (-half_width, z_roof - 0.01),
        (-half_width * 0.78, z_roof + crown * 0.55),
        (-half_width * 0.42, z_roof + crown * 0.90),
        (0.0, z_roof + crown),
        (half_width * 0.42, z_roof + crown * 0.90),
        (half_width * 0.78, z_roof + crown * 0.55),
        (half_width, z_roof - 0.01),
    ]


def cube_part(name, location, dimensions, collection, mat, bevel=0.035):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    move_to_collection(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        bevel_mod = obj.modifiers.new("Manufactured edge radius", "BEVEL")
        bevel_mod.width = bevel
        bevel_mod.segments = 4
        add_weighted_normals(obj)
    return obj


def cylinder_part(name, location, radius, depth, collection, mat,
                  axis="X", vertices=48, bevel=True):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=location
    )
    obj = bpy.context.object
    obj.name = name
    if axis == "X":
        obj.rotation_euler[1] = math.radians(90)
    elif axis == "Y":
        obj.rotation_euler[0] = math.radians(90)
    move_to_collection(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    set_smooth(obj.data)
    if bevel:
        edge = obj.modifiers.new("Machined edge chamfer", "BEVEL")
        edge.width = min(0.012, radius * 0.06)
        edge.segments = 3
        add_weighted_normals(obj)
    return obj


def torus_part(name, location, major, minor, collection, mat, axis="X"):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=64, minor_segments=16, location=location
    )
    obj = bpy.context.object
    obj.name = name
    if axis == "X":
        obj.rotation_euler[1] = math.radians(90)
    elif axis == "Y":
        obj.rotation_euler[0] = math.radians(90)
    move_to_collection(obj, collection)
    obj.data.materials.append(mat)
    set_smooth(obj.data)
    return obj


def curve_line(name, points, collection, mat, radius=0.012, cyclic=False):
    data = bpy.data.curves.new(name + "_Curve", "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 2
    data.bevel_depth = radius
    data.bevel_resolution = 3
    spline = data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for point, co in zip(spline.points, points):
        point.co = (co[0], co[1], co[2], 1.0)
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    if mat:
        data.materials.append(mat)
    return obj


def panel(name, points, collection, mat, thickness=0.012, bevel=0.006):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(points, [], [tuple(range(len(points)))])
    mesh.materials.append(mat)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    solid = obj.modifiers.new("Panel thickness", "SOLIDIFY")
    solid.thickness = thickness
    if bevel:
        edge = obj.modifiers.new("Soft panel edge", "BEVEL")
        edge.width = bevel
        edge.segments = 2
    return obj


def grid_surface(name, rows, collection, mat, thickness=0.012):
    """Create a crowned surface patch from rows of (y, half-width, z)."""
    verts, faces = [], []
    x_steps = 8
    for y, half_width, base_z, crown in rows:
        for i in range(x_steps + 1):
            t = -1.0 + 2.0 * i / x_steps
            x = t * half_width
            z = base_z + crown * (1.0 - t * t)
            verts.append((x, y, z))
    for row in range(len(rows) - 1):
        for col in range(x_steps):
            a = row * (x_steps + 1) + col
            b = a + x_steps + 1
            faces.append((a, a + 1, b + 1, b))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Panel return thickness", "SOLIDIFY")
        solid.thickness = thickness
    for poly in mesh.polygons:
        poly.use_smooth = True
    return obj


def add_wheel(side, axle_name, y, center_x, center_z, cfg, wheel_col,
              rubber, alloy, dark, brake):
    label = axle_name + ("_L" if side < 0 else "_R")
    radius = cfg["wheel_radius"]
    width = cfg["wheel_width"]
    outer_face_x = side * (center_x + width * 0.48)

    torus_part("TYRE | " + label, (side * center_x, y, center_z),
               radius * 0.68, radius * 0.32, wheel_col, rubber)
    cylinder_part("RIM_BARREL | " + label, (side * center_x, y, center_z),
                  radius * 0.70, width * 0.62, wheel_col, dark, "X")
    cylinder_part("BRAKE_DISC | " + label,
                  (side * (center_x + width * 0.20), y, center_z),
                  radius * 0.54, 0.025, wheel_col, brake, "X")
    cylinder_part("RIM_FACE | " + label, (outer_face_x - side * 0.008, y, center_z),
                  radius * 0.59, 0.035, wheel_col, alloy, "X")
    torus_part("RIM_LIP | " + label,
               (outer_face_x + side * 0.012, y, center_z),
               radius * 0.56, 0.012, wheel_col, alloy)

    # Five raised spokes make the wheel visibly open rather than a blank disc.
    spoke_x = outer_face_x + side * 0.025
    for spoke in range(5):
        angle = math.radians(18 + spoke * 72)
        y0, z0 = y + math.cos(angle) * radius * 0.10, center_z + math.sin(angle) * radius * 0.10
        y1, z1 = y + math.cos(angle) * radius * 0.51, center_z + math.sin(angle) * radius * 0.51
        curve_line("RIM_SPOKE | " + label + "_" + str(spoke),
                   [(spoke_x, y0, z0), (spoke_x, (y0 + y1) / 2, (z0 + z1) / 2),
                    (spoke_x, y1, z1)], wheel_col, alloy, radius * 0.045)
    cylinder_part("HUB | " + label, (outer_face_x + side * 0.035, y, center_z),
                  radius * 0.15, 0.045, wheel_col, dark, "X", 32)
    for lug in range(5):
        angle = 2 * math.pi * lug / 5
        cylinder_part(
            "LUG | " + label + "_" + str(lug),
            (outer_face_x + side * 0.055,
             y + math.cos(angle) * radius * 0.29,
             center_z + math.sin(angle) * radius * 0.29),
            0.014, 0.018, wheel_col, dark, "X", 16
        )
    cube_part("BRAKE_CALIPER | " + label,
              (side * (center_x + width * 0.15), y - radius * 0.25, center_z + radius * 0.14),
              (0.08, 0.12, 0.22), wheel_col, brake, 0.025)


def add_arch_trim(side, axle_y, center_z, radius, x, collection, mat):
    points = []
    for i in range(25):
        a = math.pi * i / 24
        points.append((x, axle_y + math.cos(a) * radius, center_z + math.sin(a) * radius))
    curve_line("WHEEL_ARCH_TRIM | " + str(side) + "_" + str(axle_y),
               points, collection, mat, 0.014)


def make_studio(scene, collection, target, span):
    floor_mat = material("Studio | neutral graphite", (0.075, 0.085, 0.10, 1), roughness=0.84)
    bpy.ops.mesh.primitive_plane_add(size=span * 5.0, location=(0, 0, 0.015))
    floor = bpy.context.object
    floor.name = "STUDIO_ONLY_Floor"
    floor.data.materials.append(floor_mat)
    move_to_collection(floor, collection)
    floor["not_vehicle_geometry"] = True

    world = bpy.data.worlds.new("Pishtaz | soft studio world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.28, 0.31, 0.36, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.28
    scene.world = world

    for name, loc, power, size in [
        ("Key", (4.5, -4.5, 6.0), 950, 4.5),
        ("Fill", (-4.0, -1.0, 3.8), 620, 4.8),
        ("Rim", (0.0, 5.0, 5.0), 850, 3.8),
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

    camera_specs = {
        "ThreeQuarter": ((5.7, -7.2, 3.55), 6.7),
        "Side": ((8.0, 0.0, 2.45), 5.2),
        "Front": ((0.0, -8.5, 2.35), 3.65),
        "RearThreeQuarter": ((-5.7, 7.2, 3.55), 6.7),
    }
    cameras = {}
    for view_name, (location, ortho_scale) in camera_specs.items():
        cam_data = bpy.data.cameras.new("Pishtaz_Sedan_" + view_name + "_Camera")
        cam_data.type = "ORTHO"
        cam_data.ortho_scale = ortho_scale
        cam = bpy.data.objects.new("STUDIO_ONLY_Camera_" + view_name, cam_data)
        collection.objects.link(cam)
        cam.location = location
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
        cam["not_vehicle_geometry"] = True
        cameras[view_name] = cam
    scene.camera = cameras["ThreeQuarter"]
    return cameras


def build_vehicle():
    validate_config()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except (TypeError, ValueError):
        scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 1920
    scene.render.resolution_y = 1080
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False
    scene.render.image_settings.compression = 18
    if hasattr(scene, "eevee") and hasattr(scene.eevee, "taa_render_samples"):
        scene.eevee.taa_render_samples = int(CFG["render_samples"])
    scene.view_settings.view_transform = "AgX"

    L, W, H = CFG["length"], CFG["width"], CFG["height"]
    WB, TRACK = CFG["wheelbase"], CFG["track"]
    R = CFG["wheel_radius"]
    body_bottom = max(0.27, R * 0.90)
    belt_z = H * 0.66
    hood_z = H * 0.64
    roof_z = H * 0.965
    roof_front_y, roof_rear_y = -WB * 0.27, WB * 0.27
    cabin_base_front, cabin_base_rear = -WB * 0.51, WB * 0.51
    side_x = W * 0.425
    roof_x = W * 0.315

    root = bpy.data.collections.new("PISHTAZ | Original Procedural Sedan")
    scene.collection.children.link(root)
    body_col = bpy.data.collections.new("01 | Main body, hood and trunk")
    cabin_col = bpy.data.collections.new("02 | Glazing, roof and pillars")
    wheel_col = bpy.data.collections.new("03 | Wheels, tyres and brakes")
    detail_col = bpy.data.collections.new("04 | Exterior details and trim")
    interior_col = bpy.data.collections.new("05 | Interior")
    studio_col = bpy.data.collections.new("STUDIO | Preview only")
    for col in (body_col, cabin_col, wheel_col, detail_col, interior_col, studio_col):
        root.children.link(col)

    paint = material("Paint | deep metallic blue", CFG["body_color"], metallic=0.52, roughness=0.31)
    glass = material("Glass | deep blue tint", (0.006, 0.018, 0.030, 1), metallic=0.0, roughness=0.30)
    glass_shader = glass.node_tree.nodes.get("Principled BSDF")
    if glass_shader:
        if "Specular IOR Level" in glass_shader.inputs:
            glass_shader.inputs["Specular IOR Level"].default_value = 0.14
        elif "Specular" in glass_shader.inputs:
            glass_shader.inputs["Specular"].default_value = 0.14
        if "Transmission Weight" in glass_shader.inputs:
            glass_shader.inputs["Transmission Weight"].default_value = 0.12
        elif "Transmission" in glass_shader.inputs:
            glass_shader.inputs["Transmission"].default_value = 0.12
    windshield_glass = material("Glass | smoked windshield", (0.003, 0.006, 0.010, 1), metallic=0.0, roughness=0.62)
    windshield_shader = windshield_glass.node_tree.nodes.get("Principled BSDF")
    if windshield_shader:
        if "Specular IOR Level" in windshield_shader.inputs:
            windshield_shader.inputs["Specular IOR Level"].default_value = 0.0
        elif "Specular" in windshield_shader.inputs:
            windshield_shader.inputs["Specular"].default_value = 0.0
        if "Transmission Weight" in windshield_shader.inputs:
            windshield_shader.inputs["Transmission Weight"].default_value = 0.0
        elif "Transmission" in windshield_shader.inputs:
            windshield_shader.inputs["Transmission"].default_value = 0.0
    rubber = material("Rubber | satin black", (0.010, 0.012, 0.015, 1), roughness=0.88)
    alloy = material("Alloy | machined silver", (0.48, 0.54, 0.60, 1), metallic=0.74, roughness=0.30)
    black = material("Trim | piano black", (0.010, 0.014, 0.019, 1), metallic=0.025, roughness=0.52)
    lamp = material("Headlamp | clear lens", (0.72, 0.84, 0.95, 1), metallic=0.18, roughness=0.12)
    red = material("Tail lamp | ruby red", (0.52, 0.012, 0.022, 1), metallic=0.18, roughness=0.20)
    amber = material("Indicator | amber", (0.95, 0.30, 0.025, 1), metallic=0.1, roughness=0.24)
    interior_mat = material("Interior | charcoal", (0.025, 0.032, 0.041, 1), roughness=0.78)
    seat_mat = material("Interior | seat upholstery", (0.055, 0.065, 0.075, 1), roughness=0.72)
    plate_mat = material("Exterior | neutral plate", (0.78, 0.82, 0.86, 1), metallic=0.18, roughness=0.50)
    brake_mat = material("Brake | dark steel", (0.12, 0.14, 0.16, 1), metallic=0.72, roughness=0.32)

    # The lower shell has realistic front/rear taper and a lower roofline beneath the cabin.
    front_axle, rear_axle = -WB / 2, WB / 2
    station_data = [
        (-L * 0.500, 0.70, body_bottom + 0.07, belt_z * 0.77, belt_z * 0.90, hood_z * 0.99),
        (-L * 0.465, 0.80, body_bottom + 0.02, belt_z * 0.79, belt_z * 0.94, hood_z * 1.01),
        (-L * 0.405, 0.91, body_bottom, belt_z * 0.80, belt_z * 0.97, hood_z * 1.025),
        (front_axle - 0.21, 0.93, body_bottom, belt_z * 0.80, belt_z * 0.98, belt_z * 1.005),
        (front_axle + 0.08, 0.94, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01),
        (0.0, 0.945, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01),
        (rear_axle - 0.08, 0.935, body_bottom, belt_z * 0.80, belt_z * 0.98, belt_z * 1.00),
        (rear_axle + 0.21, 0.91, body_bottom + 0.01, belt_z * 0.79, belt_z * 0.96, belt_z * 0.99),
        (L * 0.405, 0.86, body_bottom + 0.04, belt_z * 0.77, belt_z * 0.92, belt_z * 0.97),
        (L * 0.465, 0.77, body_bottom + 0.07, belt_z * 0.75, belt_z * 0.88, belt_z * 0.93),
        (L * 0.500, 0.66, body_bottom + 0.11, belt_z * 0.73, belt_z * 0.84, belt_z * 0.89),
    ]
    sections = []
    for y, width_factor, bottom_z, belt, shoulder, top in station_data:
        sections.append({
            "y": y,
            "profile": body_profile(W * 0.5 * width_factor, bottom_z, belt, shoulder, top)
        })
    body = loft_mesh("BODY | Sculpted lower outer shell", sections, body_col, paint, 0)
    body["generator"] = GENERATOR_VERSION
    body["design_note"] = "Original metric procedural geometry; no copied reference mesh."

    # Boolean wheel openings are cut into the body before surface refinement.
    for axle_name, axle_y in (("Front", front_axle), ("Rear", rear_axle)):
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=96, radius=R + 0.105, depth=W * 2.2,
            location=(0, axle_y, R + 0.035)
        )
        cutter = bpy.context.object
        cutter.name = "TEMP_WheelArchCutter_" + axle_name
        cutter.rotation_euler[1] = math.radians(90)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        boolean = body.modifiers.new("True wheel arch opening " + axle_name, "BOOLEAN")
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

    # Subdivision occurs after the Boolean cut, preserving the wheel arch outline.
    if int(CFG["subdivision"]) > 0:
        sub = body.modifiers.new("Continuous outer panel smoothing", "SUBSURF")
        sub.subdivision_type = "CATMULL_CLARK"
        sub.levels = min(2, int(CFG["subdivision"]))
        sub.render_levels = min(2, int(CFG["subdivision"]) + 1)
    for poly in body.data.polygons:
        poly.use_smooth = True
    body["wheel_arches"] = "Boolean cut, not painted decal"

    # Hood and trunk are softly crowned independent panels, with a precise center crease.
    grid_surface("PANEL | Hood outer skin", [
        (-L * 0.465, W * 0.385, hood_z * 0.98, 0.018),
        (-L * 0.435, W * 0.420, hood_z * 0.99, 0.026),
        (-L * 0.390, W * 0.425, hood_z * 1.00, 0.032),
        (front_axle - 0.20, W * 0.425, hood_z * 1.00, 0.030),
        (front_axle + 0.06, W * 0.420, hood_z * 1.00, 0.026),
    ], body_col, paint, 0.018)
    grid_surface("PANEL | Rear deck and trunk skin", [
        (rear_axle + 0.10, W * 0.420, hood_z * 0.99, 0.022),
        (rear_axle + 0.24, W * 0.420, hood_z * 0.99, 0.028),
        (L * 0.390, W * 0.405, hood_z * 0.98, 0.028),
        (L * 0.445, W * 0.375, hood_z * 0.96, 0.020),
        (L * 0.475, W * 0.330, hood_z * 0.92, 0.012),
    ], body_col, paint, 0.018)

    # Open cabin: no solid window-block mesh. Only roof, glass and structural pillars.
    roof_rows = []
    for y, width_factor, z_factor in [
        (roof_front_y - 0.04, 0.94, 0.985),
        (roof_front_y + 0.12, 1.00, 1.000),
        (-0.20, 1.01, 1.006),
        (0.20, 1.01, 1.006),
        (roof_rear_y - 0.12, 1.00, 1.000),
        (roof_rear_y + 0.04, 0.94, 0.985),
    ]:
        roof_rows.append((y, roof_x * width_factor, roof_z * z_factor, 0.022))
    grid_surface("ROOF | Crowned roof skin", roof_rows, cabin_col, paint, 0.028)

    side_window_front = [
        (side_x, cabin_base_front, belt_z * 1.015),
        (roof_x * 0.98, roof_front_y, roof_z * 0.985),
        (roof_x * 0.99, -0.035, roof_z * 0.995),
        (side_x, -0.015, belt_z * 1.015),
    ]
    side_window_rear = [
        (side_x, 0.055, belt_z * 1.015),
        (roof_x * 0.99, 0.045, roof_z * 0.995),
        (roof_x * 0.98, roof_rear_y, roof_z * 0.985),
        (side_x * 0.98, cabin_base_rear, belt_z * 1.015),
    ]
    for side in (-1, 1):
        front_points = [(side * x, y, z) for x, y, z in side_window_front]
        rear_points = [(side * x, y, z) for x, y, z in side_window_rear]
        panel("GLASS | Front door window " + str(side), front_points, cabin_col, glass, 0.014)
        panel("GLASS | Rear door window " + str(side), rear_points, cabin_col, glass, 0.014)

        # Painted window pillars are narrow beams rather than opaque cabin walls.
        curve_line("PILLAR | A " + str(side), [
            (side * side_x, cabin_base_front, belt_z * 1.01),
            (side * roof_x * 0.98, roof_front_y, roof_z * 0.985),
        ], cabin_col, paint, 0.035)
        curve_line("PILLAR | B " + str(side), [
            (side * side_x, -0.015, belt_z * 1.01),
            (side * roof_x * 0.99, 0.005, roof_z * 0.995),
        ], cabin_col, paint, 0.038)
        curve_line("PILLAR | C " + str(side), [
            (side * side_x * 0.98, cabin_base_rear, belt_z * 1.01),
            (side * roof_x * 0.98, roof_rear_y, roof_z * 0.985),
        ], cabin_col, paint, 0.043)
        curve_line("TRIM | Upper window surround " + str(side), [
            (side * roof_x * 0.98, roof_front_y, roof_z * 0.985),
            (side * roof_x * 0.99, 0.005, roof_z * 0.995),
            (side * roof_x * 0.98, roof_rear_y, roof_z * 0.985),
        ], cabin_col, black, 0.012)
        curve_line("TRIM | Beltline " + str(side), [
            (side * side_x, cabin_base_front, belt_z * 1.005),
            (side * side_x, -0.02, belt_z * 1.005),
            (side * side_x, cabin_base_rear, belt_z * 1.005),
        ], cabin_col, black, 0.012)

    # Front and rear glass are separate fitted surfaces with body-coloured surrounds.
    front_windshield = [
        (-side_x * 0.90, cabin_base_front - 0.02, belt_z * 1.005),
        (side_x * 0.90, cabin_base_front - 0.02, belt_z * 1.005),
        (roof_x * 0.96, roof_front_y - 0.025, roof_z * 0.98),
        (-roof_x * 0.96, roof_front_y - 0.025, roof_z * 0.98),
    ]
    rear_windshield = [
        (-roof_x * 0.96, roof_rear_y + 0.025, roof_z * 0.98),
        (roof_x * 0.96, roof_rear_y + 0.025, roof_z * 0.98),
        (side_x * 0.90, cabin_base_rear + 0.02, belt_z * 1.005),
        (-side_x * 0.90, cabin_base_rear + 0.02, belt_z * 1.005),
    ]
    panel("GLASS | Front windshield", front_windshield, cabin_col, windshield_glass, 0.016)
    panel("GLASS | Rear windshield", rear_windshield, cabin_col, windshield_glass, 0.016)
    # Twin low-profile wipers follow the inclined plane of the front glass.
    curve_line("WIPER | Front driver", [
        (-0.48, -1.265, 1.075), (-0.25, -1.255, 1.082), (0.02, -1.245, 1.090)
    ], detail_col, black, 0.012)
    curve_line("WIPER | Front passenger", [
        (0.06, -1.235, 1.096), (0.28, -1.245, 1.090), (0.49, -1.255, 1.083)
    ], detail_col, black, 0.012)

    # Wheel assemblies, arch trim and brakes.
    wheel_z = R + 0.035
    for side in (-1, 1):
        for axle_name, axle_y in (("Front", front_axle), ("Rear", rear_axle)):
            add_wheel(side, axle_name, axle_y, TRACK / 2, wheel_z, CFG,
                      wheel_col, rubber, alloy, black, brake_mat)
            add_arch_trim(side, axle_y, wheel_z, R + 0.085,
                          side * (W * 0.5 * 0.94), detail_col, black)

    # Front and rear fascias are shaped with layered painted and dark inserts.
    front_y = -L * 0.497
    rear_y = L * 0.497
    cube_part("FASCIA | Front painted bumper", (0, front_y, 0.54),
              (W * 0.84, 0.17, 0.22), detail_col, paint, 0.075)
    cube_part("FASCIA | Front lower air dam", (0, front_y - 0.045, 0.405),
              (W * 0.78, 0.07, 0.075), detail_col, black, 0.028)
    cube_part("PLATE | Front registration", (0, front_y - 0.030, 0.475),
              (0.34, 0.024, 0.085), detail_col, plate_mat, 0.012)
    cylinder_part("BADGE | Front emblem", (0, front_y - 0.055, 0.755),
                  0.035, 0.014, detail_col, alloy, "Y", 32)
    # Fascia inserts overlap the front cap slightly so no lamp/grille floats away from the shell.
    cube_part("GRILLE | Main intake surround", (0, front_y - 0.020, 0.755),
              (W * 0.36, 0.045, 0.18), detail_col, black, 0.050)
    for i in range(5):
        cube_part("GRILLE | Horizontal slat " + str(i),
                  (0, front_y - 0.047, 0.69 + i * 0.029),
                  (W * 0.31, 0.014, 0.008), detail_col, alloy, 0.004)
    for side in (-1, 1):
        lamp_x = side * W * 0.245
        cube_part("HEADLAMP | Main lens " + str(side),
                  (lamp_x, front_y - 0.018, 0.84),
                  (W * 0.17, 0.060, 0.125), detail_col, lamp, 0.058)
        cube_part("HEADLAMP | Inner projector " + str(side),
                  (lamp_x, front_y - 0.052, 0.84),
                  (0.055, 0.014, 0.065), detail_col, black, 0.026)
        cube_part("FOG_LAMP | " + str(side),
                  (side * W * 0.30, front_y - 0.022, 0.55),
                  (0.105, 0.05, 0.05), detail_col, lamp, 0.022)
        cube_part("FENDER_INDICATOR | " + str(side),
                  (side * W * 0.493, -0.92, 0.89),
                  (0.025, 0.105, 0.035), detail_col, amber, 0.012)

    cube_part("FASCIA | Rear painted bumper", (0, rear_y, 0.55),
              (W * 0.83, 0.16, 0.20), detail_col, paint, 0.07)
    cube_part("FASCIA | Rear lower diffuser", (0, rear_y + 0.05, 0.405),
              (W * 0.70, 0.08, 0.08), detail_col, black, 0.025)
    cube_part("PLATE | Rear registration", (0, rear_y + 0.093, 0.55),
              (0.34, 0.022, 0.09), detail_col, plate_mat, 0.012)
    for side in (-1, 1):
        tail_x = side * W * 0.255
        cube_part("TAIL_LAMP | Outer housing " + str(side),
                  (tail_x, rear_y + 0.018, 0.72),
                  (W * 0.155, 0.060, 0.105), detail_col, red, 0.046)
        cube_part("TAIL_LAMP | Clear strip " + str(side),
                  (tail_x, rear_y + 0.052, 0.72),
                  (W * 0.105, 0.014, 0.020), detail_col, lamp, 0.008)
        cylinder_part("EXHAUST | Tail pipe " + str(side),
                      (side * W * 0.28, rear_y + 0.12, 0.34),
                      0.045, 0.13, detail_col, alloy, "Y", 32)
        mirror_y = -1.18
        mirror_x = side * (W * 0.535)
        curve_line("MIRROR | Mount arm " + str(side), [
            (side * W * 0.475, mirror_y, 1.035),
            (side * W * 0.515, mirror_y, 1.095),
            (side * W * 0.535, mirror_y, 1.115),
        ], detail_col, black, 0.020)
        cube_part("MIRROR | Housing " + str(side),
                  (mirror_x, mirror_y, 1.14),
                  (0.15, 0.18, 0.105), detail_col, paint, 0.052)
        cube_part("MIRROR | Glass " + str(side),
                  (side * (W * 0.535 + 0.072), mirror_y, 1.145),
                  (0.012, 0.12, 0.060), detail_col, windshield_glass, 0.018)

        # Door seams and lower rocker trim are visible, shallow and deliberately restrained.
        for door_idx, y0, y1 in ((1, -1.04, 0.06), (2, 0.14, 1.18)):
            curve_line("PANEL_GAP | Door " + str(door_idx) + " front edge " + str(side), [
                (side * W * 0.475, y0, 0.94),
                (side * W * 0.482, y0, 0.68),
                (side * W * 0.470, y0 + 0.04, 0.43),
            ], detail_col, black, 0.006)
            curve_line("PANEL_GAP | Door " + str(door_idx) + " lower edge " + str(side), [
                (side * W * 0.470, y0 + 0.04, 0.43),
                (side * W * 0.465, (y0 + y1) * 0.5, 0.415),
                (side * W * 0.470, y1 - 0.04, 0.43),
            ], detail_col, black, 0.006)
            curve_line("PANEL_GAP | Door " + str(door_idx) + " rear edge " + str(side), [
                (side * W * 0.470, y1 - 0.04, 0.43),
                (side * W * 0.482, y1, 0.68),
                (side * W * 0.475, y1, 0.94),
            ], detail_col, black, 0.006)
        for door_y in (-0.48, 0.67):
            cube_part("HANDLE | " + str(side) + "_" + str(door_y),
                      (side * W * 0.465, door_y, 0.94),
                      (0.025, 0.15, 0.032), detail_col, alloy, 0.012)
        # Subtle shoulder crease to break up the large door panels.
        curve_line("BODY_LINE | Side shoulder " + str(side), [
            (side * 0.865, -1.02, 0.805),
            (side * 0.872, -0.35, 0.815),
            (side * 0.872, 0.45, 0.815),
            (side * 0.860, 1.10, 0.800),
        ], detail_col, paint, 0.009)
        curve_line("ROCKER | Side sill " + str(side), [
            (side * W * 0.46, -1.20, 0.37),
            (side * W * 0.47, 0.00, 0.35),
            (side * W * 0.46, 1.23, 0.37),
        ], detail_col, black, 0.035)

    # Interior components are placed below the glass line, not hidden inside a solid cabin.
    cube_part("INTERIOR | Floor pan", (0, 0.02, 0.78),
              (W * 0.70, WB * 0.91, 0.10), interior_col, interior_mat, 0.025)
    cube_part("INTERIOR | Dashboard", (0, -0.96, 0.99),
              (W * 0.77, 0.22, 0.19), interior_col, interior_mat, 0.055)
    cube_part("INTERIOR | Instrument binnacle", (-W * 0.17, -0.90, 1.105),
              (0.28, 0.13, 0.09), interior_col, black, 0.035)
    cube_part("INTERIOR | Center console", (0, -0.18, 0.92),
              (0.24, 0.82, 0.13), interior_col, black, 0.045)

    # Four cushioned seats; each has a separate backrest and base.
    for row_y, row_name in ((-0.48, "Front"), (0.60, "Rear")):
        for side in (-1, 1):
            seat_x = side * W * 0.19
            cube_part("SEAT | " + row_name + " cushion " + str(side),
                      (seat_x, row_y, 0.91), (0.43, 0.48, 0.16),
                      interior_col, seat_mat, 0.075)
            cube_part("SEAT | " + row_name + " backrest " + str(side),
                      (seat_x, row_y + (0.18 if row_name == "Front" else 0.16), 1.075),
                      (0.43, 0.17, 0.36), interior_col, seat_mat, 0.075)
            cube_part("SEAT | " + row_name + " headrest " + str(side),
                      (seat_x, row_y + 0.25, 1.245),
                      (0.22, 0.12, 0.12), interior_col, seat_mat, 0.045)

    # Steering wheel, column and pedals on the left-hand driver side.
    torus_part("INTERIOR | Steering wheel",
               (-W * 0.20, -0.79, 1.13), 0.15, 0.018, interior_col, black, "Y")
    cylinder_part("INTERIOR | Steering hub",
                  (-W * 0.20, -0.79, 1.13), 0.045, 0.055, interior_col, alloy, "Y", 32)
    curve_line("INTERIOR | Steering column", [
        (-W * 0.20, -0.80, 1.13), (-W * 0.20, -0.88, 1.00)
    ], interior_col, black, 0.025)
    cube_part("INTERIOR | Pedal box", (-W * 0.20, -1.00, 0.82),
              (0.34, 0.10, 0.08), interior_col, black, 0.018)

    # Keep a lightweight underbody hidden from the hero view but included in export.
    cube_part("CHASSIS | Central undertray", (0, 0, 0.285),
              (W * 0.68, WB * 0.92, 0.07), body_col, black, 0.03)

    review_cameras = make_studio(scene, studio_col, (0, 0, 0.78), L * 1.2)
    scene.render.filepath = str(RENDER_OUT)
    scene["vehicle_generator"] = "Pishtaz procedural sedan"
    scene["vehicle_generator_version"] = GENERATOR_VERSION
    scene["vehicle_dimensions_m"] = json.dumps({
        "length": L, "width": W, "height": H,
        "wheelbase": WB, "track": TRACK, "wheel_radius": R,
    }, sort_keys=True)
    scene["vehicle_design"] = "Original four-door sedan with open cabin glazing and separate roof."

    # Select only exported vehicle geometry; studio lights, camera and floor stay out of GLB.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in root.all_objects:
        if not obj.get("not_vehicle_geometry"):
            obj.select_set(True)
    bpy.context.view_layer.objects.active = body

    BLEND_OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    vehicle_objects = [
        obj for obj in root.all_objects
        if not obj.get("not_vehicle_geometry")
    ]
    print("SAVED_BLEND:", BLEND_OUT)
    print("VEHICLE_OBJECTS:", len(vehicle_objects))
    print("VEHICLE_MESH_OBJECTS:", sum(1 for obj in vehicle_objects if obj.type == "MESH"))
    print("GENERATOR_VERSION:", GENERATOR_VERSION)

    if os.environ.get("PISHTAZ_RENDER_REVIEW", "1") == "1":
        for view_name, camera in review_cameras.items():
            scene.camera = camera
            view_path = RENDER_OUT if view_name == "ThreeQuarter" else RENDER_OUT.with_name(
                BLEND_OUT.stem + "_" + view_name + ".png"
            )
            scene.render.filepath = str(view_path)
            bpy.ops.render.render(write_still=True)
            if not view_path.is_file() or view_path.stat().st_size < 50000:
                raise RuntimeError(f"{view_name} review render is missing or unexpectedly small.")
            print("SAVED_RENDER_" + view_name.upper() + ":", view_path)
        scene.camera = review_cameras["ThreeQuarter"]
        scene.render.filepath = str(RENDER_OUT)

    if os.environ.get("PISHTAZ_EXPORT_GLB", "0") == "1":
        bpy.ops.object.select_all(action="DESELECT")
        for obj in vehicle_objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = body
        bpy.ops.export_scene.gltf(
            filepath=str(GLB_OUT),
            export_format="GLB",
            use_selection=True,
            export_apply=True,
            export_draco_mesh_compression_enable=False,
        )
        if not GLB_OUT.is_file() or GLB_OUT.stat().st_size < 50000:
            raise RuntimeError("GLB export is missing or unexpectedly small.")
        print("SAVED_GLB:", GLB_OUT)


if __name__ == "__main__":
    build_vehicle()
