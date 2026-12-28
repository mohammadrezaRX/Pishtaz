"""Pishtaz Peugeot Pars realistic exterior generator v4.0.

A continuous, smoothly lofted stamped-body shell drives the silhouette.
Front is -Y, rear is +Y, width is X and height is Z. All dimensions are metres.
The model is deliberately surface-led: no cube-built body panels.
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
    str(OUT_DIR / "Pishtaz_Peugeot_Pars_V7.blend")
))
GLB_OUT = BLEND_OUT.with_suffix(".glb")
RENDER_OUT = BLEND_OUT.with_suffix(".png")
PROFILE_PATH = Path(__file__).with_name("sedan_profile.json")
P = json.loads(PROFILE_PATH.read_text(encoding="utf-8"))
D = P["dimensions"]
FF = P["front_fascia"]
RF = P["rear_fascia"]
SD = P["side_details"]
C = P["cabin"]
W = P["wheels"]
M = P["materials"]
R = P["render"]
VERSION = "7.0.0"

L = float(D["length"])
WIDTH = float(D["width"])
HEIGHT = float(D["height"])
Y_FRONT = -L * 0.5
Y_REAR = L * 0.5
FRONT_AXLE = Y_FRONT + float(D["front_overhang"])
REAR_AXLE = Y_REAR - float(D["rear_overhang"])
WHEELBASE = REAR_AXLE - FRONT_AXLE
WHEEL_RADIUS = float(W["radius"])
WHEEL_Z = WHEEL_RADIUS + 0.035
BODY_FLOOR_Z = 0.555
BODY_BOTTOM_Z = 0.292

# Stations follow the actual 405/Pars silhouette: a long bonnet, compact
# rear deck, low beltline and a separate, raised greenhouse.
# Each row: u, width scale, lower edge, belt, shoulder, deck, cabin opening.
# One authoritative source for the measured Peugeot Pars body profile.
# The same profile file also carries axle, cabin, fascia and wheel references.
STATIONS = [
    (
        float(section["u"]),
        float(section["width"]),
        float(section["bottom"]),
        float(section["belt"]),
        float(section["shoulder"]),
        float(section["deck"]),
        float(section["cabin_open"]),
    )
    for section in P["body_surface"]["sections"]
]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate_dimensions():
    for key in ("length", "width", "height", "wheelbase",
                "front_overhang", "rear_overhang"):
        value = float(D[key])
        require(math.isfinite(value) and value > 0, f"Invalid dimension: {key}")
    require(abs(WHEELBASE - float(D["wheelbase"])) < 0.005,
            "Axle spacing disagrees with the declared wheelbase.")
    require(abs((Y_REAR - Y_FRONT) - L) < 1e-8, "Length envelope mismatch.")
    require(abs(HEIGHT - 1.410) < 0.01, "Unexpected Pars roof height.")
    require(abs(WIDTH - 1.704) < 0.01, "Unexpected Pars body width.")
    require(len(STATIONS) >= 20, "Body surface needs dense longitudinal stations.")
    require(STATIONS[0][0] == 0.0 and STATIONS[-1][0] == 1.0,
            "Body stations must span 0..1.")


def make_collection(parent, name):
    col = bpy.data.collections.new(name)
    parent.children.link(col)
    return col


def move_to(obj, collection):
    for old in list(obj.users_collection):
        old.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def material(name, color, metallic=0.0, roughness=0.4, alpha=1.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (color[0], color[1], color[2], alpha)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    if shader:
        shader.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1)
        shader.inputs["Metallic"].default_value = metallic
        shader.inputs["Roughness"].default_value = roughness
        if "Alpha" in shader.inputs:
            shader.inputs["Alpha"].default_value = alpha
        if "Coat Weight" in shader.inputs:
            shader.inputs["Coat Weight"].default_value = 0.26
        if "Coat Roughness" in shader.inputs:
            shader.inputs["Coat Roughness"].default_value = 0.23
        if "Specular IOR Level" in shader.inputs:
            shader.inputs["Specular IOR Level"].default_value = 0.38
    if alpha < 0.999:
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "BLENDED"
        elif hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def smooth_mesh(mesh):
    for polygon in mesh.polygons:
        polygon.use_smooth = True


def make_curve(name, points, collection, mat, radius=0.004, cyclic=False):
    if len(points) < 2:
        return None
    data = bpy.data.curves.new(name + "_Curve", "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 3
    data.bevel_depth = radius
    data.bevel_resolution = 4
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


def ellipsoid(name, location, scale, collection, mat, rotation=None):
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=40, ring_count=24, location=location
    )
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    if rotation is not None:
        obj.rotation_euler = rotation
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    move_to(obj, collection)
    obj.data.materials.append(mat)
    smooth_mesh(obj.data)
    return obj


def cylinder(name, location, radius, depth, collection, mat,
             axis="X", vertices=64):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=location
    )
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
    bevel = obj.modifiers.new("Machined edge radius", "BEVEL")
    bevel.width = 0.003
    bevel.segments = 3
    return obj


def torus(name, location, major, minor, collection, mat, axis="X"):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=80, minor_segments=24, location=location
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


def hermite(a, b, ma, mb, span, t):
    t2, t3 = t * t, t * t * t
    return ((2*t3 - 3*t2 + 1) * a
            + (t3 - 2*t2 + t) * span * ma
            + (-2*t3 + 3*t2) * b
            + (t3 - t2) * span * mb)


def dense_stations():
    us = [row[0] for row in STATIONS]
    result = []
    for i in range(len(STATIONS) - 1):
        a, b = STATIONS[i], STATIONS[i + 1]
        span = b[0] - a[0]
        for step in range(8):
            t = step / 8.0
            values = []
            for k in range(1, len(a)):
                if i == 0:
                    ma = (STATIONS[1][k] - STATIONS[0][k]) / (us[1] - us[0])
                else:
                    ma = (STATIONS[i + 1][k] - STATIONS[i - 1][k]) / (us[i + 1] - us[i - 1])
                if i + 1 == len(STATIONS) - 1:
                    mb = (STATIONS[-1][k] - STATIONS[-2][k]) / (us[-1] - us[-2])
                else:
                    mb = (STATIONS[i + 2][k] - STATIONS[i][k]) / (us[i + 2] - us[i])
                values.append(hermite(a[k], b[k], ma, mb, span, t))
            u = a[0] + span * t
            result.append((u, *values))
    result.append(STATIONS[-1])
    return result


def body_ring(width_scale, bottom, belt, shoulder, deck, opening):
    """Rounded stamped cross-section with a rolled shoulder and crowned panels."""
    half = WIDTH * 0.5 * min(width_scale, 1.0) / 1.020
    left = [
        (-0.76*half, bottom),
        (-0.885*half, bottom + 0.022),
        (-0.972*half, bottom + 0.085),
        (-1.008*half, belt - 0.130),
        (-1.020*half, belt - 0.050),
        (-1.020*half, belt + 0.012),
        (-0.995*half, shoulder + 0.012),
        (-0.945*half, shoulder + 0.040),
        (-0.865*half, shoulder + 0.050),
    ]
    xs = [-.82, -.62, -.41, -.205, 0.0, .205, .41, .62, .82]
    closed = [(x*half, deck + 0.020*(1.0-(x/.82)**2)) for x in xs]
    floor = [
        BODY_FLOOR_Z + z for z in (.105, .064, .030, .008, 0.0,
                                   .008, .030, .064, .105)
    ]
    opened = [(x*half, z) for x, z in zip(xs, floor)]
    opening = max(0.0, min(1.0, opening))
    middle = [
        (closed[i][0], closed[i][1]*(1-opening) + opened[i][1]*opening)
        for i in range(len(xs))
    ]
    right = [
        (0.865*half, shoulder + 0.050),
        (0.945*half, shoulder + 0.040),
        (0.995*half, shoulder + 0.012),
        (1.020*half, belt + 0.012),
        (1.020*half, belt - 0.050),
        (1.008*half, belt - 0.130),
        (0.972*half, bottom + 0.085),
        (0.885*half, bottom + 0.022),
        (0.76*half, bottom),
    ]
    return left + middle + right



def create_body_shell(collection, paint):
    samples = dense_stations()
    sections = []
    for row in samples:
        u, width, bottom, belt, shoulder, deck, opening = row
        y = Y_FRONT + u * L
        sections.append({
            "y": y,
            "profile": body_ring(width, bottom, belt, shoulder, deck, opening)
        })
    ring_count = len(sections[0]["profile"])
    verts, faces = [], []
    for section in sections:
        for x, z in section["profile"]:
            verts.append((x, section["y"], z))
    for j in range(len(sections) - 1):
        base, next_base = j * ring_count, (j + 1) * ring_count
        for k in range(ring_count):
            kn = (k + 1) % ring_count
            faces.append((base+k, base+kn, next_base+kn, next_base+k))
    faces.append(tuple(range(ring_count - 1, -1, -1)))
    last = (len(sections) - 1) * ring_count
    faces.append(tuple(last + k for k in range(ring_count)))
    mesh = bpy.data.meshes.new("Pars_V7_405_Reference_Shell_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(paint)
    mesh.update()
    smooth_mesh(mesh)
    body = bpy.data.objects.new("BODY | Peugeot Pars V7 405-derived formed shell", mesh)
    collection.objects.link(body)
    sub = body.modifiers.new("Stamped sheet-metal surface smoothing", "SUBSURF")
    sub.subdivision_type = "CATMULL_CLARK"
    sub.levels = 1
    sub.render_levels = 2
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    with bpy.context.temp_override(
        object=body, active_object=body,
        selected_objects=[body], selected_editable_objects=[body]
    ):
        bpy.ops.object.modifier_apply(modifier=sub.name)
    body.select_set(False)
    body["surface_method"] = "Dense longitudinal loft + Catmull-Clark"
    body["bonnet_length_m"] = 1.13
    body["boot_lid_length_m"] = 0.79
    return body


def make_patch(name, corners, collection, mat, bulge_axis=None, bulge=0.0,
               u_steps=24, v_steps=14, thickness=0.004):
    p0, p1, p2, p3 = [Vector(p) for p in corners]
    verts, faces = [], []
    for j in range(v_steps + 1):
        v = j / v_steps
        for i in range(u_steps + 1):
            u = i / u_steps
            p = p0*(1-u)*(1-v) + p1*u*(1-v) + p2*u*v + p3*(1-u)*v
            if bulge_axis is not None:
                p[bulge_axis] += bulge * math.sin(math.pi*u) * math.sin(math.pi*v)
            verts.append(tuple(p))
    for j in range(v_steps):
        for i in range(u_steps):
            a = j*(u_steps + 1) + i
            b = a + u_steps + 1
            faces.append((a, a+1, b+1, b))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    smooth_mesh(mesh)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Formed panel / glass thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0.0
    return obj


def roof_surface_point(t, side, lateral):
    """Shared analytic roof edge used by both the mesh and glazing boundaries."""
    t = max(0.0, min(1.0, float(t)))
    lateral = max(-1.0, min(1.0, float(lateral)))
    front = float(C["roof_front_y"])
    rear = float(C["roof_rear_y"])
    half_width = float(C["roof_half_width"])
    y = front + (rear-front)*t
    taper = 0.93 + 0.07*(max(0.0, math.sin(math.pi*t))**0.50)
    base_z = 1.322 + 0.042*math.sin(math.pi*t)
    u = abs(lateral)
    z = base_z + 0.046*(1.0-u*u) - 0.004*(u**4)
    x = float(side)*half_width*taper*lateral
    return (x, y, z)


def create_roof(collection, paint):
    """Rounded, crowned roof skin; the side rails share exact points with glass."""
    rows, across = 41, 48
    verts, faces = [], []
    for j in range(rows):
        t = j/(rows-1)
        for i in range(across+1):
            lateral = -1.0 + 2.0*i/across
            # A slightly tucked end profile follows the 405 greenhouse rather
            # than leaving the broad rectangular roof plate seen in V6.
            verts.append(roof_surface_point(t, 1, lateral))
    for j in range(rows-1):
        for i in range(across):
            a = j*(across+1)+i
            b = a+across+1
            faces.append((a, a+1, b+1, b))
    mesh = bpy.data.meshes.new("Pars_V7_405_Crowned_Roof_Skin")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(paint)
    mesh.update()
    smooth_mesh(mesh)
    roof = bpy.data.objects.new("ROOF | Rounded 405-derived crowned skin", mesh)
    collection.objects.link(roof)
    solid = roof.modifiers.new("Pressed roof inner return", "SOLIDIFY")
    solid.thickness = 0.012
    solid.offset = -0.35
    bevel = roof.modifiers.new("Soft roof perimeter roll", "BEVEL")
    bevel.width = 0.006
    bevel.segments = 4
    sub = roof.modifiers.new("Roof surface fairing", "SUBSURF")
    sub.levels = 1
    sub.render_levels = 2
    return roof


def ray_hit(bvh, origin, direction, distance=7.0):
    location, normal, face, hit_distance = bvh.ray_cast(
        Vector(origin), Vector(direction).normalized(), distance
    )
    if location is None:
        raise RuntimeError("Body surface sample missed.")
    return Vector(location), Vector(normal).normalized()


def top_point(bvh, x, y, offset=0.004):
    p, normal = ray_hit(bvh, (x, y, 3.0), (0, 0, -1))
    return tuple(p + normal*offset)


def side_point(bvh, side, y, z, offset=0.004):
    last_error = None
    offsets = [0.0]
    for step in range(1, 16):
        offsets.extend((-step*0.007, step*0.007))
    for dz in offsets:
        try:
            p, normal = ray_hit(bvh, (side*2.6, y, z+dz), (-side, 0, 0), 5.2)
            return tuple(p + normal*offset)
        except RuntimeError as error:
            last_error = error
    raise RuntimeError(f"Side shell sample failed near y={y:.3f}, z={z:.3f}: {last_error}")


def side_path(bvh, side, samples, z, offset=0.005):
    points = []
    for y in samples:
        try:
            points.append(side_point(bvh, side, y, z, offset))
        except RuntimeError:
            continue
    return points


def front_point(bvh, x, z, offset=0.010):
    p, normal = ray_hit(bvh, (x, Y_FRONT-1.0, z), (0, 1, 0), 7.0)
    return tuple(p + Vector((0, -offset, 0)))


def rear_point(bvh, x, z, offset=0.010):
    p, normal = ray_hit(bvh, (x, Y_REAR+1.0, z), (0, -1, 0), 7.0)
    return tuple(p + Vector((0, offset, 0)))


def add_wheel(side, axle_name, axle_y, track, wheel_col, mats):
    x = side * track * 0.5
    label = axle_name + ("_L" if side < 0 else "_R")
    radius = WHEEL_RADIUS
    width = float(W["width"])
    outer_x = x + side*(width*0.50 + 0.012)
    torus("TYRE | Rounded sidewall " + label, (x, axle_y, WHEEL_Z),
          radius*0.70, radius*0.30, wheel_col, mats["rubber"])
    cylinder("WHEEL | Inner barrel " + label,
             (x, axle_y, WHEEL_Z), radius*0.70, width*0.70,
             wheel_col, mats["dark"], "X")
    cylinder("BRAKE | Ventilated disc " + label,
             (x+side*width*0.20, axle_y, WHEEL_Z),
             radius*0.52, 0.025, wheel_col, mats["brake"], "X")
    cylinder("WHEEL | Alloy face " + label,
             (outer_x, axle_y, WHEEL_Z),
             radius*0.59, 0.035, wheel_col, mats["alloy"], "X")
    torus("WHEEL | Machined rim lip " + label,
          (outer_x+side*0.020, axle_y, WHEEL_Z),
          radius*0.565, 0.009, wheel_col, mats["alloy"])
    face_x = outer_x + side*0.026
    for i in range(10):
        angle = 2*math.pi*i/10
        inner_r = radius*0.13
        outer_r = radius*0.51
        a0 = angle + math.radians(7)
        a1 = angle + math.radians(24)
        points = [
            (face_x, axle_y+math.cos(a0)*inner_r, WHEEL_Z+math.sin(a0)*inner_r),
            (face_x, axle_y+math.cos((a0+a1)*.5)*outer_r*.72,
             WHEEL_Z+math.sin((a0+a1)*.5)*outer_r*.72),
            (face_x, axle_y+math.cos(a1)*outer_r, WHEEL_Z+math.sin(a1)*outer_r),
        ]
        make_curve("WHEEL | Sculpted alloy spoke " + label + "_" + str(i),
                   points, wheel_col, mats["alloy"], 0.012)
    cylinder("WHEEL | Centre cap " + label,
             (face_x+side*0.010, axle_y, WHEEL_Z),
             0.048, 0.025, wheel_col, mats["alloy"], "X", 48)
    for i in range(5):
        angle = 2*math.pi*i/5
        cylinder("WHEEL | Lug " + label + "_" + str(i),
                 (face_x+side*0.020,
                  axle_y+math.cos(angle)*radius*0.285,
                  WHEEL_Z+math.sin(angle)*radius*0.285),
                 0.009, 0.012, wheel_col, mats["dark"], "X", 24)


def add_arch_lip(bvh, side, axle_y, collection, mat):
    radius = WHEEL_RADIUS + float(W["arch_clearance"])
    points = []
    for i in range(49):
        angle = math.pi*i/48
        y = axle_y + math.cos(angle)*radius
        z = WHEEL_Z + math.sin(angle)*radius
        try:
            points.append(side_point(bvh, side, y, z, 0.006))
        except RuntimeError:
            pass
    if len(points) > 18:
        make_curve("WHEEL_ARCH | Rolled fender edge " + str(side) + "_" + str(axle_y),
                   points, collection, mat, 0.006)


def add_side_panels(bvh, side, detail_col, mats):
    # Door shut lines follow the stamped side surface instead of floating as
    # straight box edges. Front and rear doors have intentionally different spans.
    for seam_y, label in ((-1.095, "Front fender / door"),
                          (0.055, "B pillar / door split"),
                          (1.075, "Rear door / quarter")):
        points = []
        for i in range(15):
            z = 0.405 + i*(0.485/14)
            try:
                points.append(side_point(bvh, side, seam_y + 0.008*math.sin(math.pi*i/14),
                                         z, 0.006))
            except RuntimeError:
                continue
        if len(points) > 7:
            make_curve("PANEL_GAP | " + label + " " + str(side),
                       points, detail_col, mats["panel_gap"], 0.0025)
    for y0, y1, name in ((-1.09, 0.045, "Front door lower contour"),
                         (0.065, 1.06, "Rear door lower contour")):
        points = side_path(bvh, side, [y0+(y1-y0)*i/28 for i in range(29)],
                           0.475, 0.006)
        if len(points) > 12:
            make_curve("BODY_LINE | " + name + " " + str(side),
                       points, detail_col, mats["paint"], 0.003)
    # Continuous shoulder crease and lower rubbing strip.
    for z, label, mat, radius in (
        (0.835, "Shoulder character line", mats["paint"], 0.004),
        (0.665, "Protective side moulding", mats["black"], 0.012),
    ):
        points = side_path(bvh, side,
                           [Y_FRONT+0.16+(L-0.32)*i/58 for i in range(59)],
                           z, 0.008)
        if len(points) > 20:
            make_curve("SIDE | " + label + " " + str(side),
                       points, detail_col, mat, radius)
    # Handles are small oval forms aligned with the door length.
    for y in (-0.49, 0.62):
        try:
            p = Vector(side_point(bvh, side, y, 0.875, 0.018))
            ellipsoid("DOOR | Flush oval handle " + str(side) + "_" + str(y),
                      tuple(p), (0.014, 0.062, 0.012), detail_col, mats["black"])
            make_curve("DOOR | Handle recess " + str(side) + "_" + str(y),
                       [tuple(p+Vector((0, -0.052, 0))),
                        tuple(p+Vector((0, 0.052, 0)))],
                       detail_col, mats["alloy"], 0.0015)
        except RuntimeError:
            pass
    # Fuel-filler flap: a subtle rounded outline on the rear quarter.
    fuel = side_path(bvh, side,
                     [1.55+0.17*i/32 for i in range(33)], 0.805, 0.008)
    if len(fuel) > 8:
        make_curve("FUEL | Filler door upper arc " + str(side),
                   fuel, detail_col, mats["panel_gap"], 0.002)


def add_glazing(bvh, cabin_col, detail_col, mats):
    # The 405/Pars greenhouse has two door panes and three structural pillars.
    # All upper pane corners are sampled from the exact roof surface function.
    roof_front = float(C["roof_front_y"])
    roof_rear = float(C["roof_rear_y"])
    roof_half = float(C["roof_half_width"])
    lower_z = float(C["window_bottom_z"])
    y_a = float(C["front_glass_base_y"])
    y_b = float(C["front_door_b_pillar_y"])
    y_c = float(C["rear_glass_base_y"])
    t_b = (y_b-roof_front)/(roof_rear-roof_front)

    for side in (-1, 1):
        lower_a = side_point(bvh, side, y_a, lower_z, 0.008)
        lower_b = side_point(bvh, side, y_b, lower_z, 0.008)
        lower_c = side_point(bvh, side, y_c, lower_z, 0.008)

        upper_a = roof_surface_point(0.0, side, 0.82)
        upper_b = roof_surface_point(t_b, side, 0.995)
        upper_c = roof_surface_point(1.0, side, 0.82)

        front_window = [lower_a, lower_b, upper_b, upper_a]
        rear_window = [lower_b, lower_c, upper_c, upper_b]
        make_patch("GLASS | Front door pane " + str(side),
                   front_window, cabin_col, mats["glass"], 0,
                   side*0.010, 40, 22, 0.006)
        make_patch("GLASS | Rear door pane " + str(side),
                   rear_window, cabin_col, mats["glass"], 0,
                   side*0.010, 40, 22, 0.006)

        for label, pts in (("Front", front_window), ("Rear", rear_window)):
            make_curve("GLASS | " + label + " perimeter seal " + str(side),
                       pts+[pts[0]], cabin_col, mats["black"], 0.0045)

        for label, lower, upper, radius in (
            ("A", lower_a, upper_a, 0.014),
            ("B", lower_b, upper_b, 0.015),
            ("C", lower_c, upper_c, 0.018),
        ):
            make_curve("PILLAR | " + label + " structural pillar " + str(side),
                       [lower, upper], cabin_col, mats["paint"], radius)

        make_curve("TRIM | Upper glass reveal " + str(side),
                   [upper_a, upper_b, upper_c], cabin_col, mats["black"], 0.005)
        make_curve("TRIM | Lower glass reveal " + str(side),
                   [lower_a, lower_b, lower_c], cabin_col, mats["black"], 0.005)

    fl = side_point(bvh, -1, y_a, lower_z, 0.008)
    fr = side_point(bvh, 1, y_a, lower_z, 0.008)
    rl = side_point(bvh, -1, y_c, lower_z, 0.008)
    rr = side_point(bvh, 1, y_c, lower_z, 0.008)
    top_fl = roof_surface_point(0.0, -1, 0.82)
    top_fr = roof_surface_point(0.0, 1, 0.82)
    top_rl = roof_surface_point(1.0, -1, 0.82)
    top_rr = roof_surface_point(1.0, 1, 0.82)

    make_patch("GLASS | Curved front windshield",
               [fl, fr, top_fr, top_fl], cabin_col, mats["glass"],
               1, -float(C["windshield_bulge"]), 44, 26, 0.008)
    make_patch("GLASS | Curved rear backlight",
               [rl, rr, top_rr, top_rl], cabin_col, mats["glass"],
               1, float(C["rear_glass_bulge"]), 44, 26, 0.008)

    for name, pair in (("Windshield", [fl, fr]),
                       ("Backlight", [rl, rr])):
        make_curve("GLASS | " + name + " lower seal",
                   pair, cabin_col, mats["black"], 0.007)
    make_curve("GLASS | Windshield upper seal", [top_fl, top_fr],
               cabin_col, mats["black"], 0.005)
    make_curve("GLASS | Backlight upper seal", [top_rl, top_rr],
               cabin_col, mats["black"], 0.005)

    for side in (-1, 1):
        make_curve("PILLAR | Windshield A-frame " + str(side),
                   [side_point(bvh, side, y_a, lower_z, 0.010),
                    roof_surface_point(0.0, side, 0.82)],
                   cabin_col, mats["paint"], 0.014)
    for index, x in enumerate((-0.30, 0.30)):
        make_curve("WIPER | Front arm " + str(index),
                   [(x*0.72, -1.00, 0.925), (x, -0.93, 0.936),
                    (x*1.35, -0.88, 0.941)],
                   detail_col, mats["black"], 0.005)



def add_bonnet_and_boot_lines(bvh, detail_col, mats):
    # Explicitly unequal panel spans: long bonnet / shorter boot lid.
    hood_front = Y_FRONT + 0.085
    hood_rear = -1.035
    boot_front = 1.350
    boot_rear = Y_REAR - 0.105
    samples = [(-.68 + 1.36*i/40) for i in range(41)]
    for y, label in ((hood_front, "Bonnet front shutline"),
                     (hood_rear, "Bonnet rear shutline"),
                     (boot_front, "Boot lid front shutline"),
                     (boot_rear, "Boot lid rear shutline")):
        points = []
        for x in samples:
            try:
                points.append(top_point(bvh, x, y, 0.005))
            except RuntimeError:
                pass
        if len(points) > 20:
            make_curve("PANEL_GAP | " + label, points,
                       detail_col, mats["panel_gap"], 0.0027)
    for side in (-1, 1):
        points = []
        for i in range(42):
            t = i/41
            y = hood_front + (hood_rear-hood_front)*t
            x = side*(.27 + .055*math.sin(math.pi*t))
            try:
                points.append(top_point(bvh, x, y, 0.004))
            except RuntimeError:
                pass
        if len(points) > 20:
            make_curve("BODY_LINE | Long bonnet power bulge " + str(side),
                       points, detail_col, mats["paint"], 0.0045)
        points = []
        for i in range(25):
            t = i/24
            y = boot_front + (boot_rear-boot_front)*t
            x = side*(.48 - .035*math.sin(math.pi*t))
            try:
                points.append(top_point(bvh, x, y, 0.004))
            except RuntimeError:
                pass
        if len(points) > 12:
            make_curve("BODY_LINE | Boot lid pressed edge " + str(side),
                       points, detail_col, mats["paint"], 0.0035)


def add_front_fascia(bvh, detail_col, mats):
    # Lamps, grille, intake and bumper are projected onto the nose shell.
    half = float(FF["grille_half_width"])
    z0, z1 = float(FF["grille_bottom_z"]), float(FF["grille_top_z"])
    grille = [front_point(bvh, -half, z0, .014),
              front_point(bvh, half, z0, .014),
              front_point(bvh, half, z1, .014),
              front_point(bvh, -half, z1, .014)]
    make_patch("GRILLE | Recessed upper Pars grille", grille,
               detail_col, mats["black"], 1, -.004, 28, 12, .008)
    make_curve("GRILLE | Chrome surround", grille+[grille[0]],
               detail_col, mats["alloy"], .004)
    for i in range(4):
        z = z0+.018+i*.022
        make_curve("GRILLE | Chrome slat " + str(i),
                   [front_point(bvh,-half*.86,z,.023),
                    front_point(bvh,0,z+.002,.025),
                    front_point(bvh,half*.86,z,.023)],
                   detail_col,mats["alloy"],.003)
    emblem=front_point(bvh,0,float(FF["badge_z"]),.026)
    cylinder("BADGE | Peugeot shield",emblem,.041,.012,detail_col,mats["alloy"],"Y",48)

    for side in (-1,1):
        inner=float(FF["headlamp_inner_x"])
        outer=float(FF["headlamp_outer_x"])
        x0,x1=sorted((side*inner,side*outer))
        a,b=float(FF["headlamp_bottom_z"]),float(FF["headlamp_top_z"])
        corners=[front_point(bvh,x0,a,.016),front_point(bvh,x1,a,.016),
                 front_point(bvh,x1,b,.016),front_point(bvh,x0,b,.016)]
        make_curve("HEADLAMP | Gasket "+str(side),corners+[corners[0]],
                   detail_col,mats["black"],.005)
        make_patch("HEADLAMP | Clear formed lens "+str(side),corners,
                   detail_col,mats["lamp"],1,-.005,30,16,.007)
        for j,t in enumerate((.27,.68)):
            xx=x0+(x1-x0)*t
            center=front_point(bvh,xx,(a+b)*.5,.025)
            ellipsoid("HEADLAMP | Reflector "+str(side)+"_"+str(j),
                      center,(.038,.010,.030),detail_col,mats["alloy"])
        ix=x0+.024 if side<0 else x1-.024
        indicator=[front_point(bvh,ix-.014,a+.008,.027),
                   front_point(bvh,ix+.014,a+.008,.027),
                   front_point(bvh,ix+.014,b-.008,.027),
                   front_point(bvh,ix-.014,b-.008,.027)]
        make_patch("HEADLAMP | Amber indicator "+str(side),indicator,
                   detail_col,mats["amber"],1,-.002,10,8,.004)

    iw=float(FF["lower_intake_half_width"])
    intake=[front_point(bvh,-iw,.455,.014),front_point(bvh,iw,.455,.014),
            front_point(bvh,iw*.90,.535,.014),front_point(bvh,-iw*.90,.535,.014)]
    make_patch("FASCIA | Lower black air intake",intake,
               detail_col,mats["black"],1,-.004,30,10,.009)
    for side in (-1,1):
        cx=side*float(FF["foglamp_x"]); z=float(FF["foglamp_z"])
        fog=[front_point(bvh,cx-.060,z-.023,.025),
             front_point(bvh,cx+.060,z-.023,.025),
             front_point(bvh,cx+.060,z+.023,.025),
             front_point(bvh,cx-.060,z+.023,.025)]
        make_curve("FOG | Bezel "+str(side),fog+[fog[0]],
                   detail_col,mats["black"],.004)
        make_patch("FOG | Rectangular lens "+str(side),fog,
                   detail_col,mats["lamp"],1,-.002,14,8,.004)
    bumper=[front_point(bvh,x,float(FF["bumper_mid_z"]),.020)
            for x in [(-WIDTH*.37)+i*(WIDTH*.74/48) for i in range(49)]]
    lower=[front_point(bvh,x,float(FF["bumper_lower_z"]),.018)
           for x in [(-WIDTH*.34)+i*(WIDTH*.68/48) for i in range(49)]]
    make_curve("BUMPER | Integrated painted front line",bumper,
               detail_col,mats["paint"],.016)
    make_curve("BUMPER | Lower black trim",lower,
               detail_col,mats["black"],.008)
    pz=float(FF["plate_z"])
    plate=[front_point(bvh,-.175,pz-.043,.026),front_point(bvh,.175,pz-.043,.026),
           front_point(bvh,.175,pz+.043,.026),front_point(bvh,-.175,pz+.043,.026)]
    make_patch("PLATE | Front recess",plate,detail_col,mats["black"],1,-.002,16,8,.006)



def add_rear_fascia(bvh, detail_col, mats):
    for side in (-1,1):
        x0,x1=sorted((side*float(RF["tail_inner_x"]),side*float(RF["tail_outer_x"])))
        z0,z1=float(RF["tail_bottom_z"]),float(RF["tail_top_z"])
        corners=[rear_point(bvh,x0,z0,.016),rear_point(bvh,x1,z0,.016),
                 rear_point(bvh,x1,z1,.016),rear_point(bvh,x0,z1,.016)]
        make_curve("TAIL | Lamp gasket "+str(side),corners+[corners[0]],
                   detail_col,mats["black"],.005)
        make_patch("TAIL | Red Pars lamp "+str(side),corners,
                   detail_col,mats["red"],1,.006,28,16,.007)
        clear=[rear_point(bvh,x0+.025,z0+.070,.026),
               rear_point(bvh,(x0+x1)*.5,z0+.070,.028),
               rear_point(bvh,x1-.025,z0+.070,.026)]
        make_curve("TAIL | Clear reverse strip "+str(side),clear,
                   detail_col,mats["lamp"],.010)
    pz=float(RF["plate_z"])
    plate=[rear_point(bvh,-.175,pz-.043,.026),rear_point(bvh,.175,pz-.043,.026),
           rear_point(bvh,.175,pz+.043,.026),rear_point(bvh,-.175,pz+.043,.026)]
    make_patch("PLATE | Rear recess",plate,detail_col,mats["black"],1,.002,18,8,.006)
    bumper=[rear_point(bvh,x,float(RF["bumper_mid_z"]),.020)
            for x in [(-WIDTH*.36)+i*(WIDTH*.72/48) for i in range(49)]]
    lower=[rear_point(bvh,x,float(RF["bumper_lower_z"]),.018)
           for x in [(-WIDTH*.34)+i*(WIDTH*.68/48) for i in range(49)]]
    make_curve("BUMPER | Integrated painted rear line",bumper,
               detail_col,mats["paint"],.016)
    make_curve("BUMPER | Lower black rear trim",lower,
               detail_col,mats["black"],.008)
    cylinder("BADGE | Rear medallion",rear_point(bvh,0,.835,.028),
             .032,.010,detail_col,mats["alloy"],"Y",40)



def add_mirrors(detail_col, mats):
    for side in (-1, 1):
        stem = [
            (side*.805, -1.02, .915),
            (side*.865, -1.025, .955),
            (side*.915, -1.02, .972),
        ]
        make_curve("MIRROR | Sculpted mounting stem " + str(side),
                   stem, detail_col, mats["black"], .012)
        ellipsoid("MIRROR | Aerodynamic housing " + str(side),
                  (side*.935, -1.035, .984), (.085, .145, .058),
                  detail_col, mats["paint"],
                  (math.radians(4), 0, math.radians(side*8)))
        ellipsoid("MIRROR | Reflective glass " + str(side),
                  (side*.986, -1.040, .986), (.006, .112, .039),
                  detail_col, mats["glass"])


def add_studio(scene, studio_col):
    floor_mat = material("Studio | graphite matte", (.055, .063, .074), 0, .88)
    bpy.ops.mesh.primitive_plane_add(size=24, location=(0, 0, .012))
    floor = bpy.context.object
    floor.name = "STUDIO_ONLY_Floor"
    floor.data.materials.append(floor_mat)
    move_to(floor, studio_col)
    floor["not_vehicle_geometry"] = True

    world = bpy.data.worlds.new("Pishtaz | neutral automotive studio")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (.32, .35, .39, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = .30
    scene.world = world
    for name, location, energy, size in (
        ("Key", (4.8, -4.5, 6.0), 1250, 4.8),
        ("Fill", (-4.2, -1.0, 3.7), 820, 5.2),
        ("Rim", (.5, 5.0, 5.3), 1450, 4.0),
    ):
        data = bpy.data.lights.new("STUDIO_ONLY_" + name, "AREA")
        data.energy = energy
        data.shape = "DISK"
        data.size = size
        obj = bpy.data.objects.new("STUDIO_ONLY_" + name, data)
        studio_col.objects.link(obj)
        obj.location = location
        obj.rotation_euler = (Vector((0, 0, .78))-obj.location).to_track_quat("-Z", "Y").to_euler()
        obj["not_vehicle_geometry"] = True

    specs = {
        "ThreeQuarter": ((4.8, -8.5, 2.85), 6.2, (0, 0, .80)),
        "Side": ((8.0, 0, 2.35), 5.25, (0, 0, .78)),
        "Front": ((0, -8.5, 2.25), 3.55, (0, 0, .78)),
        "RearThreeQuarter": ((-5.7, 7.0, 3.2), 6.5, (0, 0, .78)),
    }
    cameras = {}
    for key, (location, scale, target) in specs.items():
        data = bpy.data.cameras.new("Pishtaz_Pars_" + key + "_Camera")
        data.type = "ORTHO"
        data.ortho_scale = scale
        camera = bpy.data.objects.new("STUDIO_ONLY_Camera_" + key, data)
        studio_col.objects.link(camera)
        camera.location = location
        camera.rotation_euler = (Vector(target)-camera.location).to_track_quat("-Z", "Y").to_euler()
        camera["not_vehicle_geometry"] = True
        cameras[key] = camera
    return cameras


def build_vehicle():
    validate_dimensions()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except (TypeError, ValueError):
        scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = int(R.get("resolution_x", 1920))
    scene.render.resolution_y = int(R.get("resolution_y", 1080))
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False
    scene.render.image_settings.compression = 18
    scene.view_settings.view_transform = "AgX"
    if hasattr(scene, "eevee") and hasattr(scene.eevee, "taa_render_samples"):
        scene.eevee.taa_render_samples = 80

    root = bpy.data.collections.new("PISHTAZ | Peugeot Pars V7 405 silhouette")
    scene.collection.children.link(root)
    body_col = make_collection(root, "01 | Continuous stamped body shell")
    cabin_col = make_collection(root, "02 | Sculpted roof and glazing")
    wheel_col = make_collection(root, "03 | Wheels, tyres and brakes")
    detail_col = make_collection(root, "04 | Formed panels, optics and trim")
    studio_col = bpy.data.collections.new("STUDIO | Preview only")
    scene.collection.children.link(studio_col)

    mats = {
        "paint": material("Paint | Pars metallic silver", M["body_color_rgba"],
                          float(M["paint_metallic"]), .29),
        "glass": material("Glass | Deep blue smoke", (.018, .041, .052), .12, .18, .92),
        "rubber": material("Tyre | Natural satin rubber", (.009, .011, .014), 0, .84),
        "alloy": material("Wheel | Machined alloy", (.56, .60, .64), .78, .24),
        "black": material("Trim | Black polymer", (.012, .016, .020), .04, .42),
        "dark": material("Wheel | Inner graphite", (.045, .052, .060), .35, .42),
        "lamp": material("Lamp | Clear optical lens", (.82, .89, .94), .25, .12),
        "red": material("Lamp | Ruby red lens", (.62, .012, .022), .12, .18),
        "amber": material("Lamp | Amber indicator", (.98, .28, .012), .04, .20),
        "brake": material("Brake | Dark steel", (.13, .15, .17), .72, .35),
        "panel_gap": material("Panel gap | Graphite", (.010, .013, .016), .02, .58),
        "plate": material("Plate | Satin enamel", (.78, .81, .83), .12, .42),
    }

    body = create_body_shell(body_col, mats["paint"])
    # Real wheel openings are cut into the continuous shell, not represented by
    # black semicircles placed over a flat side panel.
    for axle_name, axle_y in (("Front", FRONT_AXLE), ("Rear", REAR_AXLE)):
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=160, radius=WHEEL_RADIUS + float(W["arch_clearance"]),
            depth=WIDTH*2.2, location=(0, axle_y, WHEEL_Z)
        )
        cutter = bpy.context.object
        cutter.name = "TEMP_WheelArchCutter_" + axle_name
        cutter.rotation_euler[1] = math.radians(90)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        boolean = body.modifiers.new("Stamped wheel opening " + axle_name, "BOOLEAN")
        boolean.operation = "DIFFERENCE"
        boolean.solver = "EXACT"
        boolean.object = cutter
        bpy.context.view_layer.objects.active = body
        with bpy.context.temp_override(
            object=body, active_object=body,
            selected_objects=[body], selected_editable_objects=[body]
        ):
            bpy.ops.object.modifier_apply(modifier=boolean.name)
        bpy.data.objects.remove(cutter, do_unlink=True)
    bevel = body.modifiers.new("Fine rolled arch edges", "BEVEL")
    bevel.limit_method = "ANGLE"
    bevel.angle_limit = math.radians(42)
    bevel.width = .006
    bevel.segments = 3
    smooth_mesh(body.data)
    body["generator_version"] = VERSION
    body["overall_dimensions_m"] = json.dumps({
        "length": L, "width": WIDTH, "height": HEIGHT, "wheelbase": WHEELBASE,
        "front_overhang": D["front_overhang"], "rear_overhang": D["rear_overhang"]
    }, sort_keys=True)

    bpy.context.view_layer.update()
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    require(bvh is not None, "Could not build body surface lookup.")

    create_roof(cabin_col, mats["paint"])
    add_glazing(bvh, cabin_col, detail_col, mats)
    add_bonnet_and_boot_lines(bvh, detail_col, mats)
    for side in (-1, 1):
        add_side_panels(bvh, side, detail_col, mats)
        add_arch_lip(bvh, side, FRONT_AXLE, detail_col, mats["paint"])
        add_arch_lip(bvh, side, REAR_AXLE, detail_col, mats["paint"])
        add_wheel(side, "Front", FRONT_AXLE, float(W["front_track"]), wheel_col, mats)
        add_wheel(side, "Rear", REAR_AXLE, float(W["rear_track"]), wheel_col, mats)
    add_front_fascia(bvh, detail_col, mats)
    add_rear_fascia(bvh, detail_col, mats)
    add_mirrors(detail_col, mats)

    # A continuous, gently curved sill finish follows the lower side profile.
    for side in (-1, 1):
        sill = side_path(bvh, side,
                         [Y_FRONT+.22+(L-.44)*i/64 for i in range(65)],
                         .365, .010)
        if len(sill) > 25:
            make_curve("SILL | Formed lower rocker edge " + str(side),
                       sill, detail_col, mats["black"], .014)

    cameras = add_studio(scene, studio_col)
    scene["vehicle_generator"] = "Pishtaz Peugeot Pars 405 silhouette geometry generator"
    scene["vehicle_generator_version"] = VERSION
    scene["vehicle_generator_version"] = VERSION
    scene["vehicle_front_axis"] = "-Y"
    scene["vehicle_rear_axis"] = "+Y"
    scene["body_surface_method"] = "405-derived silhouette stations, aligned roof and two-door-pane greenhouse geometry"
    scene["bonnet_length_m"] = 1.13
    scene["boot_lid_length_m"] = .79
    scene["vehicle_profile"] = "Peugeot Pars / 405-derived saloon"
    scene["v7_geometry_rules"] = "405-derived measured side silhouette; greenhouse relocated to traced A/B/C stations; roof and glazing share analytic edge coordinates; body deck crown lifted at bonnet and boot"
    scene["v7_reference_basis"] = "Peugeot Pars dimensions drawing, three orthographic views; side silhouette follows 405-derived Pars greenhouse and overhang proportions"
    scene["v7_acceptance"] = "Visual silhouette review required; a passing mesh check is not visual acceptance"

    # Longitudinal dimensional checks against the Pars owner's manual.
    require(abs((REAR_AXLE-FRONT_AXLE)-float(D["wheelbase"])) < .005,
            "Front and rear axle spacing is incorrect.")
    require(FRONT_AXLE < 0 < REAR_AXLE, "Axle order must be front-to-rear.")
    require(abs((FRONT_AXLE-Y_FRONT)-float(D["front_overhang"])) < .005,
            "Front overhang mismatch.")
    require(abs((Y_REAR-REAR_AXLE)-float(D["rear_overhang"])) < .005,
            "Rear overhang mismatch.")
    require(scene["bonnet_length_m"] > scene["boot_lid_length_m"]*1.35,
            "Bonnet and boot panel proportions have collapsed.")

    bpy.ops.object.select_all(action="DESELECT")
    vehicle_objects = [obj for obj in root.all_objects if not obj.get("not_vehicle_geometry")]
    for obj in vehicle_objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = body
    BLEND_OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    print("GENERATOR_VERSION:", VERSION)
    print("BODY_OBJECTS:", len(vehicle_objects))
    print("BODY_VERTICES:", len(body.data.vertices))
    print("SAVED_BLEND:", BLEND_OUT)

    if os.environ.get("PISHTAZ_RENDER_REVIEW", "1") == "1":
        for name, camera in cameras.items():
            scene.camera = camera
            destination = (RENDER_OUT if name == "ThreeQuarter" else
                           RENDER_OUT.with_name(BLEND_OUT.stem + "_" + name + ".png"))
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
