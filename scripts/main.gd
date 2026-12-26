extends Node3D

const ROAD_LENGTH := 380.0
const ROAD_WIDTH := 22.0

var player: RigidBody3D
var follow_camera: Camera3D
var speed_label: Label
var debug_label: Label
var _debug_visible := false
var _debug_key_was_pressed := false
var grass_material: StandardMaterial3D
var asphalt_material: StandardMaterial3D
var concrete_material: StandardMaterial3D
var touch_state: Dictionary = {
	"left": false,
	"right": false,
	"gas": false,
	"brake": false
}


func _ready() -> void:
	_prepare_materials()
	_build_environment()
	_build_ground()
	_build_road()
	_build_road_markings()
	_build_parked_cars()
	_build_roadside_props()
	_build_player()
	_build_camera()
	_build_hud()
	get_viewport().size_changed.connect(_layout_touch_controls)


func _process(_delta: float) -> void:
	if not is_instance_valid(player):
		return

	if is_instance_valid(speed_label):
		speed_label.text = "%03d KM/H" % roundi(float(player.call("get_speed_kmh")))

	var debug_pressed := Input.is_key_pressed(KEY_F3)
	if debug_pressed and not _debug_key_was_pressed:
		_debug_visible = not _debug_visible
		if is_instance_valid(debug_label):
			debug_label.visible = _debug_visible
	_debug_key_was_pressed = debug_pressed

	if _debug_visible and is_instance_valid(debug_label):
		var data: Dictionary = player.call("get_physics_debug_data")
		var lines := [
			"RPM: %04d   GEAR: %s   CLUTCH: %d%%" % [
				roundi(float(data.get("rpm", 0.0))),
				str(data.get("gear", "-")),
				roundi(float(data.get("clutch_engagement", 0.0)) * 100.0)
			],
			"ABS: %s   TCS: %s   ESC: %s" % [
				"ACTIVE" if bool(data.get("abs_active", false)) else "READY",
				"ACTIVE" if bool(data.get("tcs_active", false)) else "READY",
				"ON" if bool(data.get("stability_enabled", false)) else "OFF"
			],
			"Grounded wheels: %d/4" % int(data.get("grounded_wheels", 0)),
			"Steer: %.2f rad" % float(data.get("steering_angle", 0.0))
		]
		var wheel_data: Array = data.get("wheels", [])
		for wheel in wheel_data:
			lines.append(
				"W%d load %4dN slip %+.2f angle %+.2f comp %.2fm" % [
					int(wheel.get("index", 0)) + 1,
					roundi(float(wheel.get("normal_load", 0.0))),
					float(wheel.get("slip_ratio", 0.0)),
					float(wheel.get("slip_angle", 0.0)),
					float(wheel.get("suspension_compression", 0.0))
				]
			)
		debug_label.text = "\n".join(lines)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		return

	var steering := 0.0
	if bool(touch_state["left"]):
		steering -= 1.0
	if bool(touch_state["right"]):
		steering += 1.0
	player.call(
		"set_touch_input",
		steering,
		1.0 if bool(touch_state["gas"]) else 0.0,
		1.0 if bool(touch_state["brake"]) else 0.0
	)

func _build_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.20, 0.43, 0.70)
	sky_material.sky_horizon_color = Color(0.72, 0.82, 0.90)
	sky_material.ground_bottom_color = Color(0.12, 0.16, 0.11)
	sky_material.ground_horizon_color = Color(0.42, 0.52, 0.40)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.77, 0.82)
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var sunlight := DirectionalLight3D.new()
	sunlight.name = "Sun"
	sunlight.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sunlight.light_energy = 1.15
	sunlight.shadow_enabled = true
	add_child(sunlight)


func _prepare_materials() -> void:
	grass_material = _load_pbr_material(
		"Grass001", "Grass001", Vector2(125.0, 125.0)
	)
	asphalt_material = _load_pbr_material(
		"Asphalt033", "Asphalt033", Vector2(22.0, ROAD_LENGTH)
	)
	concrete_material = _load_pbr_material(
		"Concrete034", "Concrete034", Vector2(3.0, ROAD_LENGTH)
	)


