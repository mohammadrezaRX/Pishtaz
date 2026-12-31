extends Node
class_name VehiclePhysics

signal gear_shifted(previous_gear: int, new_gear: int, automatic: bool)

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
var _tcs := VehicleTractionControl.new()
var _stability := VehicleStabilityControl.new()
var _steering := VehicleSteering.new()

var _steering_input := 0.0
var _throttle_input := 0.0
var _brake_input := 0.0
var _handbrake_input := 0.0
var _handbrake_state := 0.0
var _clutch_input := 0.0
var _reverse_input := false
var _steering_angle := 0.0
var _grounded_count := 0
var _abs_active := false
var _tcs_active := false
var _esc_active := false
var _esc_wheel_index := -1
var _vehicle_speed := 0.0
var _average_driven_wheel_angular_speed := 0.0
var _average_driven_wheel_signed_angular_speed := 0.0
var _gravity_along_forward := 0.0
var _drivetrain_output_torque := 0.0
var _aero_drag := 0.0
var _front_normal_load := 0.0
var _rear_normal_load := 0.0
var _left_normal_load := 0.0
var _right_normal_load := 0.0
var _longitudinal_acceleration := 0.0
var _lateral_acceleration := 0.0
var _previous_linear_velocity := Vector3.ZERO
var _gravity_vector := Vector3(0.0, -9.8, 0.0)
var _has_previous_velocity := false
var _idle_clutch_assist_active := false


static func should_apply_idle_clutch_assist(
	vehicle_speed: float,
	service_brake: float,
	handbrake: float,
	throttle: float,
	config: VehicleConfig,
	automatic: bool = false,
	neutral: bool = false,
	direction_change_pending: bool = false
) -> bool:
	return (
		not direction_change_pending
		and not automatic
		and not neutral
		and absf(vehicle_speed) < config.clutch_idle_hold_speed
		and (service_brake > 0.08 or handbrake > 0.08)
		and throttle < config.clutch_idle_hold_throttle
	)


static func average_driven_wheel_speeds(
	wheel_states: Array,
	driven_wheel_indices: Array[int]
) -> Vector2:
	# An open differential couples the engine to the mean signed axle speed,
	# not the mean of the wheels' absolute speeds. Airborne wheels still count.
	var signed_sum := 0.0
	var count := 0
	for index in driven_wheel_indices:
		if index < 0 or index >= wheel_states.size():
			continue
		var wheel := wheel_states[index] as VehicleWheelState
		if wheel == null:
			continue
		signed_sum += wheel.angular_velocity
		count += 1
	if count == 0:
		return Vector2.ZERO
	var signed_average := signed_sum / float(count)
	return Vector2(absf(signed_average), signed_average)


static func apply_wheel_brake_torque(
	next_angular_speed: float,
	brake_torque: float,
	wheel_inertia: float,
	delta: float,
	road_speed: float,
	previous_angular_speed: float
) -> float:
	if brake_torque <= 0.0 or delta <= 0.0:
		return next_angular_speed
	var brake_direction := signf(next_angular_speed)
	if is_zero_approx(brake_direction):
		brake_direction = signf(road_speed)
	if is_zero_approx(brake_direction):
		brake_direction = signf(previous_angular_speed)
	if is_zero_approx(brake_direction):
		return 0.0
	var brake_delta := brake_torque / maxf(wheel_inertia, 0.1) * delta
	if absf(next_angular_speed) <= brake_delta:
		return 0.0
	return next_angular_speed - brake_direction * brake_delta


func configure(owner: RigidBody3D, vehicle_config: VehicleConfig) -> void:
	chassis = owner
	config = vehicle_config
	_transmission.neutral_selected = not config.automatic_transmission
	var gravity_direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	_gravity_vector = gravity_direction.normalized() * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_wheels.clear()
	for i in range(4):
		var wheel := VehicleWheelState.new()
		wheel.index = i
		wheel.suspension_length = config.suspension_rest_length
		_wheels.append(wheel)
	_previous_linear_velocity = chassis.linear_velocity
	_has_previous_velocity = false

func set_inputs(
	steering: float,
	throttle: float,
	brake: float,
	handbrake: float = 0.0,
	reverse: bool = false,
	clutch: float = 0.0
) -> void:
	_steering_input = clampf(steering, -1.0, 1.0)
	_throttle_input = clampf(throttle, 0.0, 1.0)
	_brake_input = clampf(brake, 0.0, 1.0)
	_handbrake_input = clampf(handbrake, 0.0, 1.0)
	_clutch_input = clampf(clutch, 0.0, 1.0)
	_reverse_input = reverse

