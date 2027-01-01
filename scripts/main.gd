extends Node3D

const GRAPHICS_MANAGER_SCRIPT := preload("res://scripts/Rendering/GraphicsManager.gd")

const ROAD_LENGTH := 380.0
const ROAD_WIDTH := 22.0
const ROAD_ASPHALT_TILE_SIZE := 19.0
const GRASS_TEXTURE_TILE_SIZE := 40.0
const CITY_SIDE_ROAD_X := [-82.0, 82.0]
const CITY_CROSS_STREET_Z := [-96.5, -26.5, 43.5, 113.5]

var player: RigidBody3D
var follow_camera: Camera3D
var speed_label: Label
var gear_label: Label
var debug_label: Label
var debug_panel: PanelContainer
var debug_toggle_button: Button
var asphalt_tile_slider: HSlider
var grass_tile_slider: HSlider
var asphalt_tile_value: Label
var grass_tile_value: Label
var graphics_quality_option: OptionButton
var graphics_manager: PishtazGraphicsManager
var _debug_visible := false
var _debug_key_was_pressed := false
var terrain_generator: TerrainGenerator
var asphalt_material: StandardMaterial3D
var concrete_material: StandardMaterial3D
var touch_state: Dictionary = {"left": false, "right": false, "gas": false, "brake": false, "handbrake": false, "clutch": false, "reverse": false}
var _touch_control_buttons: Dictionary = {}

var _mobile_mode := false
var _debug_refresh_accumulator := 0.0
var _last_displayed_speed := -1
var _last_displayed_gear := 999

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_momentary_touch_controls()


func _reset_momentary_touch_controls() -> void:
	for action in ["left", "right", "gas", "brake", "handbrake", "clutch"]:
		touch_state[action] = false
	# Reverse is a latched transmission selection, so it deliberately survives
	# focus loss and app pause while all momentary pedal/steering inputs are cleared.


var _gameplay_initialized := false


func _ready() -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	get_viewport().use_debanding = true
	# Keep the splash/progress bar responsive while the world is assembled.
	call_deferred("_initialize_gameplay")


func _initialize_gameplay() -> void:
	_set_loading_progress(70.0)
	_apply_mobile_runtime_profile()
	_prepare_materials()
	_set_loading_progress(74.0)
	await get_tree().process_frame
	_build_environment()
	_set_loading_progress(78.0)
	await get_tree().process_frame
	await _build_ground()
	_set_loading_progress(86.0)
	_build_road()
	_build_city_streets()
	_build_road_markings()
	await get_tree().process_frame
	await _build_city_assets()
	_set_loading_progress(94.0)
	_build_roadside_props()
	await get_tree().process_frame
	_build_player()
	_build_camera()
	_build_hud()
	_set_loading_progress(99.0)
	get_viewport().size_changed.connect(_layout_touch_controls)
	_gameplay_initialized = true
	print("PISHTAZ_GAMEPLAY_SCENE_READY")
	call_deferred("_notify_loading_overlay_gameplay_ready")


func is_gameplay_initialized() -> bool:
	return _gameplay_initialized


func _set_loading_progress(progress: float) -> void:
	var overlay := get_tree().root.get_node_or_null("PishtazLoadingOverlay")
	if overlay != null and overlay.has_method("set_loading_progress"):
		overlay.call("set_loading_progress", progress)


