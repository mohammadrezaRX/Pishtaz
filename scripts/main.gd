extends Node3D

const ROAD_LENGTH := 380.0
const ROAD_WIDTH := 22.0

var player: RigidBody3D
var follow_camera: Camera3D
var speed_label: Label
var debug_label: Label
var debug_panel: PanelContainer
var debug_toggle_button: Button
var asphalt_tile_slider: HSlider
var grass_tile_slider: HSlider
var asphalt_tile_value: Label
var grass_tile_value: Label
var _debug_visible := false
var _debug_key_was_pressed := false
@export var grass_material_resource: StandardMaterial3D
var grass_material: StandardMaterial3D
var asphalt_material: StandardMaterial3D
var concrete_material: StandardMaterial3D
var touch_state: Dictionary = {"left": false, "right": false, "gas": false, "brake": false, "handbrake": false, "clutch": false, "reverse": false}

var _mobile_mode := false
var _debug_refresh_accumulator := 0.0
var _last_displayed_speed := -1

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_momentary_touch_controls()


func _reset_momentary_touch_controls() -> void:
	for action in ["left", "right", "gas", "brake", "handbrake", "clutch"]:
		touch_state[action] = false
	# Reverse is a latched transmission selection, so it deliberately survives
	# focus loss and app pause while all momentary pedal/steering inputs are cleared.


func _ready() -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	get_viewport().use_debanding = true
	_apply_mobile_runtime_profile()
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
	call_deferred("_notify_loading_overlay_gameplay_ready")


func _notify_loading_overlay_gameplay_ready() -> void:
	# Run after the complete main-scene _ready() and allow the first world frames to render.
	await get_tree().process_frame
	await get_tree().process_frame
	var loading_overlay := get_tree().root.get_node_or_null("PishtazLoadingOverlay")
	if loading_overlay != null and loading_overlay.has_method("notify_gameplay_ready"):
		loading_overlay.call("notify_gameplay_ready")
	print("PISHTAZ_GAMEPLAY_SCENE_READY")


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if is_instance_valid(speed_label):
		var displayed_speed := roundi(float(player.call("get_speed_kmh")))
		if displayed_speed != _last_displayed_speed:
			speed_label.text = "%03d KM/H" % displayed_speed
			_last_displayed_speed = displayed_speed
	var pressed := Input.is_key_pressed(KEY_F3)
	if pressed and not _debug_key_was_pressed:
		_set_debug_panel_visible(not _debug_visible)
	_debug_key_was_pressed = pressed
	if _debug_visible and is_instance_valid(debug_label):
		_debug_refresh_accumulator += delta
		if _debug_refresh_accumulator >= 0.25:
			_debug_refresh_accumulator = 0.0
			_refresh_debug_telemetry()


