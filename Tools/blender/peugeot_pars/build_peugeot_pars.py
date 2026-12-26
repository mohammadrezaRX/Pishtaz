"""Procedural PISHTAZ Peugeot Pars-inspired sporty sedan.
Blender 4.x, bpy only. Run from Blender Scripting or:
blender --background --python build_peugeot_pars.py
Creates editable BLEND and Godot-ready GLB in ./output.
This is an original game-oriented interpretation, not an OEM-accurate replica.
"""
import bpy, bmesh, math, os, json, struct
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "output")
ROOT = "PARS_SPORT_ROOT"
LENGTH, WIDTH = 4.52, 1.78
WHEEL_R, WHEEL_W, WHEEL_Z = 0.345, 0.225, 0.345
WHEEL_X, WHEEL_Y = (-1.38, 1.38), (-0.78, 0.78)

def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)

def root_empty():
    o = bpy.data.objects.new(ROOT, None)
    bpy.context.collection.objects.link(o)
    o.empty_display_type, o.empty_display_size = "PLAIN_AXES", 0.35
    o["asset_id"] = "PISHTAZ_PARS_SPORT"
    o["asset_version"] = "0.5.0"
    o["asset_scale"] = "meters"
    o["forward_axis"] = "+X"
    o["material_profile"] = "automotive_PBR_glTF"
    return o

def parent(o, p=None):
    o.parent = p or bpy.data.objects.get(ROOT)
    return o

def mat(name, color, metallic=0.0, rough=0.4, transmission=0.0,
        coat=0.0, alpha=1.0, ior=1.46, coat_rough=0.10,
        emission=None, emission_strength=0.0):
    """Create a Principled material with glTF-friendly PBR properties.

    Metallic/roughness/alpha/emission are exported to glTF. Blender-only
    preview settings are kept conservative so the same asset remains usable
    in Godot without relying on unsupported procedural shader graphs.
    """
    m = bpy.data.materials.new(name)
    m.diffuse_color = (color[0], color[1], color[2], alpha)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = color
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    if "Transmission Weight" in b.inputs:
        b.inputs["Transmission Weight"].default_value = transmission
    elif "Transmission" in b.inputs:
        b.inputs["Transmission"].default_value = transmission
    if "IOR" in b.inputs:
        b.inputs["IOR"].default_value = ior
    if "Alpha" in b.inputs:
        b.inputs["Alpha"].default_value = alpha
    if "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = coat
    elif "Clearcoat" in b.inputs:
        b.inputs["Clearcoat"].default_value = coat
    if "Coat Roughness" in b.inputs:
        b.inputs["Coat Roughness"].default_value = coat_rough
    elif "Clearcoat Roughness" in b.inputs:
        b.inputs["Clearcoat Roughness"].default_value = coat_rough
    if "Specular IOR Level" in b.inputs:
        b.inputs["Specular IOR Level"].default_value = 0.5
    if emission is not None:
        if "Emission Color" in b.inputs:
            b.inputs["Emission Color"].default_value = emission
        elif "Emission" in b.inputs:
            b.inputs["Emission"].default_value = emission
        if "Emission Strength" in b.inputs:
            b.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 0.999:
        # Blender 4.2+ uses surface_render_method; older 4.x uses blend_method.
        if hasattr(m, "surface_render_method"):
            try:
                m.surface_render_method = "BLENDED"
            except (TypeError, ValueError):
                pass
        elif hasattr(m, "blend_method"):
            try:
                m.blend_method = "BLEND"
            except (TypeError, ValueError):
                pass
    return m

def add_solidify(o, thickness=0.003):
    """Give single-surface glazing a small physical edge."""
    mod = o.modifiers.new("Optical surface thickness", "SOLIDIFY")
    mod.thickness = thickness
    mod.offset = 0.0
    return o

def glazing(name, verts, material, thickness=0.003):
    # A single polygon avoids triangulation seams in the transparent surface.
    me = bpy.data.meshes.new(name + "_Mesh")
    me.from_pydata(verts, [], [tuple(range(len(verts)))])
    me.validate()
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    assign(o, material)
    smooth(o)
    parent(o)
    add_solidify(o, thickness)
    o["component"] = "glazing"
    return o

def assign(o, m):
    if o.data and hasattr(o.data, "materials"): o.data.materials.append(m)
    return o

def smooth(o):
    if o.type == "MESH":
        for p in o.data.polygons: p.use_smooth = True
    return o

def bevel(o, width=0.018, seg=3):
    b = o.modifiers.new("Soft manufactured edges", "BEVEL")
    b.width, b.segments, b.limit_method = width, seg, "ANGLE"
    return o

def mesh(name, verts, faces, material, edge=0):
    me = bpy.data.meshes.new(name + "_Mesh")
    me.from_pydata(verts, [], faces)
    me.validate(); me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o); assign(o, material); smooth(o)
    if edge: bevel(o, edge)
    return parent(o)

def cube(name, loc, dims, material, edge=0.025):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.object; o.name = name; o.dimensions = dims
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    assign(o, material)
    if edge: bevel(o, edge)
    return parent(o)

def sphere(name, loc, scale, material):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=1, location=loc)
    o = bpy.context.object; o.name = name; o.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    assign(o, material); smooth(o)
    return parent(o)

def line(name, pts, radius, material):
    c = bpy.data.curves.new(name + "_Curve", "CURVE")
    c.dimensions, c.resolution_u, c.bevel_depth, c.bevel_resolution = "3D", 12, radius, 3
    s = c.splines.new("POLY"); s.points.add(len(pts)-1)
    for p, v in zip(s.points, pts): p.co = (*v, 1)
    o = bpy.data.objects.new(name, c); bpy.context.collection.objects.link(o)
    assign(o, material); return parent(o)

