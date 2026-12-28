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
GENERATOR_VERSION = "2.0.0"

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
        "ThreeQuarter": ((5.6, -7.0, 3.25), 6.5),
        "Side": ((8.0, 0.0, 2.35), 5.15),
        "Front": ((0.0, -8.5, 2.25), 3.45),
        "RearThreeQuarter": ((-5.7, 7.0, 3.2), 6.5),
    }
    cameras = {}
    for key, (location, scale) in specs.items():
        data = bpy.data.cameras.new("Pishtaz_Pars_" + key + "_Camera")
        data.type = "ORTHO"
        data.ortho_scale = scale
        cam = bpy.data.objects.new("STUDIO_ONLY_Camera_" + key, data)
        studio_col.objects.link(cam)
        cam.location = location
        cam.rotation_euler = (Vector((0, 0, 0.78))-cam.location).to_track_quat("-Z", "Y").to_euler()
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
                               float(M["glass_alpha"])),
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

    # A detailed but lightweight cabin blockout, positioned below the glazing.
    floor_z = float(IN["floor_z"])
    rounded_box("INTERIOR | Floor pan", (0, 0.02, floor_z),
                (WIDTH*0.72, WHEELBASE*0.89, 0.055), interior_col, mats["interior"], 0.018)
    rounded_box("INTERIOR | Dashboard upper", (0, float(IN["dashboard_y"]), 1.025),
                (WIDTH*0.79, 0.19, 0.145), interior_col, mats["interior"], 0.055)
    rounded_box("INTERIOR | Instrument binnacle", (-0.28, float(IN["dashboard_y"])-0.02, 1.13),
                (0.34, 0.15, 0.10), interior_col, mats["black"], 0.035)
    rounded_box("INTERIOR | Centre console", (0, -0.18, floor_z+0.235),
                (0.24, 0.75, 0.12), interior_col, mats["black"], 0.045)
    for row_y, row_name in ((float(IN["front_seat_y"]), "Front"),
                            (float(IN["rear_seat_y"]), "Rear")):
        for side in (-1, 1):
            sx = side*float(IN["seat_center_x"])
            sw = float(IN["seat_width"])
            rounded_box("SEAT | " + row_name + " cushion " + str(side),
                        (sx, row_y, floor_z+0.15), (sw, 0.46, 0.15),
                        interior_col, mats["seat"], 0.065)
            rounded_box("SEAT | " + row_name + " backrest " + str(side),
                        (sx, row_y+0.16, floor_z+0.38), (sw, 0.17, 0.34),
                        interior_col, mats["seat"], 0.070)
            rounded_box("SEAT | " + row_name + " headrest " + str(side),
                        (sx, row_y+0.22, floor_z+0.59), (sw*0.52, 0.12, 0.12),
                        interior_col, mats["seat"], 0.045)
    steering = (float(IN["steering_x"]), float(IN["steering_y"]), floor_z+0.55)
    torus("INTERIOR | Steering wheel", steering, 0.145, 0.017,
          interior_col, mats["black"], "Y")
    cylinder("INTERIOR | Steering hub", steering, 0.042, 0.050,
             interior_col, mats["alloy"], "Y", 40)
    curve("INTERIOR | Steering column",
          [steering, (steering[0], steering[1]-0.08, steering[2]-0.15)],
          interior_col, mats["black"], 0.022)
    rounded_box("CHASSIS | Central undertray", (0, 0, 0.265),
                (WIDTH*0.68, WHEELBASE*0.90, 0.070), body_col, mats["black"], 0.025)

    cameras = add_studio(scene, studio_col)
    scene["vehicle_generator"] = "Pishtaz Peugeot Pars procedural surface generator"
    scene["vehicle_generator_version"] = GENERATOR_VERSION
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
