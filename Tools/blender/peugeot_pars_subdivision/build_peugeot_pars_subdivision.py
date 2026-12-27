"""Subdivision-surface Peugeot Pars model builder for Pishtaz.

Builds an editable vehicle from quad control cages, explicit support loops,
and Catmull-Clark subdivision. Coordinates: +X front, Y width, +Z up.
Saves a native BLEND scene and exports a vehicle-only GLB.
"""
import bpy
import bmesh
import math
import os
from mathutils import Vector

ROOT_NAME = "PEUGEOT_PARS_REFERENCE"
LENGTH = 4.498
WIDTH = 1.704
HEIGHT = 1.410
WHEELBASE = 2.669
FRONT_AXLE_X = 1.338
REAR_AXLE_X = -1.331
FRONT_TRACK_Y = 0.725
REAR_TRACK_Y = 0.7215
TIRE_RADIUS = 0.31075
TIRE_WIDTH = 0.185
ARCH_RADIUS = 0.333

# x, half-width, upper deck height, shoulder height
STATIONS = [
    # Raised and continuously blended end closures carry the lamp assemblies.
    (-2.249, .680, .820, .780), (-2.205, .720, .825, .795),
    (-2.130, .755, .835, .805), (-2.000, .785, .845, .815),
    (-1.800, .805, .850, .825), (-1.550, .820, .860, .842),
    (-1.300, .830, .866, .850), (-.950, .842, .862, .848),
    (-.500, .848, .858, .844), (0.000, .852, .858, .844),
    (.500, .848, .860, .846), (.900, .840, .870, .850),
    (1.250, .832, .885, .860), (1.550, .815, .875, .848),
    (1.820, .790, .850, .820), (2.030, .755, .840, .810),
    (2.160, .720, .830, .800), (2.249, .675, .820, .780),
]


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for datablocks in (bpy.data.meshes, bpy.data.curves, bpy.data.materials,
                       bpy.data.cameras, bpy.data.lights):
        # Remove only unused datablocks to keep reruns deterministic.
        for block in list(datablocks):
            if block.users == 0:
                datablocks.remove(block)


def make_material(name, color, metallic=0.0, roughness=.35,
                  transmission=0.0, coat=0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1.0)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if "Transmission Weight" in bsdf.inputs:
            bsdf.inputs["Transmission Weight"].default_value = transmission
        if "Coat Weight" in bsdf.inputs:
            bsdf.inputs["Coat Weight"].default_value = coat
        if "Clear headlamp" in name and "Alpha" in bsdf.inputs:
            bsdf.inputs["Alpha"].default_value = .24
    if "Clear headlamp" in name and hasattr(mat, "surface_render_method"):
        try:
            mat.surface_render_method = "DITHERED"
        except Exception:
            pass
    return mat


def create_materials():
    return {
        "paint": make_material("Pars OEM solid white", (.80, .815, .82), .035, .27, 0, .30),
        "paint_dark": make_material("Painted white shadow trim", (.70, .72, .73), .04, .30),
        "glass": make_material("Smoked green-grey safety glass", (.075, .105, .11), .035, .22, .015),
        "rubber": make_material("Tyre rubber", (.026, .030, .032), 0, .82),
        "rubber2": make_material("Raised tyre sidewall", (.055, .060, .062), 0, .72),
        "black": make_material("Black exterior polymer", (.012, .015, .016), .02, .44),
        "grille": make_material("Front grille satin black", (.018, .022, .024), .15, .26),
        "chrome": make_material("Bright chrome", (.72, .76, .78), .82, .22),
        "alloy": make_material("Silver wheel alloy", (.61, .65, .68), .72, .27),
        "alloy_dark": make_material("Dark wheel recess", (.085, .095, .10), .55, .38),
        "headlamp": make_material("Headlamp reflector", (.83, .86, .86), .9, .16),
        "lens": make_material("Clear headlamp cover", (.60, .69, .73), .045, .075, .78),
        "red": make_material("Rear lamp red lens", (.55, .012, .022), .16, .20, .04),
        "red_dark": make_material("Deep red tail lamp cavity", (.16, .006, .012), .12, .24, .04),
        "amber": make_material("Rear indicator amber lens", (.95, .25, .018), .10, .22, .02),
        "white_lens": make_material("Reverse light lens", (.72, .78, .78), .08, .20, .02),
        "seat": make_material("Dark cabin upholstery", (.075, .085, .088), 0, .83),
        "interior": make_material("Dashboard charcoal", (.025, .031, .033), .02, .65),
        "plate": make_material("Registration plate", (.88, .89, .88), .04, .48),
        "glass_black": make_material("Window seals", (.008, .010, .011), 0, .55),
    }


def parent_root(obj):
    root = bpy.data.objects.get(ROOT_NAME)
    if root and obj != root and obj.parent is None:
        obj.parent = root
    return obj


def parent_keep_world(obj, parent):
    """Attach an object to a pivot without changing its world-space location."""
    bpy.context.view_layer.update()
    world_matrix = obj.matrix_world.copy()
    parent_world = parent.matrix_world.copy()
    obj.parent = parent
    obj.matrix_parent_inverse = parent_world.inverted()
    obj.matrix_world = world_matrix
    bpy.context.view_layer.update()
    return obj


def mesh_object(name, verts, faces, mat=None, smooth=True):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.validate()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if mat:
        mesh.materials.append(mat)
    if smooth:
        for poly in mesh.polygons:
            poly.use_smooth = True
    return parent_root(obj)


