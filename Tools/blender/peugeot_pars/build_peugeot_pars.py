"""Procedural PISHTAZ Peugeot Pars-inspired sporty sedan.
Blender 4.x, bpy only. Run from Blender Scripting or:
blender --background --python build_peugeot_pars.py
Creates editable BLEND and Godot-ready GLB in ./output.
This is an original game-oriented interpretation, not an OEM-accurate replica.
"""
import bpy, math, os
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "output")
ROOT = "PARS_SPORT_ROOT"
LENGTH, WIDTH = 4.52, 1.78
WHEEL_R, WHEEL_W, WHEEL_Z = 0.345, 0.225, 0.405
WHEEL_X, WHEEL_Y = (-1.38, 1.38), (-0.91, 0.91)

def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)

def root_empty():
    o = bpy.data.objects.new(ROOT, None)
    bpy.context.collection.objects.link(o)
    o.empty_display_type, o.empty_display_size = "PLAIN_AXES", 0.35
    o["asset_id"] = "PISHTAZ_PARS_SPORT"
    return o

def parent(o, p=None):
    o.parent = p or bpy.data.objects.get(ROOT)
    return o

def mat(name, color, metallic=0.0, rough=0.4, transmission=0.0, coat=0.0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = color
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = color
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    if "Transmission" in b.inputs: b.inputs["Transmission"].default_value = transmission
    if "Coat Weight" in b.inputs: b.inputs["Coat Weight"].default_value = coat
    return m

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
    o.modifiers.new("Weighted corner normals", "WEIGHTED_NORMAL")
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
    o=bpy.context.object; o.name=name; assign(o,material); smooth(o); bevel(o,0.006,2)
    return parent(o)

def materials():
    return {
      "paint":mat("Paint | metallic midnight blue",(0.045,0.17,0.30,1),.72,.23,coat=.35),
      "black":mat("Trim | satin black",(.012,.017,.022,1),.2,.36),
      "glass":mat("Glass | smoked blue",(.018,.055,.075,1),.35,.13,.18),
      "rubber":mat("Tire | rubber",(.012,.014,.016,1),0,.84),
      "alloy":mat("Rim | machined alloy",(.52,.58,.63,1),.9,.2),
      "darkmetal":mat("Rim | graphite",(.045,.055,.065,1),.75,.28),
      "chrome":mat("Trim | chrome",(.75,.8,.84,1),.94,.16),
      "white":mat("Lamp | clear lens",(.85,.93,1,1),.15,.12,.1),
      "red":mat("Lamp | red",(.65,.012,.02,1),.2,.18),
      "amber":mat("Lamp | amber",(1,.22,.012,1),.1,.2),
      "interior":mat("Interior | charcoal",(.025,.03,.035,1),.05,.72),
      "seat":mat("Interior | fabric",(.06,.07,.08,1),0,.88),
      "plate":mat("Plate | neutral",(.72,.74,.72,1),.1,.45)
    }

def arch_floor(x):
    z=.235
    for wx in WHEEL_X:
        d=abs(x-wx)
        if d<.49: z=max(z,WHEEL_Z+WHEEL_R*.91-math.sqrt(max(0,.49**2-d**2))*.82)
    return z

def create_body(m):
    # Lofted cross-sections form a continuous body shell with tapered ends.
    stations=[(-2.23,.74,.67),(-2.12,.81,.76),(-1.88,.86,.86),(-1.48,.89,.91),
      (-1.05,.90,.92),(-.55,.90,.93),(0,.90,.94),(.55,.90,.93),
      (1.05,.90,.92),(1.48,.89,.91),(1.88,.86,.86),(2.12,.81,.76),(2.23,.74,.67)]
    ring=[(0,0),(.72,0),(.94,.10),(1,.48),(.93,.83),(.72,1),(0,1)]
    v=[]; n=len(ring)
    for side in (1,-1):
      for x,w,top in stations:
        low=arch_floor(x)
        for yf,zf in ring: v.append((x,side*yf*w,low+(top-low)*zf))
    f=[]; count=len(stations)*n
    for side_i in range(2):
      off=side_i*count
      for i in range(len(stations)-1):
        for j in range(n-1):
          a=off+i*n+j; b=a+n
          f.append((a,b,b+1,a+1) if side_i==0 else (a,a+1,b+1,b))
    for j in range(n-1):
      f.append((j,j+1,count+j+1,count+j))
      a=(len(stations)-1)*n+j
      f.append((a,count+a,count+a+1,a+1))
    o=mesh("BODY_MainShell",v,f,m["paint"])
    o["component"]="main_body_shell"; o["customization_slot"]="body_paint"

def create_cabin(m):
    # Cabin shell is a separate editable mesh.
    st=[(-1.17,.69,.91,1.37),(-.82,.67,.94,1.58),(-.48,.64,.95,1.66),
        (.63,.64,.95,1.66),(1.02,.68,.92,1.43),(1.25,.69,.88,1.12)]
    v=[]
    for x,w,lo,hi in st:
      v += [(x,-w,lo),(x,w,lo),(x,w*.84,hi),(x,-w*.84,hi)]
    f=[]
    for i in range(len(st)-1):
      a=i*4;b=a+4
      f += [(a,b,b+1,a+1),(a+1,b+1,b+2,a+2),(a+2,b+2,b+3,a+3),(a+3,b+3,b,a)]
    f += [(0,1,2,3),(len(v)-4,len(v)-1,len(v)-2,len(v)-3)]
    mesh("CABIN_RoofAndPillars",v,f,m["paint"],.012)
    # Individually replaceable side glazing.
    for side in (-1,1):
      y=side*.652
      mesh("GLASS_SideFront_"+str(side),
        [(-.98,y,1.405),(-.73,side*.625,1.575),(-.18,side*.625,1.575),(-.18,y,1.405)],
        [(0,1,2,3)],m["glass"])
      mesh("GLASS_SideRear_"+str(side),
        [(-.08,y,1.405),(-.08,side*.625,1.575),(.58,side*.625,1.575),(.88,y,1.405)],
        [(0,1,2,3)],m["glass"])
    mesh("GLASS_Windshield",[(1.025,-.62,1.43),(1.025,.62,1.43),(.66,.59,1.625),(.66,-.59,1.625)],[(0,1,2,3)],m["glass"])
    mesh("GLASS_RearScreen",[(-1.12,-.62,1.39),(-.77,-.59,1.59),(-.77,.59,1.59),(-1.12,.62,1.39)],[(0,1,2,3)],m["glass"])
    roof=mesh("BODY_RoofPanel",[(-.76,-.55,1.638),(-.76,.55,1.638),(.57,.55,1.638),(.57,-.55,1.638)],[(0,1,2,3)],m["paint"])
    roof["customization_slot"]="roof_accessory"

def create_panels(m):
    hood=mesh("PANEL_Hood",[(.92,-.69,.925),(.92,.69,.925),(1.92,.65,.86),(2.12,-.65,.79)],[(0,1,2,3)],m["paint"],.012)
    hood["customization_slot"]="hood"
    trunk=mesh("PANEL_Trunk",[(-2.10,-.65,.79),(-2.10,.65,.79),(-1.40,.68,.92),(-1.40,-.68,.92)],[(0,1,2,3)],m["paint"],.012)
    trunk["customization_slot"]="trunk"
    for side in (-1,1):
      y=side*.895
      for idx,(x0,x1) in enumerate(((-.98,-.08),(-.02,.88))):
        line("SEAM_Door_%s_%s"%(side,idx),[(x0,y,.91),(x0+.025,y,.48),((x0+x1)*.5,y,.40),(x1-.025,y,.48),(x1,y,.90)],.006,m["black"])
        cube("HANDLE_Door_%s_%s"%(side,idx),((x0+x1)*.5,side*.904,.82),(.16,.025,.035),m["chrome"],.01)
    front=cube("BUMPER_Front_Sport",(2.20,0,.48),(.20,1.63,.27),m["black"],.075)
    front["customization_slot"]="front_bumper"
    rear=cube("BUMPER_Rear_Sport",(-2.18,0,.48),(.19,1.62,.27),m["black"],.07)
    rear["customization_slot"]="rear_bumper"
    cube("GRILLE_Main",(2.305,0,.62),(.035,.78,.19),m["darkmetal"],.025)
    for z in (.56,.61,.66): line("GRILLE_Bar_"+str(z),[(2.329,-.36,z),(2.329,.36,z)],.008,m["chrome"])
    for side in (-1,1):
      h=sphere("LIGHT_Headlamp_"+str(side),(2.13,side*.59,.78),(.10,.24,.075),m["white"])
      h["customization_slot"]="headlight"
      sphere("LIGHT_Indicator_"+str(side),(2.17,side*.76,.69),(.055,.07,.035),m["amber"])
      t=sphere("LIGHT_Tail_"+str(side),(-2.13,side*.61,.77),(.075,.23,.10),m["red"])
      t["customization_slot"]="taillight"
      cube("MIRROR_Stem_"+str(side),(.72,side*.88,1.12),(.12,.09,.045),m["black"],.02)
      sphere("MIRROR_Housing_"+str(side),(.78,side*.96,1.15),(.13,.085,.065),m["paint"])
      cylinder_y("EXHAUST_Tip_"+str(side),(-2.285,side*.52,.39),.045,.10,m["chrome"],32)
    cube("DIFFUSER_Rear",(-2.235,0,.34),(.08,.90,.08),m["darkmetal"],.02)
    cube("PLATE_Front",(2.326,0,.445),(.018,.42,.105),m["plate"],.008)
    cube("PLATE_Rear",(-2.286,0,.445),(.018,.42,.105),m["plate"],.008)

def create_wheel(name,x,side,m,front):
    y=side*.91; z=WHEEL_Z
    pivot=bpy.data.objects.new(name+"_PIVOT",None); bpy.context.collection.objects.link(pivot)
    pivot.location=(x,y,z); pivot.empty_display_type="CIRCLE"; pivot.empty_display_size=.18; parent(pivot)
    bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=20,location=(x,y,z),
        major_radius=WHEEL_R*.79,minor_radius=WHEEL_R*.21,rotation=(math.radians(90),0,0))
    tire=bpy.context.object; tire.name=name+"_TIRE"; assign(tire,m["rubber"]); smooth(tire)
    tire.parent=pivot; tire.location=(0,0,0); tire["component"]="tire"; tire["customization_slot"]="tire"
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
    disc=cylinder_y(name+"_BRAKE_DISC",(x,y-side*.035,z),WHEEL_R*.48,.018,m["chrome"],64)
    disc.parent=pivot; disc.location=(0,-side*.035,0)
    cal=cube(name+"_BRAKE_CALIPER",(x+WHEEL_R*.34,y+side*.005,z),(.10,.07,.18),m["red"],.025)
    cal.parent=pivot; cal.location=(WHEEL_R*.34,side*.005,0)
    pivot["wheel_corner"]=name; pivot["steerable"]=bool(front); pivot["rotation_axis"]="local Y"