func _refresh_debug_telemetry() -> void:
	if not is_instance_valid(player) or not is_instance_valid(debug_label):
		return
	var data: Dictionary = player.call("get_physics_debug_data")
	var runtime: Dictionary = player.call("get_runtime_performance_data")
	var lines := [
		"FPS: %d  |  Frame CPU: %.1f ms" % [
			Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		],
		"Physics frame: %.2f ms  |  Vehicle step: %.2f ms" % [
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			float(runtime.get("vehicle_physics_ms", 0.0))
		],
		"Wheel visual sync: %.2f ms" % float(runtime.get("wheel_visual_sync_ms", 0.0)),
		"Render: %d calls | %d objects | %d primitives" % [
			roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			roundi(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			roundi(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		],
		"GPU memory: %.0f MB | textures: %.0f MB" % [
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
		],
		"Physics collision pairs: %d" % roundi(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)),
		"Mobile profile: %s" % ("ON" if _mobile_mode else "OFF"),
		"RPM: %04d   GEAR: %s   CLUTCH: %d%%   ENGINE: %.0fNm" % [
			roundi(float(data.get("rpm", 0.0))), str(data.get("gear", "-")),
			roundi(float(data.get("clutch_engagement", 0.0)) * 100.0),
			float(data.get("engine_torque", 0.0))
		],
		"ABS: %s   TCS: %s   ESC: %s" % [
			"ACTIVE" if bool(data.get("abs_active", false)) else "READY",
			"ACTIVE" if bool(data.get("tcs_active", false)) else "READY",
			"ON" if bool(data.get("stability_enabled", false)) else "OFF"
		],
		"Grounded wheels: %d/4   Aero drag: %.0fN" % [
			int(data.get("grounded_wheels", 0)), float(data.get("aerodynamic_drag", 0.0))
		],
		"Steer: %.2f rad" % float(data.get("steering_angle", 0.0))
	]
	for wheel in data.get("wheels", []):
		lines.append("W%d load %4dN slip %+.2f angle %+.2f brake %.2f camber %+.2f toe %+.2f" % [
			int(wheel.get("index", 0)) + 1, roundi(float(wheel.get("normal_load", 0.0))),
			float(wheel.get("slip_ratio", 0.0)), float(wheel.get("slip_angle", 0.0)),
			float(wheel.get("brake_slip", 0.0)),
			float(wheel.get("camber_angle", 0.0)), float(wheel.get("toe_angle", 0.0))
		])
	debug_label.text = "\n".join(lines)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		return
	var steering := (1.0 if bool(touch_state["right"]) else 0.0) - (1.0 if bool(touch_state["left"]) else 0.0)
	player.call(
		"set_touch_input",
		steering,
		1.0 if bool(touch_state["gas"]) else 0.0,
		1.0 if bool(touch_state["brake"]) else 0.0,
		1.0 if bool(touch_state["handbrake"]) else 0.0,
		1.0 if bool(touch_state["clutch"]) else 0.0,
		bool(touch_state["reverse"])
	)

func _apply_mobile_runtime_profile(force_mobile: bool = false) -> void:
	if not _mobile_mode and not force_mobile:
		return
	var viewport := get_viewport()
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = 0.85
	viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_2X
	Engine.max_fps = 60


func _configure_sunlight_profile(sunlight: DirectionalLight3D, mobile: bool) -> void:
	sunlight.rotation_degrees = Vector3(-47.0, -34.0, 0.0)
	sunlight.light_color = Color(1.0, 0.94, 0.84)
	sunlight.light_energy = 1.28
	sunlight.light_angular_distance = 0.10 if mobile else 0.28
	sunlight.shadow_enabled = true
	sunlight.directional_shadow_mode = (
		DirectionalLight3D.SHADOW_ORTHOGONAL
		if mobile else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	)
	sunlight.directional_shadow_max_distance = 72.0 if mobile else 125.0
	sunlight.directional_shadow_fade_start = 0.70 if mobile else 0.78
	sunlight.shadow_bias = 0.035
	sunlight.shadow_normal_bias = 1.0 if mobile else 1.25


func _build_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.34, 0.61)
	sky_material.sky_horizon_color = Color(0.72, 0.82, 0.91)
	sky_material.ground_bottom_color = Color(0.075, 0.095, 0.075)
	sky_material.ground_horizon_color = Color(0.38, 0.48, 0.37)
	sky_material.use_debanding = true
	sky.sky_material = sky_material
	environment.sky = sky

	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.78
	environment.ambient_light_sky_contribution = 0.82
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.04

	# A restrained glow keeps lamps and bright surfaces luminous without washing out the road.
	# Mobile glow adds a full-screen post-process; emissive fixtures and direct sunlight remain.
	environment.glow_enabled = not _mobile_mode
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.glow_hdr_threshold = 0.85
	environment.glow_intensity = 1.2
	environment.glow_strength = 1.05
	environment.glow_bloom = 0.035
	environment.set_glow_level(1, 0.35)
	environment.set_glow_level(2, 0.65)
	environment.set_glow_level(3, 0.28)
	environment.set_glow_level(4, 0.08)

	environment.adjustment_enabled = true
	environment.adjustment_brightness = 1.015
	environment.adjustment_contrast = 1.055
	environment.adjustment_saturation = 1.08

	# Depth fog adds distance separation; volumetric fog is intentionally not used on mobile.
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.57, 0.68, 0.79)
	environment.fog_light_energy = 0.92
	environment.fog_depth_begin = 105.0
	environment.fog_depth_end = 370.0
	environment.fog_depth_curve = 1.18
	environment.fog_sky_affect = 0.12

	# SSAO is enabled only where the active renderer supports it.
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		environment.ssao_enabled = true
		environment.ssao_radius = 0.75
		environment.ssao_intensity = 1.35
		environment.ssao_power = 1.25
		environment.ssao_detail = 0.25
	world.environment = environment
	add_child(world)

	var sunlight := DirectionalLight3D.new()
	sunlight.name = "Sun"
	_configure_sunlight_profile(sunlight, _mobile_mode)
	add_child(sunlight)

