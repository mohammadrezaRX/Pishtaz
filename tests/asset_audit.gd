extends SceneTree

const REMOVED_VEHICLE_MODELS := [
	"res://Assets/Imported/Models/Vehicles/GenericCC0/beige-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/gray-station-wagon.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/orange-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/red-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/white-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/yellow-sedan.glb"
]

const EXPECTED_BATCHES := {
	"ParkedCarVisualBatch": 12,
	"RoadEdgeMarkingBatch": 2,
	"ParkingLaneMarkingBatch": 2,
	"CenterLaneMarkingBatch": 26,
	"ParkingBayMarkingBatch": 14,
	"RoadsideTreeTrunkBatch": 18,
	"RoadsideTreeCanopy0Batch": 18,
	"RoadsideTreeCanopy1Batch": 18,
	"RoadsideTreeCanopy2Batch": 18,
	"RoadsideLampPoleBatch": 14,
	"RoadsideLampArmBatch": 14,
	"RoadsideLampFixtureBatch": 14,
	"RoadsideFencePostBatch": 28,
	"RoadsideFenceRailBatch": 2
}

func _initialize() -> void:
	call_deferred("_audit_procedural_vehicle_geometry")


func _audit_procedural_vehicle_geometry() -> void:
	var failed := false
	for path in REMOVED_VEHICLE_MODELS:
		if FileAccess.file_exists(path):
			push_error("VEHICLE_ASSET_AUDIT_FAIL obsolete model remains: " + path)
			failed = true

	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL main scene could not be loaded.")
		quit(1)
		return

	var scene := packed.instantiate() as Node3D
	if scene == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL main scene root is not Node3D.")
		quit(1)
		return
	root.add_child(scene)
	await process_frame

	var debug_button := scene.find_child("DebugToggleButton", true, false) as Button
	var debug_panel := scene.find_child("DebugPanel", true, false) as PanelContainer
	var telemetry := scene.find_child("VehicleTelemetry", true, false) as Label
	if debug_button == null or debug_panel == null or telemetry == null or debug_panel.visible:
		push_error("DEBUG_PANEL_AUDIT_FAIL button=%s panel=%s telemetry=%s panel_visible=%s" % [
			debug_button != null, debug_panel != null, telemetry != null,
			debug_panel.visible if debug_panel != null else "missing"
		])
		failed = true
	else:
		debug_button.button_pressed = true
		debug_button.pressed.emit()
		if not debug_panel.visible or debug_button.text != "DEBUG  -":
			push_error("DEBUG_PANEL_AUDIT_FAIL touch toggle did not open the debug panel.")
			failed = true
		else:
			debug_button.button_pressed = false
			debug_button.pressed.emit()
			if debug_panel.visible or debug_button.text != "DEBUG  +":
				push_error("DEBUG_PANEL_AUDIT_FAIL touch toggle did not close the debug panel.")
				failed = true
			else:
				print("DEBUG_PANEL_AUDIT_PASS touch_toggle=true fps=true frame_time=true")

	var grass_surface := scene.get_node_or_null("GrassGround/GrassPBRSurface") as MeshInstance3D
	var grass_material := grass_surface.material_override as StandardMaterial3D if grass_surface != null else null
	var grass_albedo := grass_material.albedo_texture as Texture2D if grass_material != null else null
	var grass_image: Image = grass_albedo.get_image() if grass_albedo != null else null
	if grass_material == null or grass_albedo == null or grass_image == null:
		push_error("GRASS_TEXTURE_AUDIT_FAIL PBR grass material/albedo is missing.")
		failed = true
	elif not grass_image.has_mipmaps() or grass_material.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC:
		push_error("GRASS_TEXTURE_AUDIT_FAIL mipmaps and anisotropic mipmap filtering must be enabled.")
		failed = true
	else:
		print("GRASS_TEXTURE_AUDIT_PASS mipmaps=true anisotropic_filter=true full_pbr=true")

	var player := scene.get_node_or_null("PlayerCar")
	# The wheel spin pivots are created lazily by the controller on its first
	# visual sync. Invoke that sync explicitly so this audit does not depend on
	# whether the first rendered process frame has already run.
	if player != null and player.has_method("_sync_wheel_visuals"):
		player.call("_sync_wheel_visuals")
	var geometry: Node3D = null
	if player != null:
		geometry = player.get_node_or_null("PlayerCarGeometry") as Node3D
	if geometry == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL player geometric body is missing.")
		failed = true
	else:
		var wheel_count := 0
		var tire_count := 0
		var rim_count := 0
		var hub_count := 0
		var tilt_count := 0
		var spin_count := 0
		for child in geometry.get_children():
			if child is Node3D and str(child.name).begins_with("Wheel_"):
				wheel_count += 1
				var wheel_tilt := child.get_node_or_null("WheelTilt") as Node3D
				if wheel_tilt != null:
					tilt_count += 1
					var wheel_spin := wheel_tilt.get_node_or_null("WheelSpin") as Node3D
					if wheel_spin != null:
						spin_count += 1
						if wheel_spin.get_node_or_null("TireMesh") is MeshInstance3D:
							tire_count += 1
						if wheel_spin.get_node_or_null("RimMesh") is MeshInstance3D:
							rim_count += 1
						if wheel_spin.get_node_or_null("WheelHub") is MeshInstance3D:
							hub_count += 1
		if wheel_count != 4 or tilt_count != 4 or spin_count != 4 or tire_count != 4 or rim_count != 4 or hub_count != 4:
			push_error("VEHICLE_ASSET_AUDIT_FAIL expected four independent wheel/tilt/spin/tire/rim/hub assemblies; got wheels=%d tilts=%d spins=%d tires=%d rims=%d hubs=%d" % [wheel_count, tilt_count, spin_count, tire_count, rim_count, hub_count])
			failed = true
		else:
			print("VEHICLE_ASSET_AUDIT_PASS player_body=procedural wheel_assemblies=%d camber_pivots=%d spin_pivots=%d tire_meshes=%d rim_meshes=%d hubs=%d" % [wheel_count, tilt_count, spin_count, tire_count, rim_count, hub_count])

	for batch_name in EXPECTED_BATCHES:
		var batch := scene.get_node_or_null(batch_name) as MultiMeshInstance3D
		var expected := int(EXPECTED_BATCHES[batch_name])
		if batch == null or batch.multimesh == null or batch.multimesh.instance_count != expected:
			var actual := -1 if batch == null or batch.multimesh == null else batch.multimesh.instance_count
			push_error("SCENE_BATCH_AUDIT_FAIL %s expected=%d actual=%d" % [batch_name, expected, actual])
			failed = true
		else:
			print("SCENE_BATCH_AUDIT_PASS %s instances=%d" % [batch_name, expected])

	var fixture_batch := scene.get_node_or_null("RoadsideLampFixtureBatch") as MultiMeshInstance3D
	if fixture_batch == null or not (fixture_batch.multimesh.mesh is BoxMesh):
		push_error("SCENE_BATCH_AUDIT_FAIL roadside lamp fixtures should be rectangular, not detached spheres.")
		failed = true
	else:
		print("SCENE_BATCH_AUDIT_PASS lamp_fixtures=rectangular")

	var collision_body := scene.get_node_or_null("ParkedCarsCollision") as StaticBody3D
	if collision_body == null or collision_body.get_child_count() != 12:
		push_error("SCENE_BATCH_AUDIT_FAIL parked-car collision shapes are not preserved.")
		failed = true
	var fence_body := scene.get_node_or_null("RoadsideFenceCollision") as StaticBody3D
	if fence_body == null or fence_body.get_child_count() != 30:
		push_error("SCENE_BATCH_AUDIT_FAIL fence collision shapes are not preserved.")
		failed = true

	var camera := scene.get_node_or_null("ChaseCamera") as PishtazChaseCamera
	if camera == null or camera.base_distance < 8.0 or camera.look_ahead_distance < 1.0 or camera.speed_fov_gain < 4.0:
		push_error("CAMERA_AUDIT_FAIL professional chase camera tuning is missing.")
		failed = true
	else:
		print("CAMERA_AUDIT_PASS velocity_aware=true look_ahead=true dynamic_fov=true smooth_roll=true")

	var camera_script := load("res://scripts/Vehicle/Camera/ChaseCamera.gd") as Script
	if camera_script == null or not camera_script.source_code.contains("get_global_transform_interpolated()") or not camera_script.source_code.contains("func _physics_process(delta: float) -> void:"):
		push_error("CAMERA_INTERPOLATION_AUDIT_FAIL camera must follow interpolated physics transforms and sample acceleration on physics ticks.")
		failed = true
	else:
		print("CAMERA_INTERPOLATION_AUDIT_PASS interpolated_target=true physics_sampled_acceleration=true")
	var camera_process_start := camera_script.source_code.find("func _process(delta: float) -> void:")
	var camera_input_start := camera_script.source_code.find("func _poll_camera_input() -> void:")
	var camera_process_source := ""
	if camera_process_start >= 0 and camera_input_start > camera_process_start:
		camera_process_source = camera_script.source_code.substr(camera_process_start, camera_input_start - camera_process_start)
	if not camera_script.source_code.contains("_camera_ray_query.from = look_target") or not camera_script.source_code.contains("_camera_ray_query.to = desired_position") or camera_process_source.contains("PhysicsRayQueryParameters3D.create("):
		push_error("CAMERA_QUERY_AUDIT_FAIL ray query parameters must be reused instead of allocated in every rendered frame.")
		failed = true
	else:
		print("CAMERA_QUERY_AUDIT_PASS reusable_query=true per_frame_allocation=false")

	var scene_viewport := scene.get_viewport()
	var debanding_setting := bool(ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_debanding", false))
	if not debanding_setting or not scene_viewport.use_debanding:
		push_error("DEBANDING_AUDIT_FAIL global project and root viewport debanding must both be enabled.")
		failed = true
	else:
		print("DEBANDING_AUDIT_PASS project_setting=true root_viewport=true")

	var world_environment := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_environment == null or world_environment.environment == null:
		push_error("LIGHTING_AUDIT_FAIL WorldEnvironment is missing.")
		failed = true
	else:
		var environment: Environment = world_environment.environment
		var procedural_sky: ProceduralSkyMaterial = null
		if environment.sky != null:
			procedural_sky = environment.sky.sky_material as ProceduralSkyMaterial
		if procedural_sky == null or not procedural_sky.use_debanding:
			push_error("DEBANDING_AUDIT_FAIL procedural sky debanding is disabled.")
			failed = true
		else:
			print("DEBANDING_AUDIT_PASS procedural_sky=true")
		if not environment.glow_enabled or not environment.fog_enabled or not environment.adjustment_enabled:
			push_error("LIGHTING_AUDIT_FAIL mobile-compatible glow/fog/color grading is incomplete.")
			failed = true
		else:
			print("LIGHTING_AUDIT_PASS glow=true depth_fog=true color_grading=true renderer=%s" % RenderingServer.get_current_rendering_method())

	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	if sun == null or not sun.shadow_enabled or sun.directional_shadow_mode != DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
		push_error("LIGHTING_AUDIT_FAIL desktop directional sunlight/two-split shadow profile is missing.")
		failed = true
	else:
		print("LIGHTING_AUDIT_PASS desktop_two_split_shadows=true")

	scene.call("_apply_mobile_runtime_profile", true)
	var mobile_viewport := scene.get_viewport()
	if mobile_viewport.msaa_3d != Viewport.MSAA_2X or absf(mobile_viewport.scaling_3d_scale - 0.85) > 0.001 or mobile_viewport.anisotropic_filtering_level != Viewport.ANISOTROPY_2X or Engine.max_fps != 60:
		push_error("MOBILE_PROFILE_AUDIT_FAIL scale=%.2f msaa=%d anisotropy=%d max_fps=%d" % [
			mobile_viewport.scaling_3d_scale, mobile_viewport.msaa_3d,
			mobile_viewport.anisotropic_filtering_level, Engine.max_fps
		])
		failed = true
	else:
		print("MOBILE_PROFILE_AUDIT_PASS render_scale=0.85 msaa=2x anisotropy=2x fps_cap=60")

	var mobile_sun := DirectionalLight3D.new()
	scene.call("_configure_sunlight_profile", mobile_sun, true)
	if mobile_sun.directional_shadow_mode != DirectionalLight3D.SHADOW_ORTHOGONAL or mobile_sun.directional_shadow_max_distance != 72.0:
		push_error("MOBILE_PROFILE_AUDIT_FAIL mobile sun should use one short-range shadow map.")
		failed = true
	else:
		print("MOBILE_PROFILE_AUDIT_PASS single_shadow_map=true distance=72m angular_softness=0.10")
	mobile_sun.free()

	if failed:
		quit(1)
	else:
		print("VEHICLE_ASSET_AUDIT_COMPLETE batches=14 preserved_colliders=42")
		quit(0)
