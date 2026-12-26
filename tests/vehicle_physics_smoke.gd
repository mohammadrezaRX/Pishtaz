extends SceneTree

const VEHICLE_SCRIPT = preload("res://scripts/Vehicle/VehicleController.gd")
const BRAKE_SCRIPT = preload("res://scripts/Vehicle/Physics/BrakeSystem.gd")
const DIFFERENTIAL_SCRIPT = preload("res://scripts/Vehicle/Physics/Differential.gd")
const TIRE_SCRIPT = preload("res://scripts/Vehicle/Physics/TireModel.gd")
const ABS_SCRIPT = preload("res://scripts/Vehicle/Physics/ABS.gd")
const TCS_SCRIPT = preload("res://scripts/Vehicle/Physics/TractionControl.gd")
const CLUTCH_SCRIPT = preload("res://scripts/Vehicle/Physics/Clutch.gd")

func _initialize() -> void:
	call_deferred("_run_vehicle_test")

func _check_static_systems(config: VehicleConfig) -> bool:
	var brakes = BRAKE_SCRIPT.new()
	var differential = DIFFERENTIAL_SCRIPT.new()
	var tyre = TIRE_SCRIPT.new()
	var abs_system = ABS_SCRIPT.new()
	var tcs = TCS_SCRIPT.new()
	var clutch = CLUTCH_SCRIPT.new()
	if differential.get_driven_wheel_indices(config) != [0, 1]:
		push_error("Vehicle test failed: Peugeot baseline must use front-wheel drive.")
		return false
	var front_service := brakes.get_wheel_brake_torque(1.0, 0.0, 0, config)
	var rear_service := brakes.get_wheel_brake_torque(1.0, 0.0, 2, config)
	var front_handbrake := brakes.get_wheel_brake_torque(0.0, 1.0, 0, config)
	var rear_handbrake := brakes.get_wheel_brake_torque(0.0, 1.0, 2, config)
	if front_service <= 0.0 or rear_service <= 0.0 or front_handbrake != 0.0 or rear_handbrake <= 0.0:
		push_error("Vehicle test failed: service brake / rear handbrake axle split is invalid.")
		return false
	var dry: Vector2 = tyre.calculate_forces(0.22, 0.12, 3600.0, config, 1.0)
	var wet: Vector2 = tyre.calculate_forces(0.22, 0.12, 3600.0, config, 0.45)
	if dry.length() <= wet.length() or dry.length() > config.tire_peak_friction * 3600.0 * 1.02:
		push_error("Vehicle test failed: tyre friction envelope is invalid.")
		return false
	if abs_system.brake_scale(0.65, config) >= 1.0 or abs_system.brake_scale(0.0, config) != 1.0:
		push_error("Vehicle test failed: ABS lock-slip modulation is invalid.")
		return false
	if tcs.torque_scale(0.75, config) >= 1.0 or tcs.torque_scale(0.0, config) != 1.0:
		push_error("Vehicle test failed: TCS torque modulation is invalid.")
		return false
	clutch.update(0.0, config, 0.1)
	var launch: float = clutch.engagement
	clutch.update(8.0, config, 0.5)
	if launch <= 0.0 or clutch.engagement <= launch:
		push_error("Vehicle test failed: clutch engagement progression is invalid.")
		return false
	print("VEHICLE_STATIC_SYSTEMS_PASS drivetrain=FWD brakes=all_wheels handbrake=rear tyres=combined_slip ABS=TCS=active")
	return true