def cylinder_y(name, loc, radius, depth, material, verts=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth,
        location=loc, rotation=(math.radians(90),0,0))
    o=bpy.context.object; o.name=name; assign(o,material)
    for poly in o.data.polygons:
      poly.use_smooth = len(poly.vertices) <= 4
    bevel(o,0.006,2)
    return parent(o)

def materials():
    """Automotive PBR material library; keep each optical/physical part distinct."""
    return {
      "paint": mat("BODY | metallic blue basecoat + clearcoat",
          (0.035, 0.115, 0.225, 1), .76, .265, coat=.54, coat_rough=.12, ior=1.5),
      "paint_accent": mat("BODY | dark metallic accent",
          (0.018, 0.027, 0.040, 1), .68, .25, coat=.42, coat_rough=.10),
      "black": mat("TRIM | textured satin polymer",(.009,.013,.018,1),.08,.48),
      "glass": mat("GLASS | neutral smoked safety glazing",
          (.075,.115,.145,1), .04, .075, .92, coat=.22, alpha=.30, ior=1.50),
      "windshield": mat("GLASS | laminated windshield",
          (.105,.145,.17,1), .025, .055, .96, coat=.28, alpha=.22, ior=1.52),
      "rear_glass": mat("GLASS | privacy-tinted rear glazing",
          (.025,.045,.060,1), .04, .065, .90, coat=.18, alpha=.25, ior=1.50),
      "mirror_glass": mat("MIRROR | reflective silver optical surface",
          (.68,.75,.80,1), .92, .075, coat=.18, ior=1.52),
      "rubber": mat("TIRE | carbon-black vulcanized rubber",(.012,.014,.016,1),0,.91),
      "rubber_detail": mat("TIRE | sidewall and molded details",(.025,.028,.031,1),0,.82),
      "alloy": mat("WHEEL | machined bright aluminum",(.58,.65,.71,1),.94,.19),
      "darkmetal": mat("WHEEL | graphite satin alloy",(.035,.045,.057,1),.82,.29),
      "chrome": mat("METAL | polished chrome",(.76,.82,.88,1),.96,.14),
      "brake": mat("BRAKE | ventilated iron rotor",(.22,.25,.28,1),.88,.34),
      "white": mat("LAMP | clear polycarbonate lens",(.82,.91,1,1),.12,.10,.55,coat=.24,alpha=.52,ior=1.49),
      "lamp_inner": mat("LAMP | polished reflector",(.72,.79,.84,1),.94,.12),
      "headlight_emit": mat("LIGHT | LED white emitter",(1,.92,.78,1),0,.22,
          emission=(1,.86,.68,1),emission_strength=3.0),
      "drl_emit": mat("LIGHT | cool-white DRL",(0.72,.88,1,1),0,.2,
          emission=(.66,.84,1,1),emission_strength=2.2),
      "red": mat("LAMP | red tail lens",(.48,.012,.018,1),.12,.19,.25,coat=.18,alpha=.88),
      "brake_emit": mat("LIGHT | red stop LED",(.8,.008,.012,1),0,.22,
          emission=(1,.006,.012,1),emission_strength=2.4),
      "amber": mat("LAMP | amber indicator lens",(.82,.16,.008,1),.08,.2,.18,coat=.12,alpha=.9),
      "indicator_emit": mat("LIGHT | amber indicator LED",(1,.20,.01,1),0,.22,
          emission=(1,.12,.005,1),emission_strength=1.8),
      "reverse_emit": mat("LIGHT | reverse LED",(.85,.94,1,1),0,.2,
          emission=(.8,.9,1,1),emission_strength=1.6),
      "interior": mat("INTERIOR | soft-touch charcoal",(.018,.023,.029,1),.04,.76),
      "seat": mat("INTERIOR | woven charcoal upholstery",(.045,.052,.061,1),0,.9),
      "plate": mat("PLATE | satin reflective neutral",(.72,.75,.73,1),.18,.4)
    }

def arch_floor(x):
    """Height of the outer wheel-arch edge, with tyre crown clearance."""
    base_z=.235
    peak_z=WHEEL_Z+WHEEL_R*1.05
    z=base_z
    for wx in WHEEL_X:
        d=abs(x-wx)
        if d<.49:
            profile=math.sqrt(max(0.0,1.0-(d/.49)**2))
            z=max(z,base_z+(peak_z-base_z)*profile)
    return z

def clean_mesh_topology(obj, distance=1e-6):
    """Weld duplicated seam vertices and consistently orient body normals."""
    bm=bmesh.new()
    try:
        bm.from_mesh(obj.data)
        if bm.verts:
            bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=distance)
        if bm.faces:
            bmesh.ops.dissolve_degenerate(bm,edges=bm.edges,dist=1e-8)
            bmesh.ops.recalc_face_normals(bm,faces=bm.faces)
        bm.to_mesh(obj.data)
        obj.data.validate(clean_customdata=True)
        obj.data.update()
    finally:
        bm.free()
    return obj