func _notify_loading_overlay_gameplay_ready() -> void:
	# Run after the complete main-scene _ready() and allow the first world frames to render.
	await get_tree().process_frame
	await get_tree().process_frame
	var loading_overlay := get_tree().root.get_node_or_null("PishtazLoadingOverlay")
	if loading_overlay != null and loading_overlay.has_method("notify_gameplay_ready"):
		loading_overlay.call("notify_gameplay_ready")


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if is_instance_valid(speed_label):
		var displayed_speed := roundi(float(player.call("get_speed_kmh")))
		if displayed_speed != _last_displayed_speed:
			speed_label.text = "%03d KM/H" % displayed_speed
			_last_displayed_speed = displayed_speed
	if is_instance_valid(gear_label) and player.has_method("get_drivetrain_audio_state"):
		var drivetrain: Dictionary = player.call("get_drivetrain_audio_state")
		var current_gear := int(drivetrain.get("gear", 0))
		if current_gear != _last_displayed_gear:
			var gear_text := "R" if current_gear < 0 else ("N" if current_gear == 0 else str(current_gear))
			gear_label.text = "GEAR  " + gear_text
			_last_displayed_gear = current_gear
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
		"Mobile profile: %s | 3D scale: %.2f" % [
			"ON" if _mobile_mode else "OFF",
			get_viewport().scaling_3d_scale
		],
		"RPM: %04d   GEAR: %s   CLUTCH: %d%%   ENGINE: %.0fNm" % [
			roundi(float(data.get("rpm", 0.0))), str(data.get("gear", "-")),
			roundi(float(data.get("clutch_engagement", 0.0)) * 100.0),
			float(data.get("engine_torque", 0.0))
		],
		"Ratio: %.3f   Ratio speed: %.1f km/h   Redline: %.1f km/h" % [
			float(data.get("gear_ratio", 0.0)),
			float(data.get("gear_speed_kmh", 0.0)),
			float(data.get("gear_redline_speed_kmh", 0.0))
		],
		"Throttle: %.0f%%   Engine load: %.0f%%   Transmission: %s" % [
			float(data.get("throttle", 0.0)) * 100.0,
			float(data.get("engine_load", 0.0)) * 100.0,
			"AUTO" if bool(data.get("automatic_transmission", false)) else "MANUAL"
		],
		"Engine drag: %.1f Nm   Drivetrain brake: %.0f N" % [
			float(data.get("engine_braking_torque_nm", 0.0)),
			float(data.get("engine_braking_wheel_force_n", 0.0))
		],
		"Grade force: %+.0f N   Gravity along road: %+.2f m/s2" % [
			float(data.get("grade_force_n", 0.0)),
			float(data.get("grade_acceleration_mps2", 0.0))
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
	if is_instance_valid(graphics_manager):
		lines.append(graphics_manager.get_debug_summary())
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

func _get_mobile_fps_limit() -> int:
	var refresh_rate := DisplayServer.screen_get_refresh_rate()
	if refresh_rate <= 0.0:
		return 120
	# Match the panel's actual refresh cadence, while avoiding unreasonably high
	# frame-rate targets that would increase heat and battery drain on phones.
	return clampi(roundi(refresh_rate), 60, 120)


func _apply_mobile_runtime_profile(force_mobile: bool = false) -> void:
	if not _mobile_mode and not force_mobile:
		return
	# Match the display's refresh rate (up to 120 Hz); Auto quality adapts only
	# when sustained frame-time measurements show a real rendering bottleneck.
	Engine.max_fps = _get_mobile_fps_limit()
	if is_instance_valid(graphics_manager):
		graphics_manager.apply_mobile_runtime_profile(force_mobile)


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

	# Desktop Forward+ uses screen-space reflections for the opaque glass
	# and metallic roof details. Keep SSR disabled on mobile to protect GPU time.
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		environment.ssao_enabled = true
		environment.ssao_radius = 0.75
		environment.ssao_intensity = 1.35
		environment.ssao_power = 1.25
		environment.ssao_detail = 0.25
		if not _mobile_mode:
			environment.ssr_enabled = true
			environment.ssr_max_steps = 48
			environment.ssr_fade_in = 0.12
			environment.ssr_fade_out = 2.0
			environment.ssr_depth_tolerance = 0.2
	world.environment = environment
	add_child(world)

	var sunlight := DirectionalLight3D.new()
	sunlight.name = "Sun"
	_configure_sunlight_profile(sunlight, _mobile_mode)
	add_child(sunlight)

	graphics_manager = GRAPHICS_MANAGER_SCRIPT.new() as PishtazGraphicsManager
	graphics_manager.name = "GraphicsManager"
	add_child(graphics_manager)
	graphics_manager.configure(get_viewport(), environment, sunlight, _mobile_mode)

func _prepare_materials() -> void:
	# Keep asphalt texel density consistent: one 1K tile per 4m in both axes.
	# The previous 22 x 380 tiling made the asphalt grain unnecessarily tiny at driving distance.
	# Use a larger world-space asphalt tile to reduce distant texture shimmer.
	asphalt_material = _load_pbr_material("Asphalt033", "Asphalt033", Vector2(ROAD_WIDTH / ROAD_ASPHALT_TILE_SIZE, ROAD_LENGTH / ROAD_ASPHALT_TILE_SIZE))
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
	terrain_generator = TerrainGenerator.new()
	terrain_generator.name = "ChunkedTerrainWorld"
	add_child(terrain_generator)
	await terrain_generator.build_async()
	terrain_generator.set_texture_scale(GRASS_TEXTURE_TILE_SIZE)


func _get_main_road_curb_segments() -> Array[Vector2]:
	var segments: Array[Vector2] = []
	var cursor := -ROAD_LENGTH * 0.5
	for junction_value in CITY_CROSS_STREET_Z:
		var junction_z := float(junction_value)
		var opening_start := junction_z - 4.5
		if opening_start > cursor:
			segments.append(Vector2((cursor + opening_start) * 0.5, opening_start - cursor))
		cursor = junction_z + 4.5
	var road_end := ROAD_LENGTH * 0.5
	if road_end > cursor:
		segments.append(Vector2((cursor + road_end) * 0.5, road_end - cursor))
	return segments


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
	# Ten-metre openings align with the two seven-metre cross streets.
	var curb_segments := _get_main_road_curb_segments()
	for side in [-1.0, 1.0]:
		for segment in curb_segments:
			_add_static_box(
				"ConcreteRoadCurb",
				Vector3(0.42, 0.48, segment.y),
				Vector3(side * 11.0, 0.26, segment.x),
				concrete_material
			)

	# Concrete shoulders use matching segments on both sides, leaving the
	# cross-street junctions open instead of running raised slabs through them.
	var shoulder_mesh := PlaneMesh.new()
	shoulder_mesh.size = Vector2(2.8, 1.0)
	for side in [-1.0, 1.0]:
		var shoulder_transforms: Array[Transform3D] = []
		for segment in curb_segments:
			var shoulder_basis := Basis().scaled(Vector3(1.0, 1.0, segment.y))
			shoulder_transforms.append(Transform3D(
				shoulder_basis, Vector3(side * 12.75, 0.006, segment.x)
			))
		_add_multimesh_batch(
			"ConcreteRoadsideShoulderBatch_Left" if side < 0.0 else "ConcreteRoadsideShoulderBatch_Right",
			shoulder_mesh, concrete_material, shoulder_transforms
		)

func _build_city_streets() -> void:
	# A connected neighbourhood grid: parallel collector streets link residential
	# blocks to four cross streets and the main avenue.
	var side_street_material := asphalt_material.duplicate() as StandardMaterial3D
	side_street_material.uv1_scale = Vector3(1.0, 340.0 / ROAD_ASPHALT_TILE_SIZE, 1.0)
	var cross_street_material := asphalt_material.duplicate() as StandardMaterial3D
	cross_street_material.uv1_scale = Vector3(139.0 / ROAD_ASPHALT_TILE_SIZE, 8.0 / ROAD_ASPHALT_TILE_SIZE, 1.0)
	for side_index in range(CITY_SIDE_ROAD_X.size()):
		var x := float(CITY_SIDE_ROAD_X[side_index])
		var street := StaticBody3D.new()
		street.name = "CitySideStreet_%02d" % (side_index + 1)
		street.position = Vector3(x, 0.0, 0.0)
		street.set_meta("surface_friction", 1.08)
		var physics := PhysicsMaterial.new()
		physics.friction = 1.0
		street.physics_material_override = physics
		var collision := CollisionShape3D.new()
		collision.name = "CollisionShape3D_SideRoad"
		var shape := BoxShape3D.new()
		shape.size = Vector3(8.0, 0.24, 340.0)
		collision.shape = shape
		street.add_child(collision)
		var surface := MeshInstance3D.new()
		surface.name = "AsphaltPBRSurface_SideRoad"
		var plane := PlaneMesh.new()
		plane.size = Vector2(8.0, 340.0)
		surface.mesh = plane
		surface.position.y = 0.125
		surface.material_override = side_street_material
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		street.add_child(surface)
		add_child(street)
	for street_index in range(CITY_CROSS_STREET_Z.size()):
		var z := float(CITY_CROSS_STREET_Z[street_index])
		var street := StaticBody3D.new()
		street.name = "CityCrossStreet_%02d" % (street_index + 1)
		street.position.z = z
		street.set_meta("surface_friction", 1.08)
		var physics := PhysicsMaterial.new()
		physics.friction = 1.0
		street.physics_material_override = physics
		for side in [-1.0, 1.0]:
			var segment_width := 139.0
			var segment_center_x := float(side) * (11.0 + segment_width * 0.5)
			var collision := CollisionShape3D.new()
			collision.name = "CollisionShape3D_West" if side < 0.0 else "CollisionShape3D_East"
			var shape := BoxShape3D.new()
			shape.size = Vector3(segment_width, 0.24, 8.0)
			collision.shape = shape
			collision.position.x = segment_center_x
			street.add_child(collision)
			var surface := MeshInstance3D.new()
			surface.name = "AsphaltPBRSurface_West" if side < 0.0 else "AsphaltPBRSurface_East"
			var plane := PlaneMesh.new()
			plane.size = Vector2(segment_width, 8.0)
			surface.mesh = plane
			surface.position = Vector3(segment_center_x, 0.125, 0.0)
			surface.material_override = cross_street_material
			surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			street.add_child(surface)
		add_child(street)

	_build_city_sidewalks()


func _get_collector_road_segments() -> Array[Vector2]:
	var segments: Array[Vector2] = []
	var cursor := -170.0
	for junction_value in CITY_CROSS_STREET_Z:
		var junction_z := float(junction_value)
		var opening_start := junction_z - 5.5
		if opening_start > cursor:
			segments.append(Vector2((cursor + opening_start) * 0.5, opening_start - cursor))
		cursor = junction_z + 5.5
	if 170.0 > cursor:
		segments.append(Vector2((cursor + 170.0) * 0.5, 170.0 - cursor))
	return segments


func _queue_sidewalk_segment(
	transforms: Array[Transform3D],
	collision_body: StaticBody3D,
	center: Vector3,
	length: float,
	crosswise: bool = false
) -> void:
	var basis := Basis()
	if crosswise:
		basis = Basis(Vector3.UP, PI * 0.5)
	basis = basis.scaled(Vector3(1.0, 1.0, length))
	transforms.append(Transform3D(basis, center))

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.8, 0.16, length)
	collision.shape = shape
	collision.position = center
	if crosswise:
		collision.rotation.y = PI * 0.5
	collision_body.add_child(collision)


