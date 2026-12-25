extends SceneTree

const VEHICLE_SCRIPT = preload("res://scripts/Vehicle/VehicleController.gd")

func _initialize() -> void:
	call_deferred("_run_vehicle_test")

func _run_vehicle_test() -> void:
	var test_world := Node3D.new()
	test_world.name = "VehiclePhysicsTestWorld"
	root.add_child(test_world)

	var floor_body := StaticBody3D.new()
	floor_body.name = "TestAsphalt"
	floor_body.set_meta("surface_friction", 1.0)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(80.0, 0.2, 400.0)
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.1
	test_world.add_child(floor_body)

	var vehicle := RigidBody3D.new()
	vehicle.name = "PhysicsTestVehicle"
	vehicle.set_script(VEHICLE_SCRIPT)
	vehicle.position = Vector3(0.0, 0.96, 40.0)
	var chassis_shape := CollisionShape3D.new()
	var chassis_box := BoxShape3D.new()
	chassis_box.size = Vector3(1.95, 0.62, 4.15)
	chassis_shape.shape = chassis_box
	vehicle.add_child(chassis_shape)
	test_world.add_child(vehicle)

	for frame_index in range(150):
		await physics_frame

	var resting_data: Dictionary = vehicle.call("get_physics_debug_data")
	var grounded := int(resting_data.get("grounded_wheels", 0))
	if grounded != 4:
		push_error("Vehicle test failed: expected four grounded wheels, got %d." % grounded)
		quit(1)
		return

	vehicle.call("set_touch_input", 0.0, 0.75, 0.0)
	for frame_index in range(150):
		await physics_frame
	var accelerated_speed := float(vehicle.call("get_speed_kmh"))
	var travelled_distance := 40.0 - vehicle.global_position.z
	if accelerated_speed < 8.0 or travelled_distance < 0.5:
		push_error(
			"Vehicle test failed: insufficient propulsion (%.2f km/h, %.2f m)."
			% [accelerated_speed, travelled_distance]
		)
		quit(1)
		return

	vehicle.call("set_touch_input", 0.0, 0.0, 1.0)
	for frame_index in range(120):
		await physics_frame
	var braked_speed := float(vehicle.call("get_speed_kmh"))
	if braked_speed >= accelerated_speed:
		push_error(
			"Vehicle test failed: braking did not reduce speed (%.2f -> %.2f km/h)."
			% [accelerated_speed, braked_speed]
		)
		quit(1)
		return

	print(
		"VEHICLE_PHYSICS_TEST_PASS grounded=%d speed=%.1fkmh brake=%.1fkmh"
		% [grounded, accelerated_speed, braked_speed]
	)
	quit(0)
