extends RefCounted
class_name VehicleEngine

var rpm: float = 850.0
var output_torque: float = 0.0
var throttle_state: float = 0.0
var _current_gear_ratio: float = 1.0

func set_gear_ratio(value: float) -> void:
	_current_gear_ratio = absf(value)

func update(throttle: float, average_driven_wheel_angular_speed: float, clutch_engagement: float, config: VehicleConfig, delta: float) -> void:
	throttle_state = move_toward(throttle_state, clampf(throttle, 0.0, 1.0), config.throttle_response * delta)
	var coupled_rpm := absf(average_driven_wheel_angular_speed) * maxf(config.final_drive * _current_gear_ratio, 0.01) * 60.0 / TAU
	var free_rev_rpm := config.idle_rpm + pow(throttle_state, 0.82) * (config.redline_rpm - config.idle_rpm)
	var target_rpm := lerpf(free_rev_rpm, clampf(coupled_rpm, config.idle_rpm, config.redline_rpm), clampf(clutch_engagement, 0.0, 1.0))
	target_rpm = clampf(target_rpm, config.idle_rpm, config.redline_rpm)
	var inertia_scale := 0.28 / maxf(config.engine_inertia, 0.05)
	var rate := config.engine_rpm_rise_rate if target_rpm > rpm else config.engine_rpm_fall_rate
	rpm = move_toward(rpm, target_rpm, rate * inertia_scale * delta)
	output_torque = evaluate_torque(throttle_state, rpm, config)
	if rpm < config.idle_rpm + 100.0 and throttle_state < 0.08:
		output_torque = maxf(output_torque, config.idle_control_torque)
	if throttle_state < 0.02:
		var rpm_fraction := clampf((rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0), 0.0, 1.0)
		output_torque -= config.engine_braking_torque * rpm_fraction
	if rpm >= config.redline_rpm * 0.995 and throttle_state > 0.05:
		output_torque = minf(output_torque, 0.0)

func evaluate_torque(throttle: float, engine_rpm: float, config: VehicleConfig) -> float:
	var curve := _sample_torque_curve(engine_rpm, config)
	return curve * pow(clampf(throttle, 0.0, 1.0), 0.92)

func _sample_torque_curve(engine_rpm: float, config: VehicleConfig) -> float:
	var rpms := config.engine_torque_curve_rpm
	var torques := config.engine_torque_curve_nm
	if rpms.size() >= 2 and rpms.size() == torques.size():
		if engine_rpm <= rpms[0]:
			return torques[0]
		for i in range(1, rpms.size()):
			if engine_rpm <= rpms[i]:
				var span := maxf(rpms[i] - rpms[i - 1], 1.0)
				return lerpf(torques[i - 1], torques[i], (engine_rpm - rpms[i - 1]) / span)
		return torques[torques.size() - 1]
	var normalized := clampf((engine_rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0), 0.0, 1.0)
	var curve_factor := 0.78 + 0.24 * sin(normalized * PI * 0.78)
	if normalized > 0.62:
		curve_factor -= (normalized - 0.62) * 0.38
	return config.peak_engine_torque * clampf(curve_factor, 0.62, 1.04)
