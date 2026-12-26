"""High-detail Peugeot Pars (Sal) exterior and cabin blockout for Pishtaz.
Blender 4.x / bpy. Dimensions follow the IKCO Peugeot Pars product manual.
Interactive mode builds only into the current scene; final exports require --final-export.
"""
import bpy
import bmesh
import math
import os
import json
import argparse
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "output")
ROOT = "PEUGEOT_PARS_BASE"

# Official product-manual dimensions (metres).
LENGTH = 4.498
WIDTH = 1.704
HEIGHT = 1.410
WHEELBASE = 2.669
FRONT_OVERHANG = 0.911
REAR_OVERHANG = 0.918
FRONT_TRACK = 1.450
REAR_TRACK = 1.443

# Front is +X. The official overhangs give slightly different axle positions.
FRONT_AXLE_X = LENGTH * 0.5 - FRONT_OVERHANG       # +1.338 m
REAR_AXLE_X = -LENGTH * 0.5 + REAR_OVERHANG       # -1.331 m
FRONT_WHEEL_Y = FRONT_TRACK * 0.5
REAR_WHEEL_Y = REAR_TRACK * 0.5

# IKCO product manual: standard 185/65 R15 tyre, 15-inch rim.
TIRE_WIDTH = 0.185
TIRE_OUTER_RADIUS = (0.381 + 2.0 * 0.12025) * 0.5
WHEEL_CENTER_Z = TIRE_OUTER_RADIUS
ARCH_RADIUS = 0.355
GROUND_Z = 0.0

BODY_STATIONS = [
    (-2.249, 0.7085, .785), (-2.225, 0.7297, .800), (-2.175, 0.7499, .817),
    (-2.100, 0.7692, .839), (-2.000, 0.7846, .864), (-1.850, 0.7991, .888),
    (-1.650, 0.8097, .906), (-1.400, 0.8155, .922), (-1.100, 0.8193, .933),
    (-.700, 0.8212, .938), (-.250, 0.8212, .940), (.250, 0.8212, .940),
    (.700, 0.8193, .938), (1.050, 0.8155, .930), (1.350, 0.8097, .916),
    (1.600, 0.8049, .900), (1.820, 0.7943, .879), (1.980, 0.7808, .854),
    (2.100, 0.7653, .824), (2.175, 0.7470, .798), (2.225, 0.7277, .778),
    (2.249, 0.7085, .760)
]

def material(name, color, metallic=0.0, roughness=.42,
             coat=0.0, coat_roughness=.2, transmission=0.0, emission=None, emission_strength=0.0):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    m.diffuse_color = (*color, 1.0)
    m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    if p:
        inputs = p.inputs
        def set_value(candidates, value):
            for key in candidates:
                if key in inputs:
                    inputs[key].default_value = value
                    return
        set_value(("Base Color",), (*color, 1.0))
        set_value(("Metallic",), metallic)
        set_value(("Roughness",), roughness)
        set_value(("Coat Weight", "Clearcoat"), coat)
        set_value(("Coat Roughness", "Clearcoat Roughness"), coat_roughness)
        set_value(("Transmission Weight", "Transmission"), transmission)
        if emission is not None:
            set_value(("Emission Color", "Emission"), (*emission, 1.0))
            set_value(("Emission Strength",), emission_strength)
        set_value(("IOR",), 1.46)
    return m
def add_microtexture(mat, scale, strength, distance):
    # Very restrained PBR micro-roughness: clearcoat/orange-peel on paint,
    # fine grain on rubber and fabric. Mark the material to avoid duplicate nodes.
    if mat.get("PISHTAZ_MICROTEXTURE", False):
        return
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    shader = nodes.get("Principled BSDF")
    if shader is None:
        return
    texcoord = nodes.new("ShaderNodeTexCoord")
    texcoord.label = "Generated coordinates for surface grain"
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 2.0
    noise.inputs["Roughness"].default_value = .62
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = distance
    links.new(texcoord.outputs["Generated"], noise.inputs["Vector"])
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    mat["PISHTAZ_MICROTEXTURE"] = True


def materials():
    mats = {
        "paint": material("Pars | OEM solid glacier white basecoat", (.90, .905, .91), .065, .205, .54, .16),
        "paint_dark": material("Pars | white paint edge shadow", (.77, .785, .79), .045, .235, .34, .18),
        "glass": material("Pars | green smoke safety glazing", (.012, .030, .034), .12, .13, .22, .10, .16),
        "glass_edge": material("Pars | black glass ceramic frit", (.004, .006, .007), .02, .38),
        "rubber": material("Pars | tyre sidewall rubber", (.030, .034, .037), .0, .82),
        "rubber_detail": material("Pars | tread and raised rubber", (.072, .078, .082), .0, .72),
        "black": material("Pars | satin black exterior polymer", (.012, .015, .016), .02, .48),
        "black_gloss": material("Pars | piano black grille", (.018, .022, .024), .16, .22, .18, .2),
        "chrome": material("Pars | polished bright chrome", (.82, .85, .87), .78, .22),
        "alloy": material("Pars | machined silver alloy", (.68, .71, .74), .68, .28),
        "alloy_dark": material("Pars | dark alloy recess", (.105, .115, .125), .58, .36),
        "lamp": material("Pars | frosted lamp inner optic", (.67, .78, .83), .08, .12, .28, .08, .32),
        "lamp_glass": material("Pars | clear moulded lamp outer cover", (.72, .84, .91), .0, .045, .48, .07, .94),
        "reflector": material("Pars | faceted aluminium reflector", (.82, .85, .86), .94, .13),
        "red": material("Pars | ruby red tail-lamp lens", (.42, .008, .016), .12, .16, .28, .12, .10),
        "red_dark": material("Pars | deep red lamp section", (.17, .004, .008), .10, .19),
        "amber": material("Pars | amber indicator lens", (.95, .19, .008), .08, .18, .20, .12),
        "white_lamp": material("Pars | frosted reverse lens", (.76, .82, .82), .08, .18, .16, .15),
        "plate_blue": material("Pars | registration plate blue field", (.018, .11, .38), .18, .24),
        "interior": material("Pars | textured charcoal dashboard", (.032, .038, .040), .02, .62),
        "seat": material("Pars | graphite fabric upholstery", (.075, .082, .084), .0, .84),
        "seat_insert": material("Pars | seat fabric insert", (.12, .13, .13), .0, .86),
        "carpet": material("Pars | deep charcoal carpet", (.018, .021, .023), .0, .92),
        "engine": material("Pars | cast aluminium engine", (.16, .18, .19), .55, .42),
        "engine_black": material("Pars | engine polymer", (.018, .023, .025), .02, .54),
        "glass_lamp": material("Pars | cool instrument illumination", (.10, .30, .40), .20, .28,
                               emission=(.06, .20, .28), emission_strength=.18)
    }
    add_microtexture(mats["paint"], 320.0, .018, .0012)
    add_microtexture(mats["rubber"], 165.0, .14, .006)
    add_microtexture(mats["seat"], 85.0, .12, .004)
    add_microtexture(mats["black"], 210.0, .055, .002)
    cover = mats["lamp_glass"]
    cover.diffuse_color = (.72, .84, .91, .30)
    shader = cover.node_tree.nodes.get("Principled BSDF")
    if shader and "Alpha" in shader.inputs:
        shader.inputs["Alpha"].default_value = .30
    if hasattr(cover, "surface_render_method"):
        try:
            cover.surface_render_method = "DITHERED"
        except Exception:
            pass
    if hasattr(cover, "blend_method"):
        try:
            cover.blend_method = "BLEND"
        except Exception:
            pass
    if hasattr(cover, "use_screen_refraction"):
        try:
            cover.use_screen_refraction = True
        except Exception:
            pass
    return mats
def link_to_root(obj):
    root = bpy.data.objects.get(ROOT)
    if root and obj != root:
        obj.parent = root
    return obj

def mesh_object(name, vertices, faces, mat, smooth=True, solidify=0.0):
    data = bpy.data.meshes.new(name + "_Mesh")
    data.from_pydata(vertices, [], faces)
    data.validate()
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    if mat:
        obj.data.materials.append(mat)
    if smooth:
        for poly in data.polygons:
            poly.use_smooth = True
    if solidify:
        mod = obj.modifiers.new("Manufactured panel thickness", "SOLIDIFY")
        mod.thickness = solidify
    return link_to_root(obj)

def curved_quad_surface(name, corners, mat, nx=24, ny=12,
                        thickness=.006, crown=.004, normal_sign=1):
    """Dense Coons-like quad patch for curved automotive safety glazing."""
    p00,p10,p11,p01=[Vector(point) for point in corners]
    normal=(p10-p00).cross(p01-p00)
    if normal.length < 1e-8:
        normal=Vector((1,0,0))
    else:
        normal.normalize()
    normal *= normal_sign
    verts=[]
    for j in range(ny+1):
        v=j/ny
        for i in range(nx+1):
            u=i/nx
            point=(p00*((1-u)*(1-v)) + p10*(u*(1-v)) +
                   p11*(u*v) + p01*((1-u)*v))
            point += normal*(crown*math.sin(math.pi*u)*math.sin(math.pi*v))
            verts.append(tuple(point))
    faces=[]
    stride=nx+1
    for j in range(ny):
        for i in range(nx):
            a=j*stride+i
            face=(a,a+1,a+stride+1,a+stride)
            # Keep the front-face normal pointed outward. The same sign also
            # selects the glazing crown direction for side and rear glass.
            faces.append(tuple(reversed(face)) if normal_sign < 0 else face)
    obj=mesh_object(name,verts,faces,mat,smooth=True,solidify=thickness)
    obj["surface_profile"]="curved glazed panel, subdivided 24 x 12"
    return obj