func _build_city_sidewalks() -> void:
	# Concrete walkways are a shared PBR MultiMesh, while a single static body
	# carries the matching collision segments. Junction openings line up with
	# the cross streets so paths join instead of ending at random road edges.
	var sidewalk_mesh := BoxMesh.new()
	sidewalk_mesh.size = Vector3(2.8, 0.16, 1.0)
	var sidewalk_material := concrete_material.duplicate() as StandardMaterial3D
	# The 1K concrete map repeats at a pedestrian-scale texel density along
	# long walkway segments, rather than stretching one image across 70 metres.
	sidewalk_material.uv1_scale = Vector3(1.0, 18.0, 1.0)
	var sidewalk_transforms: Array[Transform3D] = []
	var collision_body := StaticBody3D.new()
	collision_body.name = "CitySidewalkCollision"
	collision_body.set_meta("surface_friction", 0.82)
	var sidewalk_physics := PhysicsMaterial.new()
	sidewalk_physics.friction = 0.86
	collision_body.physics_material_override = sidewalk_physics
	add_child(collision_body)
	var sidewalk_center_y := 0.205

	# Main avenue sidewalks sit directly beyond the existing concrete shoulders.
	for side in [-1.0, 1.0]:
		for segment in _get_main_road_curb_segments():
			_queue_sidewalk_segment(
				sidewalk_transforms, collision_body,
				Vector3(float(side) * 15.55, sidewalk_center_y, segment.x),
				segment.y
			)

	# Collector street walks stop for each cross-street junction, with a curb
	# opening on both sides so the pedestrian route continues across the junction.
	for side in [-1.0, 1.0]:
		for segment in _get_collector_road_segments():
			_queue_sidewalk_segment(
				sidewalk_transforms, collision_body,
				Vector3(float(side) * 87.4, sidewalk_center_y, segment.x),
				segment.y
			)

	# Cross-street sidewalks are split around both collector roads and the main
	# avenue, then meet the longitudinal walks at their edges.
	var cross_segments: Array[Vector2] = [
		Vector2(-118.0, 64.0),
		Vector2(-46.075, 63.85),
		Vector2(46.075, 63.85),
		Vector2(118.0, 64.0)
	]
	for junction_value in CITY_CROSS_STREET_Z:
		var junction_z := float(junction_value)
		for side in [-1.0, 1.0]:
			for segment in cross_segments:
				_queue_sidewalk_segment(
					sidewalk_transforms, collision_body,
					Vector3(segment.x, sidewalk_center_y, junction_z + float(side) * 5.4),
					segment.y,
					true
				)

	var sidewalk_batch := _add_multimesh_batch(
		"CitySidewalkPavers", sidewalk_mesh, sidewalk_material, sidewalk_transforms
	)
	if sidewalk_batch != null:
		sidewalk_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	print("CITY_SIDEWALK_READY segments=%d collision_shapes=%d" % [
		sidewalk_transforms.size(), collision_body.get_child_count()
	])