func _prepare_materials() -> void:
	# Reduce high-frequency ground detail while preserving the original PBR maps.
	var grass_base := grass_material_resource
	assert(grass_base != null, "Missing mipmapped Grass001 PBR material.")
	grass_material = grass_base.duplicate() as StandardMaterial3D
	grass_material.uv1_scale = Vector3(500.0 / 8.0, 500.0 / 8.0, 1.0)
	grass_material.ao_enabled = not _mobile_mode and grass_material.ao_texture != null
	# Keep asphalt texel density consistent: one 1K tile per 4m in both axes.
	# The previous 22 x 380 tiling made the asphalt grain unnecessarily tiny at driving distance.
	# Use a larger world-space asphalt tile to reduce distant texture shimmer.
	asphalt_material = _load_pbr_material("Asphalt033", "Asphalt033", Vector2(ROAD_WIDTH / 12.0, ROAD_LENGTH / 12.0))
	concrete_material = _load_pbr_material("Concrete034", "Concrete034", Vector2(3.0, ROAD_LENGTH))

func _load_pbr_material(folder_name: String, texture_prefix: String, tiling: Vector2) -> StandardMaterial3D:
	var base := "res://Assets/Imported/Textures/%s/%s_1K-JPG_" % [folder_name, texture_prefix]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.roughness = 0.92
	material.uv1_scale = Vector3(tiling.x, tiling.y, 1.0)
	material.texture_repeat = true
	var color_path := base + "Color.jpg"
	assert(ResourceLoader.exists(color_path), "Missing PBR albedo texture: " + color_path)
	material.albedo_texture = load(color_path) as Texture2D
	var normal_path := base + "NormalGL.jpg"
	if ResourceLoader.exists(normal_path):
		material.normal_texture = load(normal_path) as Texture2D
		material.normal_enabled = material.normal_texture != null
	var roughness_path := base + "Roughness.jpg"
	if ResourceLoader.exists(roughness_path):
		material.roughness_texture = load(roughness_path) as Texture2D
	var ao_path := base + "AmbientOcclusion.jpg"
	if not _mobile_mode and ResourceLoader.exists(ao_path):
		material.ao_texture = load(ao_path) as Texture2D
		material.ao_enabled = material.ao_texture != null
	return material

func _build_ground() -> void:
	var ground := StaticBody3D.new()
	ground.name = "GrassGround"
	ground.position.y = -0.30
	add_child(ground)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(500.0, 0.5, 500.0)
	shape.shape = box
	ground.add_child(shape)
	ground.set_meta("surface_friction", 0.62)
	var physics := PhysicsMaterial.new()
	physics.friction = 0.62
	ground.physics_material_override = physics
	var surface := MeshInstance3D.new()
	surface.name = "GrassPBRSurface"
	var plane := PlaneMesh.new()
	plane.size = Vector2(500.0, 500.0)
	surface.mesh = plane
	surface.position.y = 0.255
	surface.material_override = grass_material
	ground.add_child(surface)

func _build_road() -> void:
	var road := StaticBody3D.new()
	road.name = "AsphaltRoad"
	add_child(road)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ROAD_WIDTH, 0.24, ROAD_LENGTH)
	shape.shape = box
	road.add_child(shape)
	road.set_meta("surface_friction", 1.08)
	var physics := PhysicsMaterial.new()
	physics.friction = 1.0
	road.physics_material_override = physics
	var surface := MeshInstance3D.new()
	surface.name = "AsphaltPBRSurface"
	var plane := PlaneMesh.new()
	plane.size = Vector2(ROAD_WIDTH, ROAD_LENGTH)
	surface.mesh = plane
	surface.position.y = 0.125
	surface.material_override = asphalt_material
	road.add_child(surface)
	for side in [-1.0, 1.0]:
		_add_static_box("ConcreteRoadCurb", Vector3(0.42, 0.48, ROAD_LENGTH), Vector3(side * 11.0, 0.26, 0.0), concrete_material)
		var shoulder := MeshInstance3D.new()
		shoulder.name = "ConcreteRoadsideShoulder"
		var shoulder_plane := PlaneMesh.new()
		shoulder_plane.size = Vector2(2.8, ROAD_LENGTH)
		shoulder.mesh = shoulder_plane
		shoulder.position = Vector3(side * 12.75, 0.006, 0.0)
		shoulder.material_override = concrete_material
		add_child(shoulder)