func _run_vehicle_test() -> void:
	var config := load("res://scripts/Vehicle/Configs/default_vehicle.tres") as VehicleConfig
	if config == null or not _check_static_systems(config):
		quit(1)
		return
	var world := Node3D.new()
	world.name = "VehiclePhysicsTestWorld"
	root.add_child(world)
	var floor := StaticBody3D.new()
	floor.name = "TestAsphalt"
	floor.set_meta("surface_friction", 1.0)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(80.0, 0.2, 400.0)
	floor_shape.shape = floor_box
	floor.add_child(floor_shape)
	floor.position.y = -0.1
	world.add_child(floor)
	var vehicle := RigidBody3D.new()
	vehicle.name = "PhysicsTestVehicle"
	vehicle.set_script(VEHICLE_SCRIPT)
	vehicle.position = Vector3(0.0, 0.96, 40.0)
	var chassis_shape := CollisionShape3D.new()
	var chassis_box := BoxShape3D.new()
	chassis_box.size = Vector3(1.95, 0.62, 4.15)
	chassis_shape.shape = chassis_box
	vehicle.add_child(chassis_shape)
	world.add_child(vehicle)
	for i in range(180):
		await physics_frame
	var resting: Dictionary = vehicle.call("get_physics_debug_data")
	var grounded := int(resting.get("grounded_wheels", 0))
	if grounded != 4:
		push_error("Vehicle test failed: expected four grounded tyres, got %d." % grounded)
		quit(1)
		return
	var total_load := 0.0
	for wheel in resting.get("wheels", []):
		total_load += float(wheel.get("normal_load", 0.0))
	var weight := config.mass * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	if total_load < weight * 0.55 or total_load > weight * 1.55:
		push_error("Vehicle test failed: spring loads %.0fN do not balance weight %.0fN." % [total_load, weight])
		quit(1)
		return
	vehicle.call("set_touch_input", 0.0, 0.75, 0.0)
	for i in range(180):
		await physics_frame
	var sample: Dictionary = vehicle.call("get_physics_debug_data")
	print("PROPULSION_SAMPLE speed=%.2fkmh velocity=%s angular=%s rpm=%.0f torque=%.1fNm clutch=%.2f gear=%s" % [
		float(vehicle.call("get_speed_kmh")), str(vehicle.linear_velocity),
		str(vehicle.angular_velocity), float(sample.get("rpm", 0.0)),
		float(sample.get("engine_torque", 0.0)), float(sample.get("clutch_engagement", 0.0)),
		str(sample.get("gear", "-"))
	])
	for wheel in sample.get("wheels", []):
		print("PROPULSION_WHEEL index=%d omega=%.2f vx=%.2fmps slip=%.3f load=%.0fN drive=%.1fNm tire=%.1fN" % [
			int(wheel.get("index", 0)), float(wheel.get("angular_velocity", 0.0)),
			float(wheel.get("longitudinal_speed", 0.0)),
			float(wheel.get("slip_ratio", 0.0)), float(wheel.get("normal_load", 0.0)),
			float(wheel.get("drive_torque", 0.0)), float(wheel.get("longitudinal_force", 0.0))
		])
	for i in range(60):
		await physics_frame
	var accelerated := float(vehicle.call("get_speed_kmh"))
	var distance := 40.0 - vehicle.global_position.z
	if accelerated < 8.0 or distance < 0.5:
		push_error("Vehicle test failed: propulsion %.2f km/h over %.2fm." % [accelerated, distance])
		quit(1)
		return
	var moving: Dictionary = vehicle.call("get_physics_debug_data")
	var wheels: Array = moving.get("wheels", [])
	var front_torque := float(wheels[0].get("drive_torque", 0.0)) + float(wheels[1].get("drive_torque", 0.0))
	var rear_torque := float(wheels[2].get("drive_torque", 0.0)) + float(wheels[3].get("drive_torque", 0.0))
	if front_torque <= 0.0 or absf(rear_torque) > 0.01:
		push_error("Vehicle test failed: engine torque is not routed to the front axle.")
		quit(1)
		return
	vehicle.call("set_touch_input", 0.0, 0.0, 1.0)
	for i in range(120):
		await physics_frame
	var stopped_speed := float(vehicle.call("get_speed_kmh"))
	if stopped_speed >= accelerated:
		push_error("Vehicle test failed: service brakes did not reduce speed.")
		quit(1)
		return
	print("VEHICLE_PHYSICS_TEST_PASS grounded=%d spring_load=%.0fN accel=%.1fkmh brake=%.1fkmh" % [grounded, total_load, accelerated, stopped_speed])
	quit(0)