func _build_road_markings() -> void:
	var line := _make_material(Color(0.88, 0.89, 0.84), 0.85)
	var yellow := _make_material(Color(0.93, 0.71, 0.19), 0.8)

	var edge_mesh := BoxMesh.new()
	edge_mesh.size = Vector3(0.14, 0.025, 1.0)
	var edge_transforms: Array[Transform3D] = []
	var parking_mesh := BoxMesh.new()
	parking_mesh.size = Vector3(0.12, 0.025, 1.0)
	var parking_transforms: Array[Transform3D] = []
	# Match the curb openings so longitudinal markings stop at each junction.
	var road_segments := _get_main_road_curb_segments()
	for side in [-1.0, 1.0]:
		for segment in road_segments:
			var segment_basis := Basis().scaled(Vector3(1.0, 1.0, segment.y))
			edge_transforms.append(Transform3D(segment_basis, Vector3(side * 10.45, 0.135, segment.x)))
			parking_transforms.append(Transform3D(segment_basis, Vector3(side * 4.7, 0.135, segment.x)))
	_add_multimesh_batch("RoadEdgeMarkingBatch", edge_mesh, line, edge_transforms)
	_add_multimesh_batch("ParkingLaneMarkingBatch", parking_mesh, yellow, parking_transforms)

	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3(0.16, 0.026, 6.0)
	var dash_transforms: Array[Transform3D] = []
	for z in range(-175, 176, 14):
		var dash_z := float(z)
		var near_junction := false
		for junction_value in CITY_CROSS_STREET_Z:
			if absf(dash_z - float(junction_value)) <= 7.0:
				near_junction = true
				break
		if near_junction:
			continue
		dash_transforms.append(Transform3D(Basis(), Vector3(0.0, 0.137, dash_z)))
	_add_multimesh_batch("CenterLaneMarkingBatch", dash_mesh, line, dash_transforms)

	var bay_mesh := BoxMesh.new()
	bay_mesh.size = Vector3(4.7, 0.025, 0.12)
	var bay_transforms: Array[Transform3D] = []
	for z in range(-145, 146, 48):
		var bay_z := float(z)
		var near_junction := false
		for junction_value in CITY_CROSS_STREET_Z:
			if absf(bay_z - float(junction_value)) <= 7.0:
				near_junction = true
				break
		if near_junction:
			continue
		for side in [-1.0, 1.0]:
			bay_transforms.append(Transform3D(Basis(), Vector3(side * 7.35, 0.138, bay_z)))
	_add_multimesh_batch("ParkingBayMarkingBatch", bay_mesh, line, bay_transforms)

	# Dashed centre lines make the new side and cross streets read as connected roads.
	var local_dash_mesh := BoxMesh.new()
	local_dash_mesh.size = Vector3(0.13, 0.024, 3.5)
	var local_dash_transforms: Array[Transform3D] = []
	for road_x_value in CITY_SIDE_ROAD_X:
		var road_x := float(road_x_value)
		for z in range(-164, 165, 12):
			local_dash_transforms.append(Transform3D(Basis(), Vector3(road_x, 0.137, float(z))))
	for junction_value in CITY_CROSS_STREET_Z:
		var junction_z := float(junction_value)
		for x in range(-140, 141, 12):
			var road_x := float(x)
			if absf(road_x) < 18.0 or absf(absf(road_x) - 82.0) < 7.0:
				continue
			local_dash_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(road_x, 0.137, junction_z)))
	_add_multimesh_batch("NeighbourhoodRoadCenterMarkings", local_dash_mesh, line, local_dash_transforms)

	# Zebra crossings are built once into a white reflective-looking road-paint
	# MultiMesh. Bars span each carriageway; five short strips mark both approaches.
	var crosswalk_mesh := BoxMesh.new()
	crosswalk_mesh.size = Vector3(1.0, 0.028, 0.52)
	var crosswalk_transforms: Array[Transform3D] = []
	for junction_value in CITY_CROSS_STREET_Z:
		var junction_z := float(junction_value)
		# Main avenue crossing: bars span the full two-way carriageway.
		for side in [-1.0, 1.0]:
			for stripe_index in range(5):
				var stripe_z := junction_z + float(side) * 5.5 + (float(stripe_index) - 2.0) * 0.88
				var transform := Transform3D(
					Basis().scaled(Vector3(18.0, 1.0, 1.0)),
					Vector3(0.0, 0.145, stripe_z)
				)
				crosswalk_transforms.append(transform)

		# Collector streets get the same treatment on both approaches to each junction.
		for road_x_value in CITY_SIDE_ROAD_X:
			var road_x := float(road_x_value)
			for side in [-1.0, 1.0]:
				for stripe_index in range(5):
					var stripe_z := junction_z + float(side) * 5.5 + (float(stripe_index) - 2.0) * 0.88
					var transform := Transform3D(
						Basis().scaled(Vector3(6.6, 1.0, 1.0)),
						Vector3(road_x, 0.145, stripe_z)
					)
					crosswalk_transforms.append(transform)
	_add_multimesh_batch("CityCrosswalkMarkings", crosswalk_mesh, line, crosswalk_transforms)

