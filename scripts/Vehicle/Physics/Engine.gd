extends RefCounted
class_name VehicleEngine

var rpm: float = 850.0
var output_torque: float = 0.0
var throttle_state: float = 0.0
var engine_braking_torque_nm: float = 0.0
var _current_gear_ratio: float = 1.0

func set_gear_ratio(value: float) -> void:
	_current_gear_ratio = absf(value)


func update(
	throttle: float,
	average_driven_wheel_angular_speed: float,
	clutch_engagement: float,
	config: VehicleConfig,
	delta: float,
	engine_rotation_sign: float = 1.0
) -> void:
	throttle_state = move_toward(throttle_state, clampf(throttle, 0.0, 1.0), config.throttle_response * delta)
	var rotation_sign := signf(engine_rotation_sign)
	if is_zero_approx(rotation_sign):
		rotation_sign = 1.0
	var coupling := clampf(clutch_engagement, 0.0, 1.0)
	var total_ratio := maxf(config.final_drive * _current_gear_ratio, 0.0)
	var coupled_rpm := absf(average_driven_wheel_angular_speed) * total_ratio * 60.0 / TAU
	var free_rev_rpm := config.idle_rpm + pow(throttle_state, 0.82) * (config.redline_rpm - config.idle_rpm)
	var target_rpm := lerpf(free_rev_rpm, coupled_rpm, coupling)
	# A mechanically connected engine is allowed below idle RPM. Clamping it to
	# idle disconnected the engine from road speed in tall gears at low speeds,
	# removing both lugging and engine-braking resistance on descents.
	if coupling < 0.75:
		target_rpm = clampf(target_rpm, config.idle_rpm, config.redline_rpm)
	else:
		target_rpm = clampf(target_rpm, 0.0, config.redline_rpm * 1.15)
	var inertia_scale := 0.28 / maxf(config.engine_inertia, 0.05)
	var rate := config.engine_rpm_rise_rate if target_rpm > rpm else config.engine_rpm_fall_rate
	rpm = move_toward(rpm, target_rpm, rate * inertia_scale * maxf(delta, 0.0))

	# Combustion remains available whenever the driver requests throttle.
	# The signed drivetrain ratio determines wheel direction; suppressing
	# combustion when the wheels momentarily roll against the selected gear
	# traps the car after a forward/reverse direction change.
	var combustion_torque := evaluate_torque(throttle_state, rpm, config)
	var closed_throttle_blend := 1.0 - smoothstep(0.02, 0.10, throttle_state)
	engine_braking_torque_nm = evaluate_engine_braking_torque(rpm, config) * closed_throttle_blend
	# Engine drag still opposes the crank rotation implied by wheel motion.
	output_torque = combustion_torque - engine_braking_torque_nm * rotation_sign
	# Idle-speed control may support a free-running/disconnected engine, but it
	# must not add positive drive torque through a fully connected gearbox.
	if coupling < 0.25 and rpm < config.idle_rpm + 100.0 and throttle_state < 0.08:
		output_torque = maxf(output_torque, config.idle_control_torque)
	if rpm >= config.redline_rpm * 0.995 and throttle_state > 0.05:
		output_torque = minf(output_torque, 0.0)


func evaluate_torque(throttle: float, engine_rpm: float, config: VehicleConfig) -> float:
	var curve := _sample_torque_curve(engine_rpm, config)
	return curve * pow(clampf(throttle, 0.0, 1.0), 0.92)


func evaluate_engine_braking_torque(engine_rpm: float, config: VehicleConfig) -> float:
	var rpms := config.engine_braking_curve_rpm
	var torques := config.engine_braking_curve_nm
	if rpms.size() >= 2 and rpms.size() == torques.size():
		return _sample_curve(engine_rpm, rpms, torques)
	if engine_rpm < config.idle_rpm:
		# Mean engine drag must tend to zero at zero crank speed. A finite,
		# constant torque at 0 RPM would act like a hidden motor and push the
		# vehicle even though the engine is stopped.
		var below_idle := clampf(engine_rpm / maxf(config.idle_rpm, 1.0), 0.0, 1.0)
		return config.engine_stall_resistance_torque * smoothstep(0.0, 1.0, below_idle)
	var normalized := clampf((engine_rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0), 0.0, 1.0)
	var idle_drag := config.engine_stall_resistance_torque * 0.30
	return lerpf(idle_drag, config.engine_braking_torque, pow(normalized, 0.75))


func _sample_torque_curve(engine_rpm: float, config: VehicleConfig) -> float:
	var rpms := config.engine_torque_curve_rpm
	var torques := config.engine_torque_curve_nm
	if rpms.size() >= 2 and rpms.size() == torques.size():
		return _sample_curve(engine_rpm, rpms, torques)
	var normalized := clampf((engine_rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0), 0.0, 1.0)
	var curve_factor := 0.78 + 0.24 * sin(normalized * PI * 0.78)
	if normalized > 0.62:
		curve_factor -= (normalized - 0.62) * 0.38
	return config.peak_engine_torque * clampf(curve_factor, 0.62, 1.04)


func _sample_curve(engine_rpm: float, rpms: PackedFloat32Array, values: PackedFloat32Array) -> float:
	if rpms.size() < 2 or rpms.size() != values.size():
		return 0.0
	if engine_rpm <= rpms[0]:
		return values[0]
	for i in range(1, rpms.size()):
		if engine_rpm <= rpms[i]:
			var span := maxf(rpms[i] - rpms[i - 1], 1.0)
			return lerpf(values[i - 1], values[i], (engine_rpm - rpms[i - 1]) / span)
	return values[values.size() - 1]
