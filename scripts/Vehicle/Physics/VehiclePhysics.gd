extends Node
class_name VehiclePhysics

var chassis: RigidBody3D
var config: VehicleConfig
var _wheels: Array[VehicleWheelState] = []
var _suspension := VehicleSuspension.new()
var _tyres := VehicleTireModel.new()
var _engine := VehicleEngine.new()
var _clutch := VehicleClutch.new()
var _transmission := VehicleTransmission.new()
var _differential := VehicleDifferential.new()
var _brakes := VehicleBrakeSystem.new()
var _abs := VehicleABS.new()
var _traction_control := VehicleTractionControl.new()
var _stability_control := VehicleStabilityControl.new()
var _steering := VehicleSteering.new()

var _steering_input: float = 0.0
var _throttle_input: float = 0.0
var _brake_input: float = 0.0
var _handbrake_input: float = 0.0
var _reverse_input: bool = false
var _steering_angle: float = 0.0
var _steering_input_smoothed: float = 0.0
var _grounded_count: int = 0
var _abs_active: bool = false
var _tcs_active: bool = false
var _vehicle_speed: float = 0.0

func configure(owner_body: RigidBody3D, vehicle_config: VehicleConfig) -> void:
	chassis = owner_body
	config = vehicle_config
	_wheels.clear()
	for index in range(config.wheel_positions.size()):
		var wheel := VehicleWheelState.new()
		wheel.index = index
		_wheels.append(wheel)

func set_inputs(
	steering: float,
	throttle: float,
	brake: float,
	handbrake: float = 0.0,
	reverse: bool = false
) -> void:
	_steering_input = clampf(steering, -1.0, 1.0)
	_throttle_input = clampf(throttle, 0.0, 1.0)
	_brake_input = clampf(brake, 0.0, 1.0)
	_handbrake_input = clampf(handbrake, 0.0, 1.0)
	_reverse_input = reverse

func _physics_process(delta: float) -> void:
	if not is_instance_valid(chassis) or config == null or _wheels.size() != 4:
		return
	if delta <= 0.0:
		return
	_simulate_vehicle(delta)