func _build_roadside_props() -> void:
	# Street lights remain as lightweight utility geometry until a matching
	# real-world street-light asset is imported. Fake trees and fence meshes
	# have been removed; vegetation and rocks now come from CC0 glTF assets.
	var lamp_metal := _make_material(Color(0.12, 0.15, 0.17), 0.55, 0.45)
	var lamp_glow := StandardMaterial3D.new()
	lamp_glow.albedo_color = Color(1.0, 0.82, 0.48)
	lamp_glow.emission_enabled = true
	lamp_glow.emission = Color(1.0, 0.68, 0.28)
	lamp_glow.emission_energy_multiplier = 1.4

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

	# Keep the lightweight lamp meshes batched for rendering, but give every pole
	# a small physical collider so the player cannot pass through street furniture.
	for index in range(lamp_positions.size()):
		var pole_body := StaticBody3D.new()
		pole_body.name = "RoadsideLampCollision_%02d" % index
		pole_body.position = lamp_positions[index] + Vector3(0.0, 3.1, 0.0)
		add_child(pole_body)
		var pole_collision := CollisionShape3D.new()
		var pole_shape := CylinderShape3D.new()
		pole_shape.radius = 0.075
		pole_shape.height = 6.2
		pole_collision.shape = pole_shape
		pole_body.add_child(pole_collision)


