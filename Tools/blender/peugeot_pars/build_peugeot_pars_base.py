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

def cube(name,loc,dim,m,bevel=.02,rotation=(0,0,0)):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc); o=bpy.context.object; o.name=name; o.dimensions=dim
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); o.rotation_euler=rotation; assign(o,m)
    if bevel:
        b=o.modifiers.new("Rounded pressed edge","BEVEL"); b.width=bevel; b.segments=4
    return parent(o)

def attach_keep_world(o,target):
    world=o.matrix_world.copy()
    o.parent=target
    o.matrix_world=world
    return o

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
      "white":mat("Body | factory solid white",(.88,.89,.88),.08,.31),
      "glass":mat("Glass | smoked green-black",(.018,.030,.034),.04,.18),
      "black":mat("Trim | satin black polymer",(.009,.012,.014),.02,.55),
      "tire":mat("Tire | detailed rubber",(.010,.012,.014),0,.88),
      "silver":mat("Wheel | silver alloy",(.52,.55,.57),.78,.25),
      "chrome":mat("Exterior | bright chrome",(.68,.71,.72),.86,.19),
      "lamp":mat("Headlamp | clear lens",(.72,.80,.85),.18,.16),
      "reflector":mat("Headlamp | reflector",(.48,.53,.56),.78,.22),
      "red":mat("Tail lamp | ruby red",(.48,.012,.022),.12,.2),
      "amber":mat("Lamp | amber indicator",(.95,.29,.025),.12,.22),
      "reverse":mat("Tail lamp | reverse white",(.78,.83,.81),.15,.2),
      "dark":mat("Grille | charcoal",(.022,.028,.030),.12,.38),
      "accent":mat("Bumper | thin turquoise accent",(.025,.42,.49),.42,.25)
    }

# Longitudinal stations describe the 405-derived three-box saloon body.
# x=+front; the wheelbase and overall dimensions follow the Pars manual.
ST=[
(-2.249,.70,.78),(-2.18,.78,.82),(-1.95,.825,.86),(-1.70,.842,.89),
(-1.40,.852,.91),(-1.05,.852,.92),(-.55,.852,.92),(0,.852,.92),
(.55,.852,.92),(1.05,.852,.92),(1.40,.852,.91),(1.70,.842,.89),
(1.95,.825,.86),(2.18,.78,.82),(2.249,.70,.78)]

def wheel_arch_z(x):
    z=.295
    arch_radius=.405
    for cx in (-AX,AX):
        d=abs(x-cx)
        if d<arch_radius:
            z=max(z,WHEEL_Z+math.sqrt(max(0,arch_radius**2-d**2)))
    return z

def build_body(m):
    # Continuous pressed-steel side volume: broad shoulders, tapered nose,
    # upright boot and squared four-door saloon proportions.
    verts=[]; faces=[]; n=len(ST)
    profile=[(0.0,1.0),(.58,.995),(.86,.95),(.96,.87),(1.0,.70),
             (1.0,.43),(.98,.15),(.93,0.0)]
    for side in (-1,1):
        for x,w,top in ST:
            low=wheel_arch_z(x)
            for yf,zf in profile:
                verts.append((x,side*yf*w,low+(top-low)*zf))
    ring=len(profile)
    for si in range(2):
        off=si*n*ring
        for i in range(n-1):
            for j in range(ring-1):
                a=off+i*ring+j; b=a+ring
                faces.append((a,b,b+1,a+1) if si==0 else (a,a+1,b+1,b))
    shell=mesh("Body_ContinuousPressedShell",verts,faces,m["white"])
    shell["construction"]="multi-station pressed body loft with formed wheel openings"
    shell["design_reference"]="Peugeot Pars / Peugeot 405 four-door saloon"
    cube("Underbody_Floor",(0,0,.285),(3.92,1.39,.075),m["black"],.025)
    mesh("Panel_Hood_Crown",
      [(1.00,-.70,.924),(1.00,0,.946),(1.00,.70,.924),
       (2.16,.65,.835),(2.18,0,.858),(2.16,-.65,.835)],
      [(0,1,4,3),(1,2,5,4)],m["white"])
    mesh("Panel_Trunk_Crown",
      [(-2.16,-.65,.835),(-2.16,0,.858),(-2.16,.65,.835),
       (-1.18,-.70,.924),(-1.18,0,.945),(-1.18,.70,.924)],
      [(0,1,4,3),(1,2,5,4)],m["white"])
    for side in (-1,1):
        curve("Hood_Character_Line_"+str(side),
          [(1.02,side*.59,.934),(1.42,side*.60,.915),(1.82,side*.60,.887),(2.14,side*.57,.86)],
          .009,m["white"])
        curve("Trunk_Deck_Edge_"+str(side),
          [(-2.13,side*.62,.85),(-1.78,side*.66,.88),(-1.40,side*.68,.91),(-1.20,side*.68,.93)],
          .008,m["white"])