func _build_road_markings() -> void:
	var line := _make_material(Color(0.88, 0.89, 0.84), 0.85)
	var yellow := _make_material(Color(0.93, 0.71, 0.19), 0.8)

	var edge_mesh := BoxMesh.new()
	edge_mesh.size = Vector3(0.14, 0.025, ROAD_LENGTH - 2.0)
	var edge_transforms: Array[Transform3D] = []
	var parking_mesh := BoxMesh.new()
	parking_mesh.size = Vector3(0.12, 0.025, ROAD_LENGTH - 2.0)
	var parking_transforms: Array[Transform3D] = []
	for side in [-1.0, 1.0]:
		edge_transforms.append(Transform3D(Basis(), Vector3(side * 10.45, 0.135, 0.0)))
		parking_transforms.append(Transform3D(Basis(), Vector3(side * 4.7, 0.135, 0.0)))
	_add_multimesh_batch("RoadEdgeMarkingBatch", edge_mesh, line, edge_transforms)
	_add_multimesh_batch("ParkingLaneMarkingBatch", parking_mesh, yellow, parking_transforms)

	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3(0.16, 0.026, 6.0)
	var dash_transforms: Array[Transform3D] = []
	for z in range(-175, 176, 14):
		dash_transforms.append(Transform3D(Basis(), Vector3(0.0, 0.137, float(z))))
	_add_multimesh_batch("CenterLaneMarkingBatch", dash_mesh, line, dash_transforms)

	var bay_mesh := BoxMesh.new()
	bay_mesh.size = Vector3(4.7, 0.025, 0.12)
	var bay_transforms: Array[Transform3D] = []
	for z in range(-145, 146, 48):
		for side in [-1.0, 1.0]:
			bay_transforms.append(Transform3D(Basis(), Vector3(side * 7.35, 0.138, float(z))))
	_add_multimesh_batch("ParkingBayMarkingBatch", bay_mesh, line, bay_transforms)

func _build_parked_cars() -> void:
	var material := _make_material(Color(0.34, 0.39, 0.45), 0.84, 0.05)
	var collision_body := StaticBody3D.new()
	collision_body.name = "ParkedCarsCollision"
	add_child(collision_body)

	var collision_shape := BoxShape3D.new()
	collision_shape.size = Vector3(2.2, 1.4, 4.5)
	var visual_mesh := BoxMesh.new()
	visual_mesh.size = Vector3(2.12, 1.48, 4.35)
	var visual_transforms: Array[Transform3D] = []

	for i in range(6):
		var left_z := -112.0 + float(i) * 43.0
		var right_z := -91.0 + float(i) * 43.0
		_add_parked_car_collision(collision_body, collision_shape, -7.35, left_z, false)
		_add_parked_car_collision(collision_body, collision_shape, 7.35, right_z, true)
		visual_transforms.append(Transform3D(Basis(), Vector3(-7.35, 0.86, left_z)))
		visual_transforms.append(Transform3D(Basis().rotated(Vector3.UP, PI), Vector3(7.35, 0.86, right_z)))

	_add_multimesh_batch("ParkedCarVisualBatch", visual_mesh, material, visual_transforms)


func _add_parked_car_collision(parent: StaticBody3D, shape: Shape3D, x: float, z: float, backwards: bool) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = Vector3(x, 0.82, z)
	if backwards:
		collider.rotation.y = PI
	parent.add_child(collider)