def curve_object(name, points, radius, mat, cyclic=False):
    data = bpy.data.curves.new(name + "_Curve", "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 18
    data.bevel_depth = radius
    data.bevel_resolution = 4
    spline = data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for p, co in zip(spline.points, points):
        p.co = (*co, 1.0)
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(mat)
    return parent_root(obj)


def cube_object(name, location, dimensions, mat, bevel=.01, rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("Soft manufactured edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    return parent_root(obj)


def sphere_object(name, location, scale, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth = True
    return parent_root(obj)


def cylinder_y(name, location, radius, depth, mat, vertices=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth,
        location=location, rotation=(math.pi / 2, 0, 0))
    obj = bpy.context.object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth = True
    bevel = obj.modifiers.new("Turned edge", "BEVEL")
    bevel.width = min(.003, depth * .15)
    bevel.segments = 2
    return parent_root(obj)


def lerp(a, b, t):
    return a + (b - a) * t


def station_values(x):
    """Non-uniform cubic-Hermite interpolation through measured body stations."""
    if x <= STATIONS[0][0]:
        return STATIONS[0][1:]
    if x >= STATIONS[-1][0]:
        return STATIONS[-1][1:]
    for k in range(len(STATIONS)-1):
        p0, p1 = STATIONS[k], STATIONS[k+1]
        if p0[0] <= x <= p1[0]:
            dx = p1[0]-p0[0]
            t = (x-p0[0])/dx
            t2, t3 = t*t, t*t*t
            h00, h10 = 2*t3-3*t2+1, t3-2*t2+t
            h01, h11 = -2*t3+3*t2, t3-t2
            values=[]
            for col in range(1,4):
                if k == 0:
                    m0=(STATIONS[1][col]-STATIONS[0][col])/(STATIONS[1][0]-STATIONS[0][0])
                else:
                    m0=(STATIONS[k+1][col]-STATIONS[k-1][col])/(STATIONS[k+1][0]-STATIONS[k-1][0])
                if k+1 == len(STATIONS)-1:
                    m1=(STATIONS[-1][col]-STATIONS[-2][col])/(STATIONS[-1][0]-STATIONS[-2][0])
                else:
                    m1=(STATIONS[k+2][col]-STATIONS[k][col])/(STATIONS[k+2][0]-STATIONS[k][0])
                values.append(h00*p0[col]+h10*dx*m0+h01*p1[col]+h11*dx*m1)
            return tuple(values)
    return STATIONS[-1][1:]


def catmull_rom(points, steps=7, closed=False):
    """Sample a C1-continuous Catmull-Rom spline through 2D/3D control points."""
    pts=[tuple(float(v) for v in p) for p in points]
    if len(pts)<2:
        return pts
    out=[]
    segment_count=len(pts) if closed else len(pts)-1
    for i in range(segment_count):
        if closed:
            p0,p1,p2,p3=pts[(i-1)%len(pts)],pts[i],pts[(i+1)%len(pts)],pts[(i+2)%len(pts)]
        else:
            p0=pts[max(0,i-1)]
            p1,p2=pts[i],pts[i+1]
            p3=pts[min(len(pts)-1,i+2)]
        for j in range(steps):
            t=j/steps
            t2,t3=t*t,t*t*t
            row=[]
            for d in range(len(p1)):
                row.append(.5*((2*p1[d])+(-p0[d]+p2[d])*t+
                    (2*p0[d]-5*p1[d]+4*p2[d]-p3[d])*t2+
                    (-p0[d]+3*p1[d]-3*p2[d]+p3[d])*t3))
            out.append(tuple(row))
    if not closed:
        out.append(pts[-1])
    return out


def rounded_polygon(points, radius, steps=5):
    """Small quadratic corner fillets; preserve straight runs and the outline shape."""
    pts=[Vector(p) for p in points]
    if len(pts)<3 or radius<=0:
        return [tuple(p) for p in pts]
    result=[]
    count=len(pts)
    for i,current in enumerate(pts):
        previous=pts[(i-1)%count]
        following=pts[(i+1)%count]
        incoming=(previous-current).normalized()
        outgoing=(following-current).normalized()
        r=min(radius,(previous-current).length*.28,(following-current).length*.28)
        start=current+incoming*r
        end=current+outgoing*r
        for j in range(steps+1):
            t=j/steps
            q=(1-t)*(1-t)*start+2*(1-t)*t*current+t*t*end
            result.append(tuple(q))
    return result



def wheel_arch_sill_height(x):
    """Lower body boundary follows the real wheel-arch arc on both axles."""
    height = .235
    for axle_x in (FRONT_AXLE_X, REAR_AXLE_X):
        dx = x - axle_x
        if abs(dx) < ARCH_RADIUS:
            arch_z = TIRE_RADIUS + math.sqrt(max(0.0, ARCH_RADIUS**2 - dx**2))
            height = max(height, arch_z)
    return height


def body_cross_profile(width, top_z, shoulder_z, x):
    """Half-section from the sill/arch edge over the shoulder to the crown."""
    sill_z = wheel_arch_sill_height(x)
    side_span = max(.08, shoulder_z - sill_z)
    crown_span = max(.025, top_z - shoulder_z)
    controls = [
        (width, sill_z),
        (.997 * width, sill_z + .045 * side_span),
        (.986 * width, sill_z + .30 * side_span),
        (.958 * width, sill_z + .66 * side_span),
        (.925 * width, shoulder_z),
        (.875 * width, shoulder_z + .24 * crown_span),
        (.760 * width, shoulder_z + .78 * crown_span),
        (.585 * width, top_z + .001),
        (.330 * width, top_z + .004),
        (0.0, top_z + .005),
    ]
    return catmull_rom(controls, steps=2)


def side_surface_y(x, z, sign, offset=0.0):
    """Map details onto the same curved control profile as the body cage."""
    width, top_z, shoulder_z = station_values(x)
    profile = body_cross_profile(width, top_z, shoulder_z, x)
    if z > top_z:
        t = min(1.0, max(0.0, (z - top_z) / max(1.345 - top_z, 1e-6)))
        y = lerp(.88 * width, .625, t)
    elif z <= profile[0][1]:
        y = width
    else:
        y = profile[-1][0]
        for (ya, za), (yb, zb) in zip(profile, profile[1:]):
            if za <= z <= zb:
                t = (z - za) / max(zb - za, 1e-6)
                y = lerp(ya, yb, t)
                break
    return sign * (y + offset)


def make_body_section(x):
    """Open transverse section: left sill -> crown -> right sill."""
    width, top_z, shoulder_z = station_values(x)
    positive = body_cross_profile(width, top_z, shoulder_z, x)
    return positive + [(-y, z) for y, z in reversed(positive[:-1])]


def body_support_stations():
    """Longitudinal support loops at pressed ends, shoulders, and wheel arches."""
    xs = {lerp(STATIONS[0][0], STATIONS[-1][0], i / 63.0) for i in range(64)}
    xs.update(row[0] for row in STATIONS)
    for end in (STATIONS[0][0], STATIONS[-1][0]):
        for inward in (.014, .032, .062, .105):
            xs.add(end + inward if end < 0 else end - inward)
    for axle_x in (FRONT_AXLE_X, REAR_AXLE_X):
        for dx in (
            -ARCH_RADIUS-.035, -ARCH_RADIUS-.014, -ARCH_RADIUS,
            -ARCH_RADIUS*.82, -ARCH_RADIUS*.58, -ARCH_RADIUS*.30, 0.0,
            ARCH_RADIUS*.30, ARCH_RADIUS*.58, ARCH_RADIUS*.82,
            ARCH_RADIUS, ARCH_RADIUS+.014, ARCH_RADIUS+.035,
        ):
            xs.add(axle_x + dx)
    return sorted(max(STATIONS[0][0], min(STATIONS[-1][0], x)) for x in xs)


def build_lower_body(mats):
    """All-quad body control cage with integrated wheel arches and Subdivision."""
    xs = body_support_stations()
    sections = [make_body_section(x) for x in xs]
    ring_size = len(sections[0])
    if any(len(section) != ring_size for section in sections):
        raise RuntimeError("Body control cage sections have inconsistent topology.")
    verts = [point for section in sections for point in section]
    faces = []
    for i in range(len(xs)-1):
        for j in range(ring_size-1):
            a = i * ring_size + j
            faces.append((a, a+1, a+ring_size+1, a+ring_size))

    body = mesh_object("Body_Lower_Shell", verts, faces, mats["paint"], True)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()

    subd = body.modifiers.new("Body — Catmull-Clark Subdivision (Control Cage)", "SUBSURF")
    subd.subdivision_type = "CATMULL_CLARK"
    subd.levels = 2
    subd.render_levels = 2

    shell = body.modifiers.new("Pressed steel shell gauge", "SOLIDIFY")
    shell.thickness = .012
    shell.offset = -.35
    shell.use_rim = True

    bevel = body.modifiers.new("Painted panel edge micro-bevel", "BEVEL")
    bevel.width = .0025
    bevel.segments = 2
    normals = body.modifiers.new("Weighted body normals", "WEIGHTED_NORMAL")
    normals.keep_sharp = True
    normals.weight = 45

    body["reference"] = "Six-view Peugeot Pars image supplied by user"
    body["overall_length_m"] = LENGTH
    body["overall_width_m"] = WIDTH
    body["overall_height_m"] = HEIGHT
    body["topology"] = "Quad-only longitudinal/transverse control cage"
    body["subdivision"] = "Catmull-Clark level 2; support loops retained"
    body["wheel_arches"] = "Integrated into lower boundary; no boolean cutters"
    body["control_stations"] = len(xs)
    body["cross_section_loops"] = ring_size
    return body

def polygon_panel(name, vertices, mat, thickness=.002, smooth=False):
    obj = mesh_object(name, vertices, [tuple(range(len(vertices)))], mat, smooth)
    if thickness:
        solid = obj.modifiers.new("Lens/panel thickness", "SOLIDIFY")
        solid.thickness = thickness
    return obj


def side_panel(name, points_xz, sign, mat, offset=.010, thickness=.002):
    # Closed Catmull-Rom outline gives the windows the rounded factory corners
    # visible in the user's side views. Concentric mesh rings create a crowned
    # glazing surface that follows the curved door skin.
    outline=rounded_polygon(points_xz,radius=.018,steps=5)
    area=sum(outline[i][0]*outline[(i+1)%len(outline)][1]-
             outline[(i+1)%len(outline)][0]*outline[i][1]
             for i in range(len(outline)))
    if area*sign>0:
        outline=list(reversed(outline))
    cx=sum(p[0] for p in outline)/len(outline)
    cz=sum(p[1] for p in outline)/len(outline)
    count=len(outline)
    rings=7
    verts=[(cx,side_surface_y(cx,cz,sign,offset)+sign*.006,cz)]
    faces=[]
    for ring in range(1,rings+1):
        r=ring/rings
        for px,pz in outline:
            x=cx+(px-cx)*r
            z=cz+(pz-cz)*r
            crown=.006*(1-r*r)
            y=side_surface_y(x,z,sign,offset)+sign*crown
            verts.append((x,y,z))
    for i in range(count):
        j=(i+1)%count
        faces.append((0,1+i,1+j))
    for ring in range(1,rings):
        inner=1+(ring-1)*count
        outer=1+ring*count
        for i in range(count):
            j=(i+1)%count
            face=(inner+i,outer+i,outer+j,inner+j)
            faces.append(face)
    obj=mesh_object(name,verts,faces,mat,True)
    bm=bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    solid=obj.modifiers.new("Curved safety glass thickness","SOLIDIFY")
    solid.thickness=thickness
    bevel=obj.modifiers.new("Rounded glazing edge","BEVEL")
    bevel.width=.002
    bevel.segments=2
    return obj


def side_window_seal(name, points_xz, sign, mat):
    outline=rounded_polygon(points_xz,radius=.018,steps=6)
    points=[(x,side_surface_y(x,z,sign,.020),z) for x,z in outline]
    return curve_object(name,points,.005,mat,True)


def pillar_surface(name, points_xz, sign, width, mat):
    """Pressed pillar strip with rounded thickness, not a cylinder-like tube."""
    path_points=catmull_rom(points_xz,steps=32)
    verts=[]
    across=5
    if len(path_points)<2:
        return None
    dx=path_points[-1][0]-path_points[0][0]
    dz=path_points[-1][1]-path_points[0][1]
    length=max(math.hypot(dx,dz),1e-6)
    nx,nz=dz/length,-dx/length
    for x,z in path_points:
        for j in range(across):
            lateral=(j/(across-1)-.5)*width
            xx=x+nx*lateral
            zz=z+nz*lateral
            yy=side_surface_y(xx,zz,sign,.016)
            verts.append((xx,yy,zz))
    faces=[]
    for i in range(len(path_points)-1):
        for j in range(across-1):
            a=i*across+j
            faces.append((a,a+1,a+across+1,a+across))
    obj=mesh_object(name,verts,faces,mat,True)
    bm=bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    solid=obj.modifiers.new("Pressed pillar thickness","SOLIDIFY")
    solid.thickness=.008
    bevel=obj.modifiers.new("Rounded pillar edge","BEVEL")
    bevel.width=.004
    bevel.segments=3
    return obj


def build_roof_surface(m):
    """Sculpted roof with longitudinal arch, transverse crown and rolled corners."""
    nx,ny=56,24
    verts,faces=[],[]
    for i in range(nx+1):
        u=i/nx
        raw_x=lerp(-.91,.43,u)
        center_x=-.24
        half_width=.612+.016*math.sin(math.pi*u)
        base_z=1.372-.018*u+.006*math.sin(math.pi*u)
        for j in range(ny+1):
            v=-1+2*j/ny
            corner_taper=.040*abs(v)**4
            x=center_x+(raw_x-center_x)*(1-corner_taper)
            crown=.030*(1-v*v)
            shoulder_roll=.009*(abs(v)**6)
            longitudinal_bow=.003*math.sin(math.pi*u)
            z=base_z+crown-shoulder_roll+longitudinal_bow
            y=half_width*v
            verts.append((x,y,z))
    stride=ny+1
    for i in range(nx):
        for j in range(ny):
            a=i*stride+j
            face=(a,a+1,a+stride+1,a+stride)
            faces.append(tuple(reversed(face)))
    obj=mesh_object("Roof_Outer_Skin",verts,faces,m["paint"],True)
    bm=bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    solid=obj.modifiers.new("Roof panel gauge","SOLIDIFY")
    solid.thickness=.012
    sub=obj.modifiers.new("Roof crown smoothing","SUBSURF")
    sub.levels=2
    sub.render_levels=2
    return obj


def x_panel(name, x, center_y, center_z, width, height, shape, sign,
            mat, thickness=.006):
    # Scanline-filled rounded polygon. A regular quad grid gives continuous
    # curved highlights instead of radial/fan shading across lamp and plate faces.
    outline=rounded_polygon(shape,radius=.085,steps=5)
    v_min=min(v for u,v in outline)
    v_max=max(v for u,v in outline)
    nu,nv=40,24
    rows=[]
    for j in range(nv+1):
        v=v_min+1e-4+(v_max-v_min-2e-4)*j/nv
        hits=[]
        for i,p0 in enumerate(outline):
            p1=outline[(i+1)%len(outline)]
            u0,v0=p0
            u1,v1=p1
            if (v0<=v<v1) or (v1<=v<v0):
                t=(v-v0)/(v1-v0)
                hits.append(lerp(u0,u1,t))
        if len(hits)>=2:
            rows.append((v,min(hits),max(hits)))
    assert len(rows)>=nv-1, "Rounded fascia outline could not be scanline-filled: "+name
    verts=[]
    for v,u_left,u_right in rows:
        for i in range(nu+1):
            u=lerp(u_left,u_right,i/nu)
            crown=.018*(1-u*u)*(0.75+0.25*(1-v*v))
            x_front=x+sign*(crown+thickness*.5)
            verts.append((x_front,center_y+u*width*.5,center_z+v*height*.5))
    faces=[]
    stride=nu+1
    for j in range(len(rows)-1):
        for i in range(nu):
            a=j*stride+i
            face=(a,a+1,a+stride+1,a+stride)
            faces.append(face if sign>0 else tuple(reversed(face)))
    obj=mesh_object(name,verts,faces,mat,True)
    solid=obj.modifiers.new("Fascia panel gauge","SOLIDIFY")
    solid.thickness=thickness
    bevel=obj.modifiers.new("Soft fascia panel edge","BEVEL")
    bevel.width=min(.004,thickness*.22)
    bevel.segments=3
    obj.location.x+=sign*.002
    return obj


def curved_patch(name, corners, mat, nx=24, ny=12, crown=.012, thickness=.004):
    p00, p10, p11, p01 = [Vector(p) for p in corners]
    normal = (p10 - p00).cross(p01 - p00)
    if normal.length:
        normal.normalize()
    verts = []
    for j in range(ny + 1):
        v = j / ny
        for i in range(nx + 1):
            u = i / nx
            p = (p00 * ((1-u)*(1-v)) + p10 * (u*(1-v)) +
                 p11 * (u*v) + p01 * ((1-u)*v))
            p += normal * (crown * math.sin(math.pi*u) * math.sin(math.pi*v))
            verts.append(tuple(p))
    faces = []
    stride = nx + 1
    for j in range(ny):
        for i in range(nx):
            a = j * stride + i
            faces.append((a, a+1, a+stride+1, a+stride))
    obj = mesh_object(name, verts, faces, mat, True)
    if thickness:
        solid = obj.modifiers.new("Safety glass thickness", "SOLIDIFY")
        solid.thickness = thickness
    return obj


def build_greenhouse(m):
    # Sculpted roof mesh replaces the old flat four-corner roof slab.
    build_roof_surface(m)

    curved_patch("Front_Windshield",
        ((.963,-.665,.895),(.963,.665,.895),(.435,.605,1.335),(.435,-.605,1.335)),
        m["glass"], 32, 18, .018, .006)
    curved_patch("Rear_Backlight",
        ((-1.305,-.655,.895),(-1.305,.655,.895),(-.895,.595,1.335),(-.895,-.595,1.335)),
        m["glass"], 32, 18, .014, .006)

    for sign in (-1, 1):
        # Side windows are tapered trapezoids matching the six-view reference.
        front_window = ((.745,.925),(.415,1.305),(-.285,1.305),(-.285,.925))
        rear_window = ((-.405,.925),(-.405,1.305),(-.875,1.305),(-1.245,.925))
        side_panel("Front_Door_Glass_" + str(sign),
            front_window, sign, m["glass"], .009, .003)
        side_panel("Rear_Door_Glass_" + str(sign),
            rear_window, sign, m["glass"], .009, .003)
        side_window_seal("Front_Door_Glass_Seal_"+str(sign),front_window,sign,m["glass_black"])
        side_window_seal("Rear_Door_Glass_Seal_"+str(sign),rear_window,sign,m["glass_black"])

        # A/C pillars are pressed painted strips; B pillar is a narrow black insert.
        pillar_surface("A_Pillar_"+str(sign),((.970,.875),(.435,1.345)),sign,.052,m["paint"])
        pillar_surface("C_Pillar_"+str(sign),((-1.315,.875),(-.905,1.345)),sign,.055,m["paint"])
        pillar_surface("B_Pillar_"+str(sign),((-.345,.890),(-.345,1.345)),sign,.034,m["black"])

        # Window base and roof seals, door glass divisions.
        curve_object("Window_Belt_Seal_" + str(sign),
            [(x, side_surface_y(x,.918,sign,.014), .918) for x in
             (.72,.45,.10,-.25,-.40,-.72,-.98,-1.23)], .006, m["glass_black"])
        curve_object("Roof_Gutter_" + str(sign),
            [(x, sign*.655, 1.355 + .025*(1-abs(x+.24)/1.2))
             for x in (.42,.10,-.25,-.55,-.90)], .006, m["black"])

    # Front and rear screen seals.
    for label, points in (
        ("Front", ((.976,-.67,.895),(.435,-.61,1.335),(.435,.61,1.335),(.976,.67,.895))),
        ("Rear", ((-1.315,-.66,.895),(-.895,-.60,1.335),(-.895,.60,1.335),(-1.315,.66,.895))),
    ):
        curve_object(label + "_Glass_Seal", points, .012, m["glass_black"], True)

    # A low rear antenna is placed near the back of the roof, as in the reference.
    curve_object("Roof_Antenna", [(-.72,0,1.395),(-.82,0,1.54)], .006, m["black"])
    sphere_object("Roof_Antenna_Base", (-.72,0,1.395), (.035,.035,.012), m["black"])


def build_wheels(m):
    for axle, x, track, steerable in (
        ("Front", FRONT_AXLE_X, FRONT_TRACK_Y, True),
        ("Rear", REAR_AXLE_X, REAR_TRACK_Y, False),
    ):
        for sign, side in ((-1,"Left"),(1,"Right")):
            hub = Vector((x, sign*track, TIRE_RADIUS))
            steer = bpy.data.objects.new("Wheel_%s_%s_SteerPivot"%(axle,side), None)
            bpy.context.collection.objects.link(steer)
            steer.location = hub
            steer.empty_display_type = "CIRCLE"
            steer.empty_display_size = .08
            parent_root(steer)
            spin = bpy.data.objects.new("Wheel_%s_%s_SpinPivot"%(axle,side), None)
            bpy.context.collection.objects.link(spin)
            spin.location = hub
            spin.empty_display_type = "CIRCLE"
            spin.empty_display_size = .055
            parent_keep_world(spin, steer)

            # Custom elliptical torus section: realistic tyre sidewall width and shoulder.
            verts, faces = [], []
            around, section = 80, 24
            major, radial, half_width = .247, .06375, .086
            for i in range(around):
                a = 2*math.pi*i/around
                for j in range(section):
                    b = 2*math.pi*j/section
                    r = major + radial*math.cos(b)
                    yy = sign*(track + half_width*math.sin(b))
                    verts.append((x+r*math.cos(a), yy,
                                  TIRE_RADIUS+r*math.sin(a)))
            for i in range(around):
                for j in range(section):
                    a=i*section+j
                    b=i*section+(j+1)%section
                    c=((i+1)%around)*section+(j+1)%section
                    d=((i+1)%around)*section+j
                    faces.append((a,b,c,d))
            tyre = mesh_object("Tire_%s_%s"%(axle,side), verts, faces, m["rubber"], True)
            parent_keep_world(tyre, spin)

            # Raised sidewall bead and alloy rim sit on the outer face of each wheel.
            outer_y = sign*(track + .086)
            bead = cylinder_y("Tyre_Bead_%s_%s"%(axle,side),
                              (x, outer_y-sign*.012, TIRE_RADIUS), .245, .012, m["rubber2"])
            parent_keep_world(bead, spin)
            disc = cylinder_y("Wheel_Disc_%s_%s"%(axle,side),
                              (x, outer_y+sign*.005, TIRE_RADIUS), .190, .018, m["alloy_dark"])
            parent_keep_world(disc, spin)
            rim = cylinder_y("Wheel_Rim_%s_%s"%(axle,side),
                             (x, outer_y+sign*.016, TIRE_RADIUS), .168, .018, m["alloy"])
            parent_keep_world(rim, spin)
            hubcap = cylinder_y("Wheel_Centre_%s_%s"%(axle,side),
                                (x, outer_y+sign*.028, TIRE_RADIUS), .052, .020, m["chrome"])
            parent_keep_world(hubcap, spin)

            # Five sculpted spokes, laid out radially in the wheel plane.
            for k in range(5):
                angle = 2*math.pi*k/5
                px = x + .092*math.cos(angle)
                pz = TIRE_RADIUS + .092*math.sin(angle)
                spoke = cube_object("Wheel_Spoke_%s_%s_%d"%(axle,side,k),
                    (px, outer_y+sign*.030, pz), (.145,.020,.034), m["alloy"],
                    .010, (0,-angle,0))
                parent_keep_world(spoke, spin)
            if axle == "Front":
                caliper = cube_object("Front_Brake_Caliper_"+side,
                    (x+.12, track*sign, TIRE_RADIUS), (.065,.075,.16), m["amber"], .012)
                parent_keep_world(caliper, steer)


def build_side_details(m):
    for sign in (-1,1):
        # Shoulder and lower door creases are embossed into the curved body side.
        shoulder=[]
        lower=[]
        for i in range(81):
            x=lerp(-1.82,1.82,i/80)
            z1=.665+.008*math.cos(x*1.35)
            z2=.315+.006*math.cos(x*1.10)
            shoulder.append((x,side_surface_y(x,z1,sign,.006),z1))
            lower.append((x,side_surface_y(x,z2,sign,.004),z2))
        curve_object("Shoulder_Character_Line_"+str(sign),shoulder,.0035,m["paint_dark"])
        curve_object("Lower_Door_Character_Line_"+str(sign),lower,.0025,m["paint_dark"])

        # Front and rear bumper shells return around the fender corners.
        front_return=[]
        rear_return=[]
        for i in range(25):
            t=i/24
            xf=lerp(1.93,2.205,t)
            xr=lerp(-1.93,-2.205,t)
            front_return.append((xf,side_surface_y(xf,.445,sign,.020),.445))
            rear_return.append((xr,side_surface_y(xr,.440,sign,.020),.440))
        curve_object("Front_Bumper_Side_Return_"+str(sign),front_return,.018,m["black"])
        curve_object("Rear_Bumper_Side_Return_"+str(sign),rear_return,.018,m["black"])

        # Continuous black body-side moulding follows the curved door surface.
        moulding = []
        for i in range(61):
            x = lerp(-1.90, 1.88, i/60)
            z = .485 + .006*math.cos(x*1.1)
            moulding.append((x, side_surface_y(x,z,sign,.017), z))
        curve_object("Side_Protective_Moulding_"+str(sign), moulding, .018, m["black"])

        # Door shuts are lines on the actual curved side surface, never large box panels.
        for label, x, z0, z1 in (
            ("Front_Front", .69, .255, .83),
            ("B_Pillar", -.365, .255, .84),
            ("Rear_Rear", -1.285, .255, .82),
        ):
            pts=[]
            for i in range(20):
                z=lerp(z0,z1,i/19)
                xx=x + .018*math.sin((z-z0)/(z1-z0)*math.pi)
                pts.append((xx,side_surface_y(xx,z,sign,.018),z))
            curve_object("Door_Shut_"+label+"_"+str(sign),pts,.0035,m["glass_black"])

        # Door handles, with a dark recess and bright pull surface.
        for x in (.20,-.83):
            y=side_surface_y(x,.705,sign,.021)
            cube_object("Door_Handle_Recess_%s_%.2f"%(sign,x),
                (x,y,.705),(.145,.012,.040),m["black"],.014)
            cube_object("Door_Handle_%s_%.2f"%(sign,x),
                (x+.006,y+sign*.009,.707),(.095,.012,.014),m["chrome"],.006)

        # Wheel-arch lips: thin arcs conform to both fenders.
        for axle,x in (("Front",FRONT_AXLE_X),("Rear",REAR_AXLE_X)):
            points=[]
            for i in range(45):
                a=math.radians(8+164*i/44)
                xx=x+ARCH_RADIUS*math.cos(a)
                zz=TIRE_RADIUS+ARCH_RADIUS*math.sin(a)
                points.append((xx,side_surface_y(xx,zz,sign,.018),zz))
            curve_object("Wheel_Arch_Lip_%s_%s"%(axle,sign),points,.009,m["paint_dark"])

        # Side indicators and lower sill moulding.
        cube_object("Side_Indicator_"+str(sign),
            (1.56,side_surface_y(1.56,.68,sign,.02),.68),(.085,.012,.035),m["amber"],.012)
        curve_object("Lower_Sill_Trim_"+str(sign),
            [(x,side_surface_y(x,.245,sign,.016),.245) for x in
             (-1.75,-1.25,-.6,0,.65,1.25,1.70)], .012,m["black"])


def build_front_rear(m):
    front_shape = [(-1,-.72),(-.86,-1),(.82,-1),(1,-.70),(.96,.72),(.82,1),(-.86,1),(-1,.68)]
    rear_shape = [(-1,-.70),(-.88,-1),(.88,-1),(1,-.68),(.95,.75),(.78,1),(-.80,1),(-1,.70)]

    # Front bumper upper band and lower lip wrap across the nose.
    x_panel("Front_Bumper_Black_Band",2.204,0,.445,1.58,.145,front_shape,1,m["black"],.050)
    x_panel("Front_Bumper_White_Valance",2.201,0,.310,1.56,.125,front_shape,1,m["paint"],.055)
    x_panel("Front_Lower_Intake",2.223,0,.320,.93,.060,
        [(-1,-1),(-.94,-.65),(.94,-.65),(1,-1),(1,1),(-1,1)],1,m["grille"],.012)

    # Upper grille and chrome bars; simple, correctly placed, recognisable fascia.
    x_panel("Front_Upper_Grille",2.222,0,.710,.680,.105,
        [(-1,-1),(-.92,-.72),(.92,-.72),(1,-1),(1,1),(-1,1)],1,m["grille"],.012)
    for z in (.680,.720,.750):
        curve_object("Front_Grille_Chrome_"+str(z),
            [(2.238,lerp(-.30,.30,i/24),z+.003*(1-(2*i/24-1)**2))
             for i in range(25)],.004,m["chrome"])
    cube_object("Peugeot_Front_Badge",(2.242,0,.710),(.018,.105,.092),m["chrome"],.018)

    # Front headlamps: individual clear covers, reflectors and amber indicator cells.
    lens_shape=[(-1,-.78),(-.86,-1),(.72,-1),(1,-.68),(.93,.68),(.76,1),(-.82,.94),(-1,.68)]
    for sign,side in ((-1,"Left"),(1,"Right")):
        x_panel("Headlamp_Black_Bezel_"+side,2.200,sign*.515,.748,.445,.182,
                lens_shape,1,m["chrome"],.012)
        x_panel("Headlamp_Outer_Lens_"+side,2.225,sign*.515,.748,.425,.158,
                lens_shape,1,m["lens"],.004)
        # Faceted reflector cups and a narrow amber indicator cell inside each lens.
        for j,dy in enumerate((-.105,0,.105)):
            sphere_object("Headlamp_Reflector_%s_%d"%(side,j),
                (2.235,sign*.515+dy,.750),(.009,.050,.043),m["headlamp"])
        cube_object("Front_Indicator_"+side,
            (2.235,sign*.675,.748),(.010,.030,.078),m["amber"],.012)
        x_panel("Front_Fog_Lamp_"+side,2.223,sign*.535,.315,.155,.066,
            [(-1,-.7),(-.8,-1),(.8,-1),(1,-.7),(1,.7),(.8,1),(-.8,1),(-1,.7)],
            1,m["lens"],.012)
        # Front plate block retained as a blank placeholder for the game.
    x_panel("Front_Registration_Plate",2.223,0,.505,.390,.080,
        [(-1,-1),(1,-1),(1,1),(-1,1)],1,m["black"],.012)

    # Rear fascia follows the same broad shoulders and black bumper band.
    x_panel("Rear_Bumper_Black_Band",-2.204,0,.440,1.58,.145,rear_shape,-1,m["black"],.050)
    x_panel("Rear_Bumper_White_Valance",-2.201,0,.305,1.56,.125,rear_shape,-1,m["paint"],.050)
    x_panel("Rear_Plate_Recess",-2.208,0,.685,.468,.145,
        [(-1,-1),(1,-1),(1,1),(-1,1)],-1,m["paint_dark"],.009)
    x_panel("Rear_Registration_Plate",-2.210,0,.685,.440,.125,
        [(-1,-1),(1,-1),(1,1),(-1,1)],-1,m["plate"],.012)

    for sign,side in ((-1,"Left"),(1,"Right")):
        rear_lamp_shape=[(-1,-.76),(-.88,-1),(.90,-1),(1,-.72),(.94,.82),(.78,1),(-.84,1),(-1,.70)]
        x_panel("Rear_Lamp_Black_Bezel_"+side,-2.215,sign*.525,.735,.378,.190,
            rear_lamp_shape,-1,m["black"],.012)
        # Dark-red cavity behind individually moulded red, amber and reverse sections.
        x_panel("Rear_Lamp_Cavity_"+side,-2.205,sign*.525,.735,.340,.165,
            [(-1,-.76),(-.88,-1),(.90,-1),(1,-.72),(.94,.82),(.78,1),(-.84,1),(-1,.70)],
            -1,m["red_dark"],.016)
        x_panel("Rear_Lamp_Upper_Red_"+side,-2.223,sign*.525,.785,.305,.052,
            [(-1,-.7),(-.85,-1),(.85,-1),(1,-.7),(1,.7),(.85,1),(-.85,1),(-1,.7)],
            -1,m["red"],.006)
        x_panel("Rear_Lamp_Lower_Red_"+side,-2.223,sign*.525,.681,.305,.040,
            [(-1,-.7),(-.85,-1),(.85,-1),(1,-.7),(1,.7),(.85,1),(-.85,1),(-1,.7)],
            -1,m["red"],.006)
        x_panel("Rear_Lamp_Reverse_"+side,-2.223,sign*.525,.750,.285,.022,
            [(-1,-1),(1,-1),(1,1),(-1,1)],-1,m["white_lens"],.004)
        x_panel("Rear_Lamp_Amber_"+side,-2.223,sign*.525,.720,.285,.022,
            [(-1,-1),(1,-1),(1,1),(-1,1)],-1,m["amber"],.004)

    # Rear lettering and central badge.
    def rear_text(name, body, y, z, size):
        data=bpy.data.curves.new(name+"_Font","FONT")
        data.body=body
        data.size=size
        data.align_x="CENTER"
        data.align_y="CENTER"
        data.extrude=.0005
        obj=bpy.data.objects.new(name,data)
        bpy.context.collection.objects.link(obj)
        obj.location=(-2.245,y,z)
        obj.rotation_euler=(math.pi/2,0,-math.pi/2)
        data.materials.append(m["black"])
        parent_root(obj)
    rear_text("Rear_Peugeot_Lettering","PEUGEOT",.205,.825,.032)
    rear_text("Rear_Pars_Lettering","PARS",-.205,.825,.036)
    sphere_object("Rear_Lion_Badge",(-2.245,0,.824),(.012,.043,.043),m["chrome"])

    # Front/rear fog/reflector inserts and exhaust outlet.
    for sign in (-1,1):
        x_panel("Rear_Bumper_Reflector_"+str(sign),-2.221,sign*.635,.405,.145,.045,
            [(-1,-1),(1,-1),(1,1),(-1,1)],-1,m["red"],.008)
    cylinder_y("Exhaust_Outlet",(-2.210,-.44,.205),.040,.085,m["chrome"],32)


def build_mirrors_and_cabin(m):
    for sign, side in ((-1,"Left"),(1,"Right")):
        cube_object("Side_Mirror_Housing_"+side,
            (.835,sign*.935,1.005),(.145,.112,.075),m["paint"],.034)
        cube_object("Side_Mirror_Glass_"+side,
            (.846,sign*1.005,1.005),(.102,.014,.050),m["glass"],.022)
        curve_object("Mirror_Mount_"+side,
            [(.78,sign*.82,.93),(.84,sign*.89,.98)],.020,m["black"])

    # Cabin silhouettes are deliberately restrained and kept below the glazing.
    cube_object("Dashboard",(0.52,0,.765),(.42,1.30,.12),m["interior"],.05)
    cube_object("Rear_Parcel_Shelf",(-1.23,0,.78),(.22,1.22,.07),m["interior"],.03)
    for sign in (-1,1):
        for x in (.24,-.67):
            cube_object("Seat_Base_%s_%.2f"%(sign,x),(x,sign*.30,.49),(.43,.48,.13),m["seat"],.07)
            cube_object("Seat_Back_%s_%.2f"%(sign,x),(x-.04,sign*.30,.70),(.14,.46,.43),m["seat"],.06,
                (0,-.08,0))
            sphere_object("Seat_Headrest_%s_%.2f"%(sign,x),(x-.10,sign*.30,.985),(.10,.19,.12),m["seat"])


def build_antenna_trim_and_wipers(m):
    for sign in (-1,1):
        # Wiper blades rest on the lower windscreen, not in mid-air.
        curve_object("Windscreen_Wiper_"+str(sign),
            [(.965,sign*.09,.910),(.970,sign*.38,.924),(.958,sign*.57,.915)],
            .009,m["black"])
    # Subtle hood and trunk shut-lines, following their curved surfaces.
    for x,label in ((1.38,"Hood"),(-1.55,"Trunk")):
        pts=[]
        for i in range(41):
            y=lerp(-.66,.66,i/40)
            w,top,shoulder=station_values(x)
            z=top+.004*(1-(y/w)**2)
            pts.append((x,y,z+.004))
        curve_object(label+"_Shut_Line",pts,.0035,m["glass_black"])


def setup_render(m):
    scene=bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x=1920
    scene.render.resolution_y=1080
    scene.render.resolution_percentage=100
    scene.render.image_settings.file_format="PNG"
    scene.render.film_transparent=False
    scene.render.filepath="/tmp/peugeot-pars-reference-preview.png"
    try:
        scene.eevee.taa_render_samples=64
    except Exception:
        pass
    world=bpy.data.worlds.new("Pars neutral studio") if not bpy.data.worlds else bpy.data.worlds[0]
    scene.world=world
    world.use_nodes=True
    world.node_tree.nodes["Background"].inputs["Color"].default_value=(.66,.69,.72,1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value=.30

    bpy.ops.mesh.primitive_plane_add(size=200, location=(0,0,.015))
    floor=bpy.context.object
    floor.name="Studio_Ground"
    floor.data.materials.append(make_material("Studio matte floor",(.70,.72,.74),0,.86))

    def area(name, location, power, size, target):
        bpy.ops.object.light_add(type="AREA", location=location)
        light=bpy.context.object
        light.name=name
        light.data.energy=power
        light.data.shape="DISK"
        light.data.size=size
        light.rotation_euler=(Vector(target)-light.location).to_track_quat("-Z","Y").to_euler()
    area("Large key softbox",(4.0,-4.5,6.0),300,5.0,(0,0,.65))
    area("Rear fill softbox",(-4.0,2.8,4.5),220,4.0,(0,0,.70))
    area("Side strip softbox",(0,-5.0,2.8),160,3.0,(0,0,.70))

    bpy.ops.object.camera_add(location=(5.6,-7.2,3.0))
    camera=bpy.context.object
    camera.name="Review_Camera"
    camera.data.lens=55
    target=Vector((0,0,.73))
    camera.rotation_euler=(target-camera.location).to_track_quat("-Z","Y").to_euler()
    scene.camera=camera
    scene.view_settings.view_transform="Standard"
    scene.view_settings.look="Medium High Contrast"
    scene.view_settings.exposure=0
    scene.view_settings.gamma=1


def render_review_views():
    """Render a six-view inspection set to the model's output/review folder."""
    scene = bpy.context.scene
    camera = scene.camera
    output_dir = os.environ.get("PISHTAZ_OUTPUT_DIR")
    if not output_dir:
        script_file = globals().get("__file__")
        script_dir = os.path.dirname(os.path.abspath(script_file)) if script_file else bpy.path.abspath("//")
        output_dir = os.path.join(script_dir, "output")
    review_dir = os.path.join(output_dir, "review")
    os.makedirs(review_dir, exist_ok=True)

    old_resolution = (scene.render.resolution_x, scene.render.resolution_y,
                      scene.render.resolution_percentage)
    old_filepath = scene.render.filepath
    old_lens = camera.data.lens
    old_type = camera.data.type
    old_ortho = camera.data.ortho_scale

    scene.render.resolution_x = 1920
    scene.render.resolution_y = 1080
    scene.render.resolution_percentage = 100
    try:
        scene.eevee.taa_render_samples = 64
    except Exception:
        pass

    views = (
        ("front-three-quarter", (5.8, -7.2, 3.0), (0, 0, .72), 58, "PERSP"),
        ("left-side-profile", (0, -9.0, 1.95), (0, 0, .72), 58, "ORTHO"),
        ("rear-three-quarter", (-5.7, -7.2, 3.0), (0, 0, .72), 58, "PERSP"),
        ("front", (8.0, 0, 1.9), (0, 0, .72), 58, "ORTHO"),
        ("rear", (-8.0, 0, 1.9), (0, 0, .72), 58, "ORTHO"),
        ("right-side-profile", (0, 9.0, 1.95), (0, 0, .72), 58, "ORTHO"),
    )
    try:
        for label, location, target, lens, camera_type in views:
            camera.location = location
            camera.data.lens = lens
            camera.data.type = camera_type
            if camera_type == "ORTHO":
                camera.data.ortho_scale = 5.65 if "side-profile" in label else 5.15
            camera.rotation_euler = (Vector(target)-camera.location).to_track_quat("-Z","Y").to_euler()
            scene.render.filepath = os.path.join(review_dir, "Peugeot_Pars_" + label + ".png")
            bpy.ops.render.render(write_still=True)
            print("PISHTAZ_REVIEW_RENDER:", label, scene.render.filepath)
    finally:
        scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = old_resolution
        scene.render.filepath = old_filepath
        camera.data.lens = old_lens
        camera.data.type = old_type
        camera.data.ortho_scale = old_ortho

def validate_scene(body):
    root=bpy.data.objects.get(ROOT_NAME)
    assert root, "Root collection object missing"
    assert root.get("source_reference_library_path")=="/Project References/Pishtaz/Peugeot Pars/multi-angle-reference.png", "Six-view library reference is not recorded on the vehicle root"
    assert abs(body.dimensions.x-LENGTH) < .03, "Lower body length is outside tolerance"
    front_bumper=bpy.data.objects["Front_Bumper_Black_Band"]
    rear_bumper=bpy.data.objects["Rear_Bumper_Black_Band"]
    front_extent=max(v.co.x for v in front_bumper.data.vertices)+front_bumper.location.x
    rear_extent=min(v.co.x for v in rear_bumper.data.vertices)+rear_bumper.location.x
    bumper_length=front_extent-rear_extent
    assert abs(bumper_length-LENGTH)<.002, "Bumper-to-bumper length %.4f m does not match %.3f m" % (bumper_length,LENGTH)
    assert len([o for o in bpy.data.objects if o.name.startswith("Tire_")]) == 4, "Expected four tyres"
    assert len([o for o in bpy.data.objects if "SpinPivot" in o.name]) == 4, "Expected four spin pivots"
    assert len([o for o in bpy.data.objects if "SteerPivot" in o.name]) == 4, "Expected four steer pivots"
    assert not any("Door_Skin" in o.name for o in bpy.data.objects), "Flat door skins are forbidden"
    assert all(len(poly.vertices) == 4 for poly in body.data.polygons), "Body control cage must contain quads only"
    body_subd = next((mod for mod in body.modifiers if mod.type == "SUBSURF"), None)
    assert body_subd is not None and body_subd.levels == 2, "Body Catmull-Clark subdivision modifier is missing"
    assert not any(mod.type == "BOOLEAN" for mod in body.modifiers), "Body must not rely on destructive wheel-arch booleans"
    bpy.context.view_layer.update()
    for axle, x, track in (("Front",FRONT_AXLE_X,FRONT_TRACK_Y),("Rear",REAR_AXLE_X,REAR_TRACK_Y)):
        for side, sign in (("Left",-1),("Right",1)):
            tire=bpy.data.objects["Tire_%s_%s"%(axle,side)]
            spin=bpy.data.objects["Wheel_%s_%s_SpinPivot"%(axle,side)]
            assert tire.parent == spin, "Tyre is not connected to its spin pivot"
            hub=spin.matrix_world.translation
            assert abs(hub.x-x)<.002 and abs(hub.y-sign*track)<.002 and abs(hub.z-TIRE_RADIUS)<.002, "Wheel pivot is displaced"
            bounds=[tire.matrix_world @ Vector(corner) for corner in tire.bound_box]
            center=Vector(((min(v.x for v in bounds)+max(v.x for v in bounds))*.5,
                           (min(v.y for v in bounds)+max(v.y for v in bounds))*.5,
                           (min(v.z for v in bounds)+max(v.z for v in bounds))*.5))
            assert abs(center.x-x)<.015 and abs(center.y-sign*track)<.015 and abs(center.z-TIRE_RADIUS)<.015, "Tyre mesh is displaced from hub"
    print("PARS_REFERENCE_VALIDATION_PASS",
          {"length_m":round(body.dimensions.x,3),"bumper_length_m":round(bumper_length,3),
           "objects":len(bpy.data.objects),"tyres":4,"wheel_arch_radius_m":ARCH_RADIUS})


def build_scene():
    clear_scene()
    root=bpy.data.objects.new(ROOT_NAME,None)
    bpy.context.collection.objects.link(root)
    root.empty_display_type="PLAIN_AXES"
    root.empty_display_size=.15
    root["source_reference_library_path"]="/Project References/Pishtaz/Peugeot Pars/multi-angle-reference.png"
    root["source_reference_views"]="front,rear,left side,right side,front three-quarter,rear three-quarter"
    mats=create_materials()
    body=build_lower_body(mats)
    build_greenhouse(mats)
    build_wheels(mats)
    build_side_details(mats)
    build_front_rear(mats)
    build_mirrors_and_cabin(mats)
    build_antenna_trim_and_wipers(mats)
    setup_render(mats)
    validate_scene(body)
    root["build_method"]="Quad control-cage Subdivision Surface modelling with support loops"
    root["reference_views"]="front,rear,left-side,right-side,front-three-quarter,rear-three-quarter"
    root["preview_only"]=False
    return root



def export_deliverables():
    """Save an editable BLEND scene and export only the vehicle hierarchy to GLB."""
    root = bpy.data.objects.get(ROOT_NAME)
    if root is None:
        raise RuntimeError("Vehicle root is missing; build_scene() must run first.")
    output_dir = os.environ.get("PISHTAZ_OUTPUT_DIR")
    if not output_dir:
        script_file = globals().get("__file__")
        script_dir = os.path.dirname(os.path.abspath(script_file)) if script_file else bpy.path.abspath("//")
        output_dir = os.path.join(script_dir, "output")
    os.makedirs(output_dir, exist_ok=True)
    blend_path = os.path.join(output_dir, "Peugeot_Pars_Subdivision.blend")
    glb_path = os.path.join(output_dir, "Peugeot_Pars_Subdivision.glb")

    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    def belongs_to_vehicle(obj):
        current = obj
        while current is not None:
            if current == root:
                return True
            current = current.parent
        return False

    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.data.objects:
        if belongs_to_vehicle(obj):
            obj.select_set(True)
    bpy.context.view_layer.objects.active = root

    glb_exported = False
    try:
        if not hasattr(bpy.ops.export_scene, "gltf"):
            bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
        bpy.ops.export_scene.gltf(
            filepath=glb_path,
            export_format="GLB",
            use_selection=True,
            export_apply=True,
        )
        glb_exported = True
    except Exception as exc:
        print("PISHTAZ_GLB_EXPORT_WARNING:", repr(exc))

    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    bpy.context.view_layer.objects.active = root
    print("PISHTAZ_BLEND_SAVED:", blend_path)
    if glb_exported:
        print("PISHTAZ_GLB_EXPORTED:", glb_path)
    return blend_path, (glb_path if glb_exported else None)


if __name__ == "__main__":
    build_scene()
    export_deliverables()
    if os.environ.get("PISHTAZ_RENDER_REVIEW","0") == "1":
        render_review_views()
    print("PEUGEOT PARS SUBDIVISION MODEL READY")