func _load_pbr_material(
	folder_name: String,
	texture_prefix: String,
	tiling: Vector2
) -> StandardMaterial3D:
	var base_path := "res://Assets/Imported/Textures/%s/%s_1K-JPG_" % [
		folder_name, texture_prefix
	]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.roughness = 0.92
	material.uv1_scale = Vector3(tiling.x, tiling.y, 1.0)
	material.texture_repeat = true

	var color_path := base_path + "Color.jpg"
	assert(ResourceLoader.exists(color_path), "Missing PBR albedo texture: " + color_path)
	material.albedo_texture = load(color_path) as Texture2D

	var normal_path := base_path + "NormalGL.jpg"
	if ResourceLoader.exists(normal_path):
		material.normal_texture = load(normal_path) as Texture2D
		material.normal_enabled = material.normal_texture != null

	var roughness_path := base_path + "Roughness.jpg"
	if ResourceLoader.exists(roughness_path):
		material.roughness_texture = load(roughness_path) as Texture2D

	var ao_path := base_path + "AmbientOcclusion.jpg"
	if ResourceLoader.exists(ao_path):
		material.ao_texture = load(ao_path) as Texture2D
		material.ao_enabled = material.ao_texture != null

	return material


func _build_ground() -> void:
	var ground := StaticBody3D.new()
	ground.name = "GrassGround"
	ground.position.y = -0.30
	add_child(ground)

	var ground_shape := CollisionShape3D.new()
	var ground_box := BoxShape3D.new()
	ground_box.size = Vector3(500.0, 0.5, 500.0)
	ground_shape.shape = ground_box
	ground.add_child(ground_shape)
	ground.set_meta("surface_friction", 0.62)
	var ground_physics := PhysicsMaterial.new()
	ground_physics.friction = 0.62
	ground.physics_material_override = ground_physics

	var grass_surface := MeshInstance3D.new()
	grass_surface.name = "GrassPBRSurface"
	var grass_plane := PlaneMesh.new()
	grass_plane.size = Vector2(500.0, 500.0)
	grass_surface.mesh = grass_plane
	grass_surface.position.y = 0.255
	grass_surface.material_override = grass_material
	ground.add_child(grass_surface)

func _build_road() -> void:
	var road := StaticBody3D.new()
	road.name = "AsphaltRoad"
	add_child(road)

	var road_shape := CollisionShape3D.new()
	var road_box := BoxShape3D.new()
	road_box.size = Vector3(ROAD_WIDTH, 0.24, ROAD_LENGTH)
	road_shape.shape = road_box
	road.add_child(road_shape)
	road.set_meta("surface_friction", 1.08)
	var road_physics := PhysicsMaterial.new()
	road_physics.friction = 1.0
	road.physics_material_override = road_physics

	var road_surface := MeshInstance3D.new()
	road_surface.name = "AsphaltPBRSurface"
	var road_plane := PlaneMesh.new()
	road_plane.size = Vector2(ROAD_WIDTH, ROAD_LENGTH)
	road_surface.mesh = road_plane
	road_surface.position.y = 0.125
	road_surface.material_override = asphalt_material
	road.add_child(road_surface)

	for side in [-1.0, 1.0]:
		_add_static_box(
			"ConcreteRoadCurb",
			Vector3(0.42, 0.48, ROAD_LENGTH),
			Vector3(side * 11.0, 0.26, 0.0),
			concrete_material
		)

		var shoulder := MeshInstance3D.new()
		shoulder.name = "ConcreteRoadsideShoulder"
		var shoulder_plane := PlaneMesh.new()
		shoulder_plane.size = Vector2(2.8, ROAD_LENGTH)
		shoulder.mesh = shoulder_plane
		shoulder.position = Vector3(side * 12.75, 0.006, 0.0)
		shoulder.material_override = concrete_material
		add_child(shoulder)