def create_body(m):
    # Lofted cross-sections form a continuous body shell with tapered ends.
    stations=[(-2.23,.74,.67),(-2.12,.81,.76),(-1.88,.86,.86),(-1.65,.88,.90),
      (-1.38,.89,.91),(-1.15,.90,.92),(-.55,.90,.93),(0,.90,.94),
      (.55,.90,.93),(1.15,.90,.92),(1.38,.89,.91),(1.65,.88,.90),
      (1.88,.86,.86),(2.12,.81,.76),(2.23,.74,.67)]
    ring=[(0,0),(.72,0),(.94,.10),(1,.48),(.93,.83),(.72,1),(0,1)]
    v=[]; n=len(ring)
    for side in (1,-1):
      for x,w,top in stations:
        edge_low=arch_floor(x)
        for yf,zf in ring:
          # Keep the central underbody level; raise only the outer sill where
          # the wheel opening is cut. This avoids an arch-shaped floor pan.
          low=.235+(edge_low-.235)*(yf*yf)
          v.append((x,side*yf*w,low+(top-low)*zf))
    f=[]; count=len(stations)*n
    for side_i in range(2):
      off=side_i*count
      for i in range(len(stations)-1):
        for j in range(n-1):
          a=off+i*n+j; b=a+n
          f.append((a,b,b+1,a+1) if side_i==0 else (a,a+1,b+1,b))
    # End-cap strips use only ring segments with real surface area.
    # The bottom and roof centerline segments are collinear across the body
    # width, so creating faces there would create zero-area polygons.
    for j in range(1,n-2):
      f.append((j,j+1,count+j+1,count+j))
      a=(len(stations)-1)*n+j
      f.append((a,count+a,count+a+1,a+1))
    o=mesh("BODY_MainShell",v,f,m["paint"])
    clean_mesh_topology(o)
    o["component"]="main_body_shell"; o["customization_slot"]="body_paint"

def create_cabin(m):
    """Build the sedan greenhouse directly on the body beltline.

    The body shell top is roughly 0.9 m; all glazing lower edges now meet that
    surface, while the roof crown sits around 1.48 m. Every window remains an
    independent thickened part for material replacement and damage states.
    """
    for side in (-1, 1):
      y0=side*.655
      yt=side*.625

      # Front and rear side windows follow the body beltline at z ~= 0.9 m.
      front=[(.91,y0,.932),(.66,yt,1.465),(.08,yt,1.465),(-.08,y0,.925)]
      rear=[(-.14,y0,.925),(-.19,yt,1.445),(-.76,yt,1.415),(-1.03,y0,.885)]
      glazing("GLASS_SideFront_"+str(side),front,m["glass"])
      glazing("GLASS_SideRear_"+str(side),rear,m["rear_glass"])
      line("SEAL_SideFront_"+str(side),front+[front[0]],.010,m["black"])
      line("SEAL_SideRear_"+str(side),rear+[rear[0]],.010,m["black"])

      # A/B/C pillars connect the glazing openings to the roof structure.
      line("CABIN_PILLAR_A_"+str(side),
        [(1.025,side*.69,.932),(.66,yt,1.475)],.034,m["paint"])
      line("CABIN_PILLAR_B_"+str(side),
        [(-.08,side*.675,.925),(-.10,yt,1.465)],.031,m["paint"])
      line("CABIN_PILLAR_C_"+str(side),
        [(-1.12,side*.69,.885),(-.77,yt,1.435)],.036,m["paint"])
      line("CABIN_BELT_RAIL_"+str(side),
        [(-1.12,side*.69,.885),(-.45,side*.69,.925),(.35,side*.69,.932),(1.025,side*.69,.932)],
        .025,m["paint"])
      line("CABIN_ROOF_RAIL_"+str(side),
        [(-.77,yt,1.435),(-.42,side*.59,1.485),(.35,side*.59,1.485),(.66,yt,1.475)],
        .027,m["paint"])
      line("CABIN_WINDOW_DIVIDER_"+str(side),
        [(-.12,side*.681,.925),(-.12,yt,1.46)],.012,m["black"])

    # Curved roof crown, with the side edges seated on the roof rails.
    roof_rows=[(-.78,.49,1.435),(-.55,.55,1.485),(.38,.55,1.485),(.66,.49,1.465)]
    verts=[]
    for x,w,z in roof_rows:
      verts.extend([(x,-w,z-.014),(x,0,z),(x,w,z-.014)])
    faces=[]
    for i in range(len(roof_rows)-1):
      a=i*3; b=a+3
      faces.extend([(a,b,b+1,a+1),(a+1,b+1,b+2,a+2)])
    roof=mesh("BODY_RoofPanel",verts,faces,m["paint"])
    roof["customization_slot"]="roof_accessory"
    roof["component"]="roof_skin"

    # Laminated windscreen and rear screen terminate at hood/trunk height.
    windshield=[(1.025,-.62,.932),(1.025,.62,.932),(.66,.59,1.475),(.66,-.59,1.475)]
    rear_screen=[(-1.12,-.62,.885),(-.77,-.59,1.435),(-.77,.59,1.435),(-1.12,.62,.885)]
    glazing("GLASS_Windshield",windshield,m["windshield"],.004)
    glazing("GLASS_RearScreen",rear_screen,m["rear_glass"],.004)
    line("SEAL_Windshield",windshield+[windshield[0]],.014,m["black"])
    line("SEAL_RearScreen",rear_screen+[rear_screen[0]],.012,m["black"])

    # Rear-window heater filaments lie on the sloped rear-glass plane.
    for i in range(1,8):
      t=i/8.0
      x=-1.12+(.35*t)
      z=.885+(.55*t)
      line("GLASS_RearDefroster_"+str(i),
        [(x,-.55,z),(x,.55,z)],.0014,m["darkmetal"])

    # Roof accessories and windshield wipers now follow the revised roofline.
    for side in (-1,1):
      line("TRIM_RoofRail_"+str(side),
        [(-.55,side*.51,1.50),(-.30,side*.53,1.504),(.42,side*.53,1.50)],
        .008,m["darkmetal"])
      line("WIPER_"+str(side),
        [(.99,side*.12,.955),(.93,side*.31,.965),(.89,side*.43,.967)],
        .008,m["darkmetal"])

