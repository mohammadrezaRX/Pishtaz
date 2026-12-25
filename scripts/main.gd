extends Node3D

const PLAYER_CAR_SCRIPT = preload("res://scripts/player_car.gd")
const ROAD_LENGTH := 380.0
const ROAD_WIDTH := 22.0

var player: CharacterBody3D
var follow_camera: Camera3D
var speed_label: Label
var touch_state: Dictionary = {
	"left": false,
	"right": false,
	"gas": false,
	"brake": false
}


func _ready() -> void:
	_build_environment()
	_build_ground()
	_build_road()
	_build_road_markings()
	_build_parked_cars()
	_build_player()
	_build_camera()
	_build_hud()
	get_viewport().size_changed.connect(_layout_touch_controls)


func _process(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(follow_camera):
		return

	var desired_position := player.global_position + player.global_transform.basis * Vector3(0.0, 5.4, 12.0)
	follow_camera.global_position = follow_camera.global_position.lerp(
		desired_position, 1.0 - exp(-4.5 * delta)
	)
	follow_camera.look_at(player.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)

	if is_instance_valid(speed_label):
		speed_label.text = "%03d KM/H" % roundi(float(player.call("get_speed_kmh")))


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		return

	var steering := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or bool(touch_state["left"]):
		steering -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or bool(touch_state["right"]):
		steering += 1.0

	var accelerating := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or bool(touch_state["gas"])
	var braking := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or bool(touch_state["brake"])
	player.call("set_drive_input", steering, 1.0 if accelerating else 0.0, 1.0 if braking else 0.0)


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

	var grass_mesh := MeshInstance3D.new()
	var grass_box := BoxMesh.new()
	grass_box.size = Vector3(500.0, 0.5, 500.0)
	grass_mesh.mesh = grass_box
	grass_mesh.material_override = _make_material(Color(0.20, 0.36, 0.17), 1.0)
	ground.add_child(grass_mesh)


func _build_road() -> void:
	var road := StaticBody3D.new()
	road.name = "AsphaltRoad"
	add_child(road)

	var road_shape := CollisionShape3D.new()
	var road_box := BoxShape3D.new()
	road_box.size = Vector3(ROAD_WIDTH, 0.24, ROAD_LENGTH)
	road_shape.shape = road_box
	road.add_child(road_shape)

	var road_mesh := MeshInstance3D.new()
	var road_surface := BoxMesh.new()
	road_surface.size = Vector3(ROAD_WIDTH, 0.24, ROAD_LENGTH)
	road_mesh.mesh = road_surface
	road_mesh.material_override = _make_material(Color(0.085, 0.095, 0.11), 0.94)
	road.add_child(road_mesh)

	for side in [-1.0, 1.0]:
		_add_static_box(
			"RoadEdgeCurb",
			Vector3(0.42, 0.48, ROAD_LENGTH),
			Vector3(side * 11.0, 0.28, 0.0),
			_make_material(Color(0.48, 0.50, 0.49), 0.92)
		)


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
	var paint_colors: Array[Color] = [
		Color(0.78, 0.80, 0.82),
		Color(0.10, 0.24, 0.43),
		Color(0.60, 0.13, 0.10),
		Color(0.18, 0.20, 0.21),
		Color(0.78, 0.62, 0.24),
		Color(0.23, 0.34, 0.28)
	]

	for index in range(6):
		var left_z := -112.0 + float(index) * 43.0
		var right_z := -91.0 + float(index) * 43.0
		_spawn_parked_car(-7.35, left_z, paint_colors[index % paint_colors.size()], false)
		_spawn_parked_car(7.35, right_z, paint_colors[(index + 2) % paint_colors.size()], true)


func _spawn_parked_car(x: float, z: float, paint_color: Color, face_backwards: bool) -> void:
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

	_build_car_visual(parked_car, paint_color)


func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "PlayerCar"
	player.set_script(PLAYER_CAR_SCRIPT)
	player.position = Vector3(0.0, 0.12, 145.0)
	add_child(player)

	var collider := CollisionShape3D.new()
	var collision_box := BoxShape3D.new()
	collision_box.size = Vector3(2.2, 1.4, 4.5)
	collider.shape = collision_box
	collider.position.y = 0.70
	player.add_child(collider)

	_build_car_visual(player, Color(0.10, 0.34, 0.78))


func _build_car_visual(parent: Node3D, paint_color: Color) -> void:
	var paint := _make_material(paint_color, 0.42, 0.12)
	var glass := _make_material(Color(0.055, 0.12, 0.17), 0.18, 0.22)
	var rubber := _make_material(Color(0.025, 0.029, 0.033), 0.92)
	var rim := _make_material(Color(0.56, 0.59, 0.61), 0.34, 0.68)
	var dark_trim := _make_material(Color(0.045, 0.052, 0.058), 0.7)
	var headlamp := _make_material(Color(0.94, 0.91, 0.72), 0.25)
	var tail_lamp := _make_material(Color(0.72, 0.035, 0.025), 0.3)

	_add_box(parent, "CarBody", Vector3(1.92, 0.58, 4.18), Vector3(0.0, 0.64, 0.0), paint)
	_add_box(parent, "Cabin", Vector3(1.57, 0.72, 2.12), Vector3(0.0, 1.20, 0.16), paint)
	_add_box(parent, "Roof", Vector3(1.42, 0.08, 1.12), Vector3(0.0, 1.60, 0.16), paint)

	_add_box(parent, "FrontWindshield", Vector3(1.38, 0.42, 0.055),
		Vector3(0.0, 1.27, -0.82), glass).rotation.x = -0.42
	_add_box(parent, "RearWindshield", Vector3(1.34, 0.40, 0.055),
		Vector3(0.0, 1.27, 1.12), glass).rotation.x = 0.42

	for side in [-1.0, 1.0]:
		_add_box(parent, "SideWindow", Vector3(0.045, 0.39, 1.12),
			Vector3(side * 0.795, 1.32, 0.15), glass)
		_add_box(parent, "Mirror", Vector3(0.18, 0.13, 0.25),
			Vector3(side * 0.98, 1.16, -0.62), paint)

		for axle in [-1.0, 1.0]:
			var wheel := MeshInstance3D.new()
			var tire_mesh := CylinderMesh.new()
			tire_mesh.top_radius = 0.42
			tire_mesh.bottom_radius = 0.42
			tire_mesh.height = 0.34
			tire_mesh.radial_segments = 20
			wheel.mesh = tire_mesh
			wheel.position = Vector3(side * 0.98, 0.42, axle * 1.34)
			wheel.rotation.z = PI / 2.0
			wheel.material_override = rubber
			parent.add_child(wheel)

			var wheel_rim := MeshInstance3D.new()
			var rim_mesh := CylinderMesh.new()
			rim_mesh.top_radius = 0.22
			rim_mesh.bottom_radius = 0.22
			rim_mesh.height = 0.355
			rim_mesh.radial_segments = 16
			wheel_rim.mesh = rim_mesh
			wheel_rim.position = wheel.position
			wheel_rim.rotation.z = PI / 2.0
			wheel_rim.material_override = rim
			parent.add_child(wheel_rim)

	_add_box(parent, "FrontBumper", Vector3(1.88, 0.16, 0.16), Vector3(0.0, 0.39, -2.12), dark_trim)
	_add_box(parent, "RearBumper", Vector3(1.88, 0.16, 0.16), Vector3(0.0, 0.39, 2.12), dark_trim)
	_add_box(parent, "FrontGrille", Vector3(0.72, 0.22, 0.045), Vector3(0.0, 0.68, -2.105), dark_trim)

	for side in [-1.0, 1.0]:
		_add_box(parent, "Headlight", Vector3(0.36, 0.17, 0.055),
			Vector3(side * 0.64, 0.76, -2.12), headlamp)
		_add_box(parent, "TailLight", Vector3(0.34, 0.19, 0.055),
			Vector3(side * 0.66, 0.77, 2.12), tail_lamp)


func _build_camera() -> void:
	follow_camera = Camera3D.new()
	follow_camera.name = "ChaseCamera"
	follow_camera.fov = 72.0
	add_child(follow_camera)
	follow_camera.global_position = player.global_position + Vector3(0.0, 5.4, 12.0)
	follow_camera.look_at(player.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	follow_camera.current = true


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

	_create_touch_button(overlay, "◀", "left", 0.0, 24.0, 104.0)
	_create_touch_button(overlay, "▶", "right", 0.0, 112.0, 192.0)
	_create_touch_button(overlay, "BRAKE", "brake", 1.0, -196.0, -108.0)
	_create_touch_button(overlay, "GAS", "gas", 1.0, -100.0, -12.0)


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
	button.offset_top = -108.0
	button.offset_bottom = -22.0
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 19 if button_text.length() <= 2 else 14)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.055, 0.075, 0.78)
	normal.set_corner_radius_all(14)
	normal.set_border_width_all(1)
	normal.border_color = Color(0.82, 0.88, 0.91, 0.45)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.10, 0.34, 0.58, 0.92)
	pressed.set_corner_radius_all(14)
	pressed.set_border_width_all(2)
	pressed.border_color = Color(0.9, 0.95, 1.0, 0.9)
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