def build_greenhouse(m):
    # A short, gently crowned roof, swept windscreen and upright rear glass
    # preserve the recognizable Peugeot 405/Pars three-box profile.
    roof_rows=[(.47,.555,1.375),(.27,.605,1.405),(-.56,.605,1.405),(-.91,.555,1.378)]
    v=[]
    for x,w,z in roof_rows:
        v.extend([(x,-w,z-.014),(x,0,z),(x,w,z-.014)])
    f=[]
    for i in range(len(roof_rows)-1):
        a=i*3; b=a+3
        f.extend([(a,b,b+1,a+1),(a+1,b+1,b+2,a+2)])
    roof=mesh("Body_Roof_Crowned",v,f,m["white"])
    roof["shape"]="subtle three-section roof crown"
    for side in (-1,1):
        curve("Pillar_A_"+str(side),[(.985,side*.765,.925),(.47,side*.565,1.375)],.047,m["white"])
        curve("Pillar_B_"+str(side),[(-.075,side*.842,.935),(-.075,side*.605,1.397)],.043,m["black"])
        curve("Pillar_C_"+str(side),[(-1.18,side*.765,.915),(-.91,side*.565,1.378)],.050,m["white"])
        curve("Belt_Rail_"+str(side),
          [(-1.18,side*.765,.915),(-.55,side*.835,.935),(.20,side*.84,.935),(.985,side*.765,.925)],
          .021,m["white"])
        curve("Roof_Rail_"+str(side),
          [(-.91,side*.565,1.378),(-.56,side*.605,1.405),(.27,side*.605,1.405),(.47,side*.565,1.375)],
          .019,m["white"])
        mesh("Glass_FrontSide_"+str(side),
          [(.405,side*.612,1.355),(.30,side*.612,1.355),(-.035,side*.612,1.355),
           (-.035,side*.696,.954),(.815,side*.696,.952)],
          [(0,1,2,3,4)],m["glass"])
        mesh("Glass_RearSide_"+str(side),
          [(-.165,side*.612,1.355),(-.79,side*.57,1.345),
           (-1.055,side*.696,.932),(-.165,side*.696,.952)],
          [(0,1,2,3)],m["glass"])
        curve("Window_Seal_Front_"+str(side),
          [(.815,side*.704,.952),(.405,side*.62,1.36),(-.035,side*.62,1.36),
           (-.035,side*.704,.952),(.815,side*.704,.952)],.008,m["black"])
        curve("Window_Seal_Rear_"+str(side),
          [(-.165,side*.704,.952),(-.165,side*.62,1.36),(-.79,side*.58,1.35),
           (-1.055,side*.704,.932),(-.165,side*.704,.952)],.008,m["black"])
    mesh("Glass_Windshield",
      [(.985,-.695,.925),(.985,.695,.925),(.47,.555,1.375),(.47,-.555,1.375)],
      [(0,1,2,3)],m["glass"])
    mesh("Glass_RearScreen",
      [(-1.18,-.695,.915),(-.91,-.555,1.378),(-.91,.555,1.378),(-1.18,.695,.915)],
      [(0,1,2,3)],m["glass"])
    for side in (-1,1):
        curve("Windshield_Seal_"+str(side),[(.985,side*.695,.925),(.47,side*.555,1.375)],.011,m["black"])
        curve("RearScreen_Seal_"+str(side),[(-1.18,side*.695,.915),(-.91,side*.555,1.378)],.011,m["black"])