def create_wheels(m):
    for x in WHEEL_X:
      for side in (-1,1):
        axle="FRONT" if x>0 else "REAR"
        corner="LEFT" if side>0 else "RIGHT"
        create_wheel("WHEEL_"+axle+"_"+corner,x,side,m,x>0)

def create_interior(m):
    cube("INTERIOR_Floor",(-.02,0,.73),(2.40,1.35,.10),m["interior"],.04)
    cube("INTERIOR_Dashboard",(.83,0,1.03),(.30,1.28,.20),m["interior"],.055)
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
    bpy.ops.object.camera_add(location=(6.8,-8.2,4.6))
    cam=bpy.context.object; cam.name="PREVIEW_Camera"; cam.data.lens=52; look_at(cam,(0,0,.78))
    bpy.context.scene.camera=cam
    for i,(loc,power,size) in enumerate([((4.5,-4.5,6.5),1700,5),((-4,2.8,5),1300,4),((0,5,3.2),900,3)]):
      bpy.ops.object.light_add(type="AREA",location=loc)
      l=bpy.context.object; l.name="PREVIEW_AreaLight_"+str(i); l.data.energy=power; l.data.shape="DISK"; l.data.size=size; look_at(l,(0,0,.6))
    groundmat=mat("Preview | ground",(.035,.045,.055,1),.12,.7)
    bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.015))
    g=bpy.context.object; g.name="PREVIEW_Ground"; assign(g,groundmat); g["preview_only"]=True
    s=bpy.context.scene; s.render.engine="BLENDER_EEVEE_NEXT"
    s.render.resolution_x=1400; s.render.resolution_y=900; s.render.resolution_percentage=100
    s.render.image_settings.file_format="PNG"; s.view_settings.view_transform="AgX"

def export_glb(path):
    r=bpy.data.objects[ROOT]
    objs=[r]+list(r.children_recursive)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active=r
    bpy.ops.export_scene.gltf(filepath=path,export_format="GLB",use_selection=True,
      export_apply=True,export_yup=True,export_materials="EXPORT",
      export_cameras=False,export_lights=False)
    bpy.ops.object.select_all(action="DESELECT")

def build():
    os.makedirs(OUT,exist_ok=True)
    clear_scene(); root_empty(); m=materials()
    create_body(m); create_cabin(m); create_panels(m); create_wheels(m); create_interior(m); preview_setup()
    blend=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Sport.blend")
    glb=os.path.join(OUT,"Pishtaz_Peugeot_Pars_Sport.glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    export_glb(glb)
    print("PISHTAZ ASSET READY",blend,glb,sep="\n")

if __name__=="__main__": build()
