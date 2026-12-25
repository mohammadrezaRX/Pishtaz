extends RefCounted
class_name VehicleEngine

var rpm: float = 850.0
var output_torque: float = 0.0

func update(
	throttle: float,
	average_driven_wheel_angular_speed: float,
	config: VehicleConfig,
	delta: float
) -> void:
	var overall_ratio := config.final_drive * _current_gear_ratio
	var coupled_rpm := absf(average_driven_wheel_angular_speed) * overall_ratio * 60.0 / TAU
	var free_rev_rpm := config.idle_rpm + throttle * (config.redline_rpm - config.idle_rpm) * 0.34
	var clutch_speed := clampf(absf(average_driven_wheel_angular_speed) * config.wheel_radius / 5.0, 0.0, 1.0)
	var target_rpm := lerpf(free_rev_rpm, coupled_rpm, clutch_speed)
	target_rpm = clampf(target_rpm, config.idle_rpm, config.redline_rpm)
	rpm = move_toward(rpm, target_rpm, 5200.0 * delta)
	output_torque = evaluate_torque(throttle, rpm, config)

var _current_gear_ratio: float = 1.0

func set_gear_ratio(value: float) -> void:
	_current_gear_ratio = absf(value)

func evaluate_torque(throttle: float, engine_rpm: float, config: VehicleConfig) -> float:
	var normalized_rpm := clampf(
		(engine_rpm - config.idle_rpm) / maxf(config.redline_rpm - config.idle_rpm, 1.0),
		0.0,
		1.0
	)
	var curve_factor := 0.76 + 0.27 * sin(normalized_rpm * PI * 0.92)
	return config.peak_engine_torque * curve_factor * clampf(throttle, 0.0, 1.0)