func _build_road_markings() -> void:
	var line_material := _make_material(Color(0.88, 0.89, 0.84), 0.85)
	var yellow_material := _make_material(Color(0.93, 0.71, 0.19), 0.8)

	for side in [-1.0, 1.0]:
		_add_box(self, "RoadEdgeLine", Vector3(0.14, 0.025, ROAD_LENGTH - 2.0),
			Vector3(side * 10.45, 0.135, 0.0), line_material)
		_add_box(self, "ParkingLaneLine", Vector3(0.12, 0.025, ROAD_LENGTH - 2.0),
			Vector3(side * 4.7, 0.135, 0.0), yellow_material)

	for z in range(-175, 176, 14):
		_add_box(self, "CenterLaneDash", Vector3(0.16, 0.026, 6.0),
			Vector3(0.0, 0.137, float(z)), line_material)

	for z in range(-145, 146, 48):
		for side in [-1.0, 1.0]:
			_add_box(self, "ParkingBayEnd", Vector3(4.7, 0.025, 0.12),
				Vector3(side * 7.35, 0.138, float(z)), line_material)


func _build_parked_cars() -> void:
	var placeholder_material := _make_material(Color(0.34, 0.39, 0.45), 0.84, 0.05)
	for index in range(6):
		var left_z := -112.0 + float(index) * 43.0
		var right_z := -91.0 + float(index) * 43.0
		_spawn_parked_car(-7.35, left_z, false, placeholder_material)
		_spawn_parked_car(7.35, right_z, true, placeholder_material)


func _spawn_parked_car(
	x: float,
	z: float,
	face_backwards: bool,
	placeholder_material: Material
) -> void:
	var parked_car := StaticBody3D.new()
	parked_car.name = "ParkedCar"
	parked_car.position = Vector3(x, 0.12, z)
	if face_backwards:
		parked_car.rotation.y = PI
	add_child(parked_car)

	var collider := CollisionShape3D.new()
	var collision_box := BoxShape3D.new()
	collision_box.size = Vector3(2.2, 1.4, 4.5)
	collider.shape = collision_box
	collider.position.y = 0.70
	parked_car.add_child(collider)

	_add_box(
		parked_car,
		"ParkedCarPlaceholderCube",
		Vector3(2.12, 1.48, 4.35),
		Vector3(0.0, 0.74, 0.0),
		placeholder_material
	)


func _build_roadside_props() -> void:
	var trunk_material := _make_material(Color(0.24, 0.13, 0.065), 0.96)
	var foliage_material := _make_material(Color(0.16, 0.38, 0.17), 0.94)
	var foliage_light := _make_material(Color(0.24, 0.49, 0.20), 0.94)
	var lamp_material := _make_material(Color(0.12, 0.15, 0.17), 0.55, 0.45)
	var lamp_glow := StandardMaterial3D.new()
	lamp_glow.albedo_color = Color(1.0, 0.82, 0.48)
	lamp_glow.emission_enabled = true
	lamp_glow.emission = Color(1.0, 0.68, 0.28)
	lamp_glow.emission_energy_multiplier = 1.4

	for index in range(9):
		var z := -164.0 + float(index) * 41.0
		for side in [-1.0, 1.0]:
			_spawn_roadside_tree(Vector3(side * 20.0, 0.0, z), trunk_material, foliage_material, foliage_light)

	for index in range(7):
		var z := -150.0 + float(index) * 48.0
		for side in [-1.0, 1.0]:
			_spawn_roadside_lamp(Vector3(side * 14.6, 0.0, z), lamp_material, lamp_glow)

	for side in [-1.0, 1.0]:
		for segment in range(14):
			var z := -175.0 + float(segment) * 26.0
			_add_static_box(
				"RoadsideFencePost",
				Vector3(0.16, 1.15, 0.16),
				Vector3(side * 17.8, 0.58, z),
				concrete_material
			)
		_add_static_box(
			"RoadsideFenceRail",
			Vector3(0.16, 0.16, ROAD_LENGTH - 8.0),
			Vector3(side * 17.8, 0.85, 0.0),
			concrete_material
		)


