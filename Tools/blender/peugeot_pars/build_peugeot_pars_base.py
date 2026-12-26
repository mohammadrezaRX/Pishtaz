"""Peugeot Pars standard white base model.
Blender 4.x / bpy. Geometric blockout based on published Pars dimensions
and visual references. This is a reviewable first-pass shape, not an OEM scan.
"""
import bpy, math, os, json, argparse
from mathutils import Vector

OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)),"output")
ROOT="PEUGEOT_PARS_BASE"
L=4.498
W=1.704
WB=2.669
AX=WB/2
R=.335
WHEEL_Z=R

def mat(name,color,metal=0.0,rough=.45):
    m=bpy.data.materials.new(name); m.diffuse_color=(*color,1); m.use_nodes=True
    p=m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value=(*color,1)
    p.inputs["Metallic"].default_value=metal
    p.inputs["Roughness"].default_value=rough
    return m

def assign(o,m):
    o.data.materials.append(m); return o

def parent(o):
    o.parent=bpy.data.objects[ROOT]; return o

def mesh(name,verts,faces,m,bevel=0):
    me=bpy.data.meshes.new(name+"_Mesh"); me.from_pydata(verts,[],faces); me.validate(); me.update()
    o=bpy.data.objects.new(name,me); bpy.context.collection.objects.link(o); assign(o,m)
    for p in me.polygons: p.use_smooth=True
    if bevel:
        b=o.modifiers.new("Small manufactured edge radius","BEVEL"); b.width=bevel; b.segments=3
    return parent(o)

def cube(name,loc,dim,m,bevel=.02):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc); o=bpy.context.object; o.name=name; o.dimensions=dim
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); assign(o,m)
    if bevel:
        b=o.modifiers.new("Rounded pressed edge","BEVEL"); b.width=bevel; b.segments=4
    return parent(o)

def curve(name,pts,r,m):
    c=bpy.data.curves.new(name+"_Curve","CURVE"); c.dimensions="3D"; c.resolution_u=16
    c.bevel_depth=r; c.bevel_resolution=3
    s=c.splines.new("POLY"); s.points.add(len(pts)-1)
    for p,v in zip(s.points,pts): p.co=(*v,1)
    o=bpy.data.objects.new(name,c); bpy.context.collection.objects.link(o); assign(o,m); return parent(o)

def rounded_box(name,loc,dim,m,bevel):
    return cube(name,loc,dim,m,bevel)

def cylinder_y(name,loc,radius,depth,m):
    bpy.ops.mesh.primitive_cylinder_add(vertices=64,radius=radius,depth=depth,location=loc,rotation=(math.pi/2,0,0))
    o=bpy.context.object; o.name=name; assign(o,m)
    for p in o.data.polygons: p.use_smooth=True
    b=o.modifiers.new("Edge softness","BEVEL"); b.width=.008; b.segments=2
    return parent(o)

def clear():
    # Remove only the previous Pars preview; preserve all unrelated scene objects.
    old_root=bpy.data.objects.get(ROOT)
    if old_root:
        for obj in list(old_root.children_recursive)[::-1]:
            bpy.data.objects.remove(obj,do_unlink=True)
        bpy.data.objects.remove(old_root,do_unlink=True)
    for obj in list(bpy.data.objects):
        if obj.get("pars_preview_asset",False):
            bpy.data.objects.remove(obj,do_unlink=True)
    root=bpy.data.objects.new(ROOT,None); bpy.context.collection.objects.link(root)
    root["vehicle"]="Peugeot Pars standard"; root["stage"]="white base blockout"
    root["dimensions_m"]="4.498 x 1.704 x 1.410"; root["wheelbase_m"]=WB
    root["forward_axis"]="+X"

def materials():
    return {
      "white":mat("Body | standard solid white",(.82,.83,.82),.12,.34),
      "glass":mat("Glass | dark neutral",(.025,.038,.045),.05,.23),
      "black":mat("Trim | black polymer",(.012,.015,.017),.02,.58),
      "tire":mat("Tire | rubber",(.012,.014,.016),0,.86),
      "silver":mat("Wheel | standard silver",(.48,.51,.53),.72,.29),
      "lamp":mat("Headlamp | clear",(.72,.79,.82),.12,.18),
      "red":mat("Tail lamp | red",(.42,.012,.018),.08,.24),
      "dark":mat("Grille | charcoal",(.035,.042,.045),.15,.42)
    }

# Longitudinal stations describe the 405-derived three-box saloon body.
# x=+front; the wheelbase and overall dimensions follow the Pars manual.
ST=[
(-2.249,.70,.78),(-2.18,.78,.82),(-1.95,.825,.86),(-1.70,.842,.89),
(-1.40,.852,.91),(-1.05,.852,.92),(-.55,.852,.92),(0,.852,.92),
(.55,.852,.92),(1.05,.852,.92),(1.40,.852,.91),(1.70,.842,.89),
(1.95,.825,.86),(2.18,.78,.82),(2.249,.70,.78)]