func _simulate_vehicle(delta: float) -> void:
	var body_basis := chassis.global_transform.basis.orthonormalized()
	var body_forward := -body_basis.z.normalized()
	var forward_speed := chassis.linear_velocity.dot(body_forward)
	_vehicle_speed = chassis.linear_velocity.length()
	_grounded_count = 0
	_abs_active = false
	_tcs_active = false

	for wheel in _wheels:
		_suspension.update_wheel(chassis, config, wheel, delta)
		if wheel.is_grounded:
			_grounded_count += 1

	var driven_indices := _differential.get_driven_wheel_indices(config)
	var average_driven_omega := 0.0
	for index in driven_indices:
		average_driven_omega += absf(_wheels[index].angular_velocity)
	if not driven_indices.is_empty():
		average_driven_omega /= float(driven_indices.size())

	_transmission.select_reverse(_reverse_input and absf(forward_speed) < 1.5)
	_transmission.update(_engine.rpm, delta, config)
	var gear_ratio := _transmission.get_ratio(config)
	_engine.set_gear_ratio(gear_ratio)
	_engine.update(_throttle_input, average_driven_omega, config, delta)

	var clutch_engagement := _clutch.update(forward_speed, _throttle_input)
	var total_drive_torque := _engine.output_torque * clutch_engagement * gear_ratio * config.final_drive * config.drivetrain_efficiency
	var drive_torques := _differential.distribute_torque(total_drive_torque, config)
	var speed_steering_ratio := clampf(absf(forward_speed) / 42.0, 0.0, 1.0)
	var max_steer_at_speed := lerpf(config.max_steering_angle, config.high_speed_steering_angle, speed_steering_ratio)
	var target_steering_angle := _steering_input * max_steer_at_speed
	_steering_angle = move_toward(_steering_angle, target_steering_angle, config.steering_response * delta)
	_steering_input_smoothed = _steering_angle / maxf(max_steer_at_speed, 0.001)
	var steering_angles := _steering.get_wheel_angles(_steering_input_smoothed, forward_speed, config)

	var body_up := body_basis.y.normalized()
	for wheel in _wheels:
		wheel.drive_torque = drive_torques[wheel.index]
		if not wheel.is_grounded:
			wheel.angular_velocity = move_toward(wheel.angular_velocity, 0.0, delta * 1.8)
			wheel.longitudinal_force = 0.0
			wheel.lateral_force = 0.0
			wheel.slip_ratio = 0.0
			wheel.slip_angle = 0.0
			continue

		var front_wheel := wheel.index < 2
		wheel.steer_angle = steering_angles[wheel.index] if front_wheel else 0.0
		var wheel_forward := (-body_basis.z).rotated(body_up, -wheel.steer_angle).normalized()
		var contact_normal := wheel.contact_normal.normalized()
		wheel_forward = (wheel_forward - contact_normal * wheel_forward.dot(contact_normal)).normalized()
		if wheel_forward.length_squared() < 0.001:
			wheel_forward = -body_basis.z.normalized()
		var wheel_right := wheel_forward.cross(contact_normal).normalized()

		var local_contact := chassis.to_local(wheel.contact_position)
		var point_velocity := chassis.get_velocity_at_local_position(local_contact)
		var longitudinal_speed := point_velocity.dot(wheel_forward)
		var lateral_speed := point_velocity.dot(wheel_right)
		var wheel_surface_speed := wheel.angular_velocity * config.wheel_radius
		var slip_ratio := (wheel_surface_speed - longitudinal_speed) / maxf(absf(longitudinal_speed), 2.0)
		var slip_angle := atan2(lateral_speed, maxf(absf(longitudinal_speed), 2.0))
		wheel.slip_ratio = clampf(slip_ratio, -3.0, 3.0)
		wheel.slip_angle = clampf(slip_angle, -1.2, 1.2)

		var driven_slip := wheel.slip_ratio * signf(wheel.drive_torque)
		var tcs_scale := _traction_control.torque_scale(
			driven_slip,
			config.traction_control_enabled and absf(wheel.drive_torque) > 1.0
		)
		if tcs_scale < 0.995:
			_tcs_active = true
		var drive_torque := wheel.drive_torque * tcs_scale
		var requested_brake := _brakes.get_wheel_brake_torque(
			_brake_input, _handbrake_input, wheel.index, config
		)
		var braking_slip := wheel.slip_ratio * signf(longitudinal_speed)
		var abs_scale := _abs.brake_scale(braking_slip, config.abs_enabled)
		if abs_scale < 0.995:
			_abs_active = true
		wheel.brake_torque = requested_brake * abs_scale

		var tire_force := _tyres.calculate_forces(
			wheel.slip_ratio,
			wheel.slip_angle,
			wheel.normal_load,
			config,
			wheel.surface_friction_scale
		)
		wheel.longitudinal_force = tire_force.x
		wheel.lateral_force = tire_force.y
		var net_force := wheel_forward * tire_force.x + wheel_right * tire_force.y
		chassis.apply_force(net_force, wheel.contact_position - chassis.global_position)

		var rotation_direction := signf(wheel.angular_velocity)
		if absf(wheel.angular_velocity) < 0.5:
			rotation_direction = signf(longitudinal_speed / maxf(config.wheel_radius, 0.01))
		var brake_reaction := wheel.brake_torque * rotation_direction
		var rolling_torque := config.rolling_resistance * wheel.normal_load * config.wheel_radius * rotation_direction
		var engine_braking := 0.0
		if _throttle_input < 0.02 and absf(wheel.angular_velocity) > 0.5 and driven_indices.has(wheel.index):
			engine_braking = signf(wheel.angular_velocity) * config.peak_engine_torque * 0.035
		var wheel_torque := drive_torque - brake_reaction - tire_force.x * config.wheel_radius - rolling_torque - engine_braking
		wheel.angular_velocity += wheel_torque / maxf(config.wheel_inertia, 0.1) * delta
		wheel.angular_velocity = clampf(wheel.angular_velocity, -220.0, 220.0)

	if config.stability_control_enabled:
		var correction := _stability_control.get_yaw_correction_torque(
			chassis,
			_steering_angle,
			forward_speed,
			config,
			_grounded_count
		)
		if correction.length_squared() > 0.0:
			chassis.apply_torque(correction)

func shift_up() -> void:
	_transmission.shift_up(config)

func shift_down() -> void:
	_transmission.shift_down()

func get_debug_data() -> Dictionary:
	var wheel_data: Array[Dictionary] = []
	for wheel in _wheels:
		wheel_data.append({
			"index": wheel.index,
			"grounded": wheel.is_grounded,
			"angular_velocity": wheel.angular_velocity,
			"slip_ratio": wheel.slip_ratio,
			"slip_angle": wheel.slip_angle,
			"normal_load": wheel.normal_load,
			"suspension_compression": wheel.suspension_compression,
			"longitudinal_force": wheel.longitudinal_force,
			"lateral_force": wheel.lateral_force
		})
	return {
		"speed_mps": _vehicle_speed,
		"rpm": _engine.rpm,
		"gear": -1 if _transmission.reverse_selected else _transmission.gear_index + 1,
		"grounded_wheels": _grounded_count,
		"steering_angle": _steering_angle,
		"clutch_engagement": _clutch.engagement,
		"abs_active": _abs_active,
		"tcs_active": _tcs_active,
		"stability_enabled": config.stability_control_enabled,
		"wheels": wheel_data
	}