var _last_simulation_usec := 0

func _physics_process(delta: float) -> void:
	if not is_instance_valid(chassis) or config == null or _wheels.size() != 4 or delta <= 0.0:
		return
	var started_usec := Time.get_ticks_usec()
	_simulate_vehicle(delta)
	_last_simulation_usec = Time.get_ticks_usec() - started_usec


func get_performance_data() -> Dictionary:
	return {
		"vehicle_physics_ms": float(_last_simulation_usec) / 1000.0
	}

func _simulate_vehicle(delta: float) -> void:
	var basis := chassis.global_transform.basis.orthonormalized()
	var forward := -basis.z.normalized()
	var up := basis.y.normalized()
	var right := forward.cross(up).normalized()
	var forward_speed := chassis.linear_velocity.dot(forward)
	_gravity_along_forward = _gravity_vector.dot(forward)
	_vehicle_speed = chassis.linear_velocity.slide(up).length()
	_grounded_count = 0
	_abs_active = false
	_tcs_active = false
	_esc_active = false
	_esc_wheel_index = -1

	# Four independent spring/damper probes; anti-roll forces act on each axle.
	for wheel in _wheels:
		var was_grounded := wheel.is_grounded
		_suspension.update_wheel(chassis, config, wheel, delta)
		wheel.just_landed = wheel.is_grounded and not was_grounded
		if wheel.is_grounded:
			_grounded_count += 1
	_apply_anti_roll_bars(up)
	_update_chassis_acceleration(delta, forward, right)
	_update_axle_load_telemetry()

	# Drivetrain layout is selected per vehicle resource (FWD, RWD or AWD).
	var driven := _differential.get_driven_wheel_indices(config)
	var driveline_wheel_speeds := average_driven_wheel_speeds(_wheels, driven)
	var average_omega := driveline_wheel_speeds.x
	var average_signed_omega := driveline_wheel_speeds.y
	_average_driven_wheel_angular_speed = average_omega
	_average_driven_wheel_signed_angular_speed = average_signed_omega

	# Only use the standstill anti-stall assist while the driver is actually
	# holding a brake. The old speed-only test opened the clutch below 5.4 km/h
	# even while coasting downhill, disconnecting engine braking in tall gears.
	var shift_sequence_before := _transmission.shift_sequence
	_transmission.select_reverse(_reverse_input, forward_speed, _clutch.engagement, config)
	_emit_transmission_shift_if_changed(shift_sequence_before)
	var direction_change_pending := _transmission.direction_change_pending
	var effective_throttle := 0.0 if direction_change_pending else _throttle_input
	_idle_clutch_assist_active = should_apply_idle_clutch_assist(
		forward_speed,
		_brake_input,
		_handbrake_input,
		effective_throttle,
		config,
		config.automatic_transmission,
		_transmission.neutral_selected,
		direction_change_pending
	)
	# Open the clutch during a direction change so engine torque cannot fight the brakes.
	var clutch_driver_pedal := 0.0 if direction_change_pending or _idle_clutch_assist_active else (1.0 - _clutch_input)
	_clutch.update(forward_speed, config, delta, clutch_driver_pedal, effective_throttle)
	shift_sequence_before = _transmission.shift_sequence
	_transmission.update(_engine.rpm, delta, config, effective_throttle)
	_emit_transmission_shift_if_changed(shift_sequence_before)
	var gear_ratio := _transmission.get_ratio(config)
	_engine.set_gear_ratio(gear_ratio)
	var engine_clutch_engagement := 0.0 if _transmission.neutral_selected else _clutch.engagement
	# Reverse gear changes wheel direction, not crankshaft rotation.
	# Treat the engine as rotating forward in reverse even while the wheels
	# are still settling from a previous forward roll; otherwise combustion
	# torque is suppressed and the car can only creep backward on engine drag.
	var engine_rotation_sign := 1.0 if gear_ratio < 0.0 else signf(average_signed_omega * gear_ratio)
	if is_zero_approx(engine_rotation_sign):
		engine_rotation_sign = 1.0
	_engine.update(effective_throttle, average_omega, engine_clutch_engagement, config, delta, engine_rotation_sign)
	var clutch_torque := _clutch.transmit_torque(_engine.output_torque, config)
	var total_torque := 0.0
	if not direction_change_pending:
		total_torque = clutch_torque * gear_ratio * config.final_drive * config.drivetrain_efficiency * _transmission.get_torque_scale(config)
	_drivetrain_output_torque = total_torque
	var axle_torques := _differential.distribute_torque(total_torque, config)

	# Speed-sensitive steering and Ackermann angles are computed from the same
	# smoothed steering command used by stability control.
	var max_steer := _steering.get_max_steering_angle(forward_speed, config)
	_steering_angle = move_toward(_steering_angle, _steering_input * max_steer, config.steering_response * delta)
	# If speed rises while the driver is holding steering, clamp the existing
	# angle immediately so the car does not retain an unsafe low-speed lock.
	_steering_angle = clampf(_steering_angle, -max_steer, max_steer)
	var smoothed_input := _steering_angle / maxf(max_steer, 0.001)
	var steering_angles := _steering.get_wheel_angles(smoothed_input, forward_speed, config)

	# ESC applies selective wheel braking rather than an artificial yaw torque.
	var rear_slip_angle := (_wheels[2].filtered_slip_angle + _wheels[3].filtered_slip_angle) * 0.5
	var expected_yaw_rate := -forward_speed * tan(_steering_angle) / maxf(config.wheelbase, 0.1)
	var actual_yaw_rate := chassis.angular_velocity.dot(up)
	var esc_brakes := _stability.get_selective_brake_torques(
		expected_yaw_rate,
		actual_yaw_rate,
		rear_slip_angle,
		_handbrake_state,
		config,
		_grounded_count
	)
	for i in range(4):
		if esc_brakes[i] > 0.0 and _wheels[i].is_grounded:
			_esc_active = true
			_esc_wheel_index = i
			_wheels[i].esc_active = true
	_handbrake_state = move_toward(
		_handbrake_state,
		_handbrake_input,
		(config.handbrake_apply_rate if _handbrake_input > _handbrake_state else config.handbrake_release_rate) * delta
	)

	var direction_service_brake := 1.0 if direction_change_pending else 0.0
	var effective_service_brake := maxf(_brake_input, direction_service_brake)
	for wheel in _wheels:
		wheel.drive_torque = axle_torques[wheel.index]
		wheel.abs_active = false
		wheel.tcs_active = false
		wheel.esc_active = esc_brakes[wheel.index] > 0.0
		wheel.esc_brake_torque = esc_brakes[wheel.index]
		var brake_split := _brakes.get_wheel_brake_torques(
			effective_service_brake, _handbrake_state, wheel.index, config
		)
		var requested_service_brake := brake_split.x + esc_brakes[wheel.index]
		var requested_handbrake := brake_split.y

		if not wheel.is_grounded:
			wheel.slip_ratio = 0.0
			wheel.slip_angle = 0.0
			wheel.filtered_slip_ratio = move_toward(wheel.filtered_slip_ratio, 0.0, delta * 4.0)
			wheel.filtered_slip_angle = move_toward(wheel.filtered_slip_angle, 0.0, delta * 4.0)
			wheel.brake_slip = 0.0
			wheel.longitudinal_force = 0.0
			wheel.lateral_force = 0.0
			wheel.steer_angle = (steering_angles[wheel.index] if wheel.index < 2 else 0.0) + wheel.toe_angle
			wheel.service_brake_torque = requested_service_brake
			wheel.handbrake_torque = requested_handbrake
			wheel.brake_torque = requested_service_brake + requested_handbrake
			_integrate_wheel_rotation(wheel, wheel.drive_torque, wheel.brake_torque, 0.0, 0.0, delta)
			continue

		wheel.steer_angle = (steering_angles[wheel.index] if wheel.index < 2 else 0.0) + wheel.toe_angle
		var wheel_forward := (-basis.z).rotated(up, -wheel.steer_angle).normalized()
		var normal := wheel.contact_normal.normalized()
		wheel_forward = (wheel_forward - normal * wheel_forward.dot(normal)).normalized()
		if wheel_forward.length_squared() < 0.001:
			wheel_forward = forward
		var wheel_right := wheel_forward.cross(normal).normalized()
		# Camber rotates the tire lateral force axis while keeping it on the road plane.
		wheel_right = wheel_right.rotated(wheel_forward, wheel.camber_angle)
		wheel_right = (wheel_right - normal * wheel_right.dot(normal)).normalized()
		if wheel_right.length_squared() < 0.001:
			wheel_right = wheel_forward.cross(normal).normalized()
		var local_contact := chassis.to_local(wheel.contact_position)
		var point_velocity := chassis.get_velocity_at_local_position(local_contact)
		var vx := point_velocity.dot(wheel_forward)
		var vy := point_velocity.dot(wheel_right)
		wheel.longitudinal_speed = vx
		wheel.lateral_speed = vy

		# Re-contact starts at road speed; no artificial locked-wheel impulse.
		if wheel.just_landed:
			wheel.angular_velocity = vx / maxf(config.wheel_radius, 0.01)
			wheel.filtered_slip_ratio = 0.0
			wheel.filtered_slip_angle = 0.0
			wheel.just_landed = false

		var wheel_surface_speed := wheel.angular_velocity * config.wheel_radius
		var slip_denominator := maxf(maxf(absf(vx), absf(wheel_surface_speed)), config.tire_slip_reference_speed)
		wheel.slip_ratio = clampf((wheel_surface_speed - vx) / slip_denominator, -3.0, 3.0)
		# The tyre's lateral axis reverses when the wheel is rolling backwards.
		# Without this sign correction, reverse motion produces a self-reinforcing
		# lateral force instead of a force opposing the contact-patch slip.
		var rolling_direction := signf(vx)
		if absf(vx) < 0.15:
			rolling_direction = signf(wheel.angular_velocity)
		if is_zero_approx(rolling_direction):
			rolling_direction = 1.0
		wheel.slip_angle = clampf(
			atan2(vy * rolling_direction, maxf(absf(vx), config.tire_slip_reference_speed)),
			-1.2,
			1.2
		)

		# Tyre carcass relaxation distance prevents instantaneous peak-force jumps.
		var relaxation_speed := maxf(absf(vx), config.tire_slip_reference_speed)
		var relaxation_factor := 1.0 - exp(-relaxation_speed * delta / maxf(config.tire_relaxation_length, 0.05))
		wheel.filtered_slip_ratio = lerpf(wheel.filtered_slip_ratio, wheel.slip_ratio, relaxation_factor)
		wheel.filtered_slip_angle = lerpf(wheel.filtered_slip_angle, wheel.slip_angle, relaxation_factor)
		wheel.brake_slip = clampf(
			(absf(vx) - absf(wheel_surface_speed)) / maxf(absf(vx), config.tire_slip_reference_speed),
			0.0,
			1.0
		)

		var applied_drive := wheel.drive_torque
		if _throttle_input > 0.02 and absf(applied_drive) > 1.0:
			var driven_slip := wheel.slip_ratio * signf(applied_drive)
			var tcs_scale := _tcs.torque_scale(driven_slip, config)
			wheel.tcs_active = tcs_scale < 0.995
			applied_drive *= tcs_scale
		_tcs_active = _tcs_active or wheel.tcs_active

		var abs_scale := _abs.brake_scale(wheel.brake_slip, config)
		wheel.abs_active = abs_scale < 0.995 and requested_service_brake > 0.0
		_abs_active = _abs_active or wheel.abs_active
		wheel.service_brake_torque = requested_service_brake * abs_scale
		var handbrake_abs_scale := abs_scale if config.abs_handbrake_enabled else 1.0
		wheel.handbrake_torque = requested_handbrake * handbrake_abs_scale
		wheel.brake_torque = wheel.service_brake_torque + wheel.handbrake_torque

		var tire_force := _tyres.calculate_forces(
			wheel.filtered_slip_ratio,
			wheel.filtered_slip_angle,
			wheel.normal_load,
			config,
			wheel.surface_friction_scale
		)
		# At very low road speed the steady-state slip-angle model is not fully
		# conditioned. Fade its lateral response smoothly through the calibrated
		# crawl-speed range, while retaining the same contact-patch force path.
		var low_speed_lateral_blend := smoothstep(
			0.0,
			maxf(config.tire_low_speed_lateral_transition_speed, 0.1),
			absf(vx)
		)
		var net_lateral_force := tire_force.y * rolling_direction * low_speed_lateral_blend
		# Model tyre rolling resistance as a resisting wheel torque. Applying a
		# separate chassis force as well creates a false positive tyre reaction
		# that can spin the wheel back up and partially cancel the intended drag.
		var rolling_resistance_torque := 0.0
		if wheel.is_grounded and absf(vx) > 0.05:
			rolling_resistance_torque = config.rolling_resistance * wheel.normal_load * config.wheel_radius
		var net_longitudinal_force := tire_force.x
		wheel.longitudinal_force = net_longitudinal_force
		wheel.lateral_force = net_lateral_force
		var force := wheel_forward * net_longitudinal_force + wheel_right * net_lateral_force
		chassis.apply_force(force, wheel.contact_position - chassis.global_position)
		_integrate_wheel_rotation(
			wheel,
			applied_drive,
			wheel.brake_torque,
			net_longitudinal_force * config.wheel_radius,
			rolling_resistance_torque,
			delta,
			vx
		)

	_apply_aerodynamics(up)

