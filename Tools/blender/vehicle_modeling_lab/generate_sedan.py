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
GENERATOR_VERSION = "1.3.0"

CFG = {
    "length": 4.498,
    "width": 1.704,
    "height": 1.410,
    "wheelbase": 2.669,
    "track": 1.450,
    "wheel_radius": 0.298,
    "wheel_width": 0.185,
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


def material(name, color, metallic=0.0, roughness=0.4, alpha=1.0):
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
            shader.inputs["Coat Weight"].default_value = 0.12 if metallic > 0.4 else 0.025
        if "Coat Roughness" in shader.inputs:
            shader.inputs["Coat Roughness"].default_value = 0.26
        if "Specular IOR Level" in shader.inputs:
            shader.inputs["Specular IOR Level"].default_value = 0.20
        elif "Specular" in shader.inputs:
            shader.inputs["Specular"].default_value = 0.20
    if alpha < 0.999:
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "BLENDED"
        if hasattr(mat, "show_transparent_back"):
            mat.show_transparent_back = True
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
    uv_layer = mesh.uv_layers.new(name="UVMap")
    side_face_count = (len(sections) - 1) * ring_size
    x_min = min(v[0] for v in verts)
    x_max = max(v[0] for v in verts)
    z_min = min(v[2] for v in verts)
    z_max = max(v[2] for v in verts)
    for poly in mesh.polygons:
        for loop_index in poly.loop_indices:
            vertex_index = mesh.loops[loop_index].vertex_index
            if poly.index < side_face_count:
                ring = vertex_index // ring_size
                cross = vertex_index % ring_size
                uv_layer.data[loop_index].uv = (
                    ring / max(1, len(sections) - 1),
                    cross / ring_size
                )
            else:
                vertex = mesh.vertices[vertex_index].co
                uv_layer.data[loop_index].uv = (
                    (vertex.x - x_min) / max(1e-6, x_max - x_min),
                    (vertex.z - z_min) / max(1e-6, z_max - z_min)
                )
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    set_smooth(mesh)
    if subdivision:
        sub = obj.modifiers.new("Body surface refinement", "SUBSURF")
        sub.subdivision_type = "CATMULL_CLARK"
        sub.levels = subdivision
        sub.render_levels = min(2, subdivision + 1)
    return obj


def body_profile(half_width, z_bottom, z_belt, z_shoulder, z_top,
                 floor_z=0.58, cabin_open=0.0):
    """Build the lower tub; when open, its section returns inward to a low cabin floor.

    This removes the old solid cross-car upper deck that obstructed the side glass and
    hid the seats. The same 25-point perimeter is retained at every loft station so
    the longitudinal skin remains topologically consistent.
    """
    w = half_width
    opening = max(0.0, min(1.0, cabin_open))
    closed_center = [
        (-w * 0.84, z_top - 0.045),
        (-w * 0.62, z_top - 0.018),
        (-w * 0.50, z_top),
        (0.0, z_top + 0.014),
        (w * 0.50, z_top),
        (w * 0.62, z_top - 0.018),
        (w * 0.84, z_top - 0.045),
    ]
    open_center = [
        (-w * 0.84, floor_z + 0.15),
        (-w * 0.72, floor_z + 0.055),
        (-w * 0.50, floor_z + 0.012),
        (0.0, floor_z),
        (w * 0.50, floor_z + 0.012),
        (w * 0.72, floor_z + 0.055),
        (w * 0.84, floor_z + 0.15),
    ]
    center = [
        (
            closed[0] * (1.0 - opening) + opened[0] * opening,
            closed[1] * (1.0 - opening) + opened[1] * opening
        )
        for closed, opened in zip(closed_center, open_center)
    ]
    return [
        (-w * 0.84, z_bottom),
        (-w * 0.94, z_bottom + 0.035),
        (-w * 0.985, z_bottom + 0.13),
        (-w * 1.010, z_bottom + 0.23),
        (-w * 1.035, z_belt * 0.80),
        (-w * 1.050, z_belt),
        (-w * 1.035, z_shoulder - 0.035),
        (-w * 1.010, z_shoulder + 0.010),
        (-w * 0.930, z_shoulder + 0.055),
        *center,
        (w * 0.930, z_shoulder + 0.055),
        (w * 1.010, z_shoulder + 0.010),
        (w * 1.035, z_shoulder - 0.035),
        (w * 1.050, z_belt),
        (w * 1.035, z_belt * 0.80),
        (w * 1.010, z_bottom + 0.23),
        (w * 0.985, z_bottom + 0.13),
        (w * 0.94, z_bottom + 0.035),
        (w * 0.84, z_bottom),
    ]


def densify_sections(sections, subdivisions=4):
    """Add evenly spaced profile rings so longitudinal body transitions stay smooth."""
    if len(sections) < 2:
        return sections
    dense = []
    for index in range(len(sections) - 1):
        a, b = sections[index], sections[index + 1]
        for step in range(subdivisions):
            t = step / subdivisions
            profile = [
                (
                    pa[0] * (1.0 - t) + pb[0] * t,
                    pa[1] * (1.0 - t) + pb[1] * t,
                )
                for pa, pb in zip(a["profile"], b["profile"])
            ]
            dense.append({
                "y": a["y"] * (1.0 - t) + b["y"] * t,
                "profile": profile,
            })
    dense.append(sections[-1])
    return dense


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
    obj.data.name = name + "_Mesh"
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
    obj.data.name = name + "_Mesh"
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
    obj.data.name = name + "_Mesh"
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
    uv_layer = mesh.uv_layers.new(name="UVMap")
    xs = [p[0] for p in points]
    zs = [p[2] for p in points]
    xmin, xmax = min(xs), max(xs)
    zmin, zmax = min(zs), max(zs)
    for loop_index in mesh.polygons[0].loop_indices:
        vertex_index = mesh.loops[loop_index].vertex_index
        co = mesh.vertices[vertex_index].co
        uv_layer.data[loop_index].uv = (
            (co.x - xmin) / max(1e-6, xmax - xmin),
            (co.z - zmin) / max(1e-6, zmax - zmin)
        )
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
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for loop_index in poly.loop_indices:
            vertex_index = mesh.loops[loop_index].vertex_index
            row = vertex_index // (x_steps + 1)
            col = vertex_index % (x_steps + 1)
            uv_layer.data[loop_index].uv = (
                col / x_steps,
                row / max(1, len(rows) - 1)
            )
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Panel return thickness", "SOLIDIFY")
        solid.thickness = thickness
    bevel = obj.modifiers.new("Rounded exterior perimeter", "BEVEL")
    bevel.limit_method = "ANGLE"
    bevel.angle_limit = math.radians(32)
    bevel.width = 0.010
    bevel.segments = 4
    for poly in mesh.polygons:
        poly.use_smooth = True
    return obj


def curved_quad_panel(name, corners, collection, mat, thickness=0.012,
                      bulge_axis=None, bulge=0.0, u_steps=12, v_steps=6):
    """Build a gently crowned panel from [bottom-left, bottom-right, top-right, top-left]."""
    if len(corners) != 4:
        raise ValueError(f"{name}: exactly four corners are required")
    p0, p1, p2, p3 = [Vector(p) for p in corners]
    verts, faces = [], []
    for j in range(v_steps + 1):
        v = j / v_steps
        for i in range(u_steps + 1):
            u = i / u_steps
            point = (p0 * (1-u) * (1-v) + p1 * u * (1-v)
                     + p2 * u * v + p3 * (1-u) * v)
            crown = math.sin(math.pi * u) * math.sin(math.pi * v)
            if bulge_axis is not None:
                point[bulge_axis] += bulge * crown
            verts.append(tuple(point))
    for j in range(v_steps):
        for i in range(u_steps):
            a = j * (u_steps + 1) + i
            b = a + u_steps + 1
            faces.append((a, a+1, b+1, b))
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for loop_index in poly.loop_indices:
            vertex_index = mesh.loops[loop_index].vertex_index
            row = vertex_index // (u_steps + 1)
            col = vertex_index % (u_steps + 1)
            uv_layer.data[loop_index].uv = (col / u_steps, row / v_steps)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if thickness:
        solid = obj.modifiers.new("Glazing thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0.0
    for poly in mesh.polygons:
        poly.use_smooth = True
    return obj


def body_surface_hit(bvh, origin, direction, distance=6.0):
    location, normal, face_index, hit_distance = bvh.ray_cast(
        Vector(origin), Vector(direction).normalized(), distance
    )
    if location is None:
        raise RuntimeError(
            f"Body surface ray missed from {tuple(origin)} in direction {tuple(direction)}."
        )
    return Vector(location), Vector(normal).normalized()


def body_surface_point(bvh, origin, direction, offset=0.004):
    point, normal = body_surface_hit(bvh, origin, direction)
    return tuple(point + normal * offset)


def side_surface_hit(bvh, side, y, z):
    """Return the body-shell hit and its outward normal at a side-view coordinate."""
    return body_surface_hit(
        bvh, (side * 2.0, y, z), (-side, 0.0, 0.0), 4.0
    )


def side_surface_point(bvh, side, y, z, offset=0.004):
    """Return a point offset along the actual surface normal, not a world X guess."""
    point, normal = side_surface_hit(bvh, side, y, z)
    return tuple(point + normal * offset)


def front_surface_point(bvh, x, z, offset=0.006):
    """Sample the front fascia and offset the point toward the vehicle front (-Y)."""
    point, _normal = body_surface_hit(bvh, (x, -3.0, z), (0.0, 1.0, 0.0), 6.0)
    return tuple(point + Vector((0.0, -offset, 0.0)))


def rear_surface_point(bvh, x, z, offset=0.006):
    """Sample the rear fascia and offset the point toward the vehicle rear (+Y)."""
    point, _normal = body_surface_hit(bvh, (x, 3.0, z), (0.0, -1.0, 0.0), 6.0)
    return tuple(point + Vector((0.0, offset, 0.0)))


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


def add_arch_trim(side, axle_y, center_z, radius, bvh, collection, mat):
    points = []
    # The lip tracks the actual outer body surface just beyond the arch cut.
    for i in range(41):
        a = math.pi * i / 40
        y = axle_y + math.cos(a) * radius
        z = center_z + math.sin(a) * radius
        points.append(side_surface_point(bvh, side, y, z, 0.006))
    curve_line("WHEEL_ARCH_TRIM | " + str(side) + "_" + str(axle_y),
               points, collection, mat, 0.008)


def add_wheel_well_liner(side, axle_y, center_z, radius, bvh, collection, mat):
    """A dark inner semi-circular wheel-house wall behind each cut fender."""
    verts, faces = [], []
    for i in range(41):
        a = math.pi * i / 40
        y = axle_y + math.cos(a) * radius
        z = center_z + math.sin(a) * radius
        surface, normal = side_surface_hit(bvh, side, y, z)
        outer = surface - normal * 0.012
        inner = outer - normal * 0.15
        verts.extend((tuple(outer), tuple(inner)))
    for i in range(40):
        a = i * 2
        faces.append((a, a + 1, a + 3, a + 2))
    mesh = bpy.data.meshes.new("WheelWellLiner_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for loop_index in poly.loop_indices:
            vertex_index = mesh.loops[loop_index].vertex_index
            sample = vertex_index // 2
            inner_outer = vertex_index % 2
            uv_layer.data[loop_index].uv = (sample / 40.0, float(inner_outer))
    obj = bpy.data.objects.new(
        "WHEEL_WELL_LINER | " + str(side) + "_" + str(axle_y), mesh
    )
    collection.objects.link(obj)
    for poly in mesh.polygons:
        poly.use_smooth = True
    solid = obj.modifiers.new("Wheel house liner thickness", "SOLIDIFY")
    solid.thickness = 0.004
    return obj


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
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.20
    scene.world = world

    for name, loc, power, size in [
        ("Key", (4.5, -4.5, 6.0), 720, 4.8),
        ("Fill", (-4.0, -1.0, 3.8), 450, 5.0),
        ("Rim", (0.0, 5.0, 5.0), 650, 4.0),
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
    floor_z = body_bottom + 0.27
    belt_z = H * 0.66
    hood_z = H * 0.64
    roof_z = H * 0.965
    roof_front_y, roof_rear_y = -WB * 0.24, WB * 0.24
    cabin_base_front, cabin_base_rear = -WB * 0.43, WB * 0.43
    roof_x = W * 0.345
    window_bottom_z = belt_z * 0.975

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

    paint = material("Paint | deep metallic blue", CFG["body_color"], metallic=0.28, roughness=0.42)
    glass = material("Glass | deep blue tint", (0.028, 0.075, 0.095, 1), metallic=0.0, roughness=0.32, alpha=0.34)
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
    windshield_glass = material("Glass | smoked windshield", (0.025, 0.060, 0.075, 1), metallic=0.0, roughness=0.34, alpha=0.32)
    windshield_shader = windshield_glass.node_tree.nodes.get("Principled BSDF")
    if windshield_shader:
        if "Specular IOR Level" in windshield_shader.inputs:
            windshield_shader.inputs["Specular IOR Level"].default_value = 0.0
        elif "Specular" in windshield_shader.inputs:
            windshield_shader.inputs["Specular"].default_value = 0.0
        if "Transmission Weight" in windshield_shader.inputs:
            windshield_shader.inputs["Transmission Weight"].default_value = 0.16
        elif "Transmission" in windshield_shader.inputs:
            windshield_shader.inputs["Transmission"].default_value = 0.16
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
        (-L * 0.500, 0.86, body_bottom + 0.07, belt_z * 0.77, belt_z * 0.90, hood_z * 0.93, 0.0),
        (-L * 0.465, 0.91, body_bottom + 0.02, belt_z * 0.79, belt_z * 0.94, hood_z * 0.97, 0.0),
        (-L * 0.405, 0.97, body_bottom, belt_z * 0.80, belt_z * 0.97, hood_z * 1.00, 0.0),
        (front_axle - 0.21, 0.985, body_bottom, belt_z * 0.80, belt_z * 0.98, belt_z * 1.005, 0.0),
        (front_axle + 0.08, 0.995, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01, 0.0),
        (-0.78, 0.945, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01, 0.55),
        (-0.65, 0.945, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01, 1.0),
        (0.0, 0.945, body_bottom, belt_z * 0.81, belt_z * 0.99, belt_z * 1.01, 1.0),
        (0.65, 0.935, body_bottom, belt_z * 0.80, belt_z * 0.98, belt_z * 1.00, 1.0),
        (0.78, 0.92, body_bottom + 0.01, belt_z * 0.79, belt_z * 0.96, belt_z * 0.99, 0.55),
        (rear_axle + 0.21, 0.99, body_bottom + 0.01, belt_z * 0.79, belt_z * 0.96, belt_z * 0.99, 0.0),
        (L * 0.405, 0.96, body_bottom + 0.04, belt_z * 0.77, belt_z * 0.92, belt_z * 0.97, 0.0),
        (L * 0.465, 0.90, body_bottom + 0.07, belt_z * 0.75, belt_z * 0.88, belt_z * 0.93, 0.0),
        (L * 0.500, 0.84, body_bottom + 0.11, belt_z * 0.73, belt_z * 0.84, hood_z * 0.89, 0.0),
    ]
    station_data.sort(key=lambda entry: entry[0])
    sections = []
    for y, width_factor, bottom_z, belt, shoulder, top, opening in station_data:
        sections.append({
            "y": y,
            "profile": body_profile(
                W * 0.5 * width_factor, bottom_z, belt, shoulder, top,
                floor_z=floor_z, cabin_open=opening
            )
        })
    sections = densify_sections(sections, subdivisions=4)
    body = loft_mesh("BODY | Sculpted lower outer shell", sections, body_col, paint, 0)
    body["generator"] = GENERATOR_VERSION
    body["design_note"] = "Original metric procedural geometry; no copied reference mesh."

    # Apply subdivision to the continuous loft BEFORE Boolean wheel openings.
    # Subdividing after the Boolean causes pinched/ngon artifacts around the arch.
    if int(CFG["subdivision"]) > 0:
        sub = body.modifiers.new("Continuous outer panel smoothing", "SUBSURF")
        sub.subdivision_type = "CATMULL_CLARK"
        sub.levels = min(2, int(CFG["subdivision"]))
        sub.render_levels = min(2, int(CFG["subdivision"]) + 1)
        bpy.context.view_layer.objects.active = body
        bpy.ops.object.select_all(action="DESELECT")
        body.select_set(True)
        with bpy.context.temp_override(
            object=body, active_object=body,
            selected_objects=[body], selected_editable_objects=[body]
        ):
            bpy.ops.object.modifier_apply(modifier=sub.name)

    # Boolean wheel openings are cut into the smoothed body shell.
    for axle_name, axle_y in (("Front", front_axle), ("Rear", rear_axle)):
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=128, radius=R + 0.045, depth=W * 2.2,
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

    arch_bevel = body.modifiers.new("Soft radiused wheel opening edges", "BEVEL")
    arch_bevel.limit_method = "ANGLE"
    arch_bevel.angle_limit = math.radians(35)
    arch_bevel.width = 0.008
    arch_bevel.segments = 3
    arch_bevel.harden_normals = True
    for poly in body.data.polygons:
        poly.use_smooth = True
    add_weighted_normals(body)
    body["wheel_arches"] = "Boolean cut after smooth body surface, with bevelled arch edge"
    bpy.context.view_layer.update()
    body_depsgraph = bpy.context.evaluated_depsgraph_get()
    body_side_bvh = BVHTree.FromObject(body, body_depsgraph)
    if body_side_bvh is None:
        raise RuntimeError("Could not build a BVH from the evaluated vehicle body.")

    # Hood, roof and trunk remain part of the continuous lofted shell. Duplicate flat
    # skins are deliberately avoided: all body panels share one connected base surface.
    hood_seam = []
    trunk_seam = []
    for i in range(21):
        t = -1.0 + 2.0 * i / 20
        x = t * W * 0.30
        hood_seam.append(body_surface_point(
            body_side_bvh, (x, -1.46 + 0.012*t*t, 2.5), (0, 0, -1), 0.004
        ))
        trunk_seam.append(body_surface_point(
            body_side_bvh, (x, 1.46 - 0.012*t*t, 2.5), (0, 0, -1), 0.004
        ))
    curve_line("PANEL_GAP | Hood rear shut line", hood_seam, detail_col, black, 0.004)
    curve_line("PANEL_GAP | Trunk front shut line", trunk_seam, detail_col, black, 0.004)

    # Open cabin: no solid window-block mesh. Only roof, glass and structural pillars.
    roof_rows = []
    for y, width_factor, z_factor, crown in [
        (roof_front_y - 0.07, 0.82, 0.945, 0.006),
        (roof_front_y - 0.015, 0.91, 0.972, 0.014),
        (roof_front_y + 0.12, 0.985, 0.992, 0.030),
        (-0.25, 1.00, 1.000, 0.046),
        (0.25, 1.00, 1.000, 0.046),
        (roof_rear_y - 0.12, 0.985, 0.992, 0.030),
        (roof_rear_y + 0.015, 0.91, 0.972, 0.014),
        (roof_rear_y + 0.07, 0.82, 0.945, 0.006),
    ]:
        roof_rows.append((y, roof_x * width_factor, roof_z * z_factor, crown))
    grid_surface("ROOF | Crowned roof skin", roof_rows, cabin_col, paint, 0.012)

    for side in (-1, 1):
        # Lower glazing edges, pillars and trim are sampled from the actual evaluated
        # body surface. This avoids guessed X values that make details float.
        front_lower_front = side_surface_point(
            body_side_bvh, side, cabin_base_front, window_bottom_z, 0.003
        )
        front_lower_rear = side_surface_point(
            body_side_bvh, side, -0.015, window_bottom_z, 0.003
        )
        rear_lower_front = side_surface_point(
            body_side_bvh, side, 0.055, window_bottom_z, 0.003
        )
        rear_lower_rear = side_surface_point(
            body_side_bvh, side, cabin_base_rear, window_bottom_z, 0.003
        )
        b_pillar_lower = side_surface_point(
            body_side_bvh, side, 0.020, window_bottom_z, 0.003
        )

        front_points = [
            front_lower_front,
            (side * roof_x * 0.98, roof_front_y, roof_z * 0.985),
            (side * roof_x * 0.99, -0.035, roof_z * 0.995),
            front_lower_rear,
        ]
        rear_points = [
            rear_lower_front,
            (side * roof_x * 0.99, 0.045, roof_z * 0.995),
            (side * roof_x * 0.98, roof_rear_y, roof_z * 0.985),
            rear_lower_rear,
        ]
        curved_quad_panel("GLASS | Front door window " + str(side),
                          [front_points[0], front_points[3], front_points[2], front_points[1]],
                          cabin_col, glass, 0.012, 0, side * 0.018)
        curved_quad_panel("GLASS | Rear door window " + str(side),
                          [rear_points[0], rear_points[3], rear_points[2], rear_points[1]],
                          cabin_col, glass, 0.012, 0, side * 0.018)
        curve_line("WINDOW_GASKET | Front " + str(side),
                   front_points + [front_points[0]], cabin_col, black, 0.004)
        curve_line("WINDOW_GASKET | Rear " + str(side),
                   rear_points + [rear_points[0]], cabin_col, black, 0.004)

        # Structural pillars land directly on the body and roof.
        curve_line("PILLAR | A " + str(side), [
            front_lower_front,
            (side * roof_x * 0.98, roof_front_y, roof_z * 0.985),
        ], cabin_col, paint, 0.011)
        curve_line("PILLAR | B " + str(side), [
            b_pillar_lower,
            (side * roof_x * 0.99, 0.005, roof_z * 0.995),
        ], cabin_col, paint, 0.012)
        curve_line("PILLAR | C " + str(side), [
            rear_lower_rear,
            (side * roof_x * 0.98, roof_rear_y, roof_z * 0.985),
        ], cabin_col, paint, 0.013)
        curve_line("TRIM | Upper window surround " + str(side), [
            (side * roof_x * 0.98, roof_front_y, roof_z * 0.985),
            (side * roof_x * 0.99, 0.005, roof_z * 0.995),
            (side * roof_x * 0.98, roof_rear_y, roof_z * 0.985),
        ], cabin_col, black, 0.007)
        beltline_points = [
            side_surface_point(body_side_bvh, side, y, window_bottom_z + 0.008, 0.004)
            for y in (cabin_base_front, -0.02, 0.55, cabin_base_rear)
        ]
        curve_line("TRIM | Beltline " + str(side), beltline_points,
                   cabin_col, black, 0.009)

    # Front and rear glass are separate fitted surfaces with body-coloured surrounds.
    front_left = side_surface_point(
        body_side_bvh, -1, cabin_base_front - 0.02, window_bottom_z, 0.004
    )
    front_right = side_surface_point(
        body_side_bvh, 1, cabin_base_front - 0.02, window_bottom_z, 0.004
    )
    rear_left = side_surface_point(
        body_side_bvh, -1, cabin_base_rear + 0.02, window_bottom_z, 0.004
    )
    rear_right = side_surface_point(
        body_side_bvh, 1, cabin_base_rear + 0.02, window_bottom_z, 0.004
    )
    front_windshield = [
        front_left,
        front_right,
        (roof_x * 0.96, roof_front_y - 0.025, roof_z * 0.98),
        (-roof_x * 0.96, roof_front_y - 0.025, roof_z * 0.98),
    ]
    rear_windshield = [
        (-roof_x * 0.96, roof_rear_y + 0.025, roof_z * 0.98),
        (roof_x * 0.96, roof_rear_y + 0.025, roof_z * 0.98),
        rear_right,
        rear_left,
    ]
    curved_quad_panel("GLASS | Front windshield", front_windshield,
                      cabin_col, windshield_glass, 0.014, 1, -0.025)
    curved_quad_panel("GLASS | Rear windshield",
                      [rear_windshield[3], rear_windshield[2],
                       rear_windshield[1], rear_windshield[0]],
                      cabin_col, windshield_glass, 0.014, 1, 0.020)
    # Wipers are interpolated on the actual curved windshield quad, avoiding
    # floating bars caused by stale hard-coded positions.
    def windshield_point(u, v):
        p0, p1, p2, p3 = [Vector(p) for p in front_windshield]
        point = (p0 * (1-u) * (1-v) + p1 * u * (1-v)
                 + p2 * u * v + p3 * (1-u) * v)
        point.y -= 0.025 * math.sin(math.pi * u) * math.sin(math.pi * v)
        point.y -= 0.010
        return tuple(point)

    curve_line("WIPER | Front driver", [
        windshield_point(0.10, 0.10),
        windshield_point(0.25, 0.14),
        windshield_point(0.43, 0.17),
    ], detail_col, black, 0.010)
    curve_line("WIPER | Front passenger", [
        windshield_point(0.57, 0.17),
        windshield_point(0.75, 0.14),
        windshield_point(0.90, 0.10),
    ], detail_col, black, 0.010)

    # Wheel assemblies, arch trim and brakes.
    wheel_z = R + 0.035
    for side in (-1, 1):
        for axle_name, axle_y in (("Front", front_axle), ("Rear", rear_axle)):
            add_wheel(side, axle_name, axle_y, TRACK / 2, wheel_z, CFG,
                      wheel_col, rubber, alloy, black, brake_mat)
            add_arch_trim(side, axle_y, wheel_z, R + 0.062,
                          body_side_bvh, detail_col, black)
            add_wheel_well_liner(side, axle_y, wheel_z, R + 0.050,
                                 body_side_bvh, wheel_col, interior_mat)

    # Curved bumper bands follow the tapered ends instead of floating as box blocks.
    front_y = -L * 0.497
    rear_y = L * 0.497
    front_bumper, front_lip, rear_bumper, rear_diffuser = [], [], [], []
    for i in range(17):
        t = -1.0 + 2.0 * i / 16
        x = t * W * 0.315
        wrap = 0.050 * t*t
        front_bumper.append(front_surface_point(
            body_side_bvh, x, 0.535 + 0.018*(1-t*t), 0.024
        ))
        front_lip.append(front_surface_point(
            body_side_bvh, x, 0.425 + 0.010*(1-t*t), 0.018
        ))
        rear_bumper.append(rear_surface_point(
            body_side_bvh, x, 0.535 + 0.016*(1-t*t), 0.022
        ))
        rear_diffuser.append(rear_surface_point(
            body_side_bvh, x, 0.425 + 0.009*(1-t*t), 0.018
        ))
    curve_line("FASCIA | Front painted bumper band", front_bumper, detail_col, paint, 0.018)
    curve_line("FASCIA | Front lower dark lip", front_lip, detail_col, black, 0.010)
    curve_line("FASCIA | Rear painted bumper band", rear_bumper, detail_col, paint, 0.018)
    curve_line("FASCIA | Rear lower diffuser edge", rear_diffuser, detail_col, black, 0.010)
    front_plate_center = front_surface_point(body_side_bvh, 0.0, 0.490, 0.036)
    cube_part("PLATE | Front registration", front_plate_center,
              (0.34, 0.018, 0.082), detail_col, plate_mat, 0.010)
    front_badge_center = front_surface_point(body_side_bvh, 0.0, 0.755, 0.020)
    cylinder_part("BADGE | Front emblem", front_badge_center,
                  0.032, 0.012, detail_col, alloy, "Y", 32)
    # Fascia inserts overlap the front cap slightly so no lamp/grille floats away from the shell.
    grille_x = W * 0.145
    grille_corners = [
        front_surface_point(body_side_bvh, -grille_x, 0.690, 0.012),
        front_surface_point(body_side_bvh,  grille_x, 0.690, 0.012),
        front_surface_point(body_side_bvh,  grille_x, 0.820, 0.012),
        front_surface_point(body_side_bvh, -grille_x, 0.820, 0.012),
    ]
    curved_quad_panel("GRILLE | Sculpted main intake", grille_corners,
                      detail_col, black, 0.018, 1, -0.010)
    for i in range(5):
        z = 0.704 + i * 0.024
        slat_points = [
            front_surface_point(body_side_bvh, -grille_x * 0.91, z, 0.031),
            front_surface_point(body_side_bvh, 0.0, z + 0.004, 0.031),
            front_surface_point(body_side_bvh, grille_x * 0.91, z, 0.031),
        ]
        curve_line("GRILLE | Horizontal fitted slat " + str(i),
                   slat_points, detail_col, alloy, 0.006)
    for side in (-1, 1):
        lamp_inner, lamp_outer = sorted((side * W * 0.22, side * W * 0.415))
        headlamp_corners = [
            front_surface_point(body_side_bvh, lamp_inner, 0.735, 0.010),
            front_surface_point(body_side_bvh, lamp_outer, 0.735, 0.010),
            front_surface_point(body_side_bvh, lamp_outer, 0.835, 0.010),
            front_surface_point(body_side_bvh, lamp_inner, 0.835, 0.010),
        ]
        curved_quad_panel("HEADLAMP | Fitted sculpted lens " + str(side),
                          headlamp_corners, detail_col, lamp, 0.014, 1, -0.012)
        curve_line("HEADLAMP | Fine perimeter gasket " + str(side),
                   headlamp_corners + [headlamp_corners[0]],
                   detail_col, black, 0.0045)
        lamp_bar = [
            front_surface_point(body_side_bvh, lamp_inner + 0.035, 0.795, 0.022),
            front_surface_point(body_side_bvh, (lamp_inner + lamp_outer) * 0.5, 0.800, 0.022),
            front_surface_point(body_side_bvh, lamp_outer - 0.035, 0.795, 0.022),
        ]
        curve_line("HEADLAMP | Horizontal light guide " + str(side),
                   lamp_bar, detail_col, plate_mat, 0.006)
        # Recessed reflector cups sit behind the clear outer lens.
        for projector_index, projector_x in enumerate((
            lamp_inner + (lamp_outer-lamp_inner)*0.30,
            lamp_inner + (lamp_outer-lamp_inner)*0.70
        )):
            reflector_center = front_surface_point(
                body_side_bvh, projector_x, 0.785, 0.006
            )
            cylinder_part(
                "HEADLAMP | Reflector cup " + str(side) + "_" + str(projector_index),
                reflector_center, 0.026, 0.007, detail_col, alloy, "Y", 48
            )
            bulb_center = front_surface_point(
                body_side_bvh, projector_x, 0.785, 0.010
            )
            cylinder_part(
                "HEADLAMP | Projector core " + str(side) + "_" + str(projector_index),
                bulb_center, 0.011, 0.006, detail_col, black, "Y", 32
            )
        indicator_x0 = lamp_inner if side < 0 else lamp_outer - 0.042
        indicator_x1 = lamp_inner + 0.042 if side < 0 else lamp_outer
        indicator_corners = [
            front_surface_point(body_side_bvh, indicator_x0, 0.738, 0.018),
            front_surface_point(body_side_bvh, indicator_x1, 0.738, 0.018),
            front_surface_point(body_side_bvh, indicator_x1, 0.832, 0.018),
            front_surface_point(body_side_bvh, indicator_x0, 0.832, 0.018),
        ]
        curved_quad_panel(
            "HEADLAMP | Amber outer indicator " + str(side),
            indicator_corners, detail_col, amber, 0.008, 1, -0.004
        )
        fog_center = front_surface_point(
            body_side_bvh, side * W * 0.305, 0.555, 0.014
        )
        cube_part("FOG_LAMP | " + str(side),
                  fog_center, (0.105, 0.018, 0.048),
                  detail_col, lamp, 0.018)
        indicator_pos = side_surface_point(body_side_bvh, side, -0.92, 0.875, 0.010)
        cube_part("FENDER_INDICATOR | " + str(side),
                  indicator_pos, (0.018, 0.105, 0.032), detail_col, amber, 0.010)

    rear_plate_center = rear_surface_point(body_side_bvh, 0.0, 0.615, 0.038)
    cube_part("PLATE | Rear registration", rear_plate_center,
              (0.34, 0.018, 0.085), detail_col, plate_mat, 0.010)
    for side in (-1, 1):
        tail_inner, tail_outer = sorted((side * W * 0.15, side * W * 0.38))
        tail_corners = [
            rear_surface_point(body_side_bvh, tail_outer, 0.625, 0.010),
            rear_surface_point(body_side_bvh, tail_inner, 0.625, 0.010),
            rear_surface_point(body_side_bvh, tail_inner, 0.775, 0.010),
            rear_surface_point(body_side_bvh, tail_outer, 0.775, 0.010),
        ]
        curved_quad_panel("TAIL_LAMP | Wraparound fitted lens " + str(side),
                          tail_corners, detail_col, red, 0.014, 1, 0.012)
        tail_strip = [
            rear_surface_point(body_side_bvh, tail_inner + 0.025, 0.748, 0.026),
            rear_surface_point(body_side_bvh, (tail_inner + tail_outer) * 0.5, 0.748, 0.026),
            rear_surface_point(body_side_bvh, tail_outer - 0.025, 0.748, 0.026),
        ]
        curve_line("TAIL_LAMP | Clear upper strip " + str(side), tail_strip,
                   detail_col, lamp, 0.010)
        if side < 0:
            cylinder_part("EXHAUST | Tail pipe",
                          (-W * 0.28, rear_y + 0.055, 0.34),
                          0.040, 0.10, detail_col, alloy, "Y", 32)
        mirror_y = cabin_base_front + 0.02
        mirror_base = side_surface_point(body_side_bvh, side, mirror_y, window_bottom_z + 0.015, 0.006)
        mirror_center = (mirror_base[0] + side * 0.045, mirror_y, window_bottom_z + 0.115)
        mirror_mount = [
            mirror_base,
            (mirror_base[0] + side * 0.025, mirror_y, window_bottom_z + 0.060),
            (mirror_center[0], mirror_y, mirror_center[2] - 0.035),
        ]
        curve_line("MIRROR | Mount arm " + str(side), mirror_mount,
                   detail_col, black, 0.014)
        cube_part("MIRROR | Housing " + str(side),
                  mirror_center, (0.12, 0.14, 0.075), detail_col, paint, 0.042)
        cube_part("MIRROR | Glass " + str(side),
                  (mirror_center[0] + side * 0.062, mirror_y, mirror_center[2]),
                  (0.008, 0.102, 0.050), detail_col, windshield_glass, 0.014)

        # Door seams and lower rocker trim are visible, shallow and deliberately restrained.
        # Door lower corners stop before the swept wheel-arch cutouts.
        for door_idx, y0, y1 in ((1, -0.92, 0.06), (2, 0.14, 0.84)):
            front_seam = [
                side_surface_point(body_side_bvh, side, y0, window_bottom_z - 0.025, 0.006),
                side_surface_point(body_side_bvh, side, y0, 0.66, 0.006),
                side_surface_point(body_side_bvh, side, y0 + 0.04, 0.43, 0.006),
            ]
            lower_seam = [
                side_surface_point(body_side_bvh, side, y0 + 0.04, 0.43, 0.006),
                side_surface_point(body_side_bvh, side, (y0 + y1) * 0.5, 0.415, 0.006),
                side_surface_point(body_side_bvh, side, y1 - 0.04, 0.43, 0.006),
            ]
            rear_seam = [
                side_surface_point(body_side_bvh, side, y1 - 0.04, 0.43, 0.006),
                side_surface_point(body_side_bvh, side, y1, 0.66, 0.006),
                side_surface_point(body_side_bvh, side, y1, window_bottom_z - 0.025, 0.006),
            ]
            curve_line("PANEL_GAP | Door " + str(door_idx) + " front edge " + str(side),
                       front_seam, detail_col, black, 0.0025)
            curve_line("PANEL_GAP | Door " + str(door_idx) + " lower edge " + str(side),
                       lower_seam, detail_col, black, 0.0025)
            curve_line("PANEL_GAP | Door " + str(door_idx) + " rear edge " + str(side),
                       rear_seam, detail_col, black, 0.0025)
        for door_y in (-0.42, 0.57):
            handle_pos = side_surface_point(body_side_bvh, side, door_y, 0.875, 0.008)
            cube_part("HANDLE | " + str(side) + "_" + str(door_y),
                      handle_pos, (0.010, 0.115, 0.022), detail_col, alloy, 0.006)
        shoulder_points = [
            side_surface_point(body_side_bvh, side, y, z, 0.005)
            for y, z in ((-0.98, 0.805), (-0.35, 0.815), (0.45, 0.815), (1.02, 0.800))
        ]
        curve_line("BODY_LINE | Side shoulder " + str(side),
                   shoulder_points, detail_col, paint, 0.006)
        rocker_points = [
            side_surface_point(body_side_bvh, side, y, z, 0.010)
            for y, z in ((-0.88, 0.37), (0.00, 0.35), (0.88, 0.37))
        ]
        curve_line("ROCKER | Side sill " + str(side),
                   rocker_points, detail_col, black, 0.024)
        side_molding = [
            side_surface_point(body_side_bvh, side, y, 0.665, 0.008)
            for y in (-1.12, -0.82, -0.42, 0.00, 0.42, 0.82, 1.12)
        ]
        curve_line("TRIM | Pars continuous black side molding " + str(side),
                   side_molding, detail_col, black, 0.009)
        if side > 0:
            fuel_cap_center = side_surface_point(
                body_side_bvh, side, 1.63, 0.805, 0.002
            )
            cylinder_part("FUEL | Painted flush filler door", fuel_cap_center,
                          0.040, 0.004, detail_col, paint, "X", 48, False)
            ring_center = side_surface_point(
                body_side_bvh, side, 1.63, 0.805, 0.004
            )
            torus_part("FUEL | Fine filler door shut line", ring_center,
                       0.041, 0.0018, detail_col, black, "X")

    # Interior components are placed below the glass line, not hidden inside a solid cabin.
    cube_part("INTERIOR | Floor pan", (0, 0.02, floor_z + 0.025),
              (W * 0.72, WB * 0.90, 0.045), interior_col, interior_mat, 0.018)
    cube_part("INTERIOR | Dashboard", (0, -0.96, 0.99),
              (W * 0.77, 0.22, 0.19), interior_col, interior_mat, 0.055)
    cube_part("INTERIOR | Instrument binnacle", (-W * 0.17, -0.90, 1.105),
              (0.28, 0.13, 0.09), interior_col, black, 0.035)
    cube_part("INTERIOR | Center console", (0, -0.18, floor_z + 0.225),
              (0.22, 0.78, 0.12), interior_col, black, 0.040)

    # Four cushioned seats; each has a separate backrest and base.
    for row_y, row_name in ((-0.48, "Front"), (0.40, "Rear")):
        for side in (-1, 1):
            seat_x = side * W * 0.19
            cube_part("SEAT | " + row_name + " cushion " + str(side),
                      (seat_x, row_y, floor_z + 0.155), (0.43, 0.46, 0.14),
                      interior_col, seat_mat, 0.065)
            cube_part("SEAT | " + row_name + " backrest " + str(side),
                      (seat_x, row_y + (0.17 if row_name == "Front" else 0.14), floor_z + 0.395),
                      (0.43, 0.16, 0.34), interior_col, seat_mat, 0.070)
            cube_part("SEAT | " + row_name + " headrest " + str(side),
                      (seat_x, row_y + 0.23, floor_z + 0.605),
                      (0.21, 0.11, 0.11), interior_col, seat_mat, 0.040)

    # Steering wheel, column and pedals on the left-hand driver side.
    torus_part("INTERIOR | Steering wheel",
               (-W * 0.20, -0.79, floor_z + 0.55), 0.15, 0.018, interior_col, black, "Y")
    cylinder_part("INTERIOR | Steering hub",
                  (-W * 0.20, -0.79, floor_z + 0.55), 0.045, 0.055, interior_col, alloy, "Y", 32)
    curve_line("INTERIOR | Steering column", [
        (-W * 0.20, -0.80, floor_z + 0.55), (-W * 0.20, -0.88, floor_z + 0.40)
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