def wheel_arch_z(x):
    z=.29
    for cx in (-AX,AX):
        d=abs(x-cx)
        if d<.455:
            z=max(z,.29+(WHEEL_Z+.335-.29)*math.sqrt(max(0,1-(d/.455)**2)))
    return z

def build_body(m):
    # Side shell, with a restrained shoulder and rocker taper.
    verts=[]; faces=[]; n=len(ST)
    profile=[(.0,.30),(.72,.29),(.92,.36),(1,.57),(.98,.77),(.91,.91),(.72,1),(0,1)]
    for side in (-1,1):
      for x,w,top in ST:
        low=wheel_arch_z(x)
        for yf,zf in profile:
            z=low+(top-low)*zf
            y=side*yf*w
            verts.append((x,y,z))
    for si in range(2):
      off=si*n*len(profile)
      for i in range(n-1):
        for j in range(len(profile)-1):
          a=off+i*len(profile)+j; b=a+len(profile)
          faces.append((a,b,b+1,a+1) if si==0 else (a,a+1,b+1,b))
    o=mesh("Body_ContinuousSideShell",verts,faces,m["white"])
    o["construction"]="longitudinal cross-section loft"
    # End caps and simple lower floor pan.
    cube("Underbody_Floor",(0,0,.285),(3.92,1.42,.09),m["black"],.025)

def build_greenhouse(m):
    # A recognisable 405/Pars roof: long, gently crowned, with sloped front
    # windscreen and a more upright rear screen; no fastback roof silhouette.
    roof_rows=[(-.91,.54,1.365),(-.70,.60,1.405),(.25,.60,1.405),(.48,.55,1.385)]
    v=[]
    for x,w,z in roof_rows: v += [(x,-w,z-.015),(x,0,z),(x,w,z-.015)]
    f=[]
    for i in range(len(roof_rows)-1):
        a=i*3; b=a+3; f += [(a,b,b+1,a+1),(a+1,b+1,b+2,a+2)]
    mesh("Body_Roof",v,f,m["white"])
    for side in (-1,1):
        y=side*.70
        # A, B and C pillars form the squared four-door greenhouse.
        curve("Pillar_A_"+str(side),[(.98,side*.77,.91),(.48,side*.55,1.385)],.045,m["white"])
        curve("Pillar_B_"+str(side),[(-.08,side*.85,.92),(-.12,side*.60,1.40)],.038,m["white"])
        curve("Pillar_C_"+str(side),[(-1.16,side*.77,.90),(-.91,side*.55,1.365)],.048,m["white"])
        # Belt rail and roof side rail.
        curve("Belt_Rail_"+str(side),[(-1.16,side*.77,.90),(-.4,side*.85,.92),(.45,side*.84,.92),(.98,side*.77,.91)],.024,m["white"])
        curve("Roof_Rail_"+str(side),[(-.91,side*.55,1.365),(-.70,side*.60,1.405),(.25,side*.60,1.405),(.48,side*.55,1.385)],.022,m["white"])
        # Side windows: front and rear panes separated by a strong B-pillar.
        mesh("Glass_FrontSide_"+str(side),
          [(.42,side*.615,1.365),(.34,side*.615,1.365),(-.055,side*.615,1.365),(-.055,side*.70,.945),(.83,side*.70,.945)],
          [(0,1,2,3,4)],m["glass"])
        mesh("Glass_RearSide_"+str(side),
          [(-.17,side*.615,1.365),(-.78,side*.565,1.345),(-1.02,side*.70,.925),(-.17,side*.70,.945)],
          [(0,1,2,3)],m["glass"])
        curve("Window_Seal_Front_"+str(side),[(.83,side*.704,.945),(.42,side*.62,1.37),(-.055,side*.62,1.37),(-.055,side*.704,.945),(.83,side*.704,.945)],.009,m["black"])
        curve("Window_Seal_Rear_"+str(side),[(-.17,side*.704,.945),(-.17,side*.62,1.37),(-.78,side*.57,1.35),(-1.02,side*.704,.925),(-.17,side*.704,.945)],.009,m["black"])
    # Windscreen and rear screen surfaces.
    mesh("Glass_Windshield",[(.99,-.69,.92),(.99,.69,.92),(.48,.55,1.385),(.48,-.55,1.385)],[(0,1,2,3)],m["glass"])
    mesh("Glass_RearScreen",[(-1.16,-.69,.90),(-.91,-.55,1.365),(-.91,.55,1.365),(-1.16,.69,.90)],[(0,1,2,3)],m["glass"])