func _update_chassis_acceleration(delta: float, forward: Vector3, right: Vector3) -> void:
	if not _has_previous_velocity:
		_previous_linear_velocity = chassis.linear_velocity
		_has_previous_velocity = true
		_longitudinal_acceleration = 0.0
		_lateral_acceleration = 0.0
		return

	var world_acceleration := (
		chassis.linear_velocity - _previous_linear_velocity
	) / maxf(delta, 0.0001)
	# Remove gravity before resolving chassis acceleration in its local road plane.
	var tire_plane_acceleration := world_acceleration - _gravity_vector
	_longitudinal_acceleration = clampf(
		tire_plane_acceleration.dot(forward), -18.0, 18.0
	)
	_lateral_acceleration = clampf(
		tire_plane_acceleration.dot(right), -15.0, 15.0
	)
	_previous_linear_velocity = chassis.linear_velocity


func _update_axle_load_telemetry() -> void:
	_front_normal_load = 0.0
	_rear_normal_load = 0.0
	_left_normal_load = 0.0
	_right_normal_load = 0.0
	for wheel in _wheels:
		if not wheel.is_grounded:
			continue
		if wheel.index < 2:
			_front_normal_load += wheel.normal_load
		else:
			_rear_normal_load += wheel.normal_load
		if wheel.index == 0 or wheel.index == 2:
			_left_normal_load += wheel.normal_load
		else:
			_right_normal_load += wheel.normal_load