def create_panels(m):
    hood=mesh("PANEL_Hood",[(.92,-.69,.932),(.92,.69,.932),(1.92,.65,.88),(2.12,-.65,.81)],
        [(0,1,2,3)],m["paint"],.012)
    hood["customization_slot"]="hood"
    trunk=mesh("PANEL_Trunk",[(-2.10,-.65,.80),(-2.10,.65,.80),(-1.40,.68,.932),(-1.40,-.68,.932)],
        [(0,1,2,3)],m["paint"],.012)
    trunk["customization_slot"]="trunk"

    # Subtle stamped hood character lines follow the hood crown.
    for side in (-1,1):
      line("PANEL_HoodCrease_"+str(side),
        [(1.02,side*.27,.925),(1.42,side*.285,.895),
         (1.78,side*.295,.855),(2.08,side*.29,.825)],
        .006,m["paint_accent"])
    line("PANEL_TrunkEdge",
      [(-2.04,-.48,.805),(-2.04,.48,.805)],.006,m["paint_accent"])

    # Panel shut-lines, handles and a continuous shoulder character line.
    for side in (-1,1):
      y=side*.902
      for idx,(x0,x1) in enumerate(((-.98,-.08),(-.02,.88))):
        line("SEAM_Door_%s_%s"%(side,idx),
          [(x0,y,.91),(x0+.025,y,.48),((x0+x1)*.5,y,.40),(x1-.025,y,.48),(x1,y,.90)],
          .0038,m["black"])
        cube("HANDLE_Door_%s_%s"%(side,idx),
          ((x0+x1)*.5,side*.91,.82),(.16,.024,.035),m["chrome"],.01)
      line("BODY_ShoulderLine_"+str(side),
        [(-1.78,side*.872,.705),(-1.05,side*.908,.735),(-.20,side*.91,.755),
         (.68,side*.905,.75),(1.58,side*.86,.705)],.010,m["paint_accent"])
      line("TRIM_LowerSill_"+str(side),
        [(-1.28,side*.89,.30),(-.50,side*.925,.285),(.42,side*.925,.285),(1.28,side*.88,.31)],
        .012,m["black"])
      # Separate arch lips follow the corrected wheel-opening profile.
      for axle_x in WHEEL_X:
        arch_points=[]
        for step in range(25):
          ax=axle_x-.49+(.98*step/24)
          arch_points.append((ax,side*.899,arch_floor(ax)+.012))
        lip=line("TRIM_WheelArch_%s_%s"%(side,"F" if axle_x>0 else "R"),
          arch_points,.008,m["paint_accent"])
        lip["component"]="wheel_arch_trim"
      # Small fender vents are decorative, not functional openings.
      for j in range(3):
        line("TRIM_FenderVent_%s_%s"%(side,j),
          [(1.37,side*.895,.69+j*.035),(1.53,side*.875,.69+j*.035)],.006,m["darkmetal"])

    front=cube("BUMPER_Front_Sport",(2.20,0,.48),(.20,1.63,.27),m["black"],.075)
    front["customization_slot"]="front_bumper"
    rear=cube("BUMPER_Rear_Sport",(-2.18,0,.48),(.19,1.62,.27),m["black"],.07)
    rear["customization_slot"]="rear_bumper"
    cube("GRILLE_Main",(2.305,0,.62),(.035,.78,.19),m["darkmetal"],.025)
    for z in (.56,.61,.66):
      line("GRILLE_Bar_"+str(z),[(2.329,-.36,z),(2.329,.36,z)],.008,m["chrome"])
    # A small central badge gives the grille a readable focal point.
    sphere("BADGE_Front",(2.337,0,.625),(.012,.075,.052),m["chrome"])

    for side in (-1,1):
      # Recessed rectangular projector assembly with a clear outer lens.
      housing=cube("LIGHT_HeadlampHousing_"+str(side),
        (2.145,side*.59,.78),(.105,.39,.17),m["black"],.045)
      housing["customization_slot"]="headlight"
      lens=cube("LIGHT_HeadlampLens_"+str(side),
        (2.207,side*.59,.78),(.025,.335,.12),m["white"],.032)
      lens["component"]="headlamp_lens"
      cube("LIGHT_Reflector_"+str(side),
        (2.222,side*.59,.78),(.008,.255,.075),m["lamp_inner"],.022)
      sphere("LIGHT_Projector_"+str(side),
        (2.228,side*.54,.785),(.012,.045,.038),m["headlight_emit"])
      line("LIGHT_DRL_"+str(side),
        [(2.222,side*.735,.825),(2.225,side*.64,.832),(2.225,side*.47,.832)],
        .009,m["drl_emit"])
      cube("LIGHT_Indicator_"+str(side),
        (2.205,side*.81,.70),(.028,.075,.052),m["amber"],.018)
      line("LIGHT_IndicatorLED_"+str(side),
        [(2.222,side*.82,.69),(2.223,side*.77,.69)],.006,m["indicator_emit"])

      # Flush rear lamp cluster: dark housing, red lens and separate functions.
      tail=cube("LIGHT_TailHousing_"+str(side),
        (-2.145,side*.61,.77),(.13,.37,.20),m["black"],.045)
      tail["customization_slot"]="taillight"
      cube("LIGHT_TailLens_"+str(side),
        (-2.207,side*.61,.775),(.025,.315,.15),m["red"],.032)
      line("LIGHT_BrakeBar_"+str(side),
        [(-2.224,side*.75,.80),(-2.225,side*.61,.80),(-2.224,side*.47,.80)],
        .010,m["brake_emit"])
      cube("LIGHT_Reverse_"+str(side),
        (-2.222,side*.55,.735),(.015,.065,.035),m["reverse_emit"],.012)

      # Real mirror optic is a distinct reflective piece, not just a painted shell.
      cube("MIRROR_Stem_"+str(side),(.72,side*.88,1.12),(.12,.09,.045),m["black"],.02)
      mirror_shell=cube("MIRROR_Housing_"+str(side),
        (.78,side*.96,1.15),(.18,.16,.12),m["paint"],.055)
      mirror_shell["customization_slot"]="side_mirror"
      # Mirror glass is angled to face rearward as well as outward.
      mx,my,mz=.835,side*1.015,1.15
      ux,uy=.058,side*.040
      vz=.034
      mirror_pts=[(mx-ux,my-uy,mz-vz),(mx+ux,my+uy,mz-vz),
                  (mx+ux,my+uy,mz+vz),(mx-ux,my-uy,mz+vz)]
      if side>0:
        mirror_pts.reverse()
      glazing("MIRROR_Optic_"+str(side),mirror_pts,m["mirror_glass"],.002)
      line("MIRROR_Indicator_"+str(side),
        [(.88,side*.965,1.13),(.88,side*.965,1.16)],.006,m["indicator_emit"])

      cylinder_y("EXHAUST_Tip_"+str(side),(-2.285,side*.52,.39),.045,.10,m["chrome"],32)
    cube("DIFFUSER_Rear",(-2.235,0,.34),(.08,.90,.08),m["darkmetal"],.02)
    cube("PLATE_Front",(2.326,0,.445),(.018,.42,.105),m["plate"],.008)
    cube("PLATE_Rear",(-2.286,0,.445),(.018,.42,.105),m["plate"],.008)
    # Front fog lamps and lower air intake accents.
    for side in (-1,1):
      sphere("LIGHT_Fog_"+str(side),(2.305,side*.61,.405),(.025,.075,.045),m["white"])
    cube("INTAKE_Lower",(2.305,0,.405),(.035,.72,.075),m["darkmetal"],.022)

