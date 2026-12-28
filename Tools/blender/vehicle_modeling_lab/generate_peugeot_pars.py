"""Peugeot Pars procedural exterior generator for Pishtaz.

Coordinate convention: vehicle front is -Y, rear is +Y, width is X, up is Z.
All profile values are metric and editable in sedan_profile.json.
The geometry is authored here; no donor vehicle mesh is imported or traced.
"""
from pathlib import Path
import json
import math
import os

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[3]
OUT_DIR = ROOT / "Workspace" / "VehicleModeling" / "Output"
BLEND_OUT = Path(os.environ.get(
    "PISHTAZ_CAR_OUTPUT",
    str(OUT_DIR / "Pishtaz_Sedan_Procedural_Prototype.blend")
))
GLB_OUT = BLEND_OUT.with_suffix(".glb")
RENDER_OUT = BLEND_OUT.with_suffix(".png")
PROFILE_PATH = Path(__file__).with_name("sedan_profile.json")
GENERATOR_VERSION = "3.2.0"

P = json.loads(PROFILE_PATH.read_text(encoding="utf-8"))
D = P["dimensions"]
B = P["body_surface"]
C = P["cabin"]
WHEEL = P["wheels"]
FF = P["front_fascia"]
RF = P["rear_fascia"]
SD = P["side_details"]
IN = P["interior"]
M = P["materials"]
RND = P["render"]
BODY_ONLY = os.environ.get("PISHTAZ_BODY_ONLY", "0") == "1"

L, WIDTH, HEIGHT = (float(D[k]) for k in ("length", "width", "height"))
Y_FRONT = -L * 0.5
Y_REAR = L * 0.5
FRONT_AXLE = Y_FRONT + float(D["front_overhang"])
REAR_AXLE = Y_REAR - float(D["rear_overhang"])
WHEELBASE = REAR_AXLE - FRONT_AXLE
WHEEL_RADIUS = float(WHEEL["radius"])
WHEEL_Z = WHEEL_RADIUS + 0.035


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate_profile():
    for key in ("length", "width", "height", "wheelbase",
                "front_overhang", "rear_overhang"):
        value = float(D[key])
        require(math.isfinite(value) and value > 0, f"Invalid dimension {key}: {value}")
    require(abs(WHEELBASE - float(D["wheelbase"])) < 0.005,
            "Front/rear overhangs do not resolve to the declared wheelbase.")
    require(abs((Y_REAR - Y_FRONT) - L) < 1e-8, "Longitudinal envelope is inconsistent.")
    require(WHEEL_RADIUS * 2 < HEIGHT, "Wheel diameter exceeds vehicle height.")
    require(float(D["width"]) > float(WHEEL["front_track"]), "Front track exceeds body width.")
    stations = B["sections"]
    require(len(stations) >= 12, "At least twelve body cross-sections are required.")
    u_values = [float(s["u"]) for s in stations]
    require(u_values[0] == 0.0 and u_values[-1] == 1.0, "Body sections must span 0..1.")
    require(all(a < b for a, b in zip(u_values, u_values[1:])),
            "Body section coordinates must be strictly increasing.")
    require(float(C["roof_z"]) < HEIGHT, "Roof exceeds the declared vehicle height.")
    require(float(C["roof_half_width"]) < WIDTH * 0.5, "Roof is wider than the body.")
    require(float(FF["headlamp_outer_x"]) < WIDTH * 0.5, "Front headlamp exceeds body half-width.")
    require(float(RF["tail_outer_x"]) < WIDTH * 0.5, "Tail lamp exceeds body half-width.")


def make_collection(parent, name):
    col = bpy.data.collections.new(name)
    parent.children.link(col)
    return col