func _apply_anti_roll_bars(up: Vector3) -> void:
	_apply_anti_roll_axle(0, 1, config.anti_roll_front, up)
	_apply_anti_roll_axle(2, 3, config.anti_roll_rear, up)

func _apply_anti_roll_axle(left_index: int, right_index: int, stiffness: float, up: Vector3) -> void:
	var left := _wheels[left_index]
	var right := _wheels[right_index]
	if not left.is_grounded or not right.is_grounded:
		return
	var force := (left.suspension_compression - right.suspension_compression) * stiffness
	# Positive force means the left spring is more compressed. The bar adds
	# support to the loaded outside wheel and unloads the inside wheel.
	force = clampf(force, -left.normal_load * 0.5, right.normal_load * 0.5)
	if absf(force) < 0.1:
		return
	chassis.apply_force(up * force, left.contact_position - chassis.global_position)
	chassis.apply_force(-up * force, right.contact_position - chassis.global_position)
	left.normal_load = maxf(0.0, left.normal_load + force)
	right.normal_load = maxf(0.0, right.normal_load - force)

func _integrate_wheel_rotation(wheel: VehicleWheelState, drive_torque: float, brake_torque: float, tire_reaction: float, rolling_torque: float, delta: float, road_speed: float = 0.0) -> void:
	var inertia := maxf(config.wheel_inertia, 0.1)
	var free_torque := drive_torque - tire_reaction
	if wheel.is_grounded:
		var rolling_direction := signf(wheel.angular_velocity) if absf(wheel.angular_velocity) > 0.2 else signf(road_speed)
		free_torque -= rolling_torque * rolling_direction
	var next_omega := wheel.angular_velocity + free_torque / inertia * delta
	next_omega = apply_wheel_brake_torque(
		next_omega,
		brake_torque,
		inertia,
		delta,
		road_speed,
		wheel.angular_velocity
	)
	wheel.angular_velocity = clampf(next_omega, -240.0, 240.0)
	wheel.spin_angle = wrapf(wheel.spin_angle + wheel.angular_velocity * delta, -PI, PI)

