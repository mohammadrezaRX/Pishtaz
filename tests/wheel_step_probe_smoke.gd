extends SceneTree

const SUSPENSION_SCRIPT = preload("res://scripts/Vehicle/Physics/Suspension.gd")
const WHEEL_STATE_SCRIPT = preload("res://scripts/Vehicle/Physics/WheelState.gd")
const PARS_TU5_CONFIG = preload("res://scripts/Vehicle/Configs/peugeot_pars_tu5_be4.tres")

func _initialize() -> void:
	call_deferred("_run_step_probe_test")

func _run_step_probe_test() -> void:
	var world := Node3D.new()
	world.name = "WheelStepProbeTestWorld"
	root.add_child(world)

	var floor := StaticBody3D.new()
	floor.name = "StepProbeFloor"
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(8.0, 0.2, 8.0)
	floor_shape.shape = floor_box
	floor.add_child(floor_shape)
	floor.position = Vector3(20.0, -0.1, 0.0)
	world.add_child(floor)

	var curb := StaticBody3D.new()
	curb.name = "RaisedCurb"
	var curb_shape := CollisionShape3D.new()
	var curb_box := BoxShape3D.new()
	curb_box.size = Vector3(2.4, 0.2, 0.6)
	curb_shape.shape = curb_box
	curb.add_child(curb_shape)
	curb.position = Vector3(20.0, 0.1, -1.65)
	world.add_child(curb)

	var chassis := RigidBody3D.new()
	chassis.name = "StepProbeChassis"
	chassis.mass = PARS_TU5_CONFIG.mass
	chassis.collision_layer = 1
	chassis.collision_mask = 1
	chassis.position = Vector3(20.0, 0.96, 0.0)
	world.add_child(chassis)

	for frame in range(3):
		await physics_frame

	var wheel = WHEEL_STATE_SCRIPT.new()
	wheel.index = 0
	wheel.angular_velocity = 1.0
	var suspension = SUSPENSION_SCRIPT.new()
	suspension.update_wheel(chassis, PARS_TU5_CONFIG, wheel, 1.0 / 60.0)

	if not wheel.is_grounded:
		push_error("Wheel step test failed: raised curb was not detected.")
		quit(1)
		return
	if float(wheel.contact_position.y) < 0.15:
		push_error("Wheel step test failed: wheel kept the lower road contact instead of the curb top.")
		quit(1)
		return
	if float(wheel.suspension_length) < 0.0 or float(wheel.suspension_length) > PARS_TU5_CONFIG.suspension_rest_length + 0.02:
		push_error("Wheel step test failed: selected curb contact is outside suspension travel.")
		quit(1)
		return
	var mount_world: Vector3 = chassis.global_transform * PARS_TU5_CONFIG.wheel_positions[wheel.index]
	var projected_distance := maxf((mount_world - wheel.contact_position).dot(Vector3.UP), 0.0)
	var expected_suspension_length := clampf(
		projected_distance - PARS_TU5_CONFIG.wheel_radius,
		0.0,
		PARS_TU5_CONFIG.suspension_rest_length + PARS_TU5_CONFIG.suspension_droop
	)
	if absf(float(wheel.suspension_length) - expected_suspension_length) > 0.001:
		push_error("Wheel step test failed: look-ahead offset incorrectly changed vertical suspension travel (actual %.4f expected %.4f)." % [
			wheel.suspension_length,
			expected_suspension_length
		])
		quit(1)
		return

	print("WHEEL_STEP_PROBE_PASS contact_y=%.3f suspension_length=%.3f vertical_travel=true" % [
		wheel.contact_position.y,
		wheel.suspension_length
	])
	quit(0)