def create_tire_mesh(name, material):
    """Elliptical-section tire mesh with a realistic game-asset width."""
    major=WHEEL_R*.79
    radial=WHEEL_R*.21
    half_width=WHEEL_W*.47
    around,section=96,24
    verts=[]
    for i in range(around):
      u=math.tau*i/around
      for j in range(section):
        v=math.tau*j/section
        radius=major+radial*math.cos(v)
        verts.append((radius*math.sin(u),half_width*math.sin(v),radius*math.cos(u)))
    faces=[]
    for i in range(around):
      ni=(i+1)%around
      for j in range(section):
        nj=(j+1)%section
        a=i*section+j; b=ni*section+j
        faces.append((a,b,ni*section+nj,i*section+nj))
    me=bpy.data.meshes.new(name+"_Mesh")
    me.from_pydata(verts,[],faces)
    me.validate(); me.update()
    o=bpy.data.objects.new(name,me)
    bpy.context.collection.objects.link(o)
    assign(o,material); smooth(o)
    o["component"]="tire"
    o["customization_slot"]="tire"
    o["tire_width_m"]=WHEEL_W
    return o

def create_tread_detail(name, pivot, material):
    """Add shallow circumferential grooves and diagonal sipes as one curve object."""
    major=WHEEL_R*.79
    radial=WHEEL_R*.21
    half_width=WHEEL_W*.47
    curve=bpy.data.curves.new(name+"_TreadCurves","CURVE")
    curve.dimensions="3D"
    curve.resolution_u=1
    curve.bevel_depth=.0018
    curve.bevel_resolution=2

    # Main drainage channels around the tire crown.
    for yoff in (-.071,-.024,.024,.071):
      ratio=min(.999,abs(yoff)/half_width)
      radius=major+radial*math.sqrt(1-ratio*ratio)
      spline=curve.splines.new("POLY")
      spline.points.add(95)
      for i,p in enumerate(spline.points):
        a=math.tau*i/96
        p.co=(radius*math.sin(a),yoff,radius*math.cos(a),1)
      spline.use_cyclic_u=True

    # Fine diagonal tread cuts across the contact patch.
    for i in range(40):
      base=math.tau*i/40
      offsets=(-.073,-.025,.025,.073)
      spline=curve.splines.new("POLY")
      spline.points.add(len(offsets)-1)
      for p,yoff in zip(spline.points,offsets):
        ratio=min(.999,abs(yoff)/half_width)
        radius=major+radial*math.sqrt(1-ratio*ratio)-.0005
        a=base + yoff*.72
        p.co=(radius*math.sin(a),yoff,radius*math.cos(a),1)

    obj=bpy.data.objects.new(name+"_TREAD_DETAIL",curve)
    bpy.context.collection.objects.link(obj)
    assign(obj,material)
    obj.parent=pivot
    obj.location=(0,0,0)
    obj["component"]="tread_detail"
    return obj