func _apply_aerodynamics(up: Vector3) -> void:
	var velocity := chassis.linear_velocity
	var speed_sq := velocity.length_squared()
	_aero_drag = 0.0
	if speed_sq < 0.01:
		return
	var pressure := 0.5 * config.air_density * speed_sq
	_aero_drag = pressure * config.drag_coefficient * config.frontal_area
	chassis.apply_central_force(-velocity.normalized() * _aero_drag)
	var downforce := pressure * config.frontal_area * config.downforce_coefficient
	if downforce > 0.0:
		chassis.apply_central_force(-up * downforce)

func _emit_transmission_shift_if_changed(previous_sequence: int) -> void:
	if _transmission.shift_sequence == previous_sequence:
		return
	gear_shifted.emit(
		_transmission.last_shift_from,
		_transmission.last_shift_to,
		_transmission.last_shift_was_automatic
	)


func shift_up() -> bool:
	var previous_sequence := _transmission.shift_sequence
	var shifted := _transmission.shift_up(config, _clutch.engagement, _average_driven_wheel_angular_speed)
	_emit_transmission_shift_if_changed(previous_sequence)
	return shifted


func shift_down() -> bool:
	var previous_sequence := _transmission.shift_sequence
	var shifted := _transmission.shift_down(config, _clutch.engagement, _average_driven_wheel_angular_speed)
	_emit_transmission_shift_if_changed(previous_sequence)
	return shifted