func _build_roadside_props() -> void:
	var trunk_material := _make_material(Color(0.24, 0.13, 0.065), 0.96)
	var foliage_material := _make_material(Color(0.16, 0.38, 0.17), 0.94)
	var foliage_light_material := _make_material(Color(0.24, 0.49, 0.20), 0.94)
	var lamp_metal := _make_material(Color(0.12, 0.15, 0.17), 0.55, 0.45)
	var lamp_glow := StandardMaterial3D.new()
	lamp_glow.albedo_color = Color(1.0, 0.82, 0.48)
	lamp_glow.emission_enabled = true
	lamp_glow.emission = Color(1.0, 0.68, 0.28)
	lamp_glow.emission_energy_multiplier = 1.4

	var tree_positions: Array[Vector3] = []
	for i in range(9):
		var z := -164.0 + float(i) * 41.0
		for side in [-1.0, 1.0]:
			tree_positions.append(Vector3(side * 20.0, 0.0, z))

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.16
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 2.8
	var trunk_transforms: Array[Transform3D] = []
	for tree_position in tree_positions:
		trunk_transforms.append(Transform3D(Basis(), tree_position + Vector3(0.0, 1.4, 0.0)))
	_add_multimesh_batch("RoadsideTreeTrunkBatch", trunk_mesh, trunk_material, trunk_transforms)

	for layer in range(3):
		var crown_mesh := CylinderMesh.new()
		crown_mesh.top_radius = 0.04
		crown_mesh.bottom_radius = 1.35 - float(layer) * 0.18
		crown_mesh.height = 2.35
		var spread := 1.0 - float(layer) * 0.12
		var crown_transforms: Array[Transform3D] = []
		for tree_position in tree_positions:
			var crown_position := tree_position + Vector3(0.0, 2.75 + float(layer) * 0.62, 0.0)
			var crown_basis := Basis().scaled(Vector3(spread, 1.0, spread))
			crown_transforms.append(Transform3D(crown_basis, crown_position))
		var crown_material: Material = foliage_material if layer != 1 else foliage_light_material
		_add_multimesh_batch("RoadsideTreeCanopy%dBatch" % layer, crown_mesh, crown_material, crown_transforms)

	var lamp_positions: Array[Vector3] = []
	for i in range(7):
		var z := -150.0 + float(i) * 48.0
		for side in [-1.0, 1.0]:
			lamp_positions.append(Vector3(side * 14.6, 0.0, z))

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.055
	pole_mesh.bottom_radius = 0.085
	pole_mesh.height = 6.2
	var pole_transforms: Array[Transform3D] = []
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(1.15, 0.09, 0.09)
	var arm_transforms: Array[Transform3D] = []
	# A compact rectangular lamp housing replaces the visually detached tiny sphere.
	var fixture_mesh := BoxMesh.new()
	fixture_mesh.size = Vector3(0.34, 0.12, 0.24)
	var fixture_transforms: Array[Transform3D] = []
	for lamp_position in lamp_positions:
		pole_transforms.append(Transform3D(Basis(), lamp_position + Vector3(0.0, 3.1, 0.0)))
		arm_transforms.append(Transform3D(Basis(), lamp_position + Vector3(-0.5, 6.0, 0.0)))
		fixture_transforms.append(Transform3D(Basis(), lamp_position + Vector3(-1.0, 5.94, 0.0)))
	_add_multimesh_batch("RoadsideLampPoleBatch", pole_mesh, lamp_metal, pole_transforms)
	_add_multimesh_batch("RoadsideLampArmBatch", arm_mesh, lamp_metal, arm_transforms)
	_add_multimesh_batch("RoadsideLampFixtureBatch", fixture_mesh, lamp_glow, fixture_transforms)

	# Preserve fence collision while avoiding dozens of separate StaticBody3D nodes.
	var fence_collision := StaticBody3D.new()
	fence_collision.name = "RoadsideFenceCollision"
	add_child(fence_collision)
	var post_size := Vector3(0.16, 1.15, 0.16)
	var post_shape := BoxShape3D.new()
	post_shape.size = post_size
	var post_mesh := BoxMesh.new()
	post_mesh.size = post_size
	var post_transforms: Array[Transform3D] = []
	var rail_size := Vector3(0.16, 0.16, ROAD_LENGTH - 8.0)
	var rail_shape := BoxShape3D.new()
	rail_shape.size = rail_size
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = rail_size
	var rail_transforms: Array[Transform3D] = []
	for side in [-1.0, 1.0]:
		for segment in range(14):
			var post_position := Vector3(side * 17.8, 0.58, -175.0 + float(segment) * 26.0)
			var post_collider := CollisionShape3D.new()
			post_collider.shape = post_shape
			post_collider.position = post_position
			fence_collision.add_child(post_collider)
			post_transforms.append(Transform3D(Basis(), post_position))
		var rail_position := Vector3(side * 17.8, 0.85, 0.0)
		var rail_collider := CollisionShape3D.new()
		rail_collider.shape = rail_shape
		rail_collider.position = rail_position
		fence_collision.add_child(rail_collider)
		rail_transforms.append(Transform3D(Basis(), rail_position))
	_add_multimesh_batch("RoadsideFencePostBatch", post_mesh, concrete_material, post_transforms)
	_add_multimesh_batch("RoadsideFenceRailBatch", rail_mesh, concrete_material, rail_transforms)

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
	var box := BoxShape3D.new()
	box.size = Vector3(1.95, 0.62, 4.15)
	collider.shape = box
	player.add_child(collider)
	_build_geometric_player_car()