def move_to(obj, collection):
    for old in list(obj.users_collection):
        old.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def make_material(name, color, metallic=0.0, roughness=0.4, alpha=1.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (color[0], color[1], color[2], alpha)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    if shader:
        shader.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        shader.inputs["Metallic"].default_value = metallic
        shader.inputs["Roughness"].default_value = roughness
        if "Alpha" in shader.inputs:
            shader.inputs["Alpha"].default_value = alpha
        if "Coat Weight" in shader.inputs:
            shader.inputs["Coat Weight"].default_value = 0.22
        if "Coat Roughness" in shader.inputs:
            shader.inputs["Coat Roughness"].default_value = 0.24
        if "Specular IOR Level" in shader.inputs:
            shader.inputs["Specular IOR Level"].default_value = 0.35
    if alpha < 0.999:
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "BLENDED"
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
        if hasattr(mat, "show_transparent_back"):
            mat.show_transparent_back = True
    return mat


def smooth_mesh(mesh):
    for poly in mesh.polygons:
        poly.use_smooth = True


def weighted_normals(obj):
    mod = obj.modifiers.new("Production weighted normals", "WEIGHTED_NORMAL")
    mod.keep_sharp = True
    return mod


def curve(name, points, collection, mat, radius=0.006, cyclic=False):
    if len(points) < 2:
        return None
    data = bpy.data.curves.new(name + "_Curve", "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 2
    data.bevel_depth = radius
    data.bevel_resolution = 4
    spline = data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for p, co in zip(spline.points, points):
        p.co = (co[0], co[1], co[2], 1.0)
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    if mat:
        data.materials.append(mat)
    return obj


def rounded_box(name, location, dimensions, collection, mat, bevel=0.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    move_to(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    if bevel > 0:
        edge = obj.modifiers.new("Soft manufactured edges", "BEVEL")
        edge.width = bevel
        edge.segments = 4
        weighted_normals(obj)
    return obj


def ellipsoid(name, location, scale, collection, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=20, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    move_to(obj, collection)
    obj.data.materials.append(mat)
    smooth_mesh(obj.data)
    return obj


def cylinder(name, location, radius, depth, collection, mat,
             axis="X", vertices=64, bevel=0.003):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius,
                                        depth=depth, location=location)
    obj = bpy.context.object
    obj.name = name
    if axis == "X":
        obj.rotation_euler[1] = math.radians(90)
    elif axis == "Y":
        obj.rotation_euler[0] = math.radians(90)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    move_to(obj, collection)
    if mat:
        obj.data.materials.append(mat)
    smooth_mesh(obj.data)
    if bevel > 0:
        edge = obj.modifiers.new("Fine circular edge", "BEVEL")
        edge.width = bevel
        edge.segments = 3
        weighted_normals(obj)
    return obj


def torus(name, location, major, minor, collection, mat, axis="X"):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=72, minor_segments=20, location=location
    )
    obj = bpy.context.object
    obj.name = name
    if axis == "X":
        obj.rotation_euler[1] = math.radians(90)
    elif axis == "Y":
        obj.rotation_euler[0] = math.radians(90)
    move_to(obj, collection)
    obj.data.materials.append(mat)
    smooth_mesh(obj.data)
    return obj


def body_cross_section(half_width, bottom, belt, shoulder, deck, floor_z, opening):
    """A closed cross-car ring with a recessed cabin floor where glazing opens."""
    w = half_width
    opening = max(0.0, min(1.0, opening))
    outer = [
        (-0.84*w, bottom),
        (-0.95*w, bottom + 0.030),
        (-1.005*w, bottom + 0.135),
        (-1.018*w, belt - 0.100),
        (-1.012*w, belt),
        (-0.995*w, shoulder - 0.028),
        (-0.940*w, shoulder + 0.012),
    ]
    closed_top = [
        (-0.80*w, deck - 0.026), (-0.58*w, deck - 0.006),
        (-0.32*w, deck + 0.009), (0.0, deck + 0.014),
        (0.32*w, deck + 0.009), (0.58*w, deck - 0.006),
        (0.80*w, deck - 0.026),
    ]
    open_top = [
        (-0.80*w, floor_z + 0.115), (-0.66*w, floor_z + 0.055),
        (-0.43*w, floor_z + 0.014), (0.0, floor_z),
        (0.43*w, floor_z + 0.014), (0.66*w, floor_z + 0.055),
        (0.80*w, floor_z + 0.115),
    ]
    middle = [
        (closed[0]*(1-opening) + opened[0]*opening,
         closed[1]*(1-opening) + opened[1]*opening)
        for closed, opened in zip(closed_top, open_top)
    ]
    right = [
        (0.940*w, shoulder + 0.012),
        (0.995*w, shoulder - 0.028),
        (1.012*w, belt),
        (1.018*w, belt - 0.100),
        (1.005*w, bottom + 0.135),
        (0.95*w, bottom + 0.030),
        (0.84*w, bottom),
    ]
    return outer + middle + right


def interpolate_sections(raw, subdivisions):
    dense = []
    for index in range(len(raw)-1):
        a, b = raw[index], raw[index+1]
        for step in range(subdivisions):
            t = step / subdivisions
            dense.append({
                "y": a["y"]*(1-t) + b["y"]*t,
                "profile": [
                    (pa[0]*(1-t)+pb[0]*t, pa[1]*(1-t)+pb[1]*t)
                    for pa, pb in zip(a["profile"], b["profile"])
                ]
            })
    dense.append(raw[-1])
    return dense


def create_loft(name, sections, collection, mat):
    ring = len(sections[0]["profile"])
    verts, faces = [], []
    for section in sections:
        for x, z in section["profile"]:
            verts.append((x, section["y"], z))
    for j in range(len(sections)-1):
        a0, b0 = j*ring, (j+1)*ring
        for k in range(ring):
            kn = (k+1) % ring
            faces.append((a0+k, a0+kn, b0+kn, b0+k))
    faces.append(tuple(range(ring-1, -1, -1)))
    last = (len(sections)-1)*ring
    faces.append(tuple(last+k for k in range(ring)))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    smooth_mesh(mesh)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    return obj


def create_grid_surface(name, rows, collection, mat, thickness=0.010, steps=16):
    verts, faces = [], []
    for y, half_width, base_z, crown in rows:
        for i in range(steps+1):
            t = -1.0 + 2.0*i/steps
            verts.append((t*half_width, y, base_z + crown*(1-t*t)))
    for row in range(len(rows)-1):
        for col in range(steps):
            a = row*(steps+1)+col
            b = a+steps+1
            faces.append((a, a+1, b+1, b))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    smooth_mesh(mesh)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Roof inner return", "SOLIDIFY")
        solid.thickness = thickness
    bevel = obj.modifiers.new("Roof perimeter softening", "BEVEL")
    bevel.width = 0.006
    bevel.segments = 3
    return obj


def create_quad(name, corners, collection, mat, thickness=0.006,
                bulge_axis=None, bulge=0.0, u_steps=18, v_steps=10):
    require(len(corners) == 4, name + " requires four corners")
    p0, p1, p2, p3 = [Vector(p) for p in corners]
    verts, faces = [], []
    for j in range(v_steps+1):
        v = j/v_steps
        for i in range(u_steps+1):
            u = i/u_steps
            p = p0*(1-u)*(1-v) + p1*u*(1-v) + p2*u*v + p3*(1-u)*v
            if bulge_axis is not None:
                p[bulge_axis] += bulge*math.sin(math.pi*u)*math.sin(math.pi*v)
            verts.append(tuple(p))
    for j in range(v_steps):
        for i in range(u_steps):
            a = j*(u_steps+1)+i
            b = a+u_steps+1
            faces.append((a, a+1, b+1, b))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    smooth_mesh(mesh)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Glazing / lens thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0.0
    return obj


def body_hit(bvh, origin, direction, distance=7.0):
    location, normal, face, hit_distance = bvh.ray_cast(
        Vector(origin), Vector(direction).normalized(), distance
    )
    if location is None:
        raise RuntimeError(f"Body ray missed: origin={tuple(origin)} dir={tuple(direction)}")
    return Vector(location), Vector(normal).normalized()


def top_point(bvh, x, y, offset=0.004):
    p, n = body_hit(bvh, (x, y, 3.0), (0, 0, -1))
    return tuple(p+n*offset)


def side_point(bvh, side, y, z, offset=0.004):
    # Some cross-sections roll inward around the belt/greenhouse transition.
    # Search a tight vertical neighbourhood and snap to the nearest real shell
    # hit rather than placing a trim part at an assumed X coordinate.
    offsets = [0.0]
    for step in range(1, 13):
        offsets.extend((-step*0.008, step*0.008))
    last_error = None
    for dz in offsets:
        try:
            p, n = body_hit(bvh, (side*2.5, y, z+dz), (-side, 0, 0), 5.0)
            return tuple(p+n*offset)
        except RuntimeError as error:
            last_error = error
    raise RuntimeError(
        f"Side surface could not be sampled near side={side}, y={y:.4f}, z={z:.4f}: {last_error}"
    )


def front_point(bvh, x, z, offset=0.010):
    p, _ = body_hit(bvh, (x, -3.2, z), (0, 1, 0), 7.0)
    return tuple(p+Vector((0, -offset, 0)))


def rear_point(bvh, x, z, offset=0.010):
    p, _ = body_hit(bvh, (x, 3.2, z), (0, -1, 0), 7.0)
    return tuple(p+Vector((0, offset, 0)))


def add_wheel(side, axle_name, axle_y, track, wheel_col, mats):
    x = side*track*0.5
    label = axle_name + ("_L" if side < 0 else "_R")
    radius = float(WHEEL["radius"])
    width = float(WHEEL["width"])
    outer_x = x + side*width*0.48
    torus("TYRE | " + label, (x, axle_y, WHEEL_Z),
          radius*0.69, radius*0.31, wheel_col, mats["rubber"])
    cylinder("WHEEL | Inner barrel " + label, (x, axle_y, WHEEL_Z),
             radius*0.70, width*0.68, wheel_col, mats["dark"], "X")
    cylinder("BRAKE | Disc " + label,
             (x+side*width*0.18, axle_y, WHEEL_Z),
             radius*0.53, 0.025, wheel_col, mats["brake"], "X")
    cylinder("WHEEL | Alloy face " + label,
             (outer_x, axle_y, WHEEL_Z),
             radius*0.58, 0.032, wheel_col, mats["alloy"], "X")
    torus("WHEEL | Machined rim lip " + label,
          (outer_x+side*0.020, axle_y, WHEEL_Z),
          radius*0.565, 0.010, wheel_col, mats["alloy"])
    spoke_count = int(WHEEL["spoke_count"])
    spoke_x = outer_x + side*0.028
    for i in range(spoke_count):
        angle = 2*math.pi*i/spoke_count
        points = []
        for t in (0.18, 0.34, 0.53):
            r = radius*t
            points.append((spoke_x,
                           axle_y+math.cos(angle)*r,
                           WHEEL_Z+math.sin(angle)*r))
        curve("WHEEL | Spoke " + label + "_" + str(i),
              points, wheel_col, mats["alloy"], float(WHEEL["spoke_radius"]))
    cylinder("WHEEL | Centre cap " + label,
             (outer_x+side*0.050, axle_y, WHEEL_Z),
             float(WHEEL["hub_radius"]), 0.030, wheel_col, mats["alloy"], "X", 48)
    for i in range(5):
        angle = 2*math.pi*i/5
        cylinder("WHEEL | Lug " + label + "_" + str(i),
                 (outer_x+side*0.055,
                  axle_y+math.cos(angle)*radius*0.285,
                  WHEEL_Z+math.sin(angle)*radius*0.285),
                 0.010, 0.012, wheel_col, mats["dark"], "X", 20, 0.001)
    rounded_box("BRAKE | Caliper " + label,
                (x+side*width*0.16, axle_y-radius*0.24, WHEEL_Z+radius*0.13),
                (0.075, 0.11, 0.19), wheel_col, mats["brake"], 0.025)


def add_wheel_arch_trim(side, axle_y, collection, mat, bvh):
    radius = WHEEL_RADIUS + float(WHEEL["arch_clearance"])
    points = []
    for i in range(49):
        a = math.pi*i/48
        y = axle_y + math.cos(a)*radius
        z = WHEEL_Z + math.sin(a)*radius
        try:
            points.append(side_point(bvh, side, y, z, 0.007))
        except RuntimeError:
            pass
    if len(points) >= 12:
        curve("WHEEL_ARCH | Fine fender lip " + str(side) + "_" + str(axle_y),
              points, collection, mat, float(WHEEL["arch_trim_radius"]))


def add_studio(scene, studio_col):
    floor_mat = make_material("Studio | matte charcoal", (0.055, 0.063, 0.074), roughness=0.88)
    bpy.ops.mesh.primitive_plane_add(size=22, location=(0, 0, 0.012))
    floor = bpy.context.object
    floor.name = "STUDIO_ONLY_Floor"
    floor.data.materials.append(floor_mat)
    move_to(floor, studio_col)
    floor["not_vehicle_geometry"] = True

    world = bpy.data.worlds.new("Pishtaz | neutral photo studio")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.32, 0.35, 0.39, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.28
    scene.world = world
    for name, location, energy, size in (
        ("Key", (4.8, -4.5, 6.0), 1100, 4.8),
        ("Fill", (-4.2, -1.0, 3.7), 760, 5.2),
        ("Rim", (0.5, 5.0, 5.3), 1300, 4.0),
    ):
        data = bpy.data.lights.new("STUDIO_ONLY_" + name, "AREA")
        data.energy = energy
        data.shape = "DISK"
        data.size = size
        obj = bpy.data.objects.new("STUDIO_ONLY_" + name, data)
        studio_col.objects.link(obj)
        obj.location = location
        obj.rotation_euler = (Vector((0, 0, 0.78))-obj.location).to_track_quat("-Z", "Y").to_euler()
        obj["not_vehicle_geometry"] = True

    specs = {
        "ThreeQuarter": ((4.8, -8.5, 2.85), 6.2, (0.0, 0.0, 0.80)),
        "Side": ((8.0, 0.0, 2.35), 5.15, (0.0, 0.0, 0.78)),
        "Front": ((0.0, -8.5, 2.25), 3.45, (0.0, 0.0, 0.78)),
        "RearThreeQuarter": ((-5.7, 7.0, 3.2), 6.5, (0.0, 0.0, 0.78)),
        # Dedicated cabin review camera: the driver cockpit and centre stack are
        # framed separately so the interior is reviewable without an exterior crop.
        "Cabin": ((0.54, 0.20, 1.075), 1.72, (0.02, -0.72, 0.99)),
    }
    if BODY_ONLY:
        specs.pop("Cabin", None)
    cameras = {}
    for key, (location, scale, target) in specs.items():
        data = bpy.data.cameras.new("Pishtaz_Pars_" + key + "_Camera")
        data.type = "ORTHO"
        data.ortho_scale = scale
        cam = bpy.data.objects.new("STUDIO_ONLY_Camera_" + key, data)
        studio_col.objects.link(cam)
        cam.location = location
        cam.rotation_euler = (Vector(target)-cam.location).to_track_quat("-Z", "Y").to_euler()
        cam["not_vehicle_geometry"] = True
        cameras[key] = cam
    return cameras


def build_vehicle():
    validate_profile()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except (TypeError, ValueError):
        scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = int(RND["resolution_x"])
    scene.render.resolution_y = int(RND["resolution_y"])
    scene.render.resolution_percentage = int(RND["resolution_percentage"])
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False
    scene.render.image_settings.compression = 18
    scene.view_settings.view_transform = "AgX"
    if hasattr(scene, "eevee") and hasattr(scene.eevee, "taa_render_samples"):
        scene.eevee.taa_render_samples = int(RND["samples"])

    root = bpy.data.collections.new("PISHTAZ | Original Procedural Sedan")
    scene.collection.children.link(root)
    body_col = make_collection(root, "01 | Continuous body shell and panels")
    cabin_col = make_collection(root, "02 | Glass, roof and structural pillars")
    wheel_col = make_collection(root, "03 | Wheels, tyres and brakes")
    detail_col = make_collection(root, "04 | Exterior fascia and trim")
    interior_col = make_collection(root, "05 | Interior")
    studio_col = bpy.data.collections.new("STUDIO | Preview only")
    scene.collection.children.link(studio_col)

    paint_color = M["body_color_rgba"]
    mats = {
        "paint": make_material("Paint | Pars silver metallic", paint_color,
                               float(M["paint_metallic"]), float(M["paint_roughness"])),
        "glass": make_material("Glass | smoke blue", M["glass_color_rgba"], 0.06, 0.24,
                               (1.0 if BODY_ONLY else float(M["glass_alpha"]))),
        "rubber": make_material("Tyre | satin rubber", (0.009, 0.011, 0.014, 1), roughness=0.86),
        "alloy": make_material("Wheel | machined alloy", (0.56, 0.60, 0.64, 1), 0.78, 0.28),
        "black": make_material("Trim | black polymer", (0.014, 0.018, 0.022, 1), 0.02, 0.48),
        "dark": make_material("Wheel | inner graphite", (0.045, 0.052, 0.060, 1), 0.35, 0.42),
        "lamp": make_material("Lamp | clear lens", (0.78, 0.86, 0.92, 1), 0.24, 0.12),
        "red": make_material("Lamp | ruby red", (0.58, 0.012, 0.020, 1), 0.10, 0.18),
        "amber": make_material("Lamp | amber indicator", (0.98, 0.31, 0.018, 1), 0.04, 0.20),
        "interior": make_material("Interior | charcoal textile", (0.030, 0.037, 0.045, 1), roughness=0.78),
        "seat": make_material("Interior | woven upholstery", (0.085, 0.092, 0.102, 1), roughness=0.82),
        "plate": make_material("Plate | neutral enamel", (0.80, 0.83, 0.85, 1), 0.12, 0.42),
        "brake": make_material("Brake | dark steel", (0.13, 0.15, 0.17, 1), 0.72, 0.35),
    }

    # The profile is explicit and ordered: nose (-Y), bonnet, greenhouse, boot (+Y).
    raw_sections = []
    for section in B["sections"]:
        y = Y_FRONT + float(section["u"])*L
        ring = body_cross_section(
            WIDTH*0.5*float(section["width"]),
            float(section["bottom"]), float(section["belt"]),
            float(section["shoulder"]), float(section["deck"]),
            float(B["floor_z"]), float(section["cabin_open"])
        )
        raw_sections.append({"y": y, "profile": ring})
    sections = interpolate_sections(raw_sections, int(B["longitudinal_subdivision"]))
    body = create_loft("BODY | Peugeot Pars continuous outer shell",
                       sections, body_col, mats["paint"])
    body["generator_version"] = GENERATOR_VERSION
    body["front_direction"] = "-Y"
    body["rear_direction"] = "+Y"
    body["profile_source"] = "sedan_profile.json / body_surface.sections"

    sub = body.modifiers.new("Continuous stamped body surfacing", "SUBSURF")
    sub.subdivision_type = "CATMULL_CLARK"
    sub.levels = 1
    sub.render_levels = 2
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    with bpy.context.temp_override(object=body, active_object=body,
                                    selected_objects=[body], selected_editable_objects=[body]):
        bpy.ops.object.modifier_apply(modifier=sub.name)

    # Real wheel openings are cut into the same continuous body shell.
    arch_radius = WHEEL_RADIUS + float(WHEEL["arch_clearance"])
    for axle_name, axle_y in (("Front", FRONT_AXLE), ("Rear", REAR_AXLE)):
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=128, radius=arch_radius, depth=WIDTH*2.2,
            location=(0, axle_y, WHEEL_Z)
        )
        cutter = bpy.context.object
        cutter.name = "TEMP_WheelArchCutter_" + axle_name
        cutter.rotation_euler[1] = math.radians(90)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        boolean = body.modifiers.new("Cut stamped wheel opening " + axle_name, "BOOLEAN")
        boolean.operation = "DIFFERENCE"
        boolean.solver = "EXACT"
        boolean.object = cutter
        with bpy.context.temp_override(object=body, active_object=body,
                                        selected_objects=[body], selected_editable_objects=[body]):
            bpy.ops.object.modifier_apply(modifier=boolean.name)
        bpy.data.objects.remove(cutter, do_unlink=True)
    arch_bevel = body.modifiers.new("Radiused wheel arch edges", "BEVEL")
    arch_bevel.limit_method = "ANGLE"
    arch_bevel.angle_limit = math.radians(38)
    arch_bevel.width = float(B["wheel_arch_bevel"])
    arch_bevel.segments = 3
    smooth_mesh(body.data)
    weighted_normals(body)
    bpy.context.view_layer.update()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    require(bvh is not None, "Could not build the evaluated body surface index.")

    # Roof profile: long, low 405/Pars greenhouse with a subtle convex crown.
    roof_rows = []
    roof_front = float(C["roof_front_y"])
    roof_rear = float(C["roof_rear_y"])
    roof_width = float(C["roof_half_width"])
    roof_z = float(C["roof_z"])
    crown = float(C["roof_crown"])
    for t, width_factor, height_factor, edge_crown in (
        (0.00, 0.82, 0.965, 0.006),
        (0.07, 0.93, 0.985, 0.015),
        (0.18, 0.99, 0.997, 0.026),
        (0.34, 1.00, 1.000, crown),
        (0.67, 1.00, 1.000, crown),
        (0.84, 0.99, 0.997, 0.026),
        (0.94, 0.93, 0.985, 0.015),
        (1.00, 0.82, 0.965, 0.006),
    ):
        y = roof_front + (roof_rear-roof_front)*t
        roof_rows.append((y, roof_width*width_factor,
                          roof_z*height_factor, edge_crown))
    create_grid_surface("ROOF | One-piece crowned Pars roof", roof_rows,
                        cabin_col, mats["paint"], float(C["roof_skin_thickness"]), 20)

    # Side glazing and A/B/C pillars are built from the same declared cabin control points.
    glass_bottom = float(C["window_bottom_z"])
    y_front_base = float(C["front_glass_base_y"])
    y_rear_base = float(C["rear_glass_base_y"])
    y_b = float(C["front_door_b_pillar_y"])
    y_c = float(C["rear_door_c_pillar_y"])
    side_glass_points = {}
    for side in (-1, 1):
        lower_a = side_point(bvh, side, y_front_base, glass_bottom, 0.004)
        lower_b = side_point(bvh, side, y_b, glass_bottom, 0.004)
        lower_c = side_point(bvh, side, y_c, glass_bottom, 0.004)
        lower_rear = side_point(bvh, side, y_rear_base, glass_bottom, 0.004)
        upper_a = (side*roof_width*0.965, roof_front, roof_z*0.982)
        upper_b = (side*roof_width*0.995, roof_front+(roof_rear-roof_front)*0.52, roof_z*0.995)
        upper_c = (side*roof_width*0.965, roof_rear, roof_z*0.982)
        front_window = [lower_a, lower_b, upper_b, upper_a]
        rear_window = [lower_b, lower_c, upper_c, upper_b]
        create_quad("GLASS | Front door window " + str(side), front_window,
                    cabin_col, mats["glass"], float(C["glass_thickness"]),
                    0, side*float(C["glass_bulge"]))
        create_quad("GLASS | Rear door window " + str(side), rear_window,
                    cabin_col, mats["glass"], float(C["glass_thickness"]),
                    0, side*float(C["glass_bulge"]))
        side_glass_points[side] = (front_window, rear_window)
        for label, pts in (("Front", front_window), ("Rear", rear_window)):
            curve("GLASS | Window seal " + label + " " + str(side),
                  pts+[pts[0]], cabin_col, mats["black"], 0.004)
        curve("PILLAR | A " + str(side), [lower_a, upper_a],
              cabin_col, mats["paint"], float(C["pillar_width_a"])*0.5)
        curve("PILLAR | B " + str(side), [lower_b, upper_b],
              cabin_col, mats["paint"], float(C["pillar_width_b"])*0.5)
        curve("PILLAR | C " + str(side), [lower_rear, upper_c],
              cabin_col, mats["paint"], float(C["pillar_width_c"])*0.5)
        curve("TRIM | Upper side window surround " + str(side),
              [upper_a, upper_b, upper_c], cabin_col, mats["black"], 0.006)
        curve("TRIM | Beltline " + str(side),
              [lower_a, lower_b, lower_c, lower_rear],
              cabin_col, mats["black"], 0.006)

    # Front and rear windshields follow the sloping A/C pillars.
    fl = side_point(bvh, -1, y_front_base, glass_bottom, 0.004)
    fr = side_point(bvh, 1, y_front_base, glass_bottom, 0.004)
    rl = side_point(bvh, -1, y_rear_base, glass_bottom, 0.004)
    rr = side_point(bvh, 1, y_rear_base, glass_bottom, 0.004)
    front_top_l = (-roof_width*0.965, roof_front-0.018, roof_z*0.982)
    front_top_r = ( roof_width*0.965, roof_front-0.018, roof_z*0.982)
    rear_top_l = (-roof_width*0.965, roof_rear+0.018, roof_z*0.982)
    rear_top_r = ( roof_width*0.965, roof_rear+0.018, roof_z*0.982)
    front_windshield = [fl, fr, front_top_r, front_top_l]
    rear_windshield = [rl, rr, rear_top_r, rear_top_l]
    create_quad("GLASS | Front windshield", front_windshield, cabin_col,
                mats["glass"], 0.008, 1, -float(C["windshield_bulge"]), 24, 14)
    create_quad("GLASS | Rear windshield", rear_windshield, cabin_col,
                mats["glass"], 0.008, 1, float(C["rear_glass_bulge"]), 24, 14)
    # Front wipers sit close to the glass surface.
    for index, (u0, u1) in enumerate(((0.12, 0.44), (0.56, 0.88))):
        points = []
        for j in range(5):
            u = u0+(u1-u0)*j/4
            v = 0.12+0.025*math.sin(math.pi*j/4)
            p0,p1,p2,p3 = [Vector(v) for v in front_windshield]
            p = p0*(1-u)*(1-v)+p1*u*(1-v)+p2*u*v+p3*(1-u)*v
            p.y -= 0.010
            points.append(tuple(p))
        curve("WIPER | Front " + str(index), points, detail_col, mats["black"], 0.009)

    # Precisely positioned wheel centres derive from the real manual's axle dimensions.
    for side in (-1, 1):
        add_wheel(side, "Front", FRONT_AXLE, float(WHEEL["front_track"]), wheel_col, mats)
        add_wheel(side, "Rear", REAR_AXLE, float(WHEEL["rear_track"]), wheel_col, mats)
        add_wheel_arch_trim(side, FRONT_AXLE, detail_col, mats["black"], bvh)
        add_wheel_arch_trim(side, REAR_AXLE, detail_col, mats["black"], bvh)

    # Hood and boot shut-lines are projected onto the integrated body skin.
    hood_edge_y = Y_FRONT + float(B["hood"]["rear_edge_u"])*L
    trunk_edge_y = Y_FRONT + float(B["trunk"]["front_edge_u"])*L
    hood_line = [top_point(bvh, x, hood_edge_y+0.010*(1-(x/(WIDTH*.32))**2), 0.004)
                 for x in [(-WIDTH*.31)+i*(WIDTH*.62/32) for i in range(33)]]
    trunk_line = [top_point(bvh, x, trunk_edge_y-0.008*(1-(x/(WIDTH*.32))**2), 0.004)
                  for x in [(-WIDTH*.31)+i*(WIDTH*.62/32) for i in range(33)]]
    curve("PANEL_GAP | Hood rear perimeter", hood_line, detail_col, mats["black"], 0.003)
    curve("PANEL_GAP | Boot front perimeter", trunk_line, detail_col, mats["black"], 0.003)
    # Subtle pressed bonnet character lines, never floating above the paint.
    for side in (-1, 1):
        points = []
        # Stop short of the nose cap: the bonnet crease begins on the pressed
        # upper bonnet skin, not on the vertical end face of the body shell.
        crease_front_y = Y_FRONT + 0.12
        for i in range(15):
            u = i/14
            y = crease_front_y + (hood_edge_y-crease_front_y)*u
            x = side*(0.22+0.10*u)
            try:
                points.append(top_point(bvh, x, y, 0.003))
            except RuntimeError:
                continue
        if len(points) >= 8:
            curve("BODY_LINE | Bonnet pressed crease " + str(side),
                  points, detail_col, mats["paint"], 0.004)

    # Front fascia: separate, fitted optics with a central narrow grille and lower intake.
    grille_half = float(FF["grille_half_width"])
    grille_z0, grille_z1 = float(FF["grille_bottom_z"]), float(FF["grille_top_z"])
    grille = [
        front_point(bvh, -grille_half, grille_z0, 0.016),
        front_point(bvh,  grille_half, grille_z0, 0.016),
        front_point(bvh,  grille_half, grille_z1, 0.016),
        front_point(bvh, -grille_half, grille_z1, 0.016),
    ]
    create_quad("GRILLE | Upper narrow lion grille", grille, detail_col,
                mats["black"], 0.012, 1, -0.004, 18, 6)
    for i in range(4):
        z = grille_z0+0.018+i*0.022
        curve("GRILLE | Bright horizontal louvre " + str(i),
              [front_point(bvh, -grille_half*0.88, z, 0.026),
               front_point(bvh, 0.0, z+0.002, 0.028),
               front_point(bvh, grille_half*0.88, z, 0.026)],
              detail_col, mats["alloy"], 0.0038)
    # Small shield-shaped emblem mounted on the grille centre.
    emblem_y = front_point(bvh, 0.0, float(FF["badge_z"]), 0.026)
    cylinder("BADGE | Front shield", emblem_y, 0.040, 0.012,
             detail_col, mats["alloy"], "Y", 48, 0.002)
    curve("BADGE | Lion mark", [
        front_point(bvh, -0.018, FF["badge_z"]-0.018, 0.034),
        front_point(bvh, -0.004, FF["badge_z"]+0.013, 0.035),
        front_point(bvh, 0.010, FF["badge_z"]-0.004, 0.035),
        front_point(bvh, 0.018, FF["badge_z"]+0.014, 0.035),
    ], detail_col, mats["black"], 0.004)
    for side in (-1, 1):
        inner = float(FF["headlamp_inner_x"])
        outer = float(FF["headlamp_outer_x"])
        x0, x1 = sorted((side*inner, side*outer))
        lamp_corners = [
            front_point(bvh, x0, FF["headlamp_bottom_z"], 0.016),
            front_point(bvh, x1, FF["headlamp_bottom_z"], 0.016),
            front_point(bvh, x1, FF["headlamp_top_z"], 0.016),
            front_point(bvh, x0, FF["headlamp_top_z"], 0.016),
        ]
        create_quad("HEADLAMP | Pars multi-reflector lens " + str(side),
                    lamp_corners, detail_col, mats["lamp"], 0.010, 1, -0.006, 18, 8)
        curve("HEADLAMP | Black perimeter gasket " + str(side),
              lamp_corners+[lamp_corners[0]], detail_col, mats["black"], 0.004)
        # Three internal optical elements create depth rather than flat white tiles.
        for j, xx in enumerate((x0+(x1-x0)*0.28, x0+(x1-x0)*0.70)):
            center = front_point(bvh, xx, (FF["headlamp_bottom_z"]+FF["headlamp_top_z"])*0.5,
                                 0.028)
            cylinder("HEADLAMP | Reflector " + str(side) + "_" + str(j),
                     center, 0.028, 0.008, detail_col, mats["alloy"], "Y", 40, 0.001)
            core = front_point(bvh, xx, (FF["headlamp_bottom_z"]+FF["headlamp_top_z"])*0.5,
                               0.034)
            cylinder("HEADLAMP | Inner optic " + str(side) + "_" + str(j),
                     core, 0.010, 0.006, detail_col, mats["black"], "Y", 32, 0.001)
        indicator_x = x0+0.025 if side < 0 else x1-0.025
        indicator = [
            front_point(bvh, indicator_x-0.018, FF["headlamp_bottom_z"]+0.008, 0.030),
            front_point(bvh, indicator_x+0.018, FF["headlamp_bottom_z"]+0.008, 0.030),
            front_point(bvh, indicator_x+0.018, FF["headlamp_top_z"]-0.008, 0.030),
            front_point(bvh, indicator_x-0.018, FF["headlamp_top_z"]-0.008, 0.030),
        ]
        create_quad("HEADLAMP | Amber indicator " + str(side), indicator,
                    detail_col, mats["amber"], 0.004, 1, -0.002, 8, 6)

    # Wide lower air intake is a dark recessed shape, with body-coloured bumper above it.
    intake_half = float(FF["lower_intake_half_width"])
    intake_corners = [
        front_point(bvh, -intake_half, 0.455, 0.014),
        front_point(bvh, intake_half, 0.455, 0.014),
        front_point(bvh, intake_half*0.90, 0.535, 0.014),
        front_point(bvh, -intake_half*0.90, 0.535, 0.014),
    ]
    create_quad("FASCIA | Lower air intake", intake_corners, detail_col,
                mats["black"], 0.010, 1, -0.006, 20, 6)
    front_bumper = [front_point(bvh, x, FF["bumper_mid_z"], 0.020)
                    for x in [(-WIDTH*.37)+i*(WIDTH*.74/32) for i in range(33)]]
    front_lip = [front_point(bvh, x, FF["bumper_lower_z"], 0.018)
                 for x in [(-WIDTH*.34)+i*(WIDTH*.68/32) for i in range(33)]]
    curve("FASCIA | Front painted bumper crown", front_bumper,
          detail_col, mats["paint"], 0.014)
    curve("FASCIA | Front lower black lip", front_lip,
          detail_col, mats["black"], 0.010)
    for side in (-1, 1):
        fog = front_point(bvh, side*float(FF["foglamp_x"]), float(FF["foglamp_z"]), 0.020)
        rounded_box("FOG_LAMP | Recess bezel " + str(side), fog,
                    (0.155, 0.022, 0.066), detail_col, mats["black"], 0.024)
        lens = (fog[0], fog[1]-0.012, fog[2])
        rounded_box("FOG_LAMP | Clear lens " + str(side), lens,
                    (0.115, 0.009, 0.038), detail_col, mats["lamp"], 0.014)
    plate_front = front_point(bvh, 0.0, float(FF["plate_z"]), 0.034)
    rounded_box("PLATE | Front registration", plate_front,
                (0.345, 0.018, 0.085), detail_col, mats["plate"], 0.008)

    # Rear fascia and wraparound tail lamps follow the rear body cap.
    rear_bumper = [rear_point(bvh, x, RF["bumper_mid_z"], 0.020)
                   for x in [(-WIDTH*.36)+i*(WIDTH*.72/32) for i in range(33)]]
    rear_lip = [rear_point(bvh, x, RF["bumper_lower_z"], 0.018)
                for x in [(-WIDTH*.34)+i*(WIDTH*.68/32) for i in range(33)]]
    curve("FASCIA | Rear painted bumper crown", rear_bumper,
          detail_col, mats["paint"], 0.014)
    curve("FASCIA | Rear lower dark edge", rear_lip,
          detail_col, mats["black"], 0.009)
    for side in (-1, 1):
        x0, x1 = sorted((side*float(RF["tail_inner_x"]), side*float(RF["tail_outer_x"])))
        tail_corners = [
            rear_point(bvh, x0, RF["tail_bottom_z"], 0.016),
            rear_point(bvh, x1, RF["tail_bottom_z"], 0.016),
            rear_point(bvh, x1, RF["tail_top_z"], 0.016),
            rear_point(bvh, x0, RF["tail_top_z"], 0.016),
        ]
        create_quad("TAIL_LAMP | Pars rear light cluster " + str(side),
                    tail_corners, detail_col, mats["red"], 0.010, 1, 0.007, 14, 8)
        clear_bar = [
            rear_point(bvh, x0+0.025, RF["tail_top_z"]-0.035, 0.030),
            rear_point(bvh, (x0+x1)*0.5, RF["tail_top_z"]-0.035, 0.032),
            rear_point(bvh, x1-0.025, RF["tail_top_z"]-0.035, 0.030),
        ]
        curve("TAIL_LAMP | Clear reverse strip " + str(side),
              clear_bar, detail_col, mats["lamp"], 0.009)
        reflector = rear_point(bvh, side*0.56, 0.475, 0.018)
        rounded_box("REFLECTOR | Rear bumper " + str(side),
                    reflector, (0.16, 0.016, 0.032), detail_col, mats["red"], 0.010)
    rear_plate = rear_point(bvh, 0.0, float(RF["plate_z"]), 0.034)
    rounded_box("PLATE | Rear registration", rear_plate,
                (0.345, 0.018, 0.085), detail_col, mats["plate"], 0.008)
    exhaust = (WIDTH*0.28, Y_REAR+0.045, 0.32)
    cylinder("EXHAUST | Single tail pipe", exhaust, 0.035, 0.11,
             detail_col, mats["alloy"], "Y", 40, 0.003)

    # Door shut lines, flush handles, side mouldings and fuel door.
    for side in (-1, 1):
        y0 = float(SD["door_front_y"])
        yb = float(SD["door_b_y"])
        y1 = float(SD["door_rear_y"])
        z0 = glass_bottom-0.025
        for door_idx, a, b in ((1, y0, yb), (2, yb+0.035, y1)):
            for edge_y, suffix in ((a, "front"), (b, "rear")):
                pts = []
                for z in (z0, 0.70, 0.48, 0.42):
                    # Door edges bend around the stamped wheel openings instead of
                    # drawing a seam through empty wheel-arch space.
                    y_adj = edge_y
                    if z < 0.60 and edge_y < -0.9:
                        y_adj += 0.205
                    elif z < 0.60 and edge_y > 0.9:
                        y_adj -= 0.155
                    pts.append(side_point(bvh, side, y_adj, z, 0.006))
                curve("PANEL_GAP | Door " + str(door_idx) + " " + suffix + " " + str(side),
                      pts, detail_col, mats["black"], float(SD["line_radius"]))
            lower_start = max(a+0.08, FRONT_AXLE+arch_radius+0.025) if door_idx == 1 else a+0.08
            lower_end = min(b-0.08, REAR_AXLE-arch_radius-0.025) if door_idx == 2 else b-0.08
            lower = [side_point(bvh, side, lower_start+(lower_end-lower_start)*t, 0.415, 0.006)
                     for t in (0.0, 0.25, 0.50, 0.75, 1.0)]
            curve("PANEL_GAP | Door " + str(door_idx) + " lower " + str(side),
                  lower, detail_col, mats["black"], float(SD["line_radius"]))
        for index, y in enumerate((float(SD["front_handle_y"]), float(SD["rear_handle_y"]))):
            pos = side_point(bvh, side, y, float(SD["handle_z"]), 0.010)
            rounded_box("HANDLE | Flush " + str(side) + "_" + str(index),
                        pos, (0.018, 0.125, 0.026), detail_col, mats["alloy"], 0.012)
        shoulder = [side_point(bvh, side, y, float(SD["shoulder_line_z"]), 0.006)
                    for y in (-1.17, -0.72, -0.18, 0.38, 0.91, 1.20)]
        curve("BODY_LINE | Side shoulder crease " + str(side),
              shoulder, detail_col, mats["paint"], 0.0045)
        molding = [side_point(bvh, side, y, float(SD["side_molding_z"]), 0.008)
                   for y in (-1.84, -1.15, -0.55, 0.0, 0.55, 1.15, 1.84)]
        curve("TRIM | Black Pars side moulding " + str(side),
              molding, detail_col, mats["black"], float(SD["molding_radius"]))
        rocker = [side_point(bvh, side, y, float(SD["rocker_z"]), 0.010)
                  for y in (-0.96, -0.45, 0.0, 0.48, 0.96)]
        curve("ROCKER | Lower side sill " + str(side),
              rocker, detail_col, mats["black"], float(SD["rocker_radius"]))
        # Mirror stalk and organically rounded mirror shell.
        mirror_base = side_point(bvh, side, y_front_base+0.05, glass_bottom+0.02, 0.008)
        mirror_center = (mirror_base[0]+side*0.105, mirror_base[1]-0.015, mirror_base[2]+0.115)
        curve("MIRROR | Mount " + str(side),
              [mirror_base, (mirror_base[0]+side*0.055, mirror_base[1], mirror_base[2]+0.060),
               mirror_center], detail_col, mats["black"], 0.014)
        ellipsoid("MIRROR | Sculpted housing " + str(side),
                  mirror_center, (0.090, 0.135, 0.065), detail_col, mats["paint"])
        ellipsoid("MIRROR | Reflective glass " + str(side),
                  (mirror_center[0]+side*0.060, mirror_center[1]-0.006, mirror_center[2]),
                  (0.009, 0.100, 0.043), detail_col, mats["glass"])
        if side > 0:
            fuel = side_point(bvh, side, float(SD["fuel_door_y"]), float(SD["fuel_door_z"]), 0.003)
            cylinder("FUEL | Flush painted filler cover", fuel,
                     0.052, 0.004, detail_col, mats["paint"], "X", 48, 0.001)
            ring = side_point(bvh, side, float(SD["fuel_door_y"]), float(SD["fuel_door_z"]), 0.006)
            torus("FUEL | Fine shut line", ring, 0.052, 0.0018, detail_col, mats["black"], "X")

    # Fully parameterized Peugeot Pars cabin and boot.
    IP = IN["palette"]
    cabin_mats = {
        "dash": make_material("Cabin | soft-touch dashboard", IP["dashboard"], 0.0, 0.78),
        "dash_lower": make_material("Cabin | lower dashboard polymer", IP["dashboard_lower"], 0.0, 0.82),
        "wood": make_material("Cabin | dark walnut trim", IP["wood"], 0.12, 0.34),
        "wood_hi": make_material("Cabin | walnut highlight", IP["wood_highlight"], 0.16, 0.30),
        "soft": make_material("Cabin | soft trim", IP["soft_trim"], 0.0, 0.76),
        "upholstery": make_material("Cabin | beige upholstery", IP["upholstery"], 0.0, 0.90),
        "insert": make_material("Cabin | seat woven insert", IP["upholstery_insert"], 0.0, 0.94),
        "stitch": make_material("Cabin | contrast stitching", IP["stitch"], 0.0, 0.88),
        "carpet": make_material("Cabin | deep charcoal carpet", IP["carpet"], 0.0, 0.98),
        "rubber": make_material("Cabin | pedal and floor rubber", IP["rubber"], 0.0, 0.92),
        "metal": make_material("Cabin | satin metal trim", IP["metal"], 0.64, 0.30),
        "display": make_material("Cabin | instrument and radio display", IP["display"], 0.08, 0.22),
        "indicator": make_material("Cabin | indicator lamps", IP["indicator"], 0.15, 0.20),
    }
    FLOOR = IN["floor"]
    DASH = IN["dashboard"]
    CL = IN["instrument_cluster"]
    SW = IN["steering"]
    STACK = IN["center_stack"]
    CON = IN["console"]
    FSEAT = IN["front_seats"]
    RSEAT = IN["rear_seat"]
    DOOR = IN["door_cards"]
    BELT = IN["belts"]
    ROOF = IN["roof_trim"]
    FOOT = IN["footwell"]
    SHELF = IN["parcel_shelf"]
    TRUNK = IN["trunk"]

    # Carpet, floor pan, transmission tunnel and footwell mats.
    rounded_box("INTERIOR | Full cabin carpet and floor pan",
                (0, (float(FLOOR["front_y"])+float(FLOOR["rear_y"]))*0.5, float(FLOOR["z"])),
                (float(FLOOR["width"]), float(FLOOR["length"]), float(FLOOR["thickness"])),
                interior_col, cabin_mats["carpet"], 0.035)
    rounded_box("INTERIOR | Raised transmission tunnel",
                (0, -0.015, float(FLOOR["z"])+float(FLOOR["tunnel_height"])*0.5),
                (float(FLOOR["tunnel_width"]), float(FLOOR["tunnel_length"]),
                 float(FLOOR["tunnel_height"])),
                interior_col, cabin_mats["soft"], 0.065)
    for row_name, mat_y in (("Front", FLOOR["front_mat_y"]), ("Rear", FLOOR["rear_mat_y"])):
        rounded_box("INTERIOR | " + row_name + " carpet mat",
                    (0, float(mat_y), float(FLOOR["z"])+0.043),
                    (float(FLOOR["mat_width"]), float(FLOOR["mat_length"]),
                     float(FLOOR["mat_thickness"])),
                    interior_col, cabin_mats["rubber"], float(FLOOR["mat_edge_radius"]))
        curve("INTERIOR | " + row_name + " mat stitched perimeter",
              [(-FLOOR["mat_width"]*0.46, mat_y-FLOOR["mat_length"]*0.44, FLOOR["z"]+0.052),
               ( FLOOR["mat_width"]*0.46, mat_y-FLOOR["mat_length"]*0.44, FLOOR["z"]+0.052),
               ( FLOOR["mat_width"]*0.46, mat_y+FLOOR["mat_length"]*0.44, FLOOR["z"]+0.052),
               (-FLOOR["mat_width"]*0.46, mat_y+FLOOR["mat_length"]*0.44, FLOOR["z"]+0.052)],
              interior_col, cabin_mats["stitch"], 0.0015, True)

    # Dashboard is a broad, softly crowned instrument panel with an upper pad,
    # lower knee bolster, passenger glovebox, defroster slots and distinct fascia.
    rounded_box("INTERIOR | Dashboard lower carrier",
                (0, float(DASH["center_y"]), float(DASH["lower_z"])+float(DASH["lower_height"])*0.5),
                (float(DASH["width"]), float(DASH["depth"]), float(DASH["lower_height"])),
                interior_col, cabin_mats["dash_lower"], float(DASH["end_radius"]))
    dash_rows = [
        (DASH["center_y"]-DASH["upper_depth"]*0.50, DASH["width"]*0.465,
         DASH["upper_z"]-DASH["side_drop"], DASH["upper_crown"]*0.30),
        (DASH["center_y"]-DASH["upper_depth"]*0.22, DASH["width"]*0.495,
         DASH["upper_z"], DASH["upper_crown"]*0.75),
        (DASH["center_y"]+DASH["upper_depth"]*0.20, DASH["width"]*0.500,
         DASH["upper_z"]+0.008, DASH["upper_crown"]),
        (DASH["center_y"]+DASH["upper_depth"]*0.50, DASH["width"]*0.465,
         DASH["upper_z"]-DASH["side_drop"], DASH["upper_crown"]*0.30),
    ]
    create_grid_surface("INTERIOR | Sculpted dashboard upper skin", dash_rows,
                        interior_col, cabin_mats["dash"], 0.018, 24)
    rounded_box("INTERIOR | Full width dashboard front fascia",
                (0, DASH["center_y"]-DASH["depth"]*0.34, DASH["fascia_z"]),
                (DASH["width"]*0.92, DASH["fascia_depth"], DASH["fascia_height"]),
                interior_col, cabin_mats["dash_lower"], 0.045)

    # Passenger glovebox and airbag cover are separate flush panels with seams.
    rounded_box("INTERIOR | Glovebox door",
                (DASH["glovebox_center_x"], DASH["glovebox_y"], DASH["glovebox_z"]),
                (DASH["glovebox_width"], DASH["glovebox_depth"], DASH["glovebox_height"]),
                interior_col, cabin_mats["dash"], 0.018)
    gx, gy, gz = DASH["glovebox_center_x"], DASH["glovebox_y"]-0.010, DASH["glovebox_z"]
    curve("INTERIOR | Glovebox perimeter seam",
          [(gx-DASH["glovebox_width"]*0.47,gy,gz-DASH["glovebox_height"]*0.42),
           (gx+DASH["glovebox_width"]*0.47,gy,gz-DASH["glovebox_height"]*0.42),
           (gx+DASH["glovebox_width"]*0.47,gy,gz+DASH["glovebox_height"]*0.42),
           (gx-DASH["glovebox_width"]*0.47,gy,gz+DASH["glovebox_height"]*0.42)],
          interior_col, cabin_mats["black"] if "black" in cabin_mats else cabin_mats["soft"],
          float(DASH["glovebox_seam_radius"]), True)
    rounded_box("INTERIOR | Glovebox pull handle",
                (gx, gy-0.009, gz+DASH["glovebox_height"]*0.24),
                (DASH["glovebox_handle_width"], 0.012, 0.010),
                interior_col, cabin_mats["metal"], 0.004)
    curve("INTERIOR | Passenger airbag seam",
          [(DASH["passenger_airbag_x"]-0.19, DASH["center_y"]-0.145, 1.085),
           (DASH["passenger_airbag_x"], DASH["center_y"]-0.158, 1.100),
           (DASH["passenger_airbag_x"]+0.19, DASH["center_y"]-0.145, 1.085)],
          interior_col, cabin_mats["soft"], float(DASH["passenger_airbag_seam_radius"]))
    for side in (-1, 1):
        x0 = side*0.28
        curve("INTERIOR | Windshield demister slot " + str(side),
              [(x0-0.12, DASH["defrost_y"], DASH["defrost_z"]),
               (x0, DASH["defrost_y"]-0.012, DASH["defrost_z"]+0.002),
               (x0+0.12, DASH["defrost_y"], DASH["defrost_z"])],
              interior_col, cabin_mats["soft"], float(DASH["defrost_line_radius"]))

    # Instrument binnacle: two analog dials, sub-gauges, tick graduations,
    # needles and a digital odometer recess.
    rounded_box("INTERIOR | Instrument cluster hood",
                (CL["center_x"], CL["center_y"], CL["center_z"]),
                (CL["hood_width"], CL["hood_depth"], CL["hood_height"]),
                interior_col, cabin_mats["dash"], 0.055)
    dial_y = CL["center_y"]-CL["hood_depth"]*0.54
    for gauge in range(int(CL["gauge_count"])):
        dx = CL["center_x"]+(gauge-(int(CL["gauge_count"])-1)*0.5)*CL["gauge_center_spacing"]
        torus("INTERIOR | Main instrument bezel " + str(gauge),
              (dx,dial_y,CL["center_z"]), CL["gauge_radius"],
              CL["gauge_ring_minor"], interior_col, cabin_mats["metal"], "Y")
        cylinder("INTERIOR | Main gauge face " + str(gauge),
                 (dx,dial_y-0.004,CL["center_z"]), CL["gauge_radius"]*0.91,
                 CL["gauge_face_depth"], interior_col, cabin_mats["display"], "Y", 64, 0.001)
        for tick in range(int(CL["tick_count"])):
            angle = math.radians(-135.0 + tick*270.0/max(1,int(CL["tick_count"])-1))
            p0 = (dx+math.sin(angle)*CL["gauge_radius"]*0.70,
                  dial_y-0.010,
                  CL["center_z"]+math.cos(angle)*CL["gauge_radius"]*0.70)
            p1 = (dx+math.sin(angle)*CL["gauge_radius"]*0.83,
                  dial_y-0.010,
                  CL["center_z"]+math.cos(angle)*CL["gauge_radius"]*0.83)
            curve("INTERIOR | Gauge graduation " + str(gauge) + "_" + str(tick),
                  [p0,p1], interior_col, cabin_mats["stitch"], 0.0018)
        curve("INTERIOR | Gauge needle " + str(gauge),
              [(dx,dial_y-0.014,CL["center_z"]),
               (dx+CL["needle_length"]*0.38,dial_y-0.014,CL["center_z"]+CL["needle_length"]*0.72)],
              interior_col, cabin_mats["indicator"], 0.0028)
        cylinder("INTERIOR | Gauge pivot " + str(gauge),
                 (dx,dial_y-0.017,CL["center_z"]), 0.008, 0.004,
                 interior_col, cabin_mats["metal"], "Y", 24, 0.001)
    odometer_z = CL["center_z"]-CL["gauge_radius"]*0.83
    rounded_box("INTERIOR | Odometer display",
                (CL["center_x"],dial_y-0.012,odometer_z),
                (CL["digital_width"],0.006,CL["digital_height"]),
                interior_col,cabin_mats["display"],0.004)
    for i in range(2):
        sx = CL["center_x"]+(i-0.5)*0.115
        cylinder("INTERIOR | Auxiliary gauge " + str(i),
                 (sx,dial_y-0.009,CL["center_z"]-0.105),
                 CL["small_gauge_radius"],0.005,interior_col,cabin_mats["display"],"Y",32,0.001)

    # Three-spoke steering wheel and steering-column control stalks.
    steering = (float(SW["center_x"]),float(SW["center_y"]),float(SW["center_z"]))
    torus("INTERIOR | Sculpted three-spoke steering rim",
          steering,float(SW["radius"]),float(SW["rim_minor"]),
          interior_col,cabin_mats["soft"],"Y")
    cylinder("INTERIOR | Steering wheel centre hub",steering,
             float(SW["hub_radius"]),float(SW["hub_depth"]),
             interior_col,cabin_mats["soft"],"Y",48,0.005)
    curve("INTERIOR | Steering spoke upper",
          [steering,(steering[0],steering[1]-0.006,steering[2]+SW["radius"]*0.66)],
          interior_col,cabin_mats["metal"],float(SW["spoke_width"])*0.5)
    for side in (-1,1):
        curve("INTERIOR | Steering lower spoke " + str(side),
              [steering,(steering[0]+side*SW["radius"]*0.72,steering[1]-0.006,
                         steering[2]-SW["radius"]*0.34)],
              interior_col,cabin_mats["metal"],float(SW["spoke_width"])*0.5)
        for key in range(int(SW["button_count_per_side"])):
            rounded_box("INTERIOR | Steering wheel button " + str(side) + "_" + str(key),
                        (steering[0]+side*(0.065+key*0.022),steering[1]-0.018,
                         steering[2]-0.020+key*0.018),
                        (SW["button_radius"]*1.7,0.008,SW["button_radius"]*1.4),
                        interior_col,cabin_mats["display"],0.003)
    cylinder("INTERIOR | Steering emblem",
             (steering[0],steering[1]-0.018,steering[2]),0.022,0.008,
             interior_col,cabin_mats["metal"],"Y",32,0.002)
    curve("INTERIOR | Steering column",
          [steering,(steering[0],steering[1]+SW["column_length"]*0.34,
                     steering[2]-SW["column_length"]*0.68)],
          interior_col,cabin_mats["soft"],float(SW["column_radius"]))
    for side in (-1,1):
        curve("INTERIOR | Steering stalk " + str(side),
              [(steering[0]+side*0.11,steering[1]+0.045,steering[2]+0.01),
               (steering[0]+side*0.15,steering[1]+0.12,steering[2]-0.01)],
              interior_col,cabin_mats["black"] if "black" in cabin_mats else cabin_mats["soft"],
              float(SW["stalk_radius"]))

    # Centre stack with wood-effect frame, twin rectangular vents, audio controls,
    # hazard switch, HVAC dials, switch bank and lower storage pocket.
    rounded_box("INTERIOR | Centre stack wood-effect surround",
                (STACK["center_x"],STACK["front_y"],STACK["center_z"]),
                (STACK["width"],STACK["depth"],STACK["height"]),
                interior_col,cabin_mats["wood"],float(STACK["wood_border"]))
    rounded_box("INTERIOR | Centre stack inset black panel",
                (STACK["center_x"],STACK["front_y"]-0.015,STACK["center_z"]),
                (STACK["width"]-STACK["wood_border"]*1.6,0.010,
                 STACK["height"]-STACK["wood_border"]*1.7),
                interior_col,cabin_mats["soft"],0.012)
    for side in (-1,1):
        vx = side*(STACK["vent_width"]+STACK["vent_gap"])*0.5
        rounded_box("INTERIOR | Rectangular air vent frame " + str(side),
                    (vx,STACK["front_y"]-0.026,STACK["upper_vent_z"]),
                    (STACK["vent_width"],STACK["vent_frame_depth"],STACK["vent_height"]),
                    interior_col,cabin_mats["metal"],0.008)
        rounded_box("INTERIOR | Air vent dark recess " + str(side),
                    (vx,STACK["front_y"]-0.035,STACK["upper_vent_z"]),
                    (STACK["vent_width"]*0.91,0.006,STACK["vent_height"]*0.78),
                    interior_col,cabin_mats["display"],0.004)
        for slat in range(int(STACK["vent_slat_count"])):
            z = STACK["upper_vent_z"]-STACK["vent_height"]*0.29+slat*STACK["vent_height"]*0.145
            curve("INTERIOR | Air vent louvre " + str(side) + "_" + str(slat),
                  [(vx-STACK["vent_width"]*0.40,STACK["front_y"]-0.041,z),
                   (vx+STACK["vent_width"]*0.40,STACK["front_y"]-0.041,z)],
                  interior_col,cabin_mats["metal"],float(STACK["vent_slat_radius"]))
    # Hazard switch is highlighted but kept as a small physical button.
    rounded_box("INTERIOR | Hazard switch bezel",
                (0,STACK["front_y"]-0.034,STACK["hazard_z"]),
                (STACK["hazard_width"],0.010,STACK["hazard_height"]),
                interior_col,cabin_mats["soft"],0.006)
    curve("INTERIOR | Hazard triangle",
          [(-0.012,STACK["front_y"]-0.042,STACK["hazard_z"]-0.006),
           (0,STACK["front_y"]-0.042,STACK["hazard_z"]+0.007),
           (0.012,STACK["front_y"]-0.042,STACK["hazard_z"]-0.006),
           (-0.012,STACK["front_y"]-0.042,STACK["hazard_z"]-0.006)],
          interior_col,cabin_mats["indicator"],0.002)
    rounded_box("INTERIOR | Radio chassis",
                (0,STACK["front_y"]-0.031,STACK["radio_z"]),
                (STACK["radio_width"],0.012,STACK["radio_height"]),
                interior_col,cabin_mats["display"],0.006)
    rounded_box("INTERIOR | Radio LCD",
                (0,STACK["front_y"]-0.040,STACK["radio_z"]+0.010),
                (STACK["radio_screen_width"],0.004,STACK["radio_screen_height"]),
                interior_col,cabin_mats["indicator"],0.002)
    for i in range(int(STACK["radio_button_count"])):
        x = -STACK["radio_width"]*0.43+i*(STACK["radio_width"]*0.86/max(1,int(STACK["radio_button_count"])-1))
        cylinder("INTERIOR | Radio key " + str(i),
                 (x,STACK["front_y"]-0.045,STACK["radio_z"]-0.020),
                 0.006,0.006,interior_col,cabin_mats["metal"],"Y",20,0.001)
    for i in range(int(STACK["hvac_knob_count"])):
        x = (i-(int(STACK["hvac_knob_count"])-1)*0.5)*STACK["hvac_knob_spacing"]
        torus("INTERIOR | Climate control bezel " + str(i),
              (x,STACK["front_y"]-0.039,STACK["hvac_z"]),
              STACK["hvac_knob_radius"],0.004,interior_col,cabin_mats["metal"],"Y")
        cylinder("INTERIOR | Climate rotary dial " + str(i),
                 (x,STACK["front_y"]-0.045,STACK["hvac_z"]),
                 STACK["hvac_knob_radius"]*0.73,0.008,
                 interior_col,cabin_mats["soft"],"Y",40,0.001)
        curve("INTERIOR | Climate dial pointer " + str(i),
              [(x,STACK["front_y"]-0.051,STACK["hvac_z"]),
               (x+STACK["hvac_knob_radius"]*0.46,STACK["front_y"]-0.051,
                STACK["hvac_z"]+STACK["hvac_knob_radius"]*0.42)],
              interior_col,cabin_mats["stitch"],0.0018)
    for i in range(int(STACK["hvac_button_count"])):
        x = (i-(int(STACK["hvac_button_count"])-1)*0.5)*0.042
        rounded_box("INTERIOR | Climate function key " + str(i),
                    (x,STACK["front_y"]-0.042,STACK["hvac_z"]-0.065),
                    (0.029,0.007,0.018),interior_col,cabin_mats["display"],0.003)
    rounded_box("INTERIOR | Lower centre storage pocket",
                (0,STACK["front_y"]-0.028,STACK["lower_pocket_z"]),
                (STACK["lower_pocket_width"],0.022,STACK["lower_pocket_height"]),
                interior_col,cabin_mats["display"],0.010)

    # Centre tunnel, manual shifter, gaiter, handbrake, armrest and cupholders.
    console_center_y = (float(CON["front_y"])+float(CON["rear_y"]))*0.5
    console_length = float(CON["rear_y"])-float(CON["front_y"])
    rounded_box("INTERIOR | Centre tunnel console shell",
                (CON["center_x"],console_center_y,CON["top_z"]-CON["height"]*0.52),
                (max(CON["width_front"],CON["width_rear"]),console_length,CON["height"]),
                interior_col,cabin_mats["dash_lower"],0.065)
    rounded_box("INTERIOR | Gearshift gaiter surround",
                (0,CON["gear_y"],CON["gear_base_z"]),
                (CON["gaiter_width"]*1.28,CON["gaiter_length"]*1.12,0.020),
                interior_col,cabin_mats["soft"],0.014)
    rounded_box("INTERIOR | Gearshift leather gaiter",
                (0,CON["gear_y"],CON["gear_base_z"]+0.026),
                (CON["gaiter_width"],CON["gaiter_length"],0.055),
                interior_col,cabin_mats["rubber"],0.014)
    curve("INTERIOR | Gear lever",
          [(0,CON["gear_y"],CON["gear_base_z"]+0.045),
           (0,CON["gear_y"]+0.018,CON["gear_base_z"]+CON["gear_stick_height"])],
          interior_col,cabin_mats["metal"],float(CON["gear_stick_radius"]))
    ellipsoid("INTERIOR | Manual gear knob",
              (0,CON["gear_y"]+0.018,CON["gear_knob_z"]),
              (CON["gear_knob_radius"],CON["gear_knob_radius"]*0.92,
               CON["gear_knob_radius"]),interior_col,cabin_mats["soft"])
    for i in range(int(CON["cupholder_count"])):
        x = (i-(int(CON["cupholder_count"])-1)*0.5)*0.082
        torus("INTERIOR | Cupholder rim " + str(i),
              (x,CON["rear_y"]-0.11,CON["top_z"]+0.006),
              float(CON["cupholder_radius"]),0.004,interior_col,cabin_mats["metal"])
    curve("INTERIOR | Handbrake lever",
          [(0.095,CON["handbrake_y"],CON["top_z"]-0.015),
           (0.095,CON["handbrake_y"]+0.10,CON["top_z"]+CON["handbrake_height"])],
          interior_col,cabin_mats["metal"],0.012)
    rounded_box("INTERIOR | Handbrake grip",
                (0.095,CON["handbrake_y"]+0.105,CON["top_z"]+CON["handbrake_height"]),
                (0.035,0.105,0.030),interior_col,cabin_mats["rubber"],0.014)
    rounded_box("INTERIOR | Front centre armrest",
                (0,CON["armrest_y"],CON["armrest_z"]),
                (CON["armrest_width"],CON["armrest_length"],CON["armrest_height"]),
                interior_col,cabin_mats["upholstery"],0.035)

    # Front bucket seats: bolstered cushions, shaped inserts, backrests, piping,
    # individual headrests, adjustment rails and fine upholstery stitching.
    def upholstery_seat(label, x, y, settings, rear=False):
        width = float(settings["width"] if "width" in settings else settings["insert_width"]*3.2)
        cushion_depth = float(settings["cushion_depth"])
        cushion_z = float(settings["cushion_z"])
        cushion_h = float(settings["cushion_height"])
        back_y = y+float(settings["backrest_y_offset"])
        back_z = float(settings["backrest_z"])
        back_w = width
        back_h = float(settings["backrest_height"])
        back_d = float(settings["backrest_depth"])
        rounded_box("SEAT | " + label + " cushion",
                    (x,y,cushion_z),(width,cushion_depth,cushion_h),
                    interior_col,cabin_mats["upholstery"],0.075)
        rounded_box("SEAT | " + label + " cushion centre insert",
                    (x,y-cushion_depth*0.015,cushion_z+cushion_h*0.52),
                    (min(width*0.76,float(settings["insert_width"])*1.1),
                     min(cushion_depth*0.72,float(settings["insert_depth"])*0.72),
                     float(settings["insert_thickness"])),
                    interior_col,cabin_mats["insert"],0.032)
        for side in (-1,1):
            rounded_box("SEAT | " + label + " cushion bolster " + str(side),
                        (x+side*(width*0.5-float(FSEAT["bolster_width"])*0.5),
                         y-cushion_depth*0.025,cushion_z+cushion_h*0.54),
                        (float(FSEAT["bolster_width"]),cushion_depth*0.78,cushion_h*0.68),
                        interior_col,cabin_mats["upholstery"],0.028)
        rounded_box("SEAT | " + label + " backrest shell",
                    (x,back_y,back_z),(back_w,back_d,back_h),
                    interior_col,cabin_mats["upholstery"],0.085)
        insert_w = min(back_w*0.76,float(settings["insert_width"])*1.20)
        rounded_box("SEAT | " + label + " backrest insert",
                    (x,back_y-back_d*0.53,back_z),
                    (insert_w,0.014,min(back_h*0.80,float(settings["insert_depth"])*1.22)),
                    interior_col,cabin_mats["insert"],0.040)
        for side in (-1,1):
            rounded_box("SEAT | " + label + " backrest bolster " + str(side),
                        (x+side*(back_w*0.5-float(FSEAT["bolster_width"])*0.55),
                         back_y-back_d*0.20,back_z),
                        (float(FSEAT["bolster_width"])*1.05,back_d*0.78,back_h*0.76),
                        interior_col,cabin_mats["upholstery"],0.038)
        for row in range(int(settings["stitch_rows"])):
            z = back_z-back_h*0.30+row*back_h*0.60/max(1,int(settings["stitch_rows"])-1)
            curve("SEAT | " + label + " stitched insert " + str(row),
                  [(x-insert_w*0.40,back_y-back_d*0.55-0.009,z),
                   (x,back_y-back_d*0.55-0.011,z+0.003),
                   (x+insert_w*0.40,back_y-back_d*0.55-0.009,z)],
                  interior_col,cabin_mats["stitch"],float(settings["stitch_radius"]))
        if rear:
            head_count = int(settings["headrest_count"])
            spacing = float(settings["headrest_spacing"])
            for index in range(head_count):
                hx = x+(index-(head_count-1)*0.5)*spacing
                hz = float(settings["headrest_z"])
                for side in (-1,1):
                    cylinder("SEAT | " + label + " headrest post " + str(index) + "_" + str(side),
                             (hx+side*0.035,back_y, hz-0.075),
                             0.006,0.095,interior_col,cabin_mats["metal"],"Z",20,0.001)
                rounded_box("SEAT | " + label + " head restraint " + str(index),
                            (hx,back_y,hz),
                            (float(settings["headrest_width"]),float(settings["headrest_depth"]),
                             float(settings["headrest_height"])),
                            interior_col,cabin_mats["upholstery"],0.045)
        else:
            hz=float(settings["headrest_z"])
            for side in (-1,1):
                cylinder("SEAT | " + label + " headrest post " + str(side),
                         (x+side*0.055,back_y,hz-0.070),
                         float(settings["headrest_post_radius"]),0.105,
                         interior_col,cabin_mats["metal"],"Z",24,0.001)
            rounded_box("SEAT | " + label + " adjustable head restraint",
                        (x,back_y,hz),
                        (float(settings["headrest_width"]),float(settings["headrest_depth"]),
                         float(settings["headrest_height"])),
                        interior_col,cabin_mats["upholstery"],0.045)
        for side in (-1,1):
            rail_x=x+side*width*0.34
            curve("SEAT | " + label + " lower adjustment rail " + str(side),
                  [(rail_x,y-cushion_depth*0.40,cushion_z-0.075),
                   (rail_x,y+cushion_depth*0.40,cushion_z-0.075)],
                  interior_col,cabin_mats["metal"],float(FSEAT["rail_radius"]))
    for side in (-1,1):
        upholstery_seat("Front " + str(side),side*float(FSEAT["center_spacing"])*0.5,
                        float(FSEAT["seat_y"]),FSEAT,False)

    # Rear bench is a single three-place cushion/backrest with three separate
    # head restraints, stitched seating zones and a folding centre armrest.
    rear_x=float(RSEAT["center_x"])
    rear_y=float(RSEAT["center_y"])
    rear_w=float(RSEAT["width"])
    rear_cd=float(RSEAT["cushion_depth"])
    rear_cz=float(RSEAT["cushion_z"])
    rear_ch=float(RSEAT["cushion_height"])
    rear_by=rear_y+float(RSEAT["backrest_y_offset"])
    rear_bz=float(RSEAT["backrest_z"])
    rear_bd=float(RSEAT["backrest_depth"])
    rear_bh=float(RSEAT["backrest_height"])
    rounded_box("SEAT | Rear continuous three-place cushion",
                (rear_x,rear_y,rear_cz),(rear_w,rear_cd,rear_ch),
                interior_col,cabin_mats["upholstery"],0.075)
    rounded_box("SEAT | Rear cushion central woven panel",
                (rear_x,rear_y-rear_cd*0.03,rear_cz+rear_ch*0.52),
                (rear_w*0.78,rear_cd*0.72,0.012),
                interior_col,cabin_mats["insert"],0.035)
    rounded_box("SEAT | Rear continuous backrest shell",
                (rear_x,rear_by,rear_bz),(rear_w,rear_bd,rear_bh),
                interior_col,cabin_mats["upholstery"],0.085)
    for seat_index in range(3):
        sx=(seat_index-1)*float(RSEAT["headrest_spacing"])
        rounded_box("SEAT | Rear seating insert " + str(seat_index),
                    (sx,rear_by-rear_bd*0.54,rear_bz),
                    (float(RSEAT["insert_width"]),0.014,
                     min(rear_bh*0.77,float(RSEAT["insert_depth"])*1.18)),
                    interior_col,cabin_mats["insert"],0.035)
        for row in range(int(RSEAT["stitch_rows"])):
            z=rear_bz-rear_bh*0.28+row*rear_bh*0.56/max(1,int(RSEAT["stitch_rows"])-1)
            curve("SEAT | Rear stitched panel " + str(seat_index) + "_" + str(row),
                  [(sx-RSEAT["insert_width"]*0.40,rear_by-rear_bd*0.55-0.009,z),
                   (sx,rear_by-rear_bd*0.55-0.011,z+0.002),
                   (sx+RSEAT["insert_width"]*0.40,rear_by-rear_bd*0.55-0.009,z)],
                  interior_col,cabin_mats["stitch"],float(RSEAT["stitch_radius"]))
    for index in range(int(RSEAT["headrest_count"])):
        hx=(index-(int(RSEAT["headrest_count"])-1)*0.5)*float(RSEAT["headrest_spacing"])
        for side in (-1,1):
            cylinder("SEAT | Rear headrest support " + str(index) + "_" + str(side),
                     (hx+side*0.035,rear_by,float(RSEAT["headrest_z"])-0.073),
                     0.006,0.095,interior_col,cabin_mats["metal"],"Z",20,0.001)
        rounded_box("SEAT | Rear adjustable head restraint " + str(index),
                    (hx,rear_by,float(RSEAT["headrest_z"])),
                    (float(RSEAT["headrest_width"]),float(RSEAT["headrest_depth"]),
                     float(RSEAT["headrest_height"])),
                    interior_col,cabin_mats["upholstery"],0.045)
    # Centre armrest is a functional-looking fold-down module; the pass-through
    # door is a separately modelled panel representing the armrest/trunk aperture.
    if int(RSEAT["armrest_trunk_access"]):
        rounded_box("INTERIOR | Rear folding armrest",
                    (0,RSEAT["armrest_center_y"],RSEAT["armrest_center_z"]),
                    (RSEAT["armrest_width"],RSEAT["armrest_depth"],RSEAT["armrest_height"]),
                    interior_col,cabin_mats["upholstery"],0.028)
        rounded_box("INTERIOR | Rear armrest trunk pass-through door",
                    (0,RSEAT["armrest_center_y"]+RSEAT["armrest_depth"]*0.56,
                     RSEAT["armrest_center_z"]+0.01),
                    (RSEAT["armrest_width"]*0.76,0.012,RSEAT["armrest_height"]*0.63),
                    interior_col,cabin_mats["soft"],0.014)
        curve("INTERIOR | Rear armrest pass-through latch",
              [(-0.025,RSEAT["armrest_center_y"]+RSEAT["armrest_depth"]*0.58,
                RSEAT["armrest_center_z"]+0.015),
               (0.025,RSEAT["armrest_center_y"]+RSEAT["armrest_depth"]*0.58,
                RSEAT["armrest_center_z"]+0.015)],
              interior_col,cabin_mats["metal"],0.003)

    # Four door cards, each with a soft upper rail, wood-effect insert, armrest,
    # inner release, window controls, speaker grilles and lower storage pocket.
    for side in (-1,1):
        for label, door_y, door_len in (
            ("Front",float(DOOR["front_center_y"]),float(DOOR["front_length"])),
            ("Rear",float(DOOR["rear_center_y"]),float(DOOR["rear_length"]))
        ):
            panel_x=side*float(DOOR["side_inset_offset"])
            rounded_box("DOOR_CARD | " + label + " inner shell " + str(side),
                        (panel_x,door_y,float(DOOR["panel_center_z"])),
                        (float(DOOR["panel_thickness"]),door_len,float(DOOR["panel_height"])),
                        interior_col,cabin_mats["dash_lower"],float(DOOR["panel_bevel"]))
            rounded_box("DOOR_CARD | " + label + " padded upper rail " + str(side),
                        (panel_x-side*0.012,door_y,float(DOOR["panel_top_z"])),
                        (float(DOOR["panel_thickness"])*0.82,door_len*0.96,0.055),
                        interior_col,cabin_mats["upholstery"],0.025)
            curve("DOOR_CARD | " + label + " wood insert " + str(side),
                  [(panel_x-side*0.043,door_y-door_len*0.36,DOOR["wood_trim_z"]),
                   (panel_x-side*0.045,door_y,DOOR["wood_trim_z"]+0.006),
                   (panel_x-side*0.043,door_y+door_len*0.36,DOOR["wood_trim_z"])],
                  interior_col,cabin_mats["wood_hi"],0.012)
            rounded_box("DOOR_CARD | " + label + " armrest " + str(side),
                        (panel_x-side*0.050,door_y,float(DOOR["armrest_z"])),
                        (float(DOOR["armrest_width"]),door_len*0.44,
                         float(DOOR["armrest_height"])),
                        interior_col,cabin_mats["soft"],0.025)
            curve("DOOR_CARD | " + label + " pull handle " + str(side),
                  [(panel_x-side*0.080,door_y-door_len*0.10,DOOR["pull_handle_z"]),
                   (panel_x-side*0.095,door_y+door_len*0.10,DOOR["pull_handle_z"]+0.018)],
                  interior_col,cabin_mats["metal"],0.010)
            rounded_box("DOOR_CARD | " + label + " inner release surround " + str(side),
                        (panel_x-side*0.052,door_y-door_len*0.27,float(DOOR["inner_release_z"])),
                        (0.018,DOOR["inner_release_width"],0.035),
                        interior_col,cabin_mats["wood"],0.009)
            rounded_box("DOOR_CARD | " + label + " inner release lever " + str(side),
                        (panel_x-side*0.065,door_y-door_len*0.27,float(DOOR["inner_release_z"])),
                        (0.010,DOOR["inner_release_width"]*0.62,0.012),
                        interior_col,cabin_mats["metal"],0.004)
            if label=="Front":
                for switch in range(int(DOOR["switch_count_front"])):
                    yy=door_y-door_len*0.20+switch*0.032
                    rounded_box("DOOR_CARD | Power window switch " + str(side) + "_" + str(switch),
                                (panel_x-side*0.080,yy,float(DOOR["switch_panel_z"])),
                                (0.018,float(IN["detail"]["switch_width"]),
                                 float(IN["detail"]["switch_height"])),
                                interior_col,cabin_mats["display"],0.003)
            spk_y=door_y+door_len*0.29
            spk_x=panel_x-side*0.052
            cylinder("DOOR_CARD | Speaker cone " + label + " " + str(side),
                     (spk_x,spk_y,float(DOOR["speaker_center_z"])),
                     float(DOOR["speaker_radius"])*0.83,0.018,
                     interior_col,cabin_mats["soft"],"X",48,0.002)
            for ring_index in range(int(DOOR["speaker_grille_ring_count"])):
                torus("DOOR_CARD | Speaker grille ring " + label + "_" + str(side) + "_" + str(ring_index),
                      (spk_x-side*0.012,spk_y,float(DOOR["speaker_center_z"])),
                      float(DOOR["speaker_radius"])*(0.45+ring_index*0.20),
                      float(DOOR["speaker_grille_radius"]),interior_col,cabin_mats["metal"],"X")
            rounded_box("DOOR_CARD | Lower map pocket " + label + " " + str(side),
                        (panel_x-side*0.045,door_y,float(DOOR["map_pocket_z"])),
                        (0.030,door_len*0.68,float(DOOR["map_pocket_height"])),
                        interior_col,cabin_mats["soft"],0.018)

    # Three-point front/rear restraint straps and buckles.
    for side in (-1,1):
        curve("BELT | Front three-point webbing " + str(side),
              [(side*0.62,BELT["front_upper_y"],BELT["front_anchor_z"]),
               (side*0.55,-0.33,0.98),
               (side*0.43,BELT["front_lower_y"],0.82)],
              interior_col,cabin_mats["soft"],float(BELT["strap_width"])*0.5)
        rounded_box("BELT | Front buckle housing " + str(side),
                    (side*0.27,BELT["front_lower_y"],BELT["buckle_height"]),
                    (BELT["buckle_width"],0.035,0.060),interior_col,cabin_mats["metal"],0.010)
        curve("BELT | Rear three-point webbing " + str(side),
              [(side*0.62,BELT["rear_upper_y"],BELT["rear_anchor_z"]),
               (side*0.54,0.55,0.98),
               (side*0.43,BELT["rear_lower_y"],0.81)],
              interior_col,cabin_mats["soft"],float(BELT["strap_width"])*0.5)
        rounded_box("BELT | Rear buckle housing " + str(side),
                    (side*0.34,BELT["rear_lower_y"],BELT["buckle_height"]),
                    (BELT["buckle_width"],0.035,0.060),interior_col,cabin_mats["metal"],0.010)
    curve("BELT | Rear centre lap belt",
          [(-0.16,BELT["rear_center_lap_y"],0.84),(0,BELT["rear_center_lap_y"]-0.10,0.78),
           (0.16,BELT["rear_center_lap_y"],0.84)],
          interior_col,cabin_mats["soft"],float(BELT["strap_width"])*0.5)

    # Headliner, dual sun visors, rear-view mirror, dome lamp and grab handles.
    headliner_y=ROOF["headliner_length"]*0.5
    create_grid_surface("INTERIOR | Formed roof headliner",
                        [(-headliner_y,ROOF["headliner_width"]*0.5,ROOF["headliner_z"],0.018),
                         (-headliner_y*0.3,ROOF["headliner_width"]*0.5,ROOF["headliner_z"]+0.008,0.028),
                         ( headliner_y*0.3,ROOF["headliner_width"]*0.5,ROOF["headliner_z"]+0.008,0.028),
                         ( headliner_y,ROOF["headliner_width"]*0.5,ROOF["headliner_z"],0.018)],
                        interior_col,cabin_mats["upholstery"],0.012,20)
    for side in (-1,1):
        rounded_box("INTERIOR | Sun visor " + str(side),
                    (side*0.37,ROOF["sunvisor_y"],ROOF["sunvisor_z"]),
                    (ROOF["sunvisor_width"],0.040,ROOF["sunvisor_height"]),
                    interior_col,cabin_mats["upholstery"],0.025)
        for y in (ROOF["grab_handle_y_front"],ROOF["grab_handle_y_rear"]):
            curve("INTERIOR | Roof grab handle " + str(side) + "_" + str(y),
                  [(side*ROOF["headliner_width"]*0.46,y,ROOF["grab_handle_z"]),
                   (side*ROOF["headliner_width"]*0.46,y+ROOF["grab_handle_length"]*0.5,
                    ROOF["grab_handle_z"]+0.035),
                   (side*ROOF["headliner_width"]*0.46,y+ROOF["grab_handle_length"],
                    ROOF["grab_handle_z"])],
                  interior_col,cabin_mats["soft"],0.009)
    rounded_box("INTERIOR | Rear-view mirror stem",
                (0,ROOF["mirror_y"],ROOF["mirror_z"]+0.040),
                (0.018,0.025,0.080),interior_col,cabin_mats["metal"],0.008)
    rounded_box("INTERIOR | Rear-view mirror housing",
                (0,ROOF["mirror_y"]+0.025,ROOF["mirror_z"]),
                (ROOF["mirror_width"],0.032,ROOF["mirror_height"]),
                interior_col,cabin_mats["soft"],0.020)
    rounded_box("INTERIOR | Overhead dome light",
                (0,ROOF["dome_light_y"],ROOF["dome_light_z"]),
                (ROOF["dome_light_width"],ROOF["dome_light_length"],0.022),
                interior_col,cabin_mats["display"],0.012)
    for side in (-1,1):
        curve("INTERIOR | Coat hook " + str(side),
              [(side*0.57,0.55,1.21),(side*0.57,0.55,1.17),(side*0.55,0.57,1.17)],
              interior_col,cabin_mats["metal"],0.004)

    # Rear parcel shelf with two speaker grilles below the backlight.
    rounded_box("INTERIOR | Rear parcel shelf",
                (0,SHELF["center_y"],SHELF["center_z"]),
                (SHELF["width"],SHELF["depth"],SHELF["thickness"]),
                interior_col,cabin_mats["carpet"],0.025)
    for index in range(int(SHELF["speaker_count"])):
        x=(index-(int(SHELF["speaker_count"])-1)*0.5)*0.58
        cylinder("INTERIOR | Parcel shelf speaker " + str(index),
                 (x,SHELF["center_y"],SHELF["center_z"]+SHELF["thickness"]*0.55),
                 SHELF["speaker_radius"],0.010,interior_col,cabin_mats["soft"],"Z",48,0.001)
        torus("INTERIOR | Parcel shelf speaker ring " + str(index),
              (x,SHELF["center_y"],SHELF["center_z"]+SHELF["thickness"]*0.62),
              SHELF["speaker_radius"]*0.88,SHELF["speaker_grille_radius"],
              interior_col,cabin_mats["metal"],"Z")

    # Trunk interior: carpeted load floor, side trim, rear bulkhead and spare wheel.
    rounded_box("TRUNK | Carpeted luggage floor",
                (0,TRUNK["floor_y"],TRUNK["floor_z"]),
                (TRUNK["floor_width"],TRUNK["floor_length"],TRUNK["floor_thickness"]),
                interior_col,cabin_mats["carpet"],0.030)
    for side in (-1,1):
        rounded_box("TRUNK | Side inner liner " + str(side),
                    (side*(TRUNK["floor_width"]*0.5-TRUNK["side_liner_width"]*0.5),
                     TRUNK["floor_y"],TRUNK["floor_z"]+TRUNK["side_liner_height"]*0.5),
                    (TRUNK["side_liner_width"],TRUNK["floor_length"]*0.88,
                     TRUNK["side_liner_height"]),
                    interior_col,cabin_mats["soft"],0.045)
    rounded_box("TRUNK | Rear inner bulkhead",
                (0,TRUNK["rear_panel_y"],TRUNK["rear_panel_z"]),
                (TRUNK["floor_width"]*0.90,TRUNK["trim_thickness"],0.29),
                interior_col,cabin_mats["soft"],0.025)
    torus("TRUNK | Spare wheel tyre",
          (0,TRUNK["spare_wheel_y"],TRUNK["spare_wheel_z"]),
          TRUNK["spare_wheel_radius"],TRUNK["spare_wheel_minor"],
          interior_col,cabin_mats["rubber"],"Z")
    cylinder("TRUNK | Spare wheel centre",
             (0,TRUNK["spare_wheel_y"],TRUNK["spare_wheel_z"]),
             TRUNK["spare_wheel_radius"]*0.42,0.045,
             interior_col,cabin_mats["metal"],"Z",48,0.004)
    rounded_box("TRUNK | Jack and tool storage cover",
                (-TRUNK["floor_width"]*0.30,TRUNK["floor_y"],
                 TRUNK["floor_z"]+TRUNK["floor_thickness"]*0.60),
                (TRUNK["tool_compartment_width"],0.28,0.024),
                interior_col,cabin_mats["soft"],0.018)

    # Three pedals, dead pedal, and small footwell controls.
    for index in range(3):
        px=-0.47+index*float(FOOT["pedal_spacing"])
        rounded_box("INTERIOR | Pedal " + str(index),
                    (px,FOOT["pedal_y"],FOOT["pedal_z"]),
                    (FOOT["pedal_width"],0.018,FOOT["pedal_height"]),
                    interior_col,cabin_mats["rubber"],0.008)
        for groove in range(4):
            curve("INTERIOR | Pedal grip " + str(index) + "_" + str(groove),
                  [(px-FOOT["pedal_width"]*0.38,FOOT["pedal_y"]-0.011,
                    FOOT["pedal_z"]-FOOT["pedal_height"]*0.32+groove*FOOT["pedal_height"]*0.20),
                   (px+FOOT["pedal_width"]*0.38,FOOT["pedal_y"]-0.011,
                    FOOT["pedal_z"]-FOOT["pedal_height"]*0.32+groove*FOOT["pedal_height"]*0.20)],
                  interior_col,cabin_mats["soft"],0.0018)
    rounded_box("INTERIOR | Driver dead pedal",
                (-0.59,FOOT["pedal_y"],FOOT["pedal_z"]),
                (FOOT["dead_pedal_width"],0.020,FOOT["pedal_height"]*1.10),
                interior_col,cabin_mats["rubber"],0.008)

    if BODY_ONLY:
        removed = len(interior_col.objects)
        for obj in list(interior_col.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.collections.remove(interior_col)
        cabin_col.name = "02 | Exterior glazing, roof and structural pillars"
        print("BODY_ONLY_MODE: removed", removed, "interior objects")

    rounded_box("CHASSIS | Central undertray", (0, 0, 0.265),
                (WIDTH*0.68, WHEELBASE*0.90, 0.070), body_col, mats["black"], 0.025)

    cameras = add_studio(scene, studio_col)
    scene["vehicle_generator"] = "Pishtaz Peugeot Pars procedural surface generator"
    scene["vehicle_generator_version"] = GENERATOR_VERSION
    scene["body_only_mode"] = BODY_ONLY
    scene["vehicle_front_axis"] = "-Y"
    scene["vehicle_rear_axis"] = "+Y"
    scene["vehicle_dimensions_m"] = json.dumps({
        "length": L, "width": WIDTH, "height": HEIGHT,
        "wheelbase": WHEELBASE, "front_overhang": D["front_overhang"],
        "rear_overhang": D["rear_overhang"], "front_axle_y": FRONT_AXLE,
        "rear_axle_y": REAR_AXLE
    }, sort_keys=True)
    scene["vehicle_profile"] = P["profile"]

    # Explicit checks catch the earlier front/rear mix-up before saving.
    require(abs((REAR_AXLE-FRONT_AXLE)-float(D["wheelbase"])) < 0.005,
            "Front/rear axle orientation or spacing is incorrect.")
    require(FRONT_AXLE < 0 < REAR_AXLE, "Axles are not ordered front-to-rear.")
    require(abs((FRONT_AXLE-Y_FRONT)-float(D["front_overhang"])) < 0.005,
            "Front overhang does not match the technical drawing.")
    require(abs((Y_REAR-REAR_AXLE)-float(D["rear_overhang"])) < 0.005,
            "Rear overhang does not match the technical drawing.")

    bpy.ops.object.select_all(action="DESELECT")
    for obj in root.all_objects:
        if not obj.get("not_vehicle_geometry"):
            obj.select_set(True)
    bpy.context.view_layer.objects.active = body
    BLEND_OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    vehicle_objects = [o for o in root.all_objects if not o.get("not_vehicle_geometry")]
    print("GENERATOR_VERSION:", GENERATOR_VERSION)
    print("FRONT_AXIS: -Y | FRONT_AXLE_Y:", FRONT_AXLE)
    print("REAR_AXIS: +Y | REAR_AXLE_Y:", REAR_AXLE)
    print("FRONT_OVERHANG_M:", FRONT_AXLE-Y_FRONT)
    print("REAR_OVERHANG_M:", Y_REAR-REAR_AXLE)
    print("VEHICLE_OBJECTS:", len(vehicle_objects))
    print("VEHICLE_MESH_OBJECTS:", sum(o.type == "MESH" for o in vehicle_objects))
    print("SAVED_BLEND:", BLEND_OUT)

    if os.environ.get("PISHTAZ_RENDER_REVIEW", "1") == "1":
        for name, cam in cameras.items():
            scene.camera = cam
            destination = RENDER_OUT if name == "ThreeQuarter" else RENDER_OUT.with_name(
                BLEND_OUT.stem + "_" + name + ".png"
            )
            scene.render.filepath = str(destination)
            bpy.ops.render.render(write_still=True)
            require(destination.is_file() and destination.stat().st_size > 50000,
                    f"Missing or incomplete {name} render.")
            print("SAVED_RENDER_" + name.upper() + ":", destination)
        scene.camera = cameras["ThreeQuarter"]
        scene.render.filepath = str(RENDER_OUT)

    if os.environ.get("PISHTAZ_EXPORT_GLB", "0") == "1":
        bpy.ops.object.select_all(action="DESELECT")
        for obj in vehicle_objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = body
        bpy.ops.export_scene.gltf(
            filepath=str(GLB_OUT), export_format="GLB",
            use_selection=True, export_apply=True,
            export_draco_mesh_compression_enable=False
        )
        require(GLB_OUT.is_file() and GLB_OUT.stat().st_size > 50000,
                "GLB export is missing or unexpectedly small.")
        print("SAVED_GLB:", GLB_OUT)


if __name__ == "__main__":
    build_vehicle()