func _spawn_roadside_tree(
	world_position: Vector3,
	trunk_material: Material,
	foliage_material: Material,
	foliage_light: Material
) -> void:
	var tree := Node3D.new()
	tree.name = "RoadsideTree"
	tree.position = world_position
	add_child(tree)

	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.16
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 2.8
	trunk.mesh = trunk_mesh
	trunk.position.y = 1.4
	trunk.material_override = trunk_material
	tree.add_child(trunk)

	for layer in range(3):
		var crown := MeshInstance3D.new()
		var crown_mesh := CylinderMesh.new()
		crown_mesh.top_radius = 0.04
		crown_mesh.bottom_radius = 1.35 - float(layer) * 0.18
		crown_mesh.height = 2.35
		crown.mesh = crown_mesh
		var spread := 1.0 - float(layer) * 0.12
		crown.scale = Vector3(spread, 1.0, spread)
		crown.position.y = 2.75 + float(layer) * 0.62
		crown.material_override = foliage_material if layer != 1 else foliage_light
		tree.add_child(crown)


func _spawn_roadside_lamp(
	world_position: Vector3,
	metal_material: Material,
	glow_material: Material
) -> void:
	var lamp := Node3D.new()
	lamp.name = "RoadsideLamp"
	lamp.position = world_position
	add_child(lamp)

	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.055
	pole_mesh.bottom_radius = 0.085
	pole_mesh.height = 6.2
	pole.mesh = pole_mesh
	pole.position.y = 3.1
	pole.material_override = metal_material
	lamp.add_child(pole)

	var arm := MeshInstance3D.new()
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(1.15, 0.09, 0.09)
	arm.mesh = arm_mesh
	arm.position = Vector3(-0.5, 6.0, 0.0)
	arm.material_override = metal_material
	lamp.add_child(arm)

	var bulb := MeshInstance3D.new()
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.18
	bulb_mesh.height = 0.36
	bulb.mesh = bulb_mesh
	bulb.position = Vector3(-1.0, 5.94, 0.0)
	bulb.material_override = glow_material
	lamp.add_child(bulb)

func _build_player() -> void:
	player = RigidBody3D.new()
	player.name = "PlayerCar"
	player.set_script(load("res://scripts/Vehicle/VehicleController.gd"))
	player.position = Vector3(0.0, 0.96, 145.0)
	player.mass = 1450.0
	player.can_sleep = false
	player.continuous_cd = true
	add_child(player)

	var collider := CollisionShape3D.new()
	var collision_box := BoxShape3D.new()
	collision_box.size = Vector3(1.95, 0.62, 4.15)
	collider.shape = collision_box
	collider.position = Vector3.ZERO
	player.add_child(collider)

	_build_geometric_player_car()