func _build_geometric_player_car() -> void:
	var geometry := Node3D.new()
	geometry.name = "PlayerCarGeometry"
	player.add_child(geometry)
	var body := _make_material(Color(0.075, 0.22, 0.36), 0.27, 0.38)
	var highlight := _make_material(Color(0.11, 0.31, 0.48), 0.30, 0.32)
	var glass := _make_material(Color(0.018, 0.055, 0.078), 0.16, 0.12)
	var rubber := _make_material(Color(0.018, 0.021, 0.024), 0.94)
	var rim := _make_material(Color(0.48, 0.53, 0.58), 0.24, 0.82)
	var headlamp := _make_material(Color(0.90, 0.94, 1.0), 0.18, 0.12)
	var tail := _make_material(Color(0.72, 0.025, 0.018), 0.28, 0.08)
	var trim := _make_material(Color(0.035, 0.045, 0.052), 0.48, 0.35)
	_add_box(geometry, "MainBody", Vector3(1.76, 0.42, 3.86), Vector3(0.0, -0.015, 0.0), body)
	_add_box(geometry, "FrontHood", Vector3(1.72, 0.23, 1.22), Vector3(0.0, 0.245, -1.23), highlight)
	_add_box(geometry, "RearDeck", Vector3(1.72, 0.23, 0.78), Vector3(0.0, 0.245, 1.48), body)
	_add_box(geometry, "Cabin", Vector3(1.43, 0.59, 1.88), Vector3(0.0, 0.49, 0.12), body)
	_add_box(geometry, "Roof", Vector3(1.38, 0.105, 1.34), Vector3(0.0, 0.835, 0.16), highlight)
	_add_box(geometry, "FrontWindshield", Vector3(1.28, 0.37, 0.035), Vector3(0.0, 0.60, -0.835), glass)
	_add_box(geometry, "RearWindshield", Vector3(1.25, 0.34, 0.035), Vector3(0.0, 0.60, 1.075), glass)
	_add_box(geometry, "LeftSideWindow", Vector3(0.035, 0.31, 1.31), Vector3(-0.727, 0.56, 0.13), glass)
	_add_box(geometry, "RightSideWindow", Vector3(0.035, 0.31, 1.31), Vector3(0.727, 0.56, 0.13), glass)
	_add_box(geometry, "FrontBumper", Vector3(1.84, 0.15, 0.12), Vector3(0.0, -0.12, -1.96), trim)
	_add_box(geometry, "RearBumper", Vector3(1.84, 0.15, 0.12), Vector3(0.0, -0.12, 1.96), trim)
	_add_box(geometry, "FrontGrille", Vector3(0.68, 0.13, 0.035), Vector3(0.0, 0.015, -2.025), trim)
	_add_box(geometry, "LeftHeadlamp", Vector3(0.34, 0.105, 0.045), Vector3(-0.61, 0.105, -1.995), headlamp)
	_add_box(geometry, "RightHeadlamp", Vector3(0.34, 0.105, 0.045), Vector3(0.61, 0.105, -1.995), headlamp)
	_add_box(geometry, "LeftTailLamp", Vector3(0.38, 0.12, 0.045), Vector3(-0.59, 0.105, 2.005), tail)
	_add_box(geometry, "RightTailLamp", Vector3(0.38, 0.12, 0.045), Vector3(0.59, 0.105, 2.005), tail)
	var config := (player as VehicleController).vehicle_config
	var labels := ["FL", "FR", "RL", "RR"]
	for i in range(config.wheel_positions.size()):
		var mount: Vector3 = config.wheel_positions[i]
		var pivot := Node3D.new()
		pivot.name = "Wheel_" + labels[i]
		pivot.position = Vector3(mount.x, mount.y - config.suspension_rest_length, mount.z)
		geometry.add_child(pivot)
		var wheel_tilt := Node3D.new()
		wheel_tilt.name = "WheelTilt"
		pivot.add_child(wheel_tilt)
		var tire := MeshInstance3D.new()
		tire.name = "TireMesh"
		var tire_mesh := CylinderMesh.new()
		tire_mesh.top_radius = config.wheel_radius
		tire_mesh.bottom_radius = config.wheel_radius
		tire_mesh.height = 0.26
		tire_mesh.radial_segments = 24
		tire.mesh = tire_mesh
		tire.rotation.z = PI * 0.5
		tire.material_override = rubber
		wheel_tilt.add_child(tire)
		var rim_instance := MeshInstance3D.new()
		rim_instance.name = "RimMesh"
		var rim_mesh := CylinderMesh.new()
		rim_mesh.top_radius = config.wheel_radius * 0.59
		rim_mesh.bottom_radius = config.wheel_radius * 0.59
		rim_mesh.height = 0.272
		rim_mesh.radial_segments = 20
		rim_instance.mesh = rim_mesh
		rim_instance.rotation.z = PI * 0.5
		rim_instance.material_override = rim
		wheel_tilt.add_child(rim_instance)
		var hub := MeshInstance3D.new()
		hub.name = "WheelHub"
		var hub_mesh := CylinderMesh.new()
		hub_mesh.top_radius = 0.075
		hub_mesh.bottom_radius = 0.075
		hub_mesh.height = 0.285
		hub_mesh.radial_segments = 16
		hub.mesh = hub_mesh
		hub.rotation.z = PI * 0.5
		hub.material_override = trim
		wheel_tilt.add_child(hub)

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
	speed_label.add_theme_color_override("font_color", Color.WHITE)
	speed_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	speed_label.add_theme_constant_override("shadow_offset_x", 2)
	speed_label.add_theme_constant_override("shadow_offset_y", 2)
	overlay.add_child(speed_label)
	debug_toggle_button = Button.new()
	debug_toggle_button.name = "DebugToggleButton"
	debug_toggle_button.text = "DEBUG  +"
	debug_toggle_button.tooltip_text = "Show performance and vehicle telemetry"
	debug_toggle_button.anchor_left = 1.0
	debug_toggle_button.anchor_right = 1.0
	debug_toggle_button.offset_left = -154.0
	debug_toggle_button.offset_right = -16.0
	debug_toggle_button.offset_top = 18.0
	debug_toggle_button.offset_bottom = 58.0
	debug_toggle_button.focus_mode = Control.FOCUS_NONE
	debug_toggle_button.toggle_mode = true
	debug_toggle_button.add_theme_font_size_override("font_size", 15)
	debug_toggle_button.add_theme_color_override("font_color", Color.WHITE)
	debug_toggle_button.pressed.connect(_on_debug_toggle_pressed)
	overlay.add_child(debug_toggle_button)

	debug_panel = PanelContainer.new()
	debug_panel.name = "DebugPanel"
	debug_panel.anchor_left = 1.0
	debug_panel.anchor_right = 1.0
	debug_panel.offset_left = -390.0
	debug_panel.offset_right = -16.0
	debug_panel.offset_top = 66.0
	debug_panel.offset_bottom = 470.0
	debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.012, 0.025, 0.04, 0.91)
	panel_style.set_corner_radius_all(12)
	panel_style.set_border_width_all(1)
	panel_style.border_color = Color(0.36, 0.68, 0.88, 0.85)
	panel_style.content_margin_left = 12.0
	panel_style.content_margin_right = 12.0
	panel_style.content_margin_top = 10.0
	panel_style.content_margin_bottom = 10.0
	debug_panel.add_theme_stylebox_override("panel", panel_style)
	overlay.add_child(debug_panel)

	var debug_content := VBoxContainer.new()
	debug_content.add_theme_constant_override("separation", 7)
	debug_panel.add_child(debug_content)

	debug_label = Label.new()
	debug_label.name = "VehicleTelemetry"
	debug_label.custom_minimum_size = Vector2(340.0, 244.0)
	debug_label.add_theme_font_size_override("font_size", 12)
	debug_label.add_theme_color_override("font_color", Color(0.82, 0.95, 1.0))
	debug_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	debug_content.add_child(debug_label)

	asphalt_tile_value = Label.new()
	asphalt_tile_value.text = "Asphalt texture tile: 12 m"
	asphalt_tile_value.add_theme_font_size_override("font_size", 12)
	debug_content.add_child(asphalt_tile_value)
	asphalt_tile_slider = HSlider.new()
	asphalt_tile_slider.min_value = 4.0
	asphalt_tile_slider.max_value = 40.0
	asphalt_tile_slider.step = 1.0
	asphalt_tile_slider.value = 12.0
	asphalt_tile_slider.custom_minimum_size = Vector2(330.0, 22.0)
	asphalt_tile_slider.value_changed.connect(_on_asphalt_tile_changed)
	debug_content.add_child(asphalt_tile_slider)

	grass_tile_value = Label.new()
	grass_tile_value.text = "Grass texture tile: 8 m"
	grass_tile_value.add_theme_font_size_override("font_size", 12)
	debug_content.add_child(grass_tile_value)
	grass_tile_slider = HSlider.new()
	grass_tile_slider.min_value = 4.0
	grass_tile_slider.max_value = 40.0
	grass_tile_slider.step = 1.0
	grass_tile_slider.value = 8.0
	grass_tile_slider.custom_minimum_size = Vector2(330.0, 22.0)
	grass_tile_slider.value_changed.connect(_on_grass_tile_changed)
	debug_content.add_child(grass_tile_slider)
	debug_panel.visible = false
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
	_create_touch_button(overlay, "HANDBRAKE", "handbrake", 0.5, -216.0, -76.0)
	_create_touch_button(overlay, "CLUTCH", "clutch", 0.5, 76.0, 216.0)
	_create_touch_toggle_button(overlay, "R", "reverse", 0.5, -56.0, 56.0)