func _build_city_assets() -> void:
	var city_assets := CityAssetBuilder.new()
	city_assets.name = "City01RealAssets"
	add_child(city_assets)
	await city_assets.build_async(terrain_generator)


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
	_build_peugeot_player_car()

func _build_peugeot_player_car() -> void:
	var geometry := Node3D.new()
	geometry.name = "PlayerCarGeometry"
	geometry.set_script(load("res://scripts/Vehicle/PeugeotParsPlayerVisual.gd"))
	player.add_child(geometry)

	var controller := player as VehicleController
	if controller == null or not geometry.call("setup", controller.vehicle_config):
		push_error("PLAYER_VEHICLE_FAIL Peugeot Pars LX visual could not be initialized.")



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
	debug_panel.offset_bottom = 590.0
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
	asphalt_tile_value.text = "Asphalt texture tile: 19 m"
	asphalt_tile_value.add_theme_font_size_override("font_size", 12)
	debug_content.add_child(asphalt_tile_value)
	asphalt_tile_slider = HSlider.new()
	asphalt_tile_slider.min_value = 4.0
	asphalt_tile_slider.max_value = 40.0
	asphalt_tile_slider.step = 1.0
	asphalt_tile_slider.value = ROAD_ASPHALT_TILE_SIZE
	asphalt_tile_slider.custom_minimum_size = Vector2(330.0, 22.0)
	asphalt_tile_slider.value_changed.connect(_on_asphalt_tile_changed)
	debug_content.add_child(asphalt_tile_slider)

	grass_tile_value = Label.new()
	grass_tile_value.text = "Grass texture tile: %.0f m" % GRASS_TEXTURE_TILE_SIZE
	grass_tile_value.add_theme_font_size_override("font_size", 12)
	debug_content.add_child(grass_tile_value)
	grass_tile_slider = HSlider.new()
	grass_tile_slider.min_value = 4.0
	grass_tile_slider.max_value = 40.0
	grass_tile_slider.step = 1.0
	grass_tile_slider.value = GRASS_TEXTURE_TILE_SIZE
	grass_tile_slider.custom_minimum_size = Vector2(330.0, 22.0)
	grass_tile_slider.value_changed.connect(_on_grass_tile_changed)
	debug_content.add_child(grass_tile_slider)

	var graphics_label := Label.new()
	graphics_label.text = "Graphics quality (saved on this device)"
	graphics_label.add_theme_font_size_override("font_size", 12)
	debug_content.add_child(graphics_label)
	graphics_quality_option = OptionButton.new()
	graphics_quality_option.name = "GraphicsQualitySelector"
	graphics_quality_option.custom_minimum_size = Vector2(330.0, 34.0)
	graphics_quality_option.focus_mode = Control.FOCUS_NONE
	for index in range(graphics_manager.get_profile_names().size()):
		graphics_quality_option.add_item(graphics_manager.get_profile_names()[index], index)
	graphics_quality_option.select(graphics_manager.get_profile_index())
	graphics_quality_option.item_selected.connect(_on_graphics_quality_selected)
	debug_content.add_child(graphics_quality_option)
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
	_create_gear_indicator(overlay)
	_create_gear_shift_button(overlay, "▲", -232.0, -188.0, true)
	_create_gear_shift_button(overlay, "▼", -184.0, -140.0, false)
	_layout_touch_controls()