def create_wheel(name,x,side,m,front):
    y=side*abs(WHEEL_Y[1]); z=WHEEL_Z
    pivot=bpy.data.objects.new(name+"_PIVOT",None); bpy.context.collection.objects.link(pivot)
    pivot.location=(x,y,z); pivot.empty_display_type="CIRCLE"; pivot.empty_display_size=.18; parent(pivot)
    tire=create_tire_mesh(name+"_TIRE",m["rubber"])
    tire.parent=pivot; tire.location=(0,0,0)
    create_tread_detail(name,pivot,m["rubber_detail"])
    rim_y=-side*.012
    rim=cylinder_y(name+"_RIM_BARREL",(x,y+rim_y,z),WHEEL_R*.66,WHEEL_W*.76,m["darkmetal"],64)
    rim.parent=pivot; rim.location=(0,rim_y,0); rim["component"]="rim"; rim["customization_slot"]="rim"
    fy=y+side*(WHEEL_W*.39)
    face=cylinder_y(name+"_RIM_FACE",(x,fy,z),WHEEL_R*.58,.028,m["alloy"],64)
    face.parent=pivot; face.location=(0,side*(WHEEL_W*.39),0)
    hub=cylinder_y(name+"_HUB",(x,fy+side*.018,z),WHEEL_R*.13,.035,m["darkmetal"],40)
    hub.parent=pivot; hub.location=(0,side*(WHEEL_W*.39+.018),0)
    for i in range(5):
      a=math.tau*i/5; px=math.sin(a)*WHEEL_R*.38; pz=math.cos(a)*WHEEL_R*.38
      sp=cube(name+"_SPOKE_"+str(i),(x+px,fy+side*.026,z+pz),(.075,.035,WHEEL_R*.50),m["alloy"],.018)
      sp.rotation_euler[1]=a; sp.parent=pivot; sp.location=(px,side*(WHEEL_W*.39+.026),pz)
    disc=cylinder_y(name+"_BRAKE_DISC",(x,y-side*.035,z),WHEEL_R*.48,.018,m["brake"],64)
    disc.parent=pivot; disc.location=(0,-side*.035,0)
    cal=cube(name+"_BRAKE_CALIPER",(x+WHEEL_R*.34,y+side*.005,z),(.10,.07,.18),m["red"],.025)
    cal.parent=pivot; cal.location=(WHEEL_R*.34,side*.005,0)
    # Machined outer rim lip and five visible lug nuts.
    lip=bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=10,
        major_radius=WHEEL_R*.57,minor_radius=.006,
        location=(x,fy+side*.020,z),rotation=(math.radians(90),0,0))
    rim_lip=bpy.context.object; rim_lip.name=name+"_RIM_POLISHED_LIP"
    assign(rim_lip,m["chrome"]); smooth(rim_lip); rim_lip.parent=pivot
    rim_lip.location=(0,side*(WHEEL_W*.39+.020),0)
    for bolt_i in range(5):
      a=math.tau*bolt_i/5
      bx=math.sin(a)*WHEEL_R*.22
      bz=math.cos(a)*WHEEL_R*.22
      bolt=cylinder_y(name+"_LUG_"+str(bolt_i),
        (x+bx,fy+side*.027,z+bz),.014,.012,m["chrome"],16)
      bolt.parent=pivot
      bolt.location=(bx,side*(WHEEL_W*.39+.027),bz)
    # Molded sidewall bead: subtle ring, separate from the tire body.
    bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=8,
        major_radius=WHEEL_R*.84,minor_radius=.004,
        location=(x,y+side*(WHEEL_W*.46),z),rotation=(math.radians(90),0,0))
    bead=bpy.context.object; bead.name=name+"_TIRE_SIDEWALL_BEAD"
    assign(bead,m["rubber_detail"]); smooth(bead); bead.parent=pivot
    bead.location=(0,side*(WHEEL_W*.46),0)
    pivot["wheel_corner"]=name
    pivot["steerable"]=bool(front)
    pivot["spin_axis_local"]="Y"
    pivot["steering_axis_local"]="Z" if front else "none"
    pivot["rotation_axis"]="local Y"
    pivot["wheel_radius_m"]=WHEEL_R
    pivot["wheel_width_m"]=WHEEL_W

def create_wheels(m):
    for x in WHEEL_X:
      for side in (-1,1):
        axle="FRONT" if x>0 else "REAR"
        corner="LEFT" if side>0 else "RIGHT"
        create_wheel("WHEEL_"+axle+"_"+corner,x,side,m,x>0)

def create_interior(m):
    cube("INTERIOR_Floor",(-.02,0,.73),(2.40,1.35,.10),m["interior"],.04)
    cube("INTERIOR_Dashboard",(.83,0,.99),(.28,1.24,.12),m["interior"],.045)
    cube("INTERIOR_CenterConsole",(.30,0,.91),(.72,.34,.13),m["interior"],.035)
    for side in (-1,1):
      cube("SEAT_FrontBase_"+str(side),(.28,side*.39,.88),(.48,.42,.14),m["seat"],.07)
      b=cube("SEAT_FrontBack_"+str(side),(-.01,side*.39,1.10),(.15,.42,.48),m["seat"],.07)
      b.rotation_euler[1]=math.radians(-7)
      cube("SEAT_RearBase_"+str(side),(-.88,side*.39,.88),(.50,.42,.13),m["seat"],.07)
      cube("SEAT_RearBack_"+str(side),(-1.12,side*.39,1.07),(.14,.42,.37),m["seat"],.06)
    bpy.ops.mesh.primitive_torus_add(major_segments=40,minor_segments=10,location=(.79,-.39,1.13),
      major_radius=.15,minor_radius=.018,rotation=(math.radians(68),0,0))
    sw=bpy.context.object; sw.name="INTERIOR_SteeringWheel"; assign(sw,m["darkmetal"]); smooth(sw); parent(sw)
    cube("INTERIOR_GearLever",(.35,0,1.0),(.06,.06,.16),m["darkmetal"],.025)

def look_at(obj,target):
    obj.rotation_euler=(Vector(target)-obj.location).to_track_quat("-Z","Y").to_euler()