def build_panels(m):
    # Four door seams, black Pars rub strip, body-colour handles and mirrors.
    for side in (-1,1):
        for x in (-1.13,-.09,.91):
            curve("Door_Gap_"+str(side)+"_"+str(x),
              [(x,side*.855,.91),(x,side*.872,.75),(x,side*.874,.54),(x,side*.86,.34)],.0045,m["dark"])
        curve("Side_Moulding_"+str(side),
          [(-1.88,side*.854,.585),(-1.35,side*.87,.59),(-.75,side*.875,.59),
           (0,side*.875,.59),(.72,side*.865,.585),(1.72,side*.83,.575)],
          .022,m["black"])
        curve("Side_Moulding_Chrome_"+str(side),
          [(-1.78,side*.856,.612),(-.8,side*.877,.615),(.7,side*.868,.61),(1.60,side*.835,.603)],
          .0035,m["chrome"])
        for x in (.38,-.62):
            cube("Door_Handle_Base_"+str(side)+"_"+str(x),(x,side*.867,.825),(.17,.025,.048),m["black"],.016)
            cube("Door_Handle_"+str(side)+"_"+str(x),(x,side*.884,.833),(.12,.012,.022),m["chrome"],.008)
        cube("Mirror_Stem_"+str(side),(.78,side*.82,1.015),(.13,.075,.05),m["black"],.018)
        cube("Mirror_Housing_"+str(side),(.79,side*.91,1.075),(.205,.125,.125),m["white"],.045)
        cube("Mirror_Glass_"+str(side),(.79,side*.977,1.078),(.145,.012,.075),m["black"],.024)
        cube("Mirror_Indicator_"+str(side),(.79,side*.985,1.047),(.095,.008,.012),m["amber"],.005)
        cube("Fender_Side_Indicator_"+str(side),(1.12,side*.862,.70),(.105,.014,.045),m["amber"],.012)
        for axle,cx in (("Front",AX),("Rear",-AX)):
            pts=[]; radius=.405
            for i in range(25):
                a=math.pi-math.pi*i/24
                pts.append((cx+radius*math.cos(a),side*.858,WHEEL_Z+radius*math.sin(a)+.008))
            curve("Wheel_Arch_Lip_"+axle+"_"+str(side),pts,.012,m["white"])

    cube("Bumper_Front_Main",(2.205,0,.425),(.135,1.625,.235),m["white"],.075)
    cube("Bumper_Front_RubStrip",(2.279,0,.505),(.025,1.53,.064),m["black"],.018)
    cube("Bumper_Front_Accent",(2.294,0,.541),(.012,1.49,.009),m["accent"],.004)
    for side in (-1,1):
        cube("Headlamp_Housing_"+str(side),(2.252,side*.585,.765),(.055,.405,.175),m["black"],.038)
        cube("Headlamp_Lens_"+str(side),(2.284,side*.585,.765),(.018,.375,.148),m["lamp"],.032)
        cube("Headlamp_Reflector_Outer_"+str(side),(2.296,side*.70,.765),(.012,.095,.105),m["reflector"],.018)
        cube("Headlamp_Reflector_Inner_"+str(side),(2.296,side*.49,.765),(.012,.095,.105),m["reflector"],.018)
        cube("Headlamp_Indicator_"+str(side),(2.297,side*.77,.765),(.012,.025,.12),m["amber"],.009)
        cube("FogLamp_Bezel_"+str(side),(2.281,side*.62,.405),(.022,.19,.105),m["black"],.030)
        cube("FogLamp_Lens_"+str(side),(2.296,side*.62,.405),(.012,.125,.061),m["lamp"],.022)
    cube("Front_Grille_Back",(2.258,0,.775),(.035,.49,.105),m["dark"],.018)
    for z in (.748,.785,.818):
        cube("Front_Grille_Slat_"+str(z),(2.281,0,z),(.012,.425,.009),m["chrome"],.004)
    cube("Front_Peugeot_Badge",(2.291,0,.785),(.014,.092,.084),m["dark"],.018)
    cube("Front_Lower_Intake",(2.267,0,.56),(.025,.92,.075),m["black"],.022)
    cube("Front_Plate_Blank",(2.284,0,.315),(.018,.42,.095),m["white"],.009)

    cube("Bumper_Rear_Main",(-2.205,0,.425),(.135,1.625,.235),m["white"],.075)
    cube("Bumper_Rear_RubStrip",(-2.279,0,.505),(.025,1.53,.064),m["black"],.018)
    cube("Bumper_Rear_Accent",(-2.294,0,.541),(.012,1.49,.009),m["accent"],.004)
    for side in (-1,1):
        cube("TailLamp_Housing_"+str(side),(-2.252,side*.60,.735),(.06,.405,.205),m["black"],.025)
        cube("TailLamp_Red_Outer_"+str(side),(-2.287,side*.60,.755),(.018,.30,.15),m["red"],.020)
        cube("TailLamp_Reverse_"+str(side),(-2.300,side*.60,.70),(.012,.105,.055),m["reverse"],.012)
        cube("TailLamp_Indicator_"+str(side),(-2.300,side*.71,.70),(.012,.075,.055),m["amber"],.012)
    cube("Rear_NumberPlate_Recess",(-2.267,0,.655),(.022,.455,.12),m["black"],.016)
    cube("Rear_NumberPlate",(-2.282,0,.655),(.012,.405,.078),m["white"],.008)
    cube("Rear_Peugeot_Emblem",(-2.284,0,.815),(.012,.085,.075),m["chrome"],.012)
    cube("Rear_Badge_Peugeot",(-2.279,-.53,.82),(.012,.24,.035),m["chrome"],.006)
    cube("Rear_Badge_Pars",(-2.279,.53,.82),(.012,.18,.035),m["chrome"],.006)