func _build_geometric_player_car() -> void:
	var geometry := Node3D.new()
	geometry.name = "PlayerCarGeometry"
	player.add_child(geometry)

	var body_paint := _make_material(Color(0.075, 0.22, 0.36), 0.27, 0.38)
	var body_highlight := _make_material(Color(0.11, 0.31, 0.48), 0.30, 0.32)
	var glass_material := _make_material(Color(0.018, 0.055, 0.078), 0.16, 0.12)
	var rubber_material := _make_material(Color(0.018, 0.021, 0.024), 0.94)
	var rim_material := _make_material(Color(0.48, 0.53, 0.58), 0.24, 0.82)
	var headlamp_material := _make_material(Color(0.90, 0.94, 1.0), 0.18, 0.12)
	var tail_lamp_material := _make_material(Color(0.72, 0.025, 0.018), 0.28, 0.08)
	var trim_material := _make_material(Color(0.035, 0.045, 0.052), 0.48, 0.35)

	# Temporary low-poly body: nose points toward local -Z.
	_add_box(geometry, "MainBody", Vector3(1.76, 0.42, 3.86), Vector3(0.0, -0.015, 0.0), body_paint)
	_add_box(geometry, "FrontHood", Vector3(1.72, 0.23, 1.22), Vector3(0.0, 0.245, -1.23), body_highlight)
	_add_box(geometry, "RearDeck", Vector3(1.72, 0.23, 0.78), Vector3(0.0, 0.245, 1.48), body_paint)
	_add_box(geometry, "Cabin", Vector3(1.43, 0.59, 1.88), Vector3(0.0, 0.49, 0.12), body_paint)
	_add_box(geometry, "Roof", Vector3(1.38, 0.105, 1.34), Vector3(0.0, 0.835, 0.16), body_highlight)

	_add_box(geometry, "FrontWindshield", Vector3(1.28, 0.37, 0.035), Vector3(0.0, 0.60, -0.835), glass_material)
	_add_box(geometry, "RearWindshield", Vector3(1.25, 0.34, 0.035), Vector3(0.0, 0.60, 1.075), glass_material)
	_add_box(geometry, "LeftSideWindow", Vector3(0.035, 0.31, 1.31), Vector3(-0.727, 0.56, 0.13), glass_material)
	_add_box(geometry, "RightSideWindow", Vector3(0.035, 0.31, 1.31), Vector3(0.727, 0.56, 0.13), glass_material)

	_add_box(geometry, "FrontBumper", Vector3(1.84, 0.15, 0.12), Vector3(0.0, -0.12, -1.96), trim_material)
	_add_box(geometry, "RearBumper", Vector3(1.84, 0.15, 0.12), Vector3(0.0, -0.12, 1.96), trim_material)
	_add_box(geometry, "FrontGrille", Vector3(0.68, 0.13, 0.035), Vector3(0.0, 0.015, -2.025), trim_material)
	_add_box(geometry, "LeftHeadlamp", Vector3(0.34, 0.105, 0.045), Vector3(-0.61, 0.105, -1.995), headlamp_material)
	_add_box(geometry, "RightHeadlamp", Vector3(0.34, 0.105, 0.045), Vector3(0.61, 0.105, -1.995), headlamp_material)
	_add_box(geometry, "LeftTailLamp", Vector3(0.38, 0.12, 0.045), Vector3(-0.59, 0.105, 2.005), tail_lamp_material)
	_add_box(geometry, "RightTailLamp", Vector3(0.38, 0.12, 0.045), Vector3(0.59, 0.105, 2.005), tail_lamp_material)

	var controller := player as VehicleController
	var visual_config: VehicleConfig = controller.vehicle_config
	var wheel_labels := ["FL", "FR", "RL", "RR"]
	for wheel_index in range(visual_config.wheel_positions.size()):
		var mount: Vector3 = visual_config.wheel_positions[wheel_index]
		var wheel_pivot := Node3D.new()
		wheel_pivot.name = "Wheel_" + wheel_labels[wheel_index]
		wheel_pivot.position = Vector3(
			mount.x,
			mount.y - visual_config.suspension_rest_length,
			mount.z
		)
		geometry.add_child(wheel_pivot)

		var tire_instance := MeshInstance3D.new()
		tire_instance.name = "TireMesh"
		var tire_mesh := CylinderMesh.new()
		tire_mesh.top_radius = visual_config.wheel_radius
		tire_mesh.bottom_radius = visual_config.wheel_radius
		tire_mesh.height = 0.26
		tire_mesh.radial_segments = 24
		tire_instance.mesh = tire_mesh
		tire_instance.rotation.z = PI * 0.5
		tire_instance.material_override = rubber_material
		wheel_pivot.add_child(tire_instance)

		var rim_instance := MeshInstance3D.new()
		rim_instance.name = "RimMesh"
		var rim_mesh := CylinderMesh.new()
		rim_mesh.top_radius = visual_config.wheel_radius * 0.59
		rim_mesh.bottom_radius = visual_config.wheel_radius * 0.59
		rim_mesh.height = 0.272
		rim_mesh.radial_segments = 20
		rim_instance.mesh = rim_mesh
		rim_instance.rotation.z = PI * 0.5
		rim_instance.material_override = rim_material
		wheel_pivot.add_child(rim_instance)

		var hub_instance := MeshInstance3D.new()
		hub_instance.name = "WheelHub"
		var hub_mesh := CylinderMesh.new()
		hub_mesh.top_radius = 0.075
		hub_mesh.bottom_radius = 0.075
		hub_mesh.height = 0.285
		hub_mesh.radial_segments = 16
		hub_instance.mesh = hub_mesh
		hub_instance.rotation.z = PI * 0.5
		hub_instance.material_override = trim_material
		wheel_pivot.add_child(hub_instance)