def cube(name, location, dimensions, mat, bevel=.015, rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.rotation_euler = rotation
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("Pressed and softened edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    return link_to_root(obj)


def rounded_panel_x(name, x, center_y, center_z, width, height, depth, mat,
                    front_sign=1, corner=.035, crown=.006):
    """Rounded, subtly convex panel on a front/rear X-facing plane."""
    radius = min(corner, width * .22, height * .35)
    outline = []
    corners = [
        (center_y + width * .5 - radius, center_z - height * .5 + radius, -90, 0),
        (center_y + width * .5 - radius, center_z + height * .5 - radius, 0, 90),
        (center_y - width * .5 + radius, center_z + height * .5 - radius, 90, 180),
        (center_y - width * .5 + radius, center_z - height * .5 + radius, 180, 270)
    ]
    for cy, cz, a0, a1 in corners:
        for i in range(7):
            a = math.radians(a0 + (a1 - a0) * i / 6)
            outline.append((cy + radius * math.cos(a), cz + radius * math.sin(a)))
    count = len(outline)
    xf = x + front_sign * depth * .5
    xb = x - front_sign * depth * .5
    verts = []
    for y, z in outline:
        u = (y - center_y) / max(width * .5, 1e-6)
        v = (z - center_z) / max(height * .5, 1e-6)
        bulge = crown * max(0.0, 1.0 - u * u) * max(0.0, 1.0 - v * v)
        verts.append((xf + front_sign * bulge, y, z))
    center_index = len(verts)
    verts.append((xf + front_sign * crown, center_y, center_z))
    back_start = len(verts)
    verts.extend((xb, y, z) for y, z in outline)
    faces = []
    for i in range(count):
        j = (i + 1) % count
        front_face = (i, j, center_index)
        faces.append(front_face if front_sign > 0 else tuple(reversed(front_face)))
        faces.append((back_start + j, back_start + i, j, i))
    faces.append(tuple(range(back_start, back_start + count)) if front_sign < 0
                 else tuple(reversed(range(back_start, back_start + count))))
    obj = mesh_object(name, verts, faces, mat, smooth=False)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()
    bevel = obj.modifiers.new("Micro-rounded lens and panel edge", "BEVEL")
    bevel.width = min(.004, depth * .18)
    bevel.segments = 2
    return obj


def profiled_panel_x(name, x, center_y, center_z, width, height, depth,
                      mat, outline, front_sign=1, crown=.006):
    """Custom swept/trapezoidal pressed panel or lamp lens on an X-facing surface."""
    count = len(outline)
    xf = x + front_sign * depth * .5
    xb = x - front_sign * depth * .5
    verts = []
    for u, v in outline:
        bulge = crown * max(0.0, 1.0-u*u) * max(0.0, 1.0-v*v)
        verts.append((xf + front_sign*bulge,
                      center_y + u*width*.5,
                      center_z + v*height*.5))
    front_center = len(verts)
    verts.append((xf + front_sign*crown, center_y, center_z))
    back_start = len(verts)
    for u,v in outline:
        verts.append((xb, center_y+u*width*.5, center_z+v*height*.5))
    faces=[]
    for i in range(count):
        j=(i+1)%count
        face=(i,j,front_center)
        faces.append(face if front_sign>0 else tuple(reversed(face)))
        faces.append((back_start+j,back_start+i,j,i))
    faces.append(tuple(reversed(range(back_start,back_start+count))) if front_sign>0
                 else tuple(range(back_start,back_start+count)))
    obj=mesh_object(name,verts,faces,mat,smooth=False)
    bm=bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()
    bevel=obj.modifiers.new("Swept lens edge micro radius","BEVEL")
    bevel.width=min(.0035,depth*.16)
    bevel.segments=3
    obj["profile"]="asymmetric swept Pars fascia geometry"
    return obj


def curved_strip_x(name, x, y0, y1, z, thickness, mat, front_sign=1):
    """Narrow trim strip following a shallow transverse crown."""
    points = []
    for i in range(31):
        t = i / 30
        y = y0 + (y1 - y0) * t
        zz = z + .006 * (1.0 - (2.0 * t - 1.0) ** 2)
        points.append((x + front_sign * .006, y, zz))
    return curve(name, points, thickness, mat)



def build_curved_end_skin(name, center_x, front_sign, z_levels, half_widths, mat, crown=.034):
    """High-density curved front/rear closure following the body's end section."""
    ny = 45
    verts = []
    for z, half_width in zip(z_levels, half_widths):
        for j in range(ny):
            u = -1.0 + 2.0 * j / (ny - 1)
            y = half_width * u
            # The end face is crowned in the middle and rolls back toward both corners.
            x_bulge = crown * (1.0 - u * u)
            vertical_roll = .004 * math.cos((z - z_levels[0]) /
                                             max(z_levels[-1] - z_levels[0], 1e-6) * math.pi)
            verts.append((center_x + front_sign * (x_bulge + vertical_roll), y, z))
    faces = []
    for iz in range(len(z_levels) - 1):
        for iy in range(ny - 1):
            a = iz * ny + iy
            b = a + 1
            d = a + ny
            cc = d + 1
            face = (a, b, cc, d)
            faces.append(face if front_sign > 0 else tuple(reversed(face)))
    obj = mesh_object(name, verts, faces, mat, smooth=True, solidify=.003)
    obj["surface_profile"] = "curved full-width pressed end closure"
    return obj


def add_lamp_rib(name, x, y0, y1, z, sign, mat):
    points = []
    for i in range(17):
        t = i / 16
        y = y0 + (y1 - y0) * t
        zz = z + .0018 * (1.0 - (2.0 * t - 1.0) ** 2)
        points.append((x + sign * .002, y, zz))
    return curve(name, points, .0017, mat)

def uv_sphere(name, location, scale, mat, segments=24, rings=12):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if mat:
        obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return link_to_root(obj)

def curve(name, points, radius, mat, cyclic=False):
    data = bpy.data.curves.new(name + "_Curve", "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 16
    data.bevel_depth = radius
    data.bevel_resolution = 3
    spline = data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for point, co in zip(spline.points, points):
        point.co = (*co, 1.0)
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    if mat:
        obj.data.materials.append(mat)
    return link_to_root(obj)

def cylinder_y(name, location, radius, depth, mat, vertices=48):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth,
        location=location, rotation=(math.pi * .5, 0, 0)
    )
    obj = bpy.context.object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    bevel = obj.modifiers.new("Turned edge", "BEVEL")
    bevel.width = min(.004, depth*.15)
    bevel.segments = 2
    return link_to_root(obj)


def cylinder_z(name, location, radius, depth, mat, vertices=32):
    """Cylinder whose axis is vertical Z (used by dampers and struts)."""
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=location
    )
    obj=bpy.context.object
    obj.name=name
    if mat:
        obj.data.materials.append(mat)
    for poly in obj.data.polygons:
        poly.use_smooth=True
    bevel=obj.modifiers.new("Damper edge radius","BEVEL")
    bevel.width=min(.004,depth*.15)
    bevel.segments=2
    return link_to_root(obj)

def add_rear_text(name, body, x, y, z, size, mat):
    """Raised factory lettering, oriented to face rearward along -X."""
    data=bpy.data.curves.new(name+"_Font","FONT")
    data.body=body
    data.size=size
    data.align_x="CENTER"
    data.align_y="CENTER"
    data.extrude=.00035
    data.bevel_depth=.00012
    data.bevel_resolution=2
    obj=bpy.data.objects.new(name,data)
    bpy.context.collection.objects.link(obj)
    obj.location=(x,y,z)
    obj.rotation_euler=(math.pi*.5,0,-math.pi*.5)
    obj.data.materials.append(mat)
    return link_to_root(obj)


def attach_keep_world(obj, parent):
    """Parent an object without applying the parent's transform twice.

    Blender preserves an object's local basis when changing its parent.  The
    old helper reassigned matrix_world before the dependency graph had updated
    the new parent, which left wheel meshes with doubled X/Y/Z translations.
    Using the parent's inverse explicitly keeps the original world transform
    stable and allows the wheel pivots to move independently afterwards.
    """
    bpy.context.view_layer.update()
    world_matrix = obj.matrix_world.copy()
    parent_world = parent.matrix_world.copy()
    obj.parent = parent
    obj.matrix_parent_inverse = parent_world.inverted()
    obj.matrix_basis = world_matrix
    bpy.context.view_layer.update()
    return obj

def clear():
    # Delete only the last Pars model and its preview helpers; preserve other scene assets.
    root = bpy.data.objects.get(ROOT)
    if root:
        for obj in list(root.children_recursive)[::-1]:
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.objects.remove(root, do_unlink=True)
    for obj in list(bpy.data.objects):
        if obj.get("pars_preview_asset", False):
            bpy.data.objects.remove(obj, do_unlink=True)
    root = bpy.data.objects.new(ROOT, None)
    bpy.context.collection.objects.link(root)
    root["vehicle"] = "Peugeot Pars Sal / standard four-door sedan"
    root["stage"] = "high-detail review model"
    root["dimensions_m"] = [LENGTH, WIDTH, HEIGHT]
    root["wheelbase_m"] = WHEELBASE
    root["front_overhang_m"] = FRONT_OVERHANG
    root["rear_overhang_m"] = REAR_OVERHANG
    root["front_track_m"] = FRONT_TRACK
    root["rear_track_m"] = REAR_TRACK
    root["tire_spec"] = "185/65 R15"
    root["forward_axis"] = "+X"
    root["visual_reference"] = "White Peugeot Pars Sal factory exterior; swept fascia, corner-wrap lamps, high beltline and long twin-door side glazing"
    root["dimension_source"] = "IKCO Peugeot Pars product manual"

def interp(x, samples, value_index):
    if x <= samples[0][0]:
        return samples[0][value_index]
    if x >= samples[-1][0]:
        return samples[-1][value_index]
    for i in range(len(samples) - 1):
        a = samples[i]
        b = samples[i + 1]
        if a[0] <= x <= b[0]:
            t = (x - a[0]) / (b[0] - a[0])
            return a[value_index] * (1 - t) + b[value_index] * t
    return samples[-1][value_index]

def body_half_width(x):
    return interp(x, BODY_STATIONS, 1)

def deck_height(x):
    return interp(x, BODY_STATIONS, 2)

def wheel_arch_bottom(x):
    # Circular upper arch plus a short eased transition into the lower sill.
    base = .205
    radius = ARCH_RADIUS
    transition = .095
    result = base
    for axle_x in (FRONT_AXLE_X, REAR_AXLE_X):
        d = abs(x - axle_x)
        if d <= radius:
            result = max(result, WHEEL_CENTER_Z + math.sqrt(max(0.0, radius * radius - d * d)))
        elif d < radius + transition:
            t = (d - radius) / transition
            eased = t * t * (3.0 - 2.0 * t)
            result = max(result, WHEEL_CENTER_Z * (1.0 - eased) + base * eased)
    return result
SIDE_PROFILE_KEYS = [
    (0.00, .840), (0.04, .855), (0.10, .925), (0.18, .970),
    (0.27, .994), (0.36, 1.008), (0.44, 1.018), (0.52, 1.015),
    (0.60, 1.008), (0.68, 1.000), (0.76, .992), (0.84, .985),
    (0.92, .975), (1.00, .963)
]

def side_profile_width(t):
    t = max(0.0, min(1.0, t))
    for index in range(len(SIDE_PROFILE_KEYS) - 1):
        t0, v0 = SIDE_PROFILE_KEYS[index]
        t1, v1 = SIDE_PROFILE_KEYS[index + 1]
        if t0 <= t <= t1:
            u = (t - t0) / (t1 - t0)
            u = u * u * (3.0 - 2.0 * u)
            return v0 * (1.0 - u) + v1 * u
    return SIDE_PROFILE_KEYS[-1][1]

def side_profile_bulge(t):
    shoulder = .006 * math.exp(-((t - .39) / .12) ** 2)
    door_crown = .004 * math.exp(-((t - .57) / .25) ** 2)
    lower_crease = -.003 * math.exp(-((t - .86) / .055) ** 2)
    return .008 * math.sin(math.pi * t) + shoulder + door_crown + lower_crease

def side_skin_y(x, z, side, offset=0.0):
    top = deck_height(x)
    low = wheel_arch_bottom(x)
    t = max(0.0, min(1.0, (top - z) / max(top - low, 1e-6)))
    width_factor = side_profile_width(t)
    press = .0018 * math.sin((x + .15) * 2.2) * math.sin(math.pi * t)
    return side * (body_half_width(x) * width_factor +
                   side_profile_bulge(t) + press + offset)


def side_ribbon(name, samples, side, half_height, offset, mat, thickness=.002):
    """Thin stamped side moulding conforming to the actual body surface.

    Samples may be (x, z) pairs or (x, y, z) body-surface points.  The
    supplied Y is intentionally reprojected so both ribbon edges follow the
    curved side skin rather than forming a floating straight strip.
    """
    verts=[]
    for sample in samples:
        if len(sample)==2:
            x,z=sample
        elif len(sample)==3:
            x,_,z=sample
        else:
            raise ValueError("side_ribbon samples must be (x,z) or (x,y,z)")
        for zz in (z-half_height,z+half_height):
            verts.append((x,side_skin_y(x,zz,side,offset),zz))
    faces=[]
    for i in range(len(samples)-1):
        a=i*2
        face=(a,a+2,a+3,a+1)
        faces.append(tuple(reversed(face)) if side > 0 else face)
    obj=mesh_object(name,verts,faces,mat,smooth=True,solidify=thickness)
    obj["construction"]="surface-conformed thin stamped exterior moulding"
    bevel=obj.modifiers.new("Moulding edge radius","BEVEL")
    bevel.width=.001
    bevel.segments=2
    return obj


def deck_surface_z(x,y):
    half=body_half_width(x)*.79
    q=min(1.0,abs(y)/max(half,1e-6))
    return deck_height(x)+.014*(1.0-q)-.004*q


def build_lower_body(m):
    # Dense longitudinal station loft. The lower edge follows real wheel-arch
    # cut-outs instead of filling the wheel openings with flat side panels.
    count = 241
    xs = [-LENGTH * .5 + LENGTH * i / (count - 1) for i in range(count)]
    # Curved transverse section: narrow glass bed, shoulder roll, convex door skin,
    # lower pressed crease and tucked rocker. 17 rows reduce the flat-slab look.
    rows = [i / 16 for i in range(17)]
    def profile_width(t):
        return side_profile_width(t)
    for side in (-1, 1):
        verts = []
        for x in xs:
            w = body_half_width(x)
            top = deck_height(x)
            low = wheel_arch_bottom(x)
            for t in rows:
                yf = profile_width(t)
                z = top * (1.0 - t) + low * t
                bulge = side_profile_bulge(t)
                longitudinal_press = .0018 * math.sin((x + .15) * 2.2) * math.sin(math.pi * t)
                verts.append((x, side * (w * yf + bulge + longitudinal_press), z))
        faces = []
        for i in range(count - 1):
            for j in range(len(rows) - 1):
                a = i * len(rows) + j
                b = a + len(rows)
                face = (a, b, b + 1, a + 1)
                faces.append(face if side > 0 else tuple(reversed(face)))
        panel = mesh_object("Body_Side_Skin_" + str(side), verts, faces, m["paint"], solidify=.004)
        edge = panel.modifiers.new("Soft stamped panel edge", "BEVEL")
        edge.width = .0015
        edge.segments = 2
        panel["surface"] = "formed side skin with wheel-arch boundary and shoulder crown"
        panel["construction"] = "241 longitudinal stations x 17 cross-section rows"

    # Hood and boot top surfaces are lofted across width with a shallow crown.
    def make_deck(name, x_start, x_end):
        nx = 52
        ys = [-1.0, -.5, 0.0, .5, 1.0]
        verts = []
        for i in range(nx):
            x = x_start + (x_end - x_start) * i / (nx - 1)
            w = body_half_width(x) * .79
            z0 = deck_height(x)
            for yf in ys:
                crown = .014 * (1.0 - abs(yf))
                edge_drop = .004 * abs(yf)
                verts.append((x, yf * w, z0 + crown - edge_drop))
        faces = []
        for i in range(nx - 1):
            for j in range(len(ys) - 1):
                a = i * len(ys) + j
                b = a + len(ys)
                faces.append((a, b, b + 1, a + 1))
        deck = mesh_object(name, verts, faces, m["paint"], solidify=.003)
        edge = deck.modifiers.new("Hood and boot edge radius", "BEVEL")
        edge.width = .0015
        edge.segments = 2
    make_deck("Panel_Hood_Main", .91, LENGTH * .5)
    make_deck("Panel_Trunk_Main", -LENGTH * .5, -1.16)

    # Floor pan, longitudinal rails and front/rear structural cross members.
    cube("Underbody_Floor_Pan", (0, 0, .245), (3.78, 1.34, .10), m["black"], .035)
    for side in (-1, 1):
        cube("Underbody_Rail_" + str(side), (0, side * .53, .20), (3.75, .075, .10), m["engine"], .025)
    cube("Front_Subframe", (1.10, 0, .235), (.62, 1.20, .10), m["engine"], .035)
    cube("Rear_Torsion_Beam", (-1.31, 0, .235), (.13, 1.28, .12), m["engine"], .025)

    # Pressed panel seams and subtle shoulder highlights.
    for side in (-1, 1):
        hood_line=[]
        for x,fraction in ((1.02,.58),(1.32,.62),(1.65,.66),(1.96,.68),(2.14,.62)):
            half=body_half_width(x)*.79
            y=side*half*fraction
            hood_line.append((x,y,deck_surface_z(x,y)+.001))
        curve("Hood_Character_Line_" + str(side),hood_line,.0022,m["paint_dark"])
        trunk_line=[]
        for x,fraction in ((-2.13,.62),(-1.88,.66),(-1.58,.68),(-1.32,.66),(-1.18,.58)):
            half=body_half_width(x)*.79
            y=side*half*fraction
            trunk_line.append((x,y,deck_surface_z(x,y)+.001))
        curve("Trunk_Deck_Line_" + str(side),trunk_line,.0022,m["paint_dark"])

def build_greenhouse(m):
    # Roof is a shallow crown, not a flat box. The windscreen and rear screen
    # are swept to match the official side-elevation silhouette.
    roof_x = [-.91, -.72, -.32, .12, .38, .47]
    roof_half = [.555, .600, .612, .612, .585, .555]
    roof_z = [1.378, 1.402, 1.410, 1.410, 1.395, 1.375]
    verts = []
    for x, half, z in zip(roof_x, roof_half, roof_z):
        verts.extend([(x, -half, z - .012), (x, -half * .5, z - .003),
                      (x, 0, z), (x, half * .5, z - .003), (x, half, z - .012)])
    faces = []
    for i in range(len(roof_x) - 1):
        for j in range(4):
            a = i * 5 + j
            b = a + 5
            faces.append((a, b, b + 1, a + 1))
    mesh_object("Body_Roof_Crowned", verts, faces, m["paint"], solidify=.003)

    for side in (-1, 1):
        # A/C pillars and a strong central B-pillar.
        curve("Pillar_A_" + str(side),
              [(.985, side * .700, .935), (.47, side * .555, 1.375)],
              .043, m["paint"])
        curve("Pillar_B_" + str(side),
              [(-.075, side * .700, .936), (-.075, side * .605, 1.397)],
              .040, m["black"])
        curve("Pillar_C_" + str(side),
              [(-1.18, side * .700, .915), (-.91, side * .555, 1.378)],
              .047, m["paint"])
        curve("Roof_Rail_" + str(side),
              [(-.91, side * .555, 1.378), (-.72, side * .60, 1.402),
               (-.32, side * .612, 1.410), (.12, side * .612, 1.410),
               (.38, side * .585, 1.395), (.47, side * .555, 1.375)],
              .018, m["paint"])
        curve("Window_Belt_Seal_" + str(side),
              [(-1.18, side * .700, .915), (-.60, side * .700, .935),
               (0.0, side * .700, .936), (.55, side * .700, .935),
               (.985, side * .700, .935)],
              .012, m["black"])

        # Front door glass and rear door glass are separate, framed trapezoids.
        curved_quad_surface("Glass_Front_Door_" + str(side),
            [(.405, side * .616, 1.354), (-.035, side * .616, 1.354),
             (-.035, side * .695, .955), (.855, side * .695, .950)],
            m["glass"], nx=24, ny=12, thickness=.006, crown=.004,
            normal_sign=-side)
        curved_quad_surface("Glass_Rear_Door_" + str(side),
            [(-.165, side * .616, 1.354), (-.785, side * .570, 1.344),
             (-1.075, side * .695, .928), (-.165, side * .695, .955)],
            m["glass"], nx=24, ny=12, thickness=.006, crown=.004,
            normal_sign=-side)
        curve("Glass_Seal_Front_" + str(side),
              [(.855, side * .701, .950), (.405, side * .622, 1.360),
               (-.035, side * .622, 1.360), (-.035, side * .701, .955),
               (.855, side * .701, .950)], .008, m["glass_edge"])
        curve("Glass_Seal_Rear_" + str(side),
              [(-.165, side * .701, .955), (-.165, side * .622, 1.360),
               (-.785, side * .576, 1.350), (-1.075, side * .701, .928),
               (-.165, side * .701, .955)], .008, m["glass_edge"])

    # Front and rear screens, both with ceramic borders and subtle glass thickness.
    curved_quad_surface("Glass_Windshield",
        [(.985, -.695, .935), (.985, .695, .935),
         (.47, .555, 1.375), (.47, -.555, 1.375)],
        m["glass"], nx=32, ny=16, thickness=.008, crown=.010, normal_sign=1)
    curved_quad_surface("Glass_Rear_Screen",
        [(-1.18, -.695, .915), (-1.18, .695, .915),
         (-.91, .555, 1.378), (-.91, -.555, 1.378)],
        m["glass"], nx=32, ny=16, thickness=.008, crown=.010, normal_sign=-1)
    for side in (-1, 1):
        curve("Front_Screen_Seal_" + str(side),
              [(.985, side * .698, .935), (.47, side * .558, 1.377)], .0025, m["black"])
        curve("Rear_Screen_Seal_" + str(side),
              [(-1.18, side * .698, .915), (-.91, side * .558, 1.380)], .0025, m["black"])

    # Roof rain gutters and short rear aerial.
    for side in (-1, 1):
        curve("Roof_Gutter_" + str(side),
              [(-1.05, side * .70, 1.365), (-.72, side * .72, 1.400),
               (.20, side * .72, 1.398), (.49, side * .66, 1.365)],
              .0020, m["chrome"])
    curve("Roof_Antenna", [(-.86, .0, 1.414), (-.92, .0, 1.48)],
          .0022, m["black"])

def build_doors_and_side_details(m):
    # Every exterior side detail is projected onto the real lofted skin.
    # This avoids the "floating trim" effect that made the earlier body read
    # like a generic box rather than the pressed, curved Pars door shell.
    for side in (-1, 1):
        def side_y(x, z=.58, offset=.004):
            return side_skin_y(x, z, side, offset)

        # Three vertical boundaries define the two long sedan doors plus both quarter panels.
        for door_x, label in ((.93, "Front_Aperture"), (-.12, "B_Pillar"), (-1.15, "Rear_Aperture")):
            pts = []
            for z, dx in ((.925, 0), (.84, .006), (.72, .008), (.58, .004),
                          (.42, -.005), (.27, 0)):
                x = door_x + dx
                pts.append((x, side_y(x, z, .006), z))
            curve("Door_Panel_Gap_" + label + "_" + str(side), pts, .0013, m["black"])

        # A continuous shoulder crease follows the true cross-section at each height.
        shoulder_points = []
        for x, z in ((-1.82,.865),(-1.45,.892),(-1.05,.908),(-.55,.920),
                     (0.0,.925),(.50,.920),(1.05,.902),(1.55,.880),(1.88,.858)):
            shoulder_points.append((x, side_y(x, z, .005), z))
        curve("Side_Shoulder_Character_" + str(side), shoulder_points, .0022, m["paint_dark"])

        # Factory black rub strip, upper bright edge and the fine turquoise identification pin.
        moulding = []
        for x,z in ((-1.94,.574),(-1.55,.582),(-1.10,.586),(-.60,.588),(0.0,.588),
                    (.62,.582),(1.20,.572),(1.65,.558),(1.92,.540)):
            moulding.append((x, side_y(x,z,.007), z))
        side_ribbon("Side_Protective_Moulding_" + str(side), moulding, side,
                    half_height=.011, offset=.007, mat=m["black"], thickness=.002)
        upper = []
        for x,z in ((-1.78,.607),(-1.20,.612),(-.60,.612),(0.0,.610),
                    (.70,.604),(1.20,.595),(1.62,.581)):
            upper.append((x, side_y(x,z,.005), z))
        curve("Side_Moulding_Upper_Highlight_" + str(side), upper, .0013, m["chrome"])
        # Front and rear door pull handles, cup recesses and lock barrels.
        for x, label in ((.38, "Front"), (-.66, "Rear")):
            z=.824
            y=side_y(x,z,.010)
            cube("Door_Handle_Cup_" + label + "_" + str(side),
                 (x, y + side*.0025, z), (.19, .006, .050), m["black"], .010)
            cube("Door_Handle_Chrome_" + label + "_" + str(side),
                 (x, y + side*.005, z + .008), (.125, .004, .014), m["chrome"], .005)
            if side < 0:
                cylinder_y("Door_Lock_Barrel_" + label, (x-.145, y+side*.004, z+.006),
                           .008, .006, m["chrome"], vertices=16)

        # Left rear quarter fuel-filler flap, seated flush with the quarter panel.
        if side < 0:
            z=.805
            cube("Fuel_Filler_Door", (-1.78, side_y(-1.78,z,.003), z),
                 (.19, .006, .155), m["paint_dark"], .018)

        # Mirror assembly is a separate pressed housing with a real glass insert.
        cube("Mirror_Base_" + str(side), (.80, side * .715, 1.015), (.16, .070, .055), m["black"], .022)
        cube("Mirror_Housing_" + str(side), (.80, side * .815, 1.075), (.215, .145, .135), m["paint"], .048)
        cube("Mirror_Glass_" + str(side), (.80, side * .870, 1.078), (.155, .008, .083), m["glass"], .026)
        cube("Mirror_Indicator_" + str(side), (.80, side * .881, 1.043), (.105, .004, .012), m["amber"], .004)
        curve("Mirror_Support_Arm_" + str(side),
              [(.80, side*.735, 1.022),(.80, side*.775,1.055),(.80,side*.795,1.075)],
              .009,m["black"])

        # Fender side repeater and body-colour lips are conformed to the arch mesh.
        z=.705
        cube("Front_Fender_Repeater_" + str(side),
             (1.12, side_y(1.12,z,.003), z), (.105, .006, .036), m["amber"], .008)
        for axle, cx in (("Front", FRONT_AXLE_X), ("Rear", REAR_AXLE_X)):
            points = []
            for i in range(65):
                angle = math.pi - math.pi * i / 64
                x = cx + ARCH_RADIUS * math.cos(angle)
                z = WHEEL_CENTER_Z + ARCH_RADIUS * math.sin(angle)
                points.append((x, side_skin_y(x,z,side,.010), z))
            curve("Pressed_Wheel_Arch_Lip_" + axle + "_" + str(side),
                  points, .0028, m["paint"])

        # The lower sill edge has a stamped return instead of a straight floating tube.
        sill=[]
        for x,z in ((-1.20,.265),(-.75,.248),(-.20,.242),(.40,.245),(.85,.254),(1.14,.270)):
            sill.append((x,side_y(x,z,.006),z))
        curve("Rocker_Panel_Seam_" + str(side), sill, .0028, m["paint_dark"])

        # A subtle front-fender trailing seam gives the Pars side its pressed-panel break.
        fender=[]
        for x,z in ((1.18,.835),(1.12,.760),(1.08,.675),(1.10,.590),(1.18,.520)):
            fender.append((x,side_y(x,z,.005),z))
        curve("Front_Fender_Seam_" + str(side), fender, .0012, m["black"])

    # Interior cards remain inside the doors, behind the exterior skin.
    for side in (-1, 1):
        for x, label in ((.34, "Front"), (-.70, "Rear")):
            cube("Door_Card_" + label + "_" + str(side),
                 (x, side * .655, .665), (.82, .055, .26), m["interior"], .045)
            cube("Door_Armrest_" + label + "_" + str(side),
                 (x, side * .690, .715), (.36, .055, .050), m["seat_insert"], .018)

def cut_panel_opening(target, name, center, dimensions, solidify_first=False):
    """Boolean-cut a true recessed opening through a solid bumper/end skin."""
    bpy.context.view_layer.objects.active=target
    target.select_set(True)
    if solidify_first:
        # End skins begin as a surface plus a Solidify modifier; make them a
        # closed volume before the exact Boolean operation.
        for modifier in list(target.modifiers):
            if modifier.type=="SOLIDIFY":
                bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    cutter=bpy.context.object
    cutter.name="TEMP_CUTTER_"+name
    cutter.dimensions=dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    cutter.display_type="WIRE"
    cutter.hide_render=True
    boolean=target.modifiers.new(name+" | machined aperture","BOOLEAN")
    boolean.operation="DIFFERENCE"
    boolean.solver="EXACT"
    boolean.object=cutter
    # Apply the cut before the shell's finishing bevel.
    target.modifiers.move(len(target.modifiers)-1,0)
    bpy.ops.object.select_all(action="DESELECT")
    target.select_set(True)
    bpy.context.view_layer.objects.active=target
    bpy.ops.object.modifier_apply(modifier=boolean.name)
    bpy.data.objects.remove(cutter,do_unlink=True)
    target["recessed_opening_"+name]=True
    return target


def build_front_and_rear(m):
    # Full-width, crowned end skins close the shell and provide real mounting
    # surfaces for the lamps, grille and registration recess.
    front_end=build_curved_end_skin(
        "Body_Front_End_Panel", 2.176, 1,
        (.255, .315, .405, .520, .635, .735, .805),
        (.625, .715, .770, .792, .778, .735, .665), m["paint"], .032
    )
    rear_end=build_curved_end_skin(
        "Body_Rear_End_Panel", -2.176, -1,
        (.245, .315, .425, .560, .690, .790, .865),
        (.625, .710, .765, .785, .770, .720, .655), m["paint"], .036
    )
    # Lamp/grille/plate parts are mounted behind the pressed end skin. True
    # apertures prevent the full-width closure from covering those assemblies.
    for side in (-1,1):
        cut_panel_opening(front_end,"Headlamp_"+str(side),(2.176,side*.575,.770),
                          (.16,.445,.205),solidify_first=(side==-1))
        cut_panel_opening(front_end,"Fog_Lamp_"+str(side),(2.176,side*.620,.410),
                          (.16,.225,.112))
    cut_panel_opening(front_end,"Upper_Grille",(2.176,0,.790),(.16,.635,.125))
    cut_panel_opening(front_end,"Lower_Intake",(2.176,0,.390),(.16,.975,.145))
    cut_panel_opening(front_end,"Front_Plate",(2.176,0,.292),(.16,.465,.105))
    for side in (-1,1):
        cut_panel_opening(rear_end,"Tail_Lamp_"+str(side),(-2.176,side*.600,.740),
                          (.16,.435,.215),solidify_first=(side==-1))
        cut_panel_opening(rear_end,"Bumper_Reflector_"+str(side),(-2.176,side*.735,.415),
                          (.16,.145,.072))
    cut_panel_opening(rear_end,"Rear_Plate",(-2.176,0,.670),(.16,.565,.245))
    cut_panel_opening(rear_end,"Rear_Badge",(-2.176,0,.835),(.16,.115,.095))

    # The front fascia follows the Pars facelift: two long headlamp units,
    # narrow upper grille, central lion badge, black bumper strip and lower intake.
    front_bumper=rounded_panel_x("Front_Bumper_Shell", 2.1638, 0, .438, 1.645, .252, .150,
                    m["paint"], front_sign=1, corner=.085, crown=.012)
    cut_panel_opening(front_bumper,"Lower_Intake",(2.162,0,.390),(.34,.955,.151))
    for side in (-1,1):
        cut_panel_opening(front_bumper,"Fog_Lamp_"+str(side),
                          (2.162,side*.620,.410),(.34,.205,.108))
    # A thin black rub strip sits on the bumper's outside surface, not underneath it.
    rounded_panel_x("Front_Bumper_Black_Rubstrip", 2.242, 0, .506, 1.555, .061, .010,
                    m["black"], front_sign=1, corner=.025, crown=.002)

    # Broad lower air mouth with rounded ends and horizontal vanes.
    rounded_panel_x("Front_Lower_Intake_Bezel", 2.197, 0, .388, .935, .135, .030,
                    m["black"], front_sign=1, corner=.045, crown=.003)
    rounded_panel_x("Front_Lower_Intake_Inner", 2.219, 0, .390, .850, .082, .010,
                    m["black_gloss"], front_sign=1, corner=.030, crown=.002)
    for i,z in enumerate((.365,.390,.415)):
        rounded_panel_x("Front_Intake_Vane_" + str(i),2.227,0,z,
                        .760,.007,.006,m["alloy_dark"],
                        front_sign=1,corner=.003,crown=.0008)

    # Thin upper grille, horizontal bright bars and centred Peugeot shield.
    rounded_panel_x("Front_Upper_Grille_Recess", 2.185, 0, .790, .610, .108, .032,
                    m["black_gloss"], front_sign=1, corner=.040, crown=.003)
    for i, z in enumerate((.773, .812)):
        rounded_panel_x("Front_Grille_Chrome_Bar_" + str(i), 2.201, 0, z,
                        .535, .008, .004, m["chrome"],
                        front_sign=1, corner=.003, crown=.0006)
    rounded_panel_x("Front_Peugeot_Shield_Outer", 2.199, 0, .792,
                    .105, .096, .010, m["chrome"], front_sign=1, corner=.025, crown=.001)
    rounded_panel_x("Front_Peugeot_Shield_Inner", 2.201, 0, .792,
                    .074, .070, .006, m["black_gloss"], front_sign=1, corner=.020, crown=.0007)
    uv_sphere("Front_Lion_Emblem", (2.205, 0, .795), (.004, .018, .024),
              m["chrome"], 20, 12)

    # Long, slightly tapered Pars headlamp housing with clear outer lens,
    # separate reflector bowls and amber outer indicator.
    for side in (-1, 1):
        cy = side * .575
        headlamp_outline = [
            (-.50,-.22),(-.40,-.48),(.27,-.46),(.48,-.27),
            (.50,.22),(.36,.45),(-.38,.42),(-.50,.16)
        ]
        if side < 0:
            headlamp_outline = [(-u,v) for u,v in reversed(headlamp_outline)]
        profiled_panel_x("Headlamp_Housing_" + str(side), 2.150, cy, .770,
                         .390, .182, .055, m["black"], headlamp_outline, 1, .006)
        cover=profiled_panel_x("Headlamp_Clear_Lens_" + str(side), 2.183, cy, .770,
                         .360, .151, .008, m["lamp_glass"], headlamp_outline, 1, .002)
        cover["role"]="transparent outer safety lens; optics sit behind this surface"
        uv_sphere("Headlamp_Outer_Reflector_" + str(side),(2.160,side*.674,.770),
                  (.005,.045,.043),m["reflector"],32,16)
        uv_sphere("Headlamp_Inner_Reflector_" + str(side),(2.160,side*.495,.770),
                  (.005,.052,.045),m["reflector"],32,16)
        rounded_panel_x("Headlamp_Amber_Indicator_" + str(side),2.164,side*.735,.770,
                        .020,.090,.006,m["amber"],front_sign=1,corner=.009,crown=.001)
        uv_sphere("Headlamp_Inner_Bulb_" + str(side),(2.170,side*.495,.772),
                  (.004,.010,.010),m["white_lamp"],20,12)
        uv_sphere("Headlamp_Outer_Bulb_" + str(side),(2.170,side*.674,.772),
                  (.004,.009,.009),m["white_lamp"],20,12)

        # Rectangular fog lamp is inset into the bumper corner, not floating outside it.
        rounded_panel_x("Front_Fog_Lamp_Bezel_" + str(side), 2.220, side * .620, .410,
                        .190, .096, .022, m["black"], front_sign=1, corner=.032, crown=.002)
        rounded_panel_x("Front_Fog_Lamp_Reflector_" + str(side),2.218,side*.620,.410,
                        .078,.044,.004,m["reflector"],front_sign=1,corner=.018,crown=.001)
        rounded_panel_x("Front_Fog_Lamp_Lens_" + str(side), 2.239, side * .620, .410,
                        .135, .058, .006, m["lamp_glass"], front_sign=1, corner=.024, crown=.001)
        # Omit the old floating corner inserts; the bumper corners remain clean.

    rounded_panel_x("Front_Number_Plate_Bezel", 2.238, 0, .292,
                    .435, .095, .010, m["black"], front_sign=1, corner=.016, crown=.001)
    rounded_panel_x("Front_Number_Plate", 2.245, 0, .292,
                    .402, .073, .006, m["paint"], front_sign=1, corner=.010, crown=.0006)

    # Rear fascia: boot-lid plate between separate left/right horizontal tail lamps.
    # This layout follows the real Pars rear, where the rear bumper is not the plate carrier.
    rear_bumper=rounded_panel_x("Rear_Bumper_Shell", -2.1638, 0, .432, 1.650, .242, .150,
                    m["paint"], front_sign=-1, corner=.082, crown=.011)
    for side in (-1,1):
        cut_panel_opening(rear_bumper,"Corner_Reflector_"+str(side),
                          (-2.162,side*.735,.415),(.34,.118,.055))
    rounded_panel_x("Rear_Bumper_Black_Rubstrip", -2.241, 0, .501, 1.560, .060, .010,
                    m["black"], front_sign=-1, corner=.023, crown=.002)

    for side in (-1, 1):
        cy = side * .600
        # Each tail-lamp assembly has a dark gasket, red main chamber,
        # upper red chamber and distinct amber/reversing sections.
        rear_lamp_outline = [
            (-.50,-.28),(-.40,-.48),(.37,-.50),(.50,-.30),
            (.49,.30),(.36,.48),(-.38,.43),(-.50,.24)
        ]
        if side < 0:
            rear_lamp_outline = [(-u,v) for u,v in reversed(rear_lamp_outline)]
        profiled_panel_x("Rear_Lamp_Gasket_" + str(side), -2.156, cy, .740,
                         .370, .190, .045, m["black"], rear_lamp_outline, -1, .006)
        profiled_panel_x("Rear_Lamp_Red_Lens_" + str(side), -2.170, cy, .745,
                         .346, .164, .012, m["red"], rear_lamp_outline, -1, .004)
        rounded_panel_x("Rear_Lamp_Upper_Clear_" + str(side), -2.171, cy, .793,
                        .318, .043, .006, m["white_lamp"], front_sign=-1, corner=.014, crown=.001)
        rounded_panel_x("Rear_Lamp_Lower_Red_" + str(side), -2.171, cy, .722,
                        .312, .092, .008, m["red"], front_sign=-1, corner=.020, crown=.001)
        rounded_panel_x("Rear_Lamp_Reverse_" + str(side), -2.171, cy - side * .095, .793,
                        .125, .030, .006, m["white_lamp"], front_sign=-1, corner=.010, crown=.001)
        rounded_panel_x("Rear_Lamp_Amber_" + str(side), -2.171, cy + side * .105, .793,
                        .080, .030, .006, m["amber"], front_sign=-1, corner=.010, crown=.001)
        for rib in range(6):
            yy = cy - .125 + rib * .050
            add_lamp_rib("Rear_Lamp_Lens_Rib_" + str(side) + "_" + str(rib),
                         -2.173, yy, yy + .002, .745, -1, m["red_dark"])
        cover=profiled_panel_x("Rear_Lamp_Outer_Glass_Cover_" + str(side),-2.188,cy,.740,
                         .370,.190,.008,m["lamp_glass"],rear_lamp_outline,-1,.002)
        cover["role"]="transparent outer safety lens over internal colour chambers"

    # Trunk plate recess and emblems occupy the boot lid above the rear bumper.
    # Thin, flush-stacked boot-lid plate surround. The previous stepped
    # solids sat 10-20 mm proud and the letter-by-letter cubes looked artificial.
    rounded_panel_x("Rear_Plate_BodyColour_Bezel", -2.199, 0, .680, .575, .220, .040,
                    m["paint"], front_sign=-1, corner=.045, crown=.002)
    rounded_panel_x("Rear_Plate_Recess", -2.202, 0, .670, .478, .142, .014,
                    m["black"], front_sign=-1, corner=.020, crown=.001)
    rounded_panel_x("Rear_Registration_Plate", -2.207, 0, .670,
                    .438, .105, .008, m["paint"], front_sign=-1, corner=.012, crown=.0008)
    rounded_panel_x("Rear_Plate_Blue_Field", -2.208, -.184, .670,
                    .052, .101, .005, m["plate_blue"], front_sign=-1, corner=.006, crown=.0006)
    for i, z in enumerate((.640, .660, .680, .700)):
        rounded_panel_x("Rear_Plate_Blue_Mark_" + str(i), -2.209, -.184, z,
                        .022, .004, .002, m["white_lamp"],
                        front_sign=-1, corner=.0015, crown=.0002)
    rounded_panel_x("Rear_Plate_Lamp_Left", -2.210, -.185, .745, .052, .018, .005,
                    m["white_lamp"], front_sign=-1, corner=.007, crown=.0006)
    rounded_panel_x("Rear_Plate_Lamp_Right", -2.210, .185, .745, .052, .018, .005,
                    m["white_lamp"], front_sign=-1, corner=.007, crown=.0006)
    rounded_panel_x("Rear_Peugeot_Badge_Base", -2.207, 0, .835, .080, .078, .010,
                    m["chrome"], front_sign=-1, corner=.024, crown=.001)
    uv_sphere("Rear_Peugeot_Lion_Emblem", (-2.211, 0, .836),
              (.004, .020, .024), m["alloy_dark"], 20, 12)
    add_rear_text("Rear_Peugeot_Text","PEUGEOT",-2.213,-.515,.824,.026,m["chrome"])
    add_rear_text("Rear_Pars_Text","PARS",-2.213,.515,.824,.032,m["chrome"])

    rounded_panel_x("Rear_Bumper_Reflector_Left", -2.244, -.735, .415,
                    .105, .042, .006, m["red"], front_sign=-1, corner=.015, crown=.001)
    rounded_panel_x("Rear_Bumper_Reflector_Right", -2.244, .735, .415,
                    .105, .042, .006, m["red"], front_sign=-1, corner=.015, crown=.001)

def tire_mesh(name, center, mat):
    # Elliptical toroidal section: 185 mm wide and 621.5 mm nominal outside diameter.
    cx, cy, cz = center
    # 185/65 R15: 381 mm rim diameter + two 120.25 mm sidewalls.
    major = .2495
    radial = .06125
    half_width = TIRE_WIDTH * .5
    n_ring = 96
    n_section = 16
    verts = []
    for i in range(n_ring):
        theta = 2 * math.pi * i / n_ring
        for j in range(n_section):
            phi = 2 * math.pi * j / n_section
            rr = major + radial * math.cos(phi)
            yy = cy + half_width * math.sin(phi)
            verts.append((cx + rr * math.cos(theta), yy, cz + rr * math.sin(theta)))
    faces = []
    for i in range(n_ring):
        ni = (i + 1) % n_ring
        for j in range(n_section):
            nj = (j + 1) % n_section
            a = i * n_section + j
            b = ni * n_section + j
            # The parameterisation (theta, phi) above winds the tyre surface
            # inward. Reverse each quad so the outer tread/sidewall normals
            # point away from the wheel centre and receive exterior lighting.
            faces.append((a, i * n_section + nj, ni * n_section + nj, b))
    tire = mesh_object(name, verts, faces, mat)
    tire["surface_normals"] = "outward from wheel centre"
    return tire

def build_wheels_and_suspension(m):
    for axle, x, half_track in (
        ("Front", FRONT_AXLE_X, FRONT_WHEEL_Y),
        ("Rear", REAR_AXLE_X, REAR_WHEEL_Y)
    ):
        for side_name, side in (("Left", -1), ("Right", 1)):
            y = side * half_track
            steer = bpy.data.objects.new("Wheel_" + axle + "_" + side_name + "_SteerPivot", None)
            bpy.context.collection.objects.link(steer)
            steer.location = (x, y, WHEEL_CENTER_Z)
            steer.parent = bpy.data.objects[ROOT]
            spin = bpy.data.objects.new("Wheel_" + axle + "_" + side_name + "_SpinPivot", None)
            bpy.context.collection.objects.link(spin)
            spin.parent = steer
            spin.location = (0, 0, 0)
            spin["rotation_axis"] = "local Y"
            spin["independent_tire"] = True
            if axle == "Front":
                steer["steering_axis"] = "local Z"
                steer["steerable"] = True
            else:
                steer["steerable"] = False

            tire = tire_mesh("Tire_" + axle + "_" + side_name,
                             (x, y, WHEEL_CENTER_Z), m["rubber"])
            attach_keep_world(tire, spin)
            # Four circumferential tread channels.
            for channel, offset in enumerate((-.058, -.030, .030, .058)):
                points = []
                groove_y = y + side * offset
                groove_radius = .3095
                for k in range(97):
                    a = 2 * math.pi * k / 96
                    points.append((x + groove_radius * math.cos(a), groove_y,
                                   WHEEL_CENTER_Z + groove_radius * math.sin(a)))
                groove = curve("Tire_Tread_Channel_" + axle + "_" + side_name + "_" + str(channel),
                               points, .0018, m["rubber_detail"], cyclic=True)
                attach_keep_world(groove, spin)

            # Dark inner rim barrel and ventilated brake disc.
            barrel = cylinder_y("Wheel_Rim_Barrel_" + axle + "_" + side_name,
                                (x, y, WHEEL_CENTER_Z), .205, .130, m["alloy_dark"])
            attach_keep_world(barrel, spin)
            face_y = y + side * .083
            rim = cylinder_y("Wheel_Alloy_Face_" + axle + "_" + side_name,
                             (x, face_y, WHEEL_CENTER_Z), .196, .018, m["alloy"])
            attach_keep_world(rim, spin)
            disc = cylinder_y("Brake_Disc_" + axle + "_" + side_name,
                              (x, y + side * .050, WHEEL_CENTER_Z), .158, .012, m["chrome"])
            attach_keep_world(disc, spin)
            hub = cylinder_y("Wheel_Hub_" + axle + "_" + side_name,
                             (x, y + side * .096, WHEEL_CENTER_Z), .071, .018, m["chrome"])
            attach_keep_world(hub, spin)
            cap = cylinder_y("Wheel_Centre_Cap_" + axle + "_" + side_name,
                             (x, y + side * .108, WHEEL_CENTER_Z), .043, .012, m["alloy_dark"])
            attach_keep_world(cap, spin)

            # Five paired spokes based on the factory 15-inch alloy design.
            for spoke in range(5):
                angle = 2 * math.pi * spoke / 5
                for pair in (-1, 1):
                    a = angle + pair * .105
                    sx = x + math.sin(a) * .105
                    sz = WHEEL_CENTER_Z + math.cos(a) * .105
                    bar = cube("Wheel_Spoke_" + axle + "_" + side_name + "_" + str(spoke) + "_" + str(pair),
                               (sx, y + side * .100, sz),
                               (.030, .018, .118), m["alloy"], .012,
                               rotation=(0, a, 0))
                    attach_keep_world(bar, spin)
            for bolt in range(5):
                a = 2 * math.pi * bolt / 5
                bx = x + math.sin(a) * .083
                bz = WHEEL_CENTER_Z + math.cos(a) * .083
                lug = cylinder_y("Wheel_Lug_" + axle + "_" + side_name + "_" + str(bolt),
                                 (bx, y + side * .112, bz), .009, .008, m["chrome"], vertices=12)
                attach_keep_world(lug, spin)

            # Caliper and hub carrier remain attached to the rotating assembly in this visual model.
            caliper = cube("Brake_Caliper_" + axle + "_" + side_name,
                           (x + .115, y + side * .055, WHEEL_CENTER_Z),
                           (.065, .035, .155), m["red_dark"], .018)
            attach_keep_world(caliper, steer)

            # Suspension visual: strut, lower control arm and steering link.
            if axle == "Front":
                strut = cylinder_z("Front_Strut_" + side_name,
                                   (x, y - side * .020, .54), .035, .32, m["engine"])
                control = curve("Front_Lower_Control_Arm_" + side_name,
                                [(x, y, .24), (x + .22, y - side * .20, .20),
                                 (x + .06, y - side * .30, .19)], .009, m["engine"])
                rod = curve("Front_Tie_Rod_" + side_name,
                            [(x + .08, y, .33), (x + .22, y - side * .19, .32)],
                            .005, m["chrome"])
            else:
                shock = cylinder_z("Rear_Shock_" + side_name,
                                   (x, y - side * .035, .51), .030, .29, m["engine"])
                trailing = curve("Rear_Trailing_Arm_" + side_name,
                                 [(x, y, .24), (x - .35, y - side * .16, .20)],
                                 .010, m["engine"])

def build_engine_bay_and_exhaust(m):
    # Closed bonnet, but a coherent simplified XU/TU bay is present under it.
    cube("Engine_Block", (1.20, -.10, .575), (.72, .55, .34), m["engine"], .055)
    cube("Engine_Cylinder_Head", (1.18, -.10, .755), (.72, .56, .075), m["engine"], .025)
    cube("Intake_Manifold", (1.03, .15, .705), (.43, .30, .14), m["engine_black"], .035)
    cube("Air_Filter_Box", (1.56, .38, .600), (.32, .28, .22), m["engine_black"], .045)
    cube("Radiator", (2.02, 0, .505), (.075, 1.15, .38), m["engine"], .025)
    cube("Radiator_Fan", (1.965, 0, .515), (.035, .42, .32), m["black"], .020)
    cube("Battery", (1.32, .52, .535), (.28, .19, .22), m["black"], .025)
    for i in range(4):
        curve("Engine_Harness_" + str(i),
              [(1.22, -.32 + i * .12, .77), (1.45, -.28 + i * .12, .79),
               (1.62, -.20 + i * .12, .70)], .003, m["rubber_detail"])
    # Fuel tank, exhaust pipe and transverse rear silencer.
    cube("Fuel_Tank", (-.85, 0, .255), (.72, .68, .15), m["engine"], .055)
    curve("Exhaust_Mid_Pipe",
          [(-.55, .0, .205), (-.92, .0, .185), (-1.22, .0, .18), (-1.58, .0, .18),
           (-1.88, .0, .20), (-2.12, -.18, .22)], .025, m["engine"])
    cube("Rear_Muffler", (-1.64, .12, .235), (.42, .35, .15), m["engine"], .055)
    cylinder_y("Exhaust_Tail_Tip", (-2.20, -.42, .22), .035, .17, m["chrome"], vertices=24)

def build_cabin_interior(m):
    # Cabin furnishings are deliberately modelled behind the glazing for
    # recognisable silhouettes when the vehicle is viewed through the windows.
    cube("Cabin_Floor_Carpet", (-.05, 0, .335), (2.25, 1.30, .055), m["carpet"], .025)
    cube("Dashboard_Main", (.69, 0, .985), (.30, 1.38, .235), m["interior"], .060)
    cube("Dashboard_Top_Pad", (.72, 0, 1.105), (.31, 1.36, .045), m["black"], .022)
    cube("Instrument_Cluster_Hood", (.52, -.36, 1.115), (.20, .40, .095), m["black"], .035)
    for i in range(3):
        cylinder_y("Instrument_Dial_" + str(i), (.415, -.49 + i * .13, 1.112),
                   .035, .012, m["glass_lamp"], vertices=24)
    cube("Centre_Stack", (.49, 0, .945), (.20, .34, .29), m["black"], .035)
    cube("Centre_Display", (.375, 0, 1.025), (.012, .22, .075), m["glass"], .012)
    for i in range(3):
        cylinder_y("Centre_Control_" + str(i), (.365, -.075 + i * .075, .925),
                   .018, .012, m["chrome"], vertices=16)
    cube("Glove_Box_Lid", (.52, .40, .905), (.045, .43, .12), m["interior"], .018)
    # Left-hand-drive steering wheel, hub and three spokes.
    wheel = bpy.data.objects.new("Steering_Wheel", None)
    bpy.context.collection.objects.link(wheel)
    wheel.location = (.455, -.365, 1.075)
    wheel.parent = bpy.data.objects[ROOT]
    bpy.ops.mesh.primitive_torus_add(major_segments=48, minor_segments=12,
        location=wheel.location, major_radius=.178, minor_radius=.014,
        rotation=(0, math.pi * .5, 0))
    rim = bpy.context.object
    rim.name = "Steering_Wheel_Rim"
    rim.data.materials.append(m["black"])
    attach_keep_world(rim, wheel)
    hub = uv_sphere("Steering_Wheel_Hub", (.455, -.365, 1.075), (.035, .055, .055), m["alloy_dark"])
    attach_keep_world(hub, wheel)
    for i, angle in enumerate((0, 2 * math.pi / 3, 4 * math.pi / 3)):
        sy = -.365 + math.sin(angle) * .12
        sz = 1.075 + math.cos(angle) * .12
        spoke = cube("Steering_Wheel_Spoke_" + str(i), (.455, sy, sz),
                     (.018, .018, .125), m["alloy_dark"], .008, rotation=(0, angle, 0))
        attach_keep_world(spoke, wheel)
    cube("Steering_Column", (.60, -.365, .985), (.22, .085, .085), m["engine"], .025)
    # Front seats, rear bench, bolsters and headrests.
    for side, label in ((-.34, "Driver"), (.34, "Passenger")):
        cube("Front_Seat_Cushion_" + label, (-.01, side, .515), (.48, .43, .15), m["seat"], .070)
        cube("Front_Seat_Back_" + label, (-.32, side, .785), (.17, .43, .49), m["seat"], .075,
             rotation=(0, -.10, 0))
        cube("Front_Seat_Insert_" + label, (-.225, side, .785), (.025, .29, .33), m["seat_insert"], .040)
        cube("Front_Headrest_" + label, (-.38, side, 1.105), (.14, .23, .15), m["seat"], .045)
        cube("Front_Seat_Rail_" + label, (.02, side, .405), (.45, .035, .045), m["engine"], .012)
    cube("Rear_Seat_Cushion", (-.93, 0, .525), (.42, 1.04, .15), m["seat"], .070)
    cube("Rear_Seat_Back", (-1.20, 0, .775), (.18, 1.06, .48), m["seat"], .075)
    for y in (-.34, 0, .34):
        cube("Rear_Seat_Back_Insert_" + str(y), (-1.10, y, .80), (.025, .26, .32), m["seat_insert"], .035)
        cube("Rear_Headrest_" + str(y), (-1.25, y, 1.085), (.13, .22, .13), m["seat"], .040)
    # Centre tunnel, manual shifter, handbrake and pedals.
    cube("Centre_Tunnel", (-.05, 0, .445), (.95, .25, .16), m["interior"], .045)
    cube("Gear_Shifter_Boot", (.16, 0, .555), (.15, .13, .075), m["black"], .025)
    curve("Gear_Lever", [(.16, 0, .58), (.18, 0, .70)], .014, m["chrome"])
    uv_sphere("Gear_Knob", (.18, 0, .71), (.045, .040, .040), m["black"])
    curve("Handbrake_Lever", [(-.18, .12, .50), (-.12, .12, .64)], .012, m["chrome"])
    for i in range(3):
        cube("Driver_Pedal_" + str(i), (.58, -.52 + i * .12, .48),
             (.045, .075, .11), m["alloy_dark"], .012)
    # Rear-view mirror and parcel shelves.
    cube("Interior_Rear_View_Mirror", (.56, 0, 1.295), (.04, .19, .055), m["black"], .018)
    cube("Rear_Parcel_Shelf", (-1.12, 0, .925), (.20, 1.18, .035), m["interior"], .012)

def build_wipers_and_small_details(m):
    # Two independent wiper arms and blades at the windshield base.
    def windscreen_x(z):
        t=(z-.935)/(1.375-.935)
        return .985+(.47-.985)*t
    for side in (-1, 1):
        arm=[]
        for y,z in ((.12,.956),(.34,.963),(.55,.965)):
            arm.append((windscreen_x(z)+.006,side*y,z))
        curve("Windshield_Wiper_Arm_" + str(side),arm,.0022,m["black"])
        blade=[]
        for y,z in ((.48,.965),(.58,.963),(.66,.958)):
            blade.append((windscreen_x(z)+.008,side*y,z))
        curve("Windshield_Wiper_Blade_" + str(side),blade,.0015,m["black"])
    for i in range(7):
        v=.16+i*.105
        x=-1.18+(.27*v)
        z=.915+(.463*v)
        half_width=.695-.140*v
        curve("Rear_Demist_Line_" + str(i),
              [(x-.004,-half_width,z),(x-.004,0,z),(x-.004,half_width,z)],
              .00075,m["chrome"])
    for side in (-1, 1):
        cube("Hood_Washer_Nozzle_" + str(side), (.92, side * .22, .948),
             (.022, .026, .006), m["black"], .002)
    for side in (-1, 1):
        cube("Rear_Plate_Lamp_" + str(side), (-2.212, side * .20, .745),
             (.004, .052, .012), m["white_lamp"], .002)

def build_preview():
    bpy.ops.object.camera_add(location=(6.15, -7.65, 3.05))
    cam = bpy.context.object
    cam.name = "Pars_Preview_Camera"
    cam["pars_preview_asset"] = True
    cam.data.lens = 55
    cam.rotation_euler = (Vector((0, 0, .72)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    for index, (loc, power, size) in enumerate((
        ((4.5, -4.5, 6.0), 3600, 5.0),
        ((-4.0, 3.8, 5.0), 2400, 4.5),
        ((0.0, 5.0, 3.0), 1600, 3.5)
    )):
        bpy.ops.object.light_add(type="AREA", location=loc)
        light = bpy.context.object
        light.name = "Pars_Preview_Light_" + str(index + 1)
        light["pars_preview_asset"] = True
        light.data.energy = power
        light.data.shape = "DISK"
        light.data.size = size
        light.rotation_euler = (Vector((0, 0, .65)) - light.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=20, location=(0, 0, -.012))
    ground = bpy.context.object
    ground.name = "Pars_Preview_Ground"
    ground["pars_preview_asset"] = True
    ground.data.materials.append(material("Pars | preview ground", (.045, .052, .058), 0, .75))

    scene = bpy.context.scene
    engines = {item.identifier for item in scene.render.bl_rna.properties["engine"].enum_items}
    if "BLENDER_EEVEE_NEXT" in engines:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    elif "BLENDER_EEVEE" in engines:
        scene.render.engine = "BLENDER_EEVEE"
    else:
        scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 1000
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    try:
        scene.view_settings.view_transform = "AgX"
    except Exception:
        pass
    if scene.world is None:
        scene.world = bpy.data.worlds.new("Pars_Preview_World")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (.24, .27, .31, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = .62

    screen = bpy.context.screen
    if screen:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                space.shading.type = "MATERIAL"
                space.shading.color_type = "MATERIAL"
                space.shading.use_scene_lights = True
                space.shading.use_scene_world = True
                space.shading.show_cavity = True
                space.region_3d.view_perspective = "PERSP"
                space.region_3d.view_location = (0, 0, .72)
                space.region_3d.view_distance = 7.3
                space.region_3d.view_rotation = cam.rotation_euler.to_quaternion()

def validate():
    root = bpy.data.objects.get(ROOT)
    assert root is not None, "Vehicle root is missing"
    children = list(root.children_recursive)
    spin_pivots = [o for o in children if o.name.endswith("_SpinPivot")]
    steer_pivots = [o for o in children if o.name.endswith("_SteerPivot")]
    required = (
        "Body_Side_Skin_1", "Body_Roof_Crowned", "Glass_Windshield",
        "Panel_Hood_Main", "Panel_Trunk_Main", "Body_Front_End_Panel",
        "Body_Rear_End_Panel", "Front_Bumper_Shell", "Rear_Bumper_Shell",
        "Front_Upper_Grille_Recess", "Headlamp_Clear_Lens_1",
        "Front_Fog_Lamp_Lens_1", "Front_Lower_Intake_Inner",
        "Rear_Lamp_Lower_Red_1", "Rear_Lamp_Outer_Glass_Cover_1",
        "Rear_Plate_BodyColour_Bezel", "Rear_Plate_Blue_Field",
        "Rear_Lamp_Upper_Clear_1", "Rear_Lamp_Amber_1",
        "Rear_Peugeot_Text", "Rear_Pars_Text",
        "Side_Protective_Moulding_1",
        "Front_Seat_Back_Driver", "Engine_Block"
    )
    missing = [name for name in required if bpy.data.objects.get(name) is None]
    assert len(spin_pivots) == 4, "Expected four independent wheel spin pivots"
    assert len(steer_pivots) == 4, "Expected four wheel steering carrier pivots"
    assert not missing, "Missing model parts: " + ", ".join(missing)
    assert abs((FRONT_AXLE_X - REAR_AXLE_X) - WHEELBASE) < .002
    assert abs(LENGTH - 4.498) < 1e-6 and abs(WIDTH - 1.704) < 1e-6
    assert abs(HEIGHT - 1.410) < 1e-6
    assert abs(FRONT_TRACK - 1.450) < 1e-6 and abs(REAR_TRACK - 1.443) < 1e-6
    assert abs(TIRE_WIDTH - .185) < 1e-6 and abs(TIRE_OUTER_RADIUS - .31075) < 1e-6
    assert abs(ARCH_RADIUS - .355) < 1e-6

    # Check that optics are physically behind a transparent, outermost lens.
    bpy.context.view_layer.update()
    def world_x_bounds(obj):
        corners=[obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
        return min(point.x for point in corners), max(point.x for point in corners)

    head_cover=bpy.data.objects["Headlamp_Clear_Lens_1"]
    assert head_cover.get("role","").startswith("transparent outer safety lens")
    head_material=head_cover.data.materials[0]
    assert "clear moulded lamp outer cover" in head_material.name
    head_shader=head_material.node_tree.nodes.get("Principled BSDF")
    assert head_shader is not None and abs(head_shader.inputs["Alpha"].default_value-.30)<.001
    head_cover_min,_=world_x_bounds(head_cover)
    front_optics=(
        "Headlamp_Outer_Reflector_1","Headlamp_Inner_Reflector_1",
        "Headlamp_Amber_Indicator_1","Headlamp_Inner_Bulb_1","Headlamp_Outer_Bulb_1"
    )
    front_optics_max=max(world_x_bounds(bpy.data.objects[name])[1] for name in front_optics)
    assert front_optics_max < head_cover_min-.001, (
        "Headlamp optics must sit behind the clear outer lens"
    )

    rear_cover=bpy.data.objects["Rear_Lamp_Outer_Glass_Cover_1"]
    assert rear_cover.get("role","").startswith("transparent outer safety lens")
    _,rear_cover_back=world_x_bounds(rear_cover)
    rear_internals=(
        "Rear_Lamp_Red_Lens_1","Rear_Lamp_Upper_Clear_1",
        "Rear_Lamp_Lower_Red_1","Rear_Lamp_Reverse_1","Rear_Lamp_Amber_1"
    )
    rear_inner_front=min(world_x_bounds(bpy.data.objects[name])[0] for name in rear_internals)
    assert rear_inner_front >= rear_cover_back-.001, (
        "Rear lamp chambers must remain behind the outer glass cover"
    )

    # Bumpers must contain real apertures; trim must not be a thick floating tube.
    front_bumper=bpy.data.objects["Front_Bumper_Shell"]
    rear_bumper_shell=bpy.data.objects["Rear_Bumper_Shell"]
    assert front_bumper.get("recessed_opening_Lower_Intake",False)
    assert front_bumper.get("recessed_opening_Fog_Lamp_1",False)
    assert front_bumper.get("recessed_opening_Fog_Lamp_-1",False)
    assert rear_bumper_shell.get("recessed_opening_Corner_Reflector_1",False)
    assert rear_bumper_shell.get("recessed_opening_Corner_Reflector_-1",False)
    moulding=bpy.data.objects["Side_Protective_Moulding_1"]
    assert moulding.type=="MESH", "Side rub strip must be a thin conforming panel, not a tube"
    assert bpy.data.objects["Rear_Peugeot_Text"].type=="FONT"
    assert bpy.data.objects["Rear_Pars_Text"].type=="FONT"
    assert bpy.data.objects.get("Front_Bumper_End_Insert_1") is None

    # Brakes are stationary relative to the carrier; dampers use the vertical Z axis.
    for axle in ("Front","Rear"):
        for side_name in ("Left","Right"):
            steer=bpy.data.objects["Wheel_"+axle+"_"+side_name+"_SteerPivot"]
            spin=bpy.data.objects["Wheel_"+axle+"_"+side_name+"_SpinPivot"]
            caliper=bpy.data.objects["Brake_Caliper_"+axle+"_"+side_name]
            assert spin.parent==steer and caliper.parent==steer
    # The side shell must be open through every wheel centre; otherwise
    # a geometrically correct tyre can still be buried behind a filled arch.
    for side,skin_name in ((-1,"Body_Side_Skin_-1"),(1,"Body_Side_Skin_1")):
        skin=bpy.data.objects[skin_name]
        inverse=skin.matrix_world.inverted()
        for axle,x in (("Front",FRONT_AXLE_X),("Rear",REAR_AXLE_X)):
            origin=Vector((x,side*1.15,WHEEL_CENTER_Z))
            direction=Vector((0,-side,0))
            hit,_,_,_=skin.ray_cast(inverse@origin,inverse.to_3x3()@direction,distance=1.0)
            assert not hit, (
                "Wheel arch is blocked by side skin: %s %s" % (axle,skin_name)
            )

    wheel_geometry={}
    for axle,x,half_track in (
        ("Front",FRONT_AXLE_X,FRONT_WHEEL_Y),
        ("Rear",REAR_AXLE_X,REAR_WHEEL_Y)
    ):
        for side_name,side in (("Left",-1),("Right",1)):
            tire=bpy.data.objects["Tire_"+axle+"_"+side_name]
            steer=bpy.data.objects["Wheel_"+axle+"_"+side_name+"_SteerPivot"]
            spin=bpy.data.objects["Wheel_"+axle+"_"+side_name+"_SpinPivot"]
            assert steer.parent==root, "Steer pivot must remain under the vehicle root"
            assert spin.parent==steer, "Spin pivot must remain under its steer pivot"
            assert tire.parent==spin, "Tyre must be attached to its independent spin pivot"
            bounds=[world_x_bounds(tire)]
            corners=[tire.matrix_world @ Vector(corner) for corner in tire.bound_box]
            minimum=Vector((min(p.x for p in corners),min(p.y for p in corners),min(p.z for p in corners)))
            maximum=Vector((max(p.x for p in corners),max(p.y for p in corners),max(p.z for p in corners)))
            centre=(minimum+maximum)*.5
            extents=maximum-minimum
            expected_centre=Vector((x,side*half_track,WHEEL_CENTER_Z))
            assert (centre-expected_centre).length<.003, (
                "Tyre centre is not aligned with its wheel pivot: %s measured=%s expected=%s" %
                (tire.name,tuple(centre),tuple(expected_centre))
            )
            assert abs(extents[0]-2*TIRE_OUTER_RADIUS)<.004, "Tyre X diameter is incorrect"
            assert abs(extents[1]-TIRE_WIDTH)<.004, "Tyre width is incorrect"
            assert abs(extents[2]-2*TIRE_OUTER_RADIUS)<.004, "Tyre Z diameter is incorrect"
            # A toroidal tyre's inner surface correctly points toward the
            # wheel centre. Test against the ellipse normal of its own tube
            # cross-section, not against the wheel-centre radial vector.
            outward_faces=0
            major=.2495
            section_radius=.06125
            half_width=TIRE_WIDTH*.5
            for poly in tire.data.polygons:
                point=tire.matrix_world @ poly.center
                normal=tire.matrix_world.to_3x3() @ poly.normal
                theta=math.atan2(point.z-WHEEL_CENTER_Z,point.x-x)
                tube_centre=Vector((
                    x+major*math.cos(theta),
                    side*half_track,
                    WHEEL_CENTER_Z+major*math.sin(theta)
                ))
                offset=point-tube_centre
                expected=Vector((
                    offset.x/(section_radius*section_radius),
                    offset.y/(half_width*half_width),
                    offset.z/(section_radius*section_radius)
                ))
                if normal.dot(expected)>0.0:
                    outward_faces+=1
            outward_ratio=outward_faces/max(1,len(tire.data.polygons))
            assert outward_ratio>.995, (
                "Tyre surface normals must face outward: %s %.4f" %
                (tire.name,outward_ratio)
            )
            wheel_geometry[axle+"_"+side_name]={
                "center_m":[round(v,4) for v in centre],
                "dimensions_m":[round(v,4) for v in extents]
            }

    for side_name in ("Left","Right"):
        front_damper=bpy.data.objects["Front_Strut_"+side_name]
        rear_damper=bpy.data.objects["Rear_Shock_"+side_name]
        assert front_damper.dimensions.z > front_damper.dimensions.x*3.0
        assert rear_damper.dimensions.z > rear_damper.dimensions.x*3.0

    side_skins = [bpy.data.objects["Body_Side_Skin_-1"], bpy.data.objects["Body_Side_Skin_1"]]
    side_normal_ratios={}
    for side,obj in zip((-1,1),side_skins):
        outward=sum(1 for poly in obj.data.polygons if poly.normal.y*side>0.0)
        ratio=outward/max(1,len(obj.data.polygons))
        side_normal_ratios[str(side)]=round(ratio,5)
        assert ratio>.995, (
            "Body side skin normals must face outward on side %s: %.4f" %
            (side,ratio)
        )
    measured_half_width = max(abs(vertex.co.y) for obj in side_skins for vertex in obj.data.vertices)
    assert abs(measured_half_width - WIDTH * .5) < .003, (
        "Outer body width does not match the IKCO dimension: %.4f m" % (measured_half_width * 2.0)
    )
    front_end=bpy.data.objects["Body_Front_End_Panel"]
    rear_end=bpy.data.objects["Body_Rear_End_Panel"]
    for name in ("Headlamp_-1","Headlamp_1","Fog_Lamp_-1","Fog_Lamp_1",
                 "Upper_Grille","Lower_Intake","Front_Plate"):
        assert front_end.get("recessed_opening_"+name,False), (
            "Front end skin is missing aperture: "+name
        )
    for name in ("Tail_Lamp_-1","Tail_Lamp_1","Bumper_Reflector_-1",
                 "Bumper_Reflector_1","Rear_Plate","Rear_Badge"):
        assert rear_end.get("recessed_opening_"+name,False), (
            "Rear end skin is missing aperture: "+name
        )

    # Verify actual through-holes by ray-casting through the applied Boolean mesh.
    def assert_end_skin_open(obj,label,y,z,outward_sign):
        origin=Vector((outward_sign*3.0,y,z))
        direction=Vector((-outward_sign,0,0))
        inverse=obj.matrix_world.inverted()
        origin_local=inverse@origin
        direction_local=inverse.to_3x3()@direction
        hit,_,_,_=obj.ray_cast(origin_local,direction_local,distance=2.0)
        assert not hit, "End-skin aperture is blocked by geometry: "+label

    for side in (-1,1):
        assert_end_skin_open(front_end,"front headlamp "+str(side),side*.575,.770,1)
        assert_end_skin_open(front_end,"front fog lamp "+str(side),side*.620,.410,1)
        assert_end_skin_open(rear_end,"rear lamp "+str(side),side*.600,.740,-1)
        assert_end_skin_open(rear_end,"rear bumper reflector "+str(side),side*.735,.415,-1)
    assert_end_skin_open(front_end,"front upper grille",0,.790,1)
    assert_end_skin_open(front_end,"front lower intake",0,.390,1)
    assert_end_skin_open(front_end,"front plate",0,.292,1)
    assert_end_skin_open(rear_end,"rear registration plate",0,.670,-1)
    assert_end_skin_open(rear_end,"rear badge",0,.835,-1)

    front_bumper = bpy.data.objects["Front_Bumper_Shell"]
    rear_bumper = bpy.data.objects["Rear_Bumper_Shell"]
    front_extent = max(vertex.co.x for vertex in front_bumper.data.vertices)
    rear_extent = min(vertex.co.x for vertex in rear_bumper.data.vertices)
    measured_length = front_extent - rear_extent
    assert abs(measured_length - LENGTH) < .002, (
        "Bumper-to-bumper length does not match the IKCO dimension: %.4f m" % measured_length
    )
    return {
        "root": ROOT,
        "measured_body_width_m": round(measured_half_width * 2.0, 4),
        "measured_bumper_length_m": round(measured_length, 4),
        "body_side_outward_normal_ratio": side_normal_ratios,
        "child_objects": len(children),
        "mesh_objects": sum(1 for o in children if o.type == "MESH"),
        "curve_objects": sum(1 for o in children if o.type == "CURVE"),
        "font_objects": sum(1 for o in children if o.type == "FONT"),
        "wheel_geometry": wheel_geometry,
        "wheel_arch_radius_m": ARCH_RADIUS,
        "wheel_spin_pivots": len(spin_pivots),
        "wheel_steer_pivots": len(steer_pivots),
        "dimensions_m": [LENGTH, WIDTH, HEIGHT],
        "wheelbase_m": WHEELBASE,
        "front_axle_x_m": FRONT_AXLE_X,
        "rear_axle_x_m": REAR_AXLE_X,
        "front_track_m": FRONT_TRACK,
        "rear_track_m": REAR_TRACK,
        "tire_spec": "185/65 R15"
    }

def build_scene():
    # REVIEW MODE: geometry is created in the Blender scene only.
    # No output directory, render file, .blend or .glb is written in this path.
    clear()
    m = materials()
    build_lower_body(m)
    build_greenhouse(m)
    build_doors_and_side_details(m)
    build_front_and_rear(m)
    build_wheels_and_suspension(m)
    build_engine_bay_and_exhaust(m)
    build_cabin_interior(m)
    build_wipers_and_small_details(m)
    build_preview()
    report = validate()
    root = bpy.data.objects[ROOT]
    root["review_scene_validation"] = "passed"
    root["review_scene_render_ready"] = True
    root["wheel_assemblies_validated"] = 4
    print("PEUGEOT PARS HIGH-DETAIL REVIEW SCENE READY")
    print(json.dumps(report, ensure_ascii=False))
    print("No files or output folders were created. Review the vehicle in the 3D Viewport.")
    return report

def export_glb(filepath):
    if not hasattr(bpy.ops.export_scene, "gltf"):
        bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
    root = bpy.data.objects[ROOT]
    # Blender curves (door seams, seals, mouldings, hoses) must become meshes
    # for reliable game-engine export. The editable .blend is saved before this step.
    curves = [obj for obj in list(root.children_recursive) if obj.type in {"CURVE", "FONT"}]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in curves:
        obj.select_set(True)
    if curves:
        bpy.context.view_layer.objects.active = curves[0]
        bpy.ops.object.convert(target="MESH")
    objects = [root] + list(root.children_recursive)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.export_scene.gltf(
        filepath=filepath, export_format="GLB", use_selection=True,
        export_apply=True, export_yup=True, export_cameras=False,
        export_lights=False, export_extras=True
    )
    assert os.path.isfile(filepath) and os.path.getsize(filepath) > 1000

def build_final():
    # FINAL EXPORT MODE: reached only when the user explicitly passes --final-export.
    os.makedirs(OUT, exist_ok=True)
    report = build_scene()
    glb = os.path.join(OUT, "Pishtaz_Peugeot_Pars_HighDetail.glb")
    blend = os.path.join(OUT, "Pishtaz_Peugeot_Pars_HighDetail.blend")
    preview = os.path.join(OUT, "Pishtaz_Peugeot_Pars_HighDetail.png")
    # Preserve editable curve-based details in the .blend before GLB mesh conversion.
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    export_glb(glb)
    if os.environ.get("PISHTAZ_RENDER_PREVIEW", "0") == "1":
        bpy.context.scene.render.filepath = preview
        bpy.ops.render.render(write_still=True)
    report["files"] = {
        "blend": os.path.basename(blend),
        "glb": os.path.basename(glb)
    }
    with open(os.path.join(OUT, "manifest.json"), "w", encoding="utf-8") as handle:
        json.dump(report, handle, ensure_ascii=False, indent=2)
    print("PEUGEOT PARS HIGH-DETAIL FINAL EXPORT PASSED")
    print(json.dumps(report, ensure_ascii=False))

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Review or explicitly export the Peugeot Pars model.")
    parser.add_argument("--final-export", action="store_true",
                        help="Write BLEND/GLB/preview/manifest. Requires explicit approval.")
    args, _unknown = parser.parse_known_args()
    if args.final_export:
        build_final()
    else:
        build_scene()