func get_wheel_visual_values(index: int) -> Vector3:
	if index < 0 or index >= _wheels.size():
		return Vector3(config.suspension_rest_length if config != null else 0.0, 0.0, 0.0)
	var wheel := _wheels[index]
	return Vector3(wheel.suspension_length, wheel.steer_angle, wheel.spin_angle)


func get_wheel_visual_geometry(index: int) -> Vector2:
	if index < 0 or index >= _wheels.size():
		return Vector2.ZERO
	var wheel := _wheels[index]
	return Vector2(wheel.camber_angle, wheel.lateral_offset)


func get_drivetrain_audio_state() -> Dictionary:
	var gear_ratio := _transmission.get_ratio(config)
	var current_rpm := _engine.rpm
	var redline_speed := config.get_speed_kmh_for_ratio(gear_ratio, config.redline_rpm)
	var shift_progress := 1.0
	if _transmission.shift_remaining > 0.0:
		shift_progress = clampf(
			1.0 - _transmission.shift_remaining / maxf(config.gear_shift_duration, 0.01),
			0.0,
			1.0
		)
	return {
		"engine_rpm": current_rpm,
		"engine_rpm_normalized": clampf((current_rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0), 0.0, 1.0),
		"engine_torque_nm": _engine.output_torque,
		"engine_braking_torque_nm": _engine.engine_braking_torque_nm,
		"engine_load": clampf(absf(_engine.output_torque) / maxf(config.peak_engine_torque, 1.0), 0.0, 1.0),
		"throttle": _engine.throttle_state,
		"gear": _transmission.get_display_gear(),
		"gear_ratio": gear_ratio,
		"gear_speed_at_current_rpm_kmh": config.get_speed_kmh_for_ratio(gear_ratio, current_rpm),
		"gear_redline_speed_kmh": redline_speed,
		"clutch_engagement": _clutch.engagement,
		"automatic": config.automatic_transmission,
		"neutral": _transmission.neutral_selected,
		"reverse": _transmission.reverse_selected,
		"shift_active": _transmission.shift_remaining > 0.0,
		"shift_progress": shift_progress,
		"shift_sequence": _transmission.shift_sequence,
		"shift_from": _transmission.last_shift_from,
		"shift_to": _transmission.last_shift_to,
		"shift_was_automatic": _transmission.last_shift_was_automatic,
		"vehicle_speed_kmh": _vehicle_speed * 3.6,
		"grade_acceleration_mps2": _gravity_along_forward,
		"grade_force_n": config.mass * _gravity_along_forward,
		"drivetrain_output_torque_nm": _drivetrain_output_torque,
		"engine_braking_wheel_force_n": _engine.engine_braking_torque_nm * _clutch.engagement * absf(_transmission.get_ratio(config)) * config.final_drive * config.drivetrain_efficiency * _transmission.get_torque_scale(config) / maxf(config.wheel_radius, 0.01),
		"idle_clutch_assist": _idle_clutch_assist_active
	}