func _build_camera() -> void:
	follow_camera = Camera3D.new()
	follow_camera.name = "ChaseCamera"
	follow_camera.set_script(load("res://scripts/Vehicle/Camera/ChaseCamera.gd"))
	add_child(follow_camera)
	follow_camera.call("set_target", player)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(overlay)

	speed_label = Label.new()
	speed_label.text = "000 KM/H"
	speed_label.position = Vector2(24.0, 20.0)
	speed_label.size = Vector2(230.0, 42.0)
	speed_label.add_theme_font_size_override("font_size", 25)
	speed_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	speed_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	speed_label.add_theme_constant_override("shadow_offset_x", 2)
	speed_label.add_theme_constant_override("shadow_offset_y", 2)
	overlay.add_child(speed_label)

	debug_label = Label.new()
	debug_label.name = "VehicleTelemetry"
	debug_label.position = Vector2(24.0, 68.0)
	debug_label.size = Vector2(340.0, 220.0)
	debug_label.add_theme_font_size_override("font_size", 13)
	debug_label.add_theme_color_override("font_color", Color(0.82, 0.95, 1.0))
	debug_label.visible = false
	overlay.add_child(debug_label)

	var hint := Label.new()
	hint.text = "PISHTAZ  |  FREE DRIVE"
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.offset_left = -145.0
	hint.offset_right = 145.0
	hint.offset_top = 22.0
	hint.offset_bottom = 54.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 17)
	hint.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.9))
	overlay.add_child(hint)

	_create_touch_button(overlay, "◀", "left", 0.0, 24.0, 136.0)
	_create_touch_button(overlay, "▶", "right", 0.0, 148.0, 260.0)
	_create_touch_button(overlay, "BRAKE", "brake", 1.0, -260.0, -136.0)
	_create_touch_button(overlay, "GAS", "gas", 1.0, -124.0, -12.0)


func _create_touch_button(
	parent: Control,
	button_text: String,
	action: String,
	anchor_x: float,
	left_offset: float,
	right_offset: float
) -> void:
	var button := Button.new()
	button.text = button_text
	button.anchor_left = anchor_x
	button.anchor_right = anchor_x
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = left_offset
	button.offset_right = right_offset
	button.offset_top = -130.0
	button.offset_bottom = -18.0
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 34 if button_text.length() <= 2 else 17)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.025, 0.045, 0.065, 0.82)
	normal.set_corner_radius_all(20)
	normal.set_border_width_all(2)
	normal.border_color = Color(0.82, 0.90, 0.96, 0.62)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.08, 0.36, 0.62, 0.96)
	pressed.set_corner_radius_all(20)
	pressed.set_border_width_all(3)
	pressed.border_color = Color(0.94, 0.98, 1.0, 0.98)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	button.button_down.connect(_set_touch_state.bind(action, true))
	button.button_up.connect(_set_touch_state.bind(action, false))
	parent.add_child(button)

func _set_touch_state(action: String, pressed: bool) -> void:
	touch_state[action] = pressed


func _layout_touch_controls() -> void:
	# Anchored controls automatically follow screen-size changes.
	pass


func _add_static_box(
	object_name: String,
	box_size: Vector3,
	world_position: Vector3,
	material: Material
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = object_name
	body.position = world_position
	add_child(body)

	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	collider.shape = shape
	body.add_child(collider)

	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	body.add_child(mesh_instance)
	return body


func _add_box(
	parent: Node3D,
	object_name: String,
	box_size: Vector3,
	local_position: Vector3,
	material: Material
) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = object_name
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh_instance.mesh = mesh
	mesh_instance.position = local_position
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance


func _make_material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material