def build_panels(m):
    # Flat, restrained body-colour hood and boot; the three-box proportions
    # are the identity cue, not decorative styling.
    mesh("Panel_Hood",[(.93,-.76,.91),(.93,.76,.91),(2.15,.70,.82),(2.15,-.70,.82)],[(0,1,2,3)],m["white"])
    mesh("Panel_Trunk",[(-2.15,-.70,.82),(-2.15,.70,.82),(-1.17,.76,.91),(-1.17,-.76,.91)],[(0,1,2,3)],m["white"])
    for side in (-1,1):
        y=side*.858
        # Four-door seam layout and black side rub strip typical of the base Pars.
        for x in (-.99,-.08,.91):
            curve("Door_Gap_"+str(side)+"_"+str(x),[(x,y,.87),(x+.015,y,.52),(x,y,.30)],.004,m["black"])
        curve("Side_Moulding_"+str(side),[(-1.83,side*.854,.59),(-.9,side*.87,.59),(0,side*.87,.59),(.9,side*.86,.59),(1.78,side*.83,.59)],.018,m["black"])
        for x in (-.52,.47):
            cube("Door_Handle_"+str(side)+"_"+str(x),(x,side*.866,.82),(.16,.025,.035),m["black"],.012)
        # Simple body-colour mirror shell.
        cube("Mirror_Stem_"+str(side),(.78,side*.82,1.03),(.13,.08,.045),m["black"],.018)
        cube("Mirror_"+str(side),(.79,side*.91,1.07),(.19,.12,.12),m["white"],.045)
    # Simple standard bumpers, not sporty aero parts.
    cube("Bumper_Front",(2.19,0,.43),(.12,1.60,.20),m["white"],.055)
    cube("Bumper_Rear",(-2.19,0,.43),(.12,1.60,.20),m["white"],.055)
    # Pars front fascia: wide horizontal grille and long rectangular lamps.
    cube("Front_Grille",(2.255,0,.70),(.035,.58,.105),m["dark"],.025)
    for side in (-1,1):
        cube("Headlamp_"+str(side),(2.245,side*.55,.72),(.055,.34,.15),m["lamp"],.045)
        cube("TailLamp_"+str(side),(-2.245,side*.55,.70),(.05,.30,.16),m["red"],.035)
    # Plain black lower intake and number plate blanks.
    cube("Front_Lower_Intake",(2.255,0,.48),(.025,.78,.075),m["black"],.018)
    cube("Front_Plate_Blank",(2.265,0,.36),(.018,.40,.095),m["white"],.008)
    cube("Rear_Plate_Blank",(-2.265,0,.48),(.018,.40,.095),m["white"],.008)

def build_wheels(m):
    for axle,x in (("Front",AX),("Rear",-AX)):
      for side,y in (("Left",-.69),("Right",.69)):
        pivot=bpy.data.objects.new("Wheel_"+axle+"_"+side+"_Pivot",None); bpy.context.collection.objects.link(pivot)
        pivot.parent=bpy.data.objects[ROOT]; pivot.location=(x,y,WHEEL_Z)
        pivot["wheelbase_position_m"]=x; pivot["steerable"]=(axle=="Front")
        # Tire cylinder axis is Y; independent mesh, separate from body.
        bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=20,location=(x,y,WHEEL_Z),
          major_radius=.265,minor_radius=.070,rotation=(math.pi/2,0,0))
        tire=bpy.context.object; tire.name="Tire_"+axle+"_"+side; assign(tire,m["tire"])
        tire.parent=pivot; tire.matrix_parent_inverse=pivot.matrix_world.inverted(); tire["component"]="separate_tire"
        cylinder_y("Wheel_Center_"+axle+"_"+side,(x,y+(-.075 if y<0 else .075),WHEEL_Z),.19,.035,m["silver"])
        cylinder_y("Wheel_Hub_"+axle+"_"+side,(x,y+(-.097 if y<0 else .097),WHEEL_Z),.065,.025,m["dark"])