func get_debug_data() -> Dictionary:
	var wheel_data: Array[Dictionary] = []
	for wheel in _wheels:
		wheel_data.append({
			"index": wheel.index,
			"grounded": wheel.is_grounded,
			"angular_velocity": wheel.angular_velocity,
			"spin_angle": wheel.spin_angle,
			"slip_ratio": wheel.slip_ratio,
			"slip_angle": wheel.slip_angle,
			"filtered_slip_ratio": wheel.filtered_slip_ratio,
			"filtered_slip_angle": wheel.filtered_slip_angle,
			"brake_slip": wheel.brake_slip,
			"normal_load": wheel.normal_load,
			"suspension_length": wheel.suspension_length,
			"suspension_compression": wheel.suspension_compression,
			"steer_angle": wheel.steer_angle,
			"camber_angle": wheel.camber_angle,
			"toe_angle": wheel.toe_angle,
			"lateral_offset": wheel.lateral_offset,
			"longitudinal_force": wheel.longitudinal_force,
			"lateral_force": wheel.lateral_force,
			"longitudinal_speed": wheel.longitudinal_speed,
			"lateral_speed": wheel.lateral_speed,
			"drive_torque": wheel.drive_torque,
			"brake_torque": wheel.brake_torque,
			"service_brake_torque": wheel.service_brake_torque,
			"handbrake_torque": wheel.handbrake_torque,
			"esc_brake_torque": wheel.esc_brake_torque,
			"abs_active": wheel.abs_active,
			"tcs_active": wheel.tcs_active,
			"esc_active": wheel.esc_active,
			"surface_friction": wheel.surface_friction_scale
		})
	return {
		"vehicle_id": config.vehicle_id,
		"drive_type": config.drive_type,
		"speed_mps": _vehicle_speed,
		"rpm": _engine.rpm,
		"engine_torque": _engine.output_torque,
		"engine_braking_torque_nm": _engine.engine_braking_torque_nm,
		"drivetrain_output_torque_nm": _drivetrain_output_torque,
		"engine_braking_wheel_force_n": _engine.engine_braking_torque_nm * _clutch.engagement * absf(_transmission.get_ratio(config)) * config.final_drive * config.drivetrain_efficiency * _transmission.get_torque_scale(config) / maxf(config.wheel_radius, 0.01),
		"grade_acceleration_mps2": _gravity_along_forward,
		"grade_force_n": config.mass * _gravity_along_forward,
		"throttle": _engine.throttle_state,
		"engine_load": clampf(absf(_engine.output_torque) / maxf(config.peak_engine_torque, 1.0), 0.0, 1.0),
		"gear": _transmission.get_display_gear(),
		"gear_ratio": _transmission.get_ratio(config),
		"gear_speed_kmh": config.get_speed_kmh_for_ratio(_transmission.get_ratio(config), _engine.rpm),
		"gear_redline_speed_kmh": config.get_speed_kmh_for_ratio(_transmission.get_ratio(config), config.redline_rpm),
		"automatic_transmission": config.automatic_transmission,
		"neutral_selected": _transmission.neutral_selected,
		"shift_sequence": _transmission.shift_sequence,
		"direction_change_pending": _transmission.direction_change_pending,
		"signed_speed_mps": chassis.linear_velocity.dot(-chassis.global_transform.basis.z.normalized()),
		"shift_remaining": _transmission.shift_remaining,
		"grounded_wheels": _grounded_count,
		"steering_angle": _steering_angle,
		"idle_clutch_assist": _idle_clutch_assist_active,
		"yaw_rate": chassis.angular_velocity.dot(chassis.global_transform.basis.y.normalized()),
		"clutch_engagement": _clutch.engagement,
		"handbrake_state": _handbrake_state,
		"front_normal_load": _front_normal_load,
		"rear_normal_load": _rear_normal_load,
		"left_normal_load": _left_normal_load,
		"right_normal_load": _right_normal_load,
		"longitudinal_acceleration": _longitudinal_acceleration,
		"lateral_acceleration": _lateral_acceleration,
		"abs_active": _abs_active,
		"tcs_active": _tcs_active,
		"esc_active": _esc_active,
		"esc_wheel_index": _esc_wheel_index,
		"stability_enabled": config.stability_control_enabled,
		"aerodynamic_drag": _aero_drag,
		"wheels": wheel_data
	}