func _on_graphics_quality_selected(index: int) -> void:
	if is_instance_valid(graphics_manager):
		graphics_manager.set_quality_profile(index)


func _on_asphalt_tile_changed(tile_size_m: float) -> void:
	if is_instance_valid(asphalt_material):
		asphalt_material.uv1_scale = Vector3(ROAD_WIDTH / tile_size_m, ROAD_LENGTH / tile_size_m, 1.0)
	if is_instance_valid(asphalt_tile_value):
		asphalt_tile_value.text = "Asphalt texture tile: %.0f m" % tile_size_m


func _on_grass_tile_changed(tile_size_m: float) -> void:
	if is_instance_valid(terrain_generator):
		terrain_generator.set_texture_scale(tile_size_m)
	if is_instance_valid(grass_tile_value):
		grass_tile_value.text = "Grass texture tile: %.0f m" % tile_size_m


func _on_gear_up_pressed() -> void:
	if is_instance_valid(player) and player.has_method("shift_up"):
		player.call("shift_up")


func _on_gear_down_pressed() -> void:
	if is_instance_valid(player) and player.has_method("shift_down"):
		player.call("shift_down")


func _create_gear_indicator(parent: Control) -> void:
	gear_label = Label.new()
	gear_label.name = "GearIndicator"
	gear_label.text = "GEAR  N"
	gear_label.anchor_left = 1.0
	gear_label.anchor_right = 1.0
	gear_label.anchor_top = 1.0
	gear_label.anchor_bottom = 1.0
	gear_label.offset_left = -136.0
	gear_label.offset_right = -14.0
	gear_label.offset_top = -276.0
	gear_label.offset_bottom = -240.0
	gear_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gear_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gear_label.add_theme_font_size_override("font_size", 19)
	gear_label.add_theme_color_override("font_color", Color.WHITE)
	gear_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	gear_label.add_theme_constant_override("shadow_offset_x", 2)
	gear_label.add_theme_constant_override("shadow_offset_y", 2)
	parent.add_child(gear_label)