func _on_asphalt_tile_changed(tile_size_m: float) -> void:
	if is_instance_valid(asphalt_material):
		asphalt_material.uv1_scale = Vector3(ROAD_WIDTH / tile_size_m, ROAD_LENGTH / tile_size_m, 1.0)
	if is_instance_valid(asphalt_tile_value):
		asphalt_tile_value.text = "Asphalt texture tile: %.0f m" % tile_size_m


func _on_grass_tile_changed(tile_size_m: float) -> void:
	if is_instance_valid(grass_material):
		grass_material.uv1_scale = Vector3(500.0 / tile_size_m, 500.0 / tile_size_m, 1.0)
	if is_instance_valid(grass_tile_value):
		grass_tile_value.text = "Grass texture tile: %.0f m" % tile_size_m


func _on_debug_toggle_pressed() -> void:
	_set_debug_panel_visible(debug_toggle_button.button_pressed)


func _set_debug_panel_visible(visible: bool) -> void:
	_debug_visible = visible
	if is_instance_valid(debug_panel):
		debug_panel.visible = visible
	if is_instance_valid(debug_toggle_button):
		debug_toggle_button.button_pressed = visible
		debug_toggle_button.text = "DEBUG  -" if visible else "DEBUG  +"


func _create_touch_button(parent: Control, button_text: String, action: String, anchor_x: float, left_offset: float, right_offset: float) -> void:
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
	button.add_theme_color_override("font_color", Color.WHITE)
	button.button_down.connect(_set_touch_state.bind(action, true))
	button.button_up.connect(_set_touch_state.bind(action, false))
	parent.add_child(button)