def preview_setup():
    # A neutral studio rig keeps paint clearcoat, glass and machined metal readable.
    bpy.ops.object.camera_add(location=(6.8,-8.2,4.6))
    cam=bpy.context.object; cam.name="PREVIEW_Camera"; cam.data.lens=52
    look_at(cam,(0,0,.78)); bpy.context.scene.camera=cam
    for i,(loc,power,size) in enumerate([
        ((4.5,-4.5,6.5),1250,7),((-4,2.8,5),1050,6),((0,5,3.2),760,5),
        ((-1,-5,2.6),430,4)]):
      bpy.ops.object.light_add(type="AREA",location=loc)
      l=bpy.context.object; l.name="PREVIEW_AreaLight_"+str(i)
      l.data.energy=power; l.data.shape="DISK"; l.data.size=size
      look_at(l,(0,0,.6))
    groundmat=mat("PREVIEW | dark studio floor",(.028,.037,.048,1),.16,.62)
    bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,0.0))
    g=bpy.context.object; g.name="PREVIEW_Ground"; assign(g,groundmat)
    g["preview_only"]=True
    s=bpy.context.scene
    engine_items={item.identifier for item in
      s.render.bl_rna.properties["engine"].enum_items}
    if "BLENDER_EEVEE_NEXT" in engine_items:
      s.render.engine="BLENDER_EEVEE_NEXT"
    elif "BLENDER_EEVEE" in engine_items:
      s.render.engine="BLENDER_EEVEE"
    else:
      raise RuntimeError("No supported Eevee render engine is available")
    s.render.resolution_x=1600; s.render.resolution_y=1000
    s.render.resolution_percentage=100
    s.render.image_settings.file_format="PNG"
    try:
      s.view_settings.view_transform="AgX"
    except (TypeError, ValueError):
      pass
    look_items={item.name for item in
      s.view_settings.bl_rna.properties["look"].enum_items}
    if "AgX - Medium High Contrast" in look_items:
      s.view_settings.look="AgX - Medium High Contrast"
    elif "Medium High Contrast" in look_items:
      s.view_settings.look="Medium High Contrast"
    s.view_settings.exposure=0
    s.view_settings.gamma=1
    if s.world is None:
      s.world=bpy.data.worlds.new("PISHTAZ_Studio_World")
    s.world.use_nodes=True
    bg=s.world.node_tree.nodes.get("Background")
    if bg:
      bg.inputs["Color"].default_value=(.24,.29,.36,1)
      bg.inputs["Strength"].default_value=.32
    # Eevee contact shadows improve grounding; API differs slightly across Blender 4.x.
    for obj in bpy.data.objects:
      if obj.type=="LIGHT" and hasattr(obj.data,"use_shadow"):
        obj.data.use_shadow=True

def validate_scene():
    """Fail early on missing hierarchy, bad mesh data or unassigned materials."""
    root=bpy.data.objects.get(ROOT)
    if root is None:
      raise RuntimeError("Missing vehicle root: "+ROOT)
    descendants=list(root.children_recursive)
    issues=[]
    wheel_pivots=[o for o in descendants if "wheel_corner" in o]
    if len(wheel_pivots)!=4:
      issues.append("Expected 4 wheel pivots, found %d"%len(wheel_pivots))
    if abs(WHEEL_Z-WHEEL_R)>1e-6:
      issues.append("Wheel radius and ride height do not produce ground contact")
    if abs(WHEEL_Y[1])+WHEEL_W*.47>WIDTH*.5+.02:
      issues.append("Tire sidewall exceeds the intended body width")
    wheel_names={o.name for o in wheel_pivots}
    for key in ("WHEEL_FRONT_LEFT_PIVOT","WHEEL_FRONT_RIGHT_PIVOT",
                "WHEEL_REAR_LEFT_PIVOT","WHEEL_REAR_RIGHT_PIVOT"):
      if key not in wheel_names:
        issues.append("Missing wheel pivot "+key)
    for o in wheel_pivots:
      if not any(c.get("component")=="tire" for c in o.children_recursive):
        issues.append("No tire mesh under "+o.name)
      if not any("RIM" in c.name for c in o.children_recursive):
        issues.append("No rim geometry under "+o.name)
      if bool(o.get("steerable")) != ("FRONT" in o.name):
        issues.append("Incorrect steerable flag on "+o.name)

    mesh_count=0
    for o in descendants:
      if o.type=="MESH":
        mesh_count+=1
        if len(o.data.vertices)==0 or len(o.data.polygons)==0:
          issues.append("Empty mesh: "+o.name)
        if len(o.data.materials)==0:
          issues.append("Mesh without material: "+o.name)
        for v in o.data.vertices:
          if not all(math.isfinite(float(axis)) for axis in v.co):
            issues.append("Non-finite vertex in "+o.name)
            break
        for p in o.data.polygons:
          if not math.isfinite(float(p.area)) or p.area<1e-10:
            issues.append("Degenerate polygon in "+o.name)
            break
      elif o.type=="CURVE" and len(o.data.materials)==0:
        issues.append("Curve without material: "+o.name)

    if mesh_count<40:
      issues.append("Unexpectedly low mesh count: %d"%mesh_count)

    required=("GLASS_Windshield","GLASS_RearScreen","MIRROR_Optic_-1",
              "MIRROR_Optic_1","BODY_RoofPanel")
    names={o.name for o in descendants}
    for key in required:
      if key not in names:
        issues.append("Missing required component "+key)

    used_materials=set()
    for obj in descendants:
      for slot in obj.material_slots:
        if slot.material is not None:
          used_materials.add(slot.material)
    for material in used_materials:
      if not material.use_nodes or material.node_tree is None:
        issues.append("Used material without node graph: "+material.name)

    if issues:
      raise RuntimeError("Asset validation failed:\\n - "+"\\n - ".join(issues))

    return {
      "root":root.name,
      "objects":len(descendants),
      "meshes":mesh_count,
      "curves":sum(1 for o in descendants if o.type=="CURVE"),
      "wheel_pivots":len(wheel_pivots),
      "materials":len([m for m in bpy.data.materials if not m.name.startswith("PREVIEW")]),
      "asset_version":root.get("asset_version","unknown")
    }

def ensure_gltf_exporter():
    if not hasattr(bpy.ops.export_scene,"gltf"):
      try:
        bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
      except Exception as exc:
        raise RuntimeError("Blender glTF 2.0 exporter is unavailable: %s"%exc)
    if not hasattr(bpy.ops.export_scene,"gltf"):
      raise RuntimeError("Blender glTF 2.0 exporter did not register")