func _create_gear_shift_button(parent: Control, button_text: String, top_offset: float, bottom_offset: float, shift_up: bool) -> void:
	var button := Button.new()
	button.text = button_text
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = -136.0
	button.offset_right = -14.0
	button.offset_top = top_offset
	button.offset_bottom = bottom_offset
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 28)
	button.add_theme_color_override("font_color", Color.WHITE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.025, 0.045, 0.065, 0.82)
	normal.set_corner_radius_all(12)
	normal.set_border_width_all(2)
	normal.border_color = Color(0.82, 0.90, 0.96, 0.62)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.08, 0.36, 0.62, 0.96)
	pressed.set_corner_radius_all(12)
	pressed.set_border_width_all(3)
	pressed.border_color = Color(0.94, 0.98, 1.0, 0.98)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)
	button.add_theme_stylebox_override("pressed", pressed)
	if shift_up:
		button.pressed.connect(_on_gear_up_pressed)
	else:
		button.pressed.connect(_on_gear_down_pressed)
	parent.add_child(button)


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
	button.name = "TouchControl_" + action
	_touch_control_buttons[action] = button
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
	button.name = "TouchControl_" + action
	_touch_control_buttons[action] = button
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

static func get_touch_control_layout(viewport_width: float) -> Dictionary:
	if viewport_width >= 960.0:
		return {
			"left": {"anchor": 0.0, "left": 24.0, "right": 136.0},
			"right": {"anchor": 0.0, "left": 148.0, "right": 260.0},
			"handbrake": {"anchor": 0.5, "left": -216.0, "right": -76.0},
			"reverse": {"anchor": 0.5, "left": -56.0, "right": 56.0},
			"clutch": {"anchor": 0.5, "left": 76.0, "right": 216.0},
			"brake": {"anchor": 1.0, "left": -260.0, "right": -136.0},
			"gas": {"anchor": 1.0, "left": -124.0, "right": -12.0}
		}
	var button_width := clampf((viewport_width - 72.0) / 7.0, 60.0, 90.0)
	var gap := 8.0
	var center_width := button_width * 3.0 + gap * 2.0
	var center_start := -center_width * 0.5
	return {
		"left": {"anchor": 0.0, "left": 12.0, "right": 12.0 + button_width},
		"right": {"anchor": 0.0, "left": 12.0 + button_width + gap, "right": 12.0 + button_width * 2.0 + gap},
		"handbrake": {"anchor": 0.5, "left": center_start, "right": center_start + button_width},
		"reverse": {"anchor": 0.5, "left": center_start + button_width + gap, "right": center_start + button_width * 2.0 + gap},
		"clutch": {"anchor": 0.5, "left": center_start + button_width * 2.0 + gap * 2.0, "right": center_start + center_width},
		"brake": {"anchor": 1.0, "left": -12.0 - button_width * 2.0 - gap, "right": -12.0 - button_width - gap},
		"gas": {"anchor": 1.0, "left": -12.0 - button_width, "right": -12.0}
	}


func _layout_touch_controls() -> void:
	if _touch_control_buttons.is_empty():
		return
	var viewport_width: float = get_viewport().get_visible_rect().size.x
	var layouts := get_touch_control_layout(viewport_width)
	for action in layouts:
		var button := _touch_control_buttons.get(action) as Button
		if button == null:
			continue
		var layout: Dictionary = layouts[action]
		var anchor := float(layout["anchor"])
		button.anchor_left = anchor
		button.anchor_right = anchor
		button.offset_left = float(layout["left"])
		button.offset_right = float(layout["right"])
		button.offset_top = -130.0
		button.offset_bottom = -18.0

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