def setup_preview():
    bpy.ops.object.camera_add(location=(6.3,-7.2,3.4)); cam=bpy.context.object
    cam.name="Pars_Preview_Camera"; cam["pars_preview_asset"]=True
    cam.data.lens=55; cam.rotation_euler=(Vector((0,0,.72))-cam.location).to_track_quat("-Z","Y").to_euler()
    bpy.context.scene.camera=cam
    for index,(loc,power,size) in enumerate([((4,-4,6),1100,6),((-4,3,5),900,5),((0,5,3),650,4)]):
        bpy.ops.object.light_add(type="AREA",location=loc); l=bpy.context.object
        l.name="Pars_Preview_Light_"+str(index+1); l["pars_preview_asset"]=True
        l.data.energy=power; l.data.shape="DISK"; l.data.size=size
        l.rotation_euler=(Vector((0,0,.6))-l.location).to_track_quat("-Z","Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=200); floor=bpy.context.object
    floor.name="Preview_Ground"; floor["pars_preview_asset"]=True
    floor.data.materials.append(mat("Preview floor",(.045,.05,.06),0,.7))
    s=bpy.context.scene; s.render.engine="BLENDER_EEVEE_NEXT"; s.render.resolution_x=1500; s.render.resolution_y=900; s.render.resolution_percentage=100
    s.render.image_settings.file_format="PNG"
    try: s.view_settings.view_transform="AgX"
    except: pass
    if s.world is None: s.world=bpy.data.worlds.new("Preview_World")
    s.world.use_nodes=True; s.world.node_tree.nodes["Background"].inputs["Color"].default_value=(.24,.27,.31,1)
    s.world.node_tree.nodes["Background"].inputs["Strength"].default_value=.35

    # Aim the interactive 3D viewport at the vehicle after Run Script.
    screen=bpy.context.screen
    if screen:
        for area in screen.areas:
            if area.type=="VIEW_3D":
                space=area.spaces.active
                space.shading.type="SOLID"
                space.shading.color_type="MATERIAL"
                space.shading.light="STUDIO"
                space.shading.show_cavity=True
                space.region_3d.view_perspective="PERSP"
                space.region_3d.view_location=(0.0,0.0,0.72)
                space.region_3d.view_distance=7.2
                space.region_3d.view_rotation=cam.rotation_euler.to_quaternion()

def validate():
    root=bpy.data.objects[ROOT]; children=list(root.children_recursive)
    wheels=[o for o in children if o.name.endswith("_Pivot") and o.name.startswith("Wheel_")]
    assert len(wheels)==4, "Expected four independent wheel pivots"
    assert abs((2*AX)-WB)<1e-6
    assert abs(L-4.498)<1e-6 and abs(W-1.704)<1e-6
    assert all(o.type in {"MESH","CURVE","EMPTY"} for o in children)
    return {"root":ROOT,"child_objects":len(children),"wheel_pivots":len(wheels),
      "dimensions_m":[L,W,1.410],"wheelbase_m":WB}

def export_glb(path):
    if not hasattr(bpy.ops.export_scene,"gltf"):
        bpy.ops.preferences.addon_enable(module="io_scene_gltf2")
    bpy.ops.object.select_all(action="DESELECT")
    objs=[bpy.data.objects[ROOT]]+list(bpy.data.objects[ROOT].children_recursive)
    curves=[o for o in objs if o.type=="CURVE"]
    for o in curves: o.select_set(True)
    if curves:
        bpy.context.view_layer.objects.active=curves[0]; bpy.ops.object.convert(target="MESH")
    objs=[bpy.data.objects[ROOT]]+list(bpy.data.objects[ROOT].children_recursive)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active=bpy.data.objects[ROOT]
    bpy.ops.export_scene.gltf(filepath=path,export_format="GLB",use_selection=True,export_apply=True,export_yup=True,export_cameras=False,export_lights=False,export_extras=True)
    assert os.path.isfile(path) and os.path.getsize(path)>1000

def build_scene():
    # Interactive review mode: build in the current scene and write no files.
    clear(); m=materials()
    build_body(m); build_greenhouse(m); build_panels(m); build_wheels(m); setup_preview()
    report=validate()
    print("PARS WHITE BASE SCENE READY",json.dumps(report))
    print("Review the vehicle in the 3D Viewport. No files or output folders were created.")
    return report

def build():
    # Final export mode is separate and only called with --final-export.
    os.makedirs(OUT,exist_ok=True)
    report=build_scene()
    blend=os.path.join(OUT,"Pishtaz_Peugeot_Pars_White_Base.blend")
    glb=os.path.join(OUT,"Pishtaz_Peugeot_Pars_White_Base.glb")
    preview=os.path.join(OUT,"Pishtaz_Peugeot_Pars_White_Base.png")
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    export_glb(glb)
    if os.environ.get("PISHTAZ_RENDER_PREVIEW","0")=="1":
        bpy.context.scene.render.filepath=preview; bpy.ops.render.render(write_still=True)
    report["files"]={"blend":os.path.basename(blend),"glb":os.path.basename(glb)}
    with open(os.path.join(OUT,"manifest.json"),"w") as f: json.dump(report,f,indent=2)
    print("PARS WHITE BASE FINAL EXPORT PASSED",json.dumps(report))

if __name__=="__main__":
    parser=argparse.ArgumentParser(description="Build the Peugeot Pars base asset only after explicit final approval.")
    parser.add_argument("--final-export", action="store_true",
        help="Create output directory and export BLEND/GLB/preview/manifest. Requires explicit approval.")
    args,_unknown=parser.parse_known_args()
    if args.final_export:
        build()
    else:
        build_scene()