func _create_touch_toggle_button(parent: Control, button_text: String, action: String, anchor_x: float, left_offset: float, right_offset: float) -> void:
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
	button.toggle_mode = true
	button.button_pressed = bool(touch_state.get(action, false))
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.toggled.connect(_set_touch_toggle_state.bind(action))
	parent.add_child(button)


func _set_touch_toggle_state(pressed: bool, action: String) -> void:
	touch_state[action] = pressed


func _set_touch_state(action: String, pressed: bool) -> void:
	touch_state[action] = pressed

func _layout_touch_controls() -> void:
	pass

func _add_multimesh_batch(batch_name: String, mesh: Mesh, material: Material, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	if transforms.is_empty():
		return null
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	var mesh_bounds := mesh.get_aabb()
	var combined_bounds := AABB()
	for index in range(transforms.size()):
		var instance_transform := transforms[index]
		batch.set_instance_transform(index, instance_transform)
		var instance_bounds: AABB = instance_transform * mesh_bounds
		combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
	batch.custom_aabb = combined_bounds.grow(0.25)

	var instance := MultiMeshInstance3D.new()
	instance.name = batch_name
	instance.multimesh = batch
	instance.material_override = material
	add_child(instance)
	return instance


func _add_static_box(object_name: String, box_size: Vector3, position: Vector3, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = object_name
	body.position = position
	add_child(body)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	collider.shape = shape
	body.add_child(collider)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	mesh.mesh = box
	mesh.material_override = material
	body.add_child(mesh)
	return body

func _add_box(parent: Node3D, object_name: String, size: Vector3, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = object_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.position = position
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance

func _make_material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material
