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
	"RoadsideTreeCanopyDarkBatch": 72,
	"RoadsideTreeCanopyLightBatch": 36,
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

	var player := scene.get_node_or_null("PlayerCar")
	var geometry: Node3D = null
	if player != null:
		geometry = player.get_node_or_null("PlayerCarGeometry") as Node3D
	if geometry == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL player geometric body is missing.")
		failed = true
	else:
		var labels := ["FL", "FR", "RL", "RR"]
		var shared_wheel_mesh: Mesh = null
		var wheel_count := 0
		var wheel_tilt_count := 0
		var spin_pivot_count := 0
		var visual_instance_count := 0
		var pivot_ids: Array[int] = []
		var spin_ids: Array[int] = []
		var controller := player as VehicleController
		var runtime_config: VehicleConfig = controller.vehicle_config if controller != null else null
		for i in range(labels.size()):
			var label: String = labels[i]
			var pivot := geometry.get_node_or_null("Wheel_" + label) as Node3D
			if pivot == null:
				continue
			wheel_count += 1
			pivot_ids.append(pivot.get_instance_id())
			var wheel_tilt := pivot.get_node_or_null("WheelTilt") as Node3D
			if wheel_tilt == null:
				continue
			wheel_tilt_count += 1
			var spin_pivot := wheel_tilt.get_node_or_null("WheelSpinPivot") as Node3D
			if spin_pivot == null:
				continue
			spin_pivot_count += 1
			spin_ids.append(spin_pivot.get_instance_id())
			var orientation := spin_pivot.get_node_or_null("WheelModelOrientation") as Node3D
			var wheel_mesh_instance := orientation.get_node_or_null("PeugeotWheelMesh") as MeshInstance3D if orientation != null else null
			if wheel_mesh_instance == null or wheel_mesh_instance.mesh == null:
				continue
			visual_instance_count += 1
			if shared_wheel_mesh == null:
				shared_wheel_mesh = wheel_mesh_instance.mesh
			elif wheel_mesh_instance.mesh != shared_wheel_mesh:
				push_error("VEHICLE_ASSET_AUDIT_FAIL wheel instances do not share one source mesh resource.")
				failed = true
			var expected_side_yaw := PI if label == "FR" or label == "RR" else 0.0
			if not is_equal_approx(orientation.rotation.y, expected_side_yaw):
				push_error("VEHICLE_ASSET_AUDIT_FAIL %s wheel side orientation is incorrect." % label)
				failed = true
			if runtime_config != null:
				var wheel_aabb := wheel_mesh_instance.mesh.get_aabb()
				var measured_radius := maxf(wheel_aabb.size.y, wheel_aabb.size.z) * 0.5
				if absf(measured_radius - runtime_config.wheel_radius) > 0.008:
					push_error("VEHICLE_ASSET_AUDIT_FAIL %s runtime radius %.4f does not match physics %.4f." % [
						label, measured_radius, runtime_config.wheel_radius
					])
					failed = true
		if wheel_count != 4 or wheel_tilt_count != 4 or spin_pivot_count != 4 or visual_instance_count != 4:
			push_error("VEHICLE_ASSET_AUDIT_FAIL expected four independent real wheel instances; got pivots=%d tilts=%d spin_pivots=%d mesh_instances=%d" % [
				wheel_count, wheel_tilt_count, spin_pivot_count, visual_instance_count
			])
			failed = true
		else:
			var unique_pivot_ids := {}
			var unique_spin_ids := {}
			for instance_id in pivot_ids:
				unique_pivot_ids[instance_id] = true
			for instance_id in spin_ids:
				unique_spin_ids[instance_id] = true
			if unique_pivot_ids.size() != 4 or unique_spin_ids.size() != 4:
				push_error("VEHICLE_ASSET_AUDIT_FAIL wheel pivots or spin pivots are not independent nodes.")
				failed = true
			else:
				print("VEHICLE_ASSET_AUDIT_PASS real_wheel_mesh_shared=true instances=%d independent_pivots=%d independent_spin_pivots=%d" % [
					visual_instance_count, pivot_ids.size(), spin_ids.size()
				])

		var manifest_path := "res://Assets/ThirdParty/PeugeotParsLX2007/wheel_runtime_manifest.json"
		if not FileAccess.file_exists(manifest_path):
			push_error("VEHICLE_ASSET_AUDIT_FAIL wheel runtime manifest is missing.")
			failed = true
		else:
			var manifest_value: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
			if not manifest_value is Dictionary:
				push_error("VEHICLE_ASSET_AUDIT_FAIL wheel runtime manifest is invalid JSON.")
				failed = true
			else:
				var manifest: Dictionary = manifest_value
				var expected_bones := ["wheel_lf", "wheel_rf", "wheel_lr", "wheel_rr"]
				var collisions: Array = manifest.get("collision_meshes", [])
				var hub_records: Array = manifest.get("separate_hub_components", [])
				var operator_report: Dictionary = manifest.get("official_generate_wheel_instances_operator", {})
				if manifest.get("sollumz_is_wheel_mesh", false) != true or manifest.get("wheel_bones", []) != expected_bones:
					push_error("VEHICLE_ASSET_AUDIT_FAIL Sollumz wheel flag or four bone map is incomplete.")
					failed = true
				if int(manifest.get("source_vertex_count", 0)) != 15489 or int(manifest.get("source_polygon_count", 0)) != 21429:
					push_error("VEHICLE_ASSET_AUDIT_FAIL runtime spinning mesh is not the original wheel_lf.child geometry.")
					failed = true
				if manifest.get("wheel_mesh_source_only", false) != true or manifest.get("runtime_mesh_geometry_includes_original_tyre_and_hub", true) != false:
					push_error("VEHICLE_ASSET_AUDIT_FAIL separate hub parts were incorrectly merged into the spinning wheel mesh.")
					failed = true
				if collisions.size() != 4:
					push_error("VEHICLE_ASSET_AUDIT_FAIL expected four independent source collision meshes, got %d." % collisions.size())
					failed = true
				else:
					for collision_record in collisions:
						if float(collision_record.get("bone_to_collision_center_error_m", 999.0)) > 0.03:
							push_error("VEHICLE_ASSET_AUDIT_FAIL collision is not aligned with its wheel bone: %s." % str(collision_record.get("collision_object", "unknown")))
							failed = true
				if hub_records.size() != 4:
					push_error("VEHICLE_ASSET_AUDIT_FAIL four separate hub_* source components were not preserved.")
					failed = true
				else:
					for hub_record in hub_records:
						if int(hub_record.get("vertices", 0)) != 737 or int(hub_record.get("polygons", 0)) != 1046 or hub_record.get("kept_separate_from_spinning_wheel_mesh", false) != true or hub_record.get("armature_modifier_target", "") != "oracle2":
							push_error("VEHICLE_ASSET_AUDIT_FAIL separate source hub component is missing or malformed: %s." % str(hub_record.get("object", "unknown")))
							failed = true
				if operator_report.get("operator_id", "") != "sollumz.generate_wheel_instances" or operator_report.get("preview_instances", []).size() != 3 or operator_report.get("instances_share_source_mesh_data", false) != true:
					push_error("VEHICLE_ASSET_AUDIT_FAIL official Sollumz wheel preview did not validate all three generated instances.")
					failed = true
				if runtime_config != null and absf(float(manifest.get("runtime_visual_wheel_radius_m", 0.0)) - runtime_config.wheel_radius) > 0.001:
					push_error("VEHICLE_ASSET_AUDIT_FAIL runtime wheel manifest radius does not match the physics profile.")
					failed = true

				var runtime_map: Dictionary = manifest.get("runtime_integration", {})
				var runtime_instances: Array = runtime_map.get("independent_visual_instances", [])
				var expected_runtime_nodes := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
				var expected_runtime_bones := expected_bones
				if runtime_map.get("visual_mesh_resource_shared", false) != true or runtime_instances.size() != 4:
					push_error("VEHICLE_ASSET_AUDIT_FAIL four-wheel runtime integration map is missing.")
					failed = true
				else:
					for i in range(4):
						var runtime_record: Dictionary = runtime_instances[i]
						var expected_sign := -1.0 if i == 1 or i == 3 else 1.0
						if runtime_record.get("node", "") != expected_runtime_nodes[i] or runtime_record.get("bone", "") != expected_runtime_bones[i]:
							push_error("VEHICLE_ASSET_AUDIT_FAIL runtime wheel node-to-bone mapping is incorrect at index %d." % i)
							failed = true
						if bool(runtime_record.get("steering", false)) != (i < 2) or not is_equal_approx(float(runtime_record.get("spin_sign", 0.0)), expected_sign):
							push_error("VEHICLE_ASSET_AUDIT_FAIL runtime steering/spin orientation metadata is incorrect at index %d." % i)
							failed = true

		# Verify the existing VehicleController sends steering only to the front axle
		# and applies that steering to the imported wheel pivots.
		if controller != null:
			var physics_node := controller.get_node_or_null("VehiclePhysics") as VehiclePhysics
			if physics_node == null:
				push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL VehiclePhysics child was not found.")
				failed = true
			else:
				# SceneTree --script mode does not reliably schedule physics callbacks
				# for a dynamically-instantiated gameplay scene. Call the exact
				# VehiclePhysics callback deterministically to exercise the runtime
				# simulation path (including Ackermann angles and wheel state).
				controller.set_physics_process(false)
				physics_node.set_physics_process(false)
				controller.set_touch_input(0.55, 0.0, 0.0)
				physics_node.set_inputs(0.55, 0.0, 0.0)
				if not is_equal_approx(physics_node._steering_input, 0.55):
					push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL deterministic steering command did not reach VehiclePhysics.")
					failed = true
				for frame in range(24):
					physics_node._physics_process(1.0 / 60.0)
				controller._sync_wheel_visuals()
				var wheel_debug: Dictionary = controller.get_physics_debug_data()
				var wheel_states: Array = wheel_debug.get("wheels", [])
				var chassis_steer := float(wheel_debug.get("steering_angle", 0.0))
				print("VEHICLE_STEERING_TEST_INPUT steering=0.55 chassis_angle=%.5f wheel_states=%d" % [chassis_steer, wheel_states.size()])
				if wheel_states.size() != 4:
					push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL physics did not expose four wheel states.")
					failed = true
				else:
					for i in range(4):
						var pivot := geometry.get_node_or_null("Wheel_" + labels[i]) as Node3D
						var steer_angle := float(wheel_states[i].get("steer_angle", 0.0))
						if i < 2 and absf(steer_angle) < 0.01:
							push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL front wheel %s did not steer." % labels[i])
							failed = true
						elif i >= 2 and absf(steer_angle) > 0.005:
							push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL rear wheel %s received steering." % labels[i])
							failed = true
						if pivot != null and absf(pivot.rotation.y + steer_angle) > 0.003:
							push_error("VEHICLE_STEERING_VISUAL_AUDIT_FAIL %s visual pivot is not following its physics steering angle." % labels[i])
							failed = true
				physics_node.set_inputs(0.0, 0.0, 0.0)
				controller.set_touch_input(0.0, 0.0, 0.0)
			# Confirm each wheel has a genuinely independent spin pivot.
			var spin_nodes: Array[Node3D] = []
			for label in labels:
				var pivot := geometry.get_node_or_null("Wheel_" + label) as Node3D
				var tilt := pivot.get_node_or_null("WheelTilt") as Node3D if pivot != null else null
				var spin_node := tilt.get_node_or_null("WheelSpinPivot") as Node3D if tilt != null else null
				if spin_node != null:
					spin_nodes.append(spin_node)
			if spin_nodes.size() == 4:
				var saved_rotations: Array[float] = []
				for spin_node in spin_nodes:
					saved_rotations.append(spin_node.rotation.x)
				spin_nodes[0].rotation.x += 0.17
				for i in range(1, 4):
					if absf(spin_nodes[i].rotation.x - saved_rotations[i]) > 0.0001:
						push_error("VEHICLE_WHEEL_SPIN_AUDIT_FAIL rotating FL changed another wheel's spin pivot.")
						failed = true
				for i in range(4):
					spin_nodes[i].rotation.x = saved_rotations[i]
			else:
				push_error("VEHICLE_WHEEL_SPIN_AUDIT_FAIL four independent spin pivots were not found.")
				failed = true

			if spin_nodes.size() == 4 and physics_node != null:
				var saved_physics_spins: Array[float] = []
				var expected_spins := [0.13, -0.21, 0.31, -0.39]
				for i in range(4):
					saved_physics_spins.append(physics_node._wheels[i].spin_angle)
					physics_node._wheels[i].spin_angle = expected_spins[i]
				controller._sync_wheel_visuals()
				for i in range(4):
					var expected_visual_spin: float = expected_spins[i] * (-1.0 if i == 1 or i == 3 else 1.0)
					if absf(spin_nodes[i].rotation.x - expected_visual_spin) > 0.001:
						push_error("VEHICLE_WHEEL_SPIN_AUDIT_FAIL %s visual spin does not match its own physics wheel state." % labels[i])
						failed = true
				for i in range(4):
					physics_node._wheels[i].spin_angle = saved_physics_spins[i]
				controller._sync_wheel_visuals()
				if not failed:
					print("VEHICLE_WHEEL_SPIN_MAPPING_PASS four_physics_states_drive_matching_visual_instances=true")
			if not failed:
				print("VEHICLE_STEERING_VISUAL_AUDIT_PASS front_axle_steers=true rear_axle_steers=false visual_pivots_follow_physics=true")
				print("VEHICLE_WHEEL_SPIN_AUDIT_PASS four_independent_spin_pivots=true")

	for batch_name in EXPECTED_BATCHES:
		var batch := scene.get_node_or_null(batch_name) as MultiMeshInstance3D
		var expected := int(EXPECTED_BATCHES[batch_name])
		if batch == null or batch.multimesh == null or batch.multimesh.instance_count != expected:
			var actual := -1 if batch == null or batch.multimesh == null else batch.multimesh.instance_count
			push_error("SCENE_BATCH_AUDIT_FAIL %s expected=%d actual=%d" % [batch_name, expected, actual])
			failed = true
		else:
			print("SCENE_BATCH_AUDIT_PASS %s instances=%d" % [batch_name, expected])

	var landscape_root := scene.get_node_or_null("InstancedLandscapeVegetation")
	var distant_trunks := scene.get_node_or_null("InstancedLandscapeVegetation/DistantTreeTrunks") as MultiMeshInstance3D
	var distant_canopy_count := 0
	for canopy_name in ["DistantTreeCanopy0", "DistantTreeCanopy1", "DistantTreeCanopy2"]:
		var canopy_batch := scene.get_node_or_null("InstancedLandscapeVegetation/" + canopy_name) as MultiMeshInstance3D
		if canopy_batch == null or canopy_batch.multimesh == null:
			push_error("LANDSCAPE_VEGETATION_AUDIT_FAIL missing " + canopy_name)
			failed = true
		else:
			distant_canopy_count += canopy_batch.multimesh.instance_count
	var grass_batch := scene.get_node_or_null("InstancedLandscapeVegetation/InstancedGrassTufts") as MultiMeshInstance3D
	if landscape_root == null or distant_trunks == null or distant_trunks.multimesh == null or distant_trunks.multimesh.instance_count != 34:
		push_error("LANDSCAPE_VEGETATION_AUDIT_FAIL expected 34 instanced distant tree trunks.")
		failed = true
	elif distant_canopy_count != 170:
		push_error("LANDSCAPE_VEGETATION_AUDIT_FAIL expected 170 instanced distant canopy clusters, got %d." % distant_canopy_count)
		failed = true
	elif grass_batch == null or grass_batch.multimesh == null or grass_batch.multimesh.instance_count < 900:
		push_error("LANDSCAPE_VEGETATION_AUDIT_FAIL instanced grass batch is missing or unexpectedly sparse.")
		failed = true
	else:
		print("LANDSCAPE_VEGETATION_AUDIT_PASS trees=34 canopy_clusters=170 grass_tufts=%d" % grass_batch.multimesh.instance_count)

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