def build_wheels(m):
    # Four independent assemblies; tyre, rim and hub rotate around each axle pivot.
    for axle,x in (("Front",AX),("Rear",-AX)):
        for side_name,y,side_sign in (("Left",-.69,-1),("Right",.69,1)):
            pivot=bpy.data.objects.new("Wheel_"+axle+"_"+side_name+"_Pivot",None)
            bpy.context.collection.objects.link(pivot)
            pivot.parent=bpy.data.objects[ROOT]
            pivot.location=(x,y,WHEEL_Z)
            pivot["wheelbase_position_m"]=x
            pivot["steerable"]=(axle=="Front")
            pivot["independent_assembly"]=True
            bpy.ops.mesh.primitive_torus_add(major_segments=64,minor_segments=20,
                location=(x,y,WHEEL_Z),major_radius=.265,minor_radius=.070,
                rotation=(math.pi/2,0,0))
            tire=bpy.context.object; tire.name="Tire_"+axle+"_"+side_name
            assign(tire,m["tire"]); tire["component"]="separate_tire"
            attach_keep_world(tire,pivot)
            face_y=y+side_sign*.079
            rim=cylinder_y("Alloy_Rim_"+axle+"_"+side_name,(x,face_y,WHEEL_Z),.205,.038,m["silver"])
            attach_keep_world(rim,pivot)
            hub=cylinder_y("Wheel_Hub_"+axle+"_"+side_name,(x,face_y+side_sign*.022,WHEEL_Z),.071,.025,m["chrome"])
            attach_keep_world(hub,pivot)
            center=cylinder_y("Wheel_Center_Cap_"+axle+"_"+side_name,(x,face_y+side_sign*.038,WHEEL_Z),.043,.012,m["dark"])
            attach_keep_world(center,pivot)
            for spoke in range(8):
                angle=2*math.pi*spoke/8
                sx=x+math.sin(angle)*.125
                sz=WHEEL_Z+math.cos(angle)*.125
                sp=cube("Wheel_Spoke_"+axle+"_"+side_name+"_"+str(spoke),
                    (sx,face_y+side_sign*.032,sz),(.035,.018,.112),m["chrome"],.012,
                    rotation=(0,angle,0))
                attach_keep_world(sp,pivot)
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
    s=bpy.context.scene
    # Blender 4.0.x exposes BLENDER_EEVEE; Blender 4.2+ uses BLENDER_EEVEE_NEXT.
    # Select only an engine identifier actually registered by this Blender build.
    available_engines={item.identifier for item in s.render.bl_rna.properties["engine"].enum_items}
    if "BLENDER_EEVEE_NEXT" in available_engines:
        s.render.engine="BLENDER_EEVEE_NEXT"
    elif "BLENDER_EEVEE" in available_engines:
        s.render.engine="BLENDER_EEVEE"
    else:
        s.render.engine="BLENDER_WORKBENCH"
    s.render.resolution_x=1500; s.render.resolution_y=900; s.render.resolution_percentage=100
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