def export_glb(path):
    ensure_gltf_exporter()
    root=bpy.data.objects[ROOT]

    # glTF 2.0 stores triangle/line mesh primitives, not Blender curve objects.
    # Convert only the export copy in the current scene after the editable BLEND
    # has been saved, preserving editable curve sources in the .blend file.
    curve_objects=[obj for obj in root.children_recursive if obj.type=="CURVE"]
    if curve_objects:
      bpy.ops.object.select_all(action="DESELECT")
      for obj in curve_objects:
        obj.select_set(True)
      bpy.context.view_layer.objects.active=curve_objects[0]
      bpy.ops.object.convert(target="MESH")

    objects=[root]+list(root.children_recursive)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
      obj.select_set(True)
    bpy.context.view_layer.objects.active=root

    operator=bpy.ops.export_scene.gltf
    available={p.identifier for p in operator.get_rna_type().properties}
    requested={
      "filepath":path,
      "export_format":"GLB",
      "use_selection":True,
      "export_apply":True,
      "export_yup":True,
      "export_materials":"EXPORT",
      "export_cameras":False,
      "export_lights":False,
      "export_extras":True
    }
    options={k:v for k,v in requested.items() if k in available}
    result=operator(**options)
    if "FINISHED" not in result:
      raise RuntimeError("glTF exporter did not finish successfully: %r"%result)
    bpy.ops.object.select_all(action="DESELECT")

    if not os.path.isfile(path) or os.path.getsize(path)<1024:
      raise RuntimeError("GLB export is missing or unexpectedly small")
    with open(path,"rb") as stream:
      header=stream.read(12)
    if len(header)!=12:
      raise RuntimeError("GLB header is truncated")
    magic,version,total_length=struct.unpack("<4sII",header)
    if magic!=b"glTF" or version!=2 or total_length!=os.path.getsize(path):
      raise RuntimeError("Invalid GLB header/length")
    return os.path.getsize(path)

def validate_glb(path):
    """Validate the GLB container and essential scene/material payload."""
    with open(path,"rb") as stream:
      data=stream.read()
    magic,version,total=struct.unpack("<4sII",data[:12])
    if magic!=b"glTF" or version!=2 or total!=len(data):
      raise RuntimeError("Invalid GLB container")
    offset=12
    document=None
    while offset+8<=len(data):
      length,kind=struct.unpack("<II",data[offset:offset+8])
      offset+=8
      chunk=data[offset:offset+length]
      if len(chunk)!=length:
        raise RuntimeError("Truncated GLB chunk")
      if kind==0x4E4F534A:
        document=json.loads(chunk.decode("utf-8").rstrip(" \t\r\n\0"))
      offset+=length
    if document is None:
      raise RuntimeError("GLB JSON chunk is missing")
    if document.get("asset",{}).get("version")!="2.0":
      raise RuntimeError("GLB asset.version is not 2.0")
    nodes=document.get("nodes",[])
    meshes=document.get("meshes",[])
    materials=document.get("materials",[])
    if not nodes or not meshes or not materials:
      raise RuntimeError("GLB is missing nodes, meshes or materials")
    node_names={n.get("name","") for n in nodes}
    required={"PARS_SPORT_ROOT","GLASS_Windshield","GLASS_RearScreen",
              "MIRROR_Optic_-1","MIRROR_Optic_1",
              "CABIN_PILLAR_A_1","CABIN_PILLAR_C_-1",
              "WHEEL_FRONT_LEFT_TREAD_DETAIL","TRIM_WheelArch_1_F"}
    missing=required-node_names
    if missing:
      raise RuntimeError("GLB is missing required nodes: "+", ".join(sorted(missing)))
    mesh_primitives=sum(len(m.get("primitives",[])) for m in meshes)
    if mesh_primitives==0:
      raise RuntimeError("GLB contains no mesh primitives")
    return {
      "bytes":len(data),
      "nodes":len(nodes),
      "meshes":len(meshes),
      "primitives":mesh_primitives,
      "materials":len(materials),
      "version":document["asset"]["version"]
    }

def render_preview(path):
    """Optional headless preview render, enabled by PISHTAZ_RENDER_PREVIEW=1."""
    if os.environ.get("PISHTAZ_RENDER_PREVIEW","0")!="1":
      return False
    try:
      bpy.context.scene.render.filepath=path
      bpy.ops.render.render(write_still=True)
      return os.path.isfile(path) and os.path.getsize(path)>0
    except Exception as exc:
      print("PREVIEW_RENDER_WARNING",repr(exc))
      return False

def build():
    os.makedirs(OUT,exist_ok=True)
    clear_scene()
    root=root_empty()
    m=materials()
    create_body(m)
    create_cabin(m)
    create_panels(m)
    create_wheels(m)
    create_interior(m)
    preview_setup()

    scene_report=validate_scene()
    blend=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Sport.blend")
    glb=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Sport.glb")
    preview=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Preview.png")
    manifest=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Manifest.json")

    # Save the editable source before export; it includes the complete hierarchy
    # and preview rig but not generated output files as scene objects.
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    glb_bytes=export_glb(glb)
    glb_report=validate_glb(glb)
    preview_created=render_preview(preview)

    report={
      "asset":"PISHTAZ_PARS_SPORT",
      "version":root.get("asset_version","unknown"),
      "scale":"meters",
      "forward_axis":"+X",
      "material_profile":"automotive_PBR_glTF",
      "scene_validation":scene_report,
      "glb_validation":glb_report,
      "files":{
        "blend":os.path.basename(blend),
        "glb":os.path.basename(glb),
        "preview":os.path.basename(preview) if preview_created else None
      },
      "glb_bytes":glb_bytes
    }
    with open(manifest,"w",encoding="utf-8") as stream:
      json.dump(report,stream,indent=2,ensure_ascii=False)
    print("PISHTAZ ASSET BUILD AND VALIDATION PASSED")
    print(json.dumps(report,indent=2,ensure_ascii=False))

if __name__=="__main__":
    build()
