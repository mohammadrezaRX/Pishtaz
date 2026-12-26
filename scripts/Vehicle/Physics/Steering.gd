extends RefCounted
class_name VehicleSteering

func get_wheel_angles(input_value: float, speed: float, config: VehicleConfig) -> Array[float]:
	var speed_ratio := clampf(absf(speed) / maxf(config.steering_speed_reference, 1.0), 0.0, 1.0)
	var maximum := lerpf(config.max_steering_angle, config.high_speed_steering_angle, speed_ratio)
	var center_angle := clampf(input_value, -1.0, 1.0) * maximum
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	if absf(center_angle) < 0.0001:
		return result
	var radius := config.wheelbase / maxf(absf(tan(center_angle)), 0.0001)
	var half_track := config.track_width * 0.5
	var outer_angle := atan(config.wheelbase / maxf(radius + half_track, 0.1))
	var inner_angle := atan(config.wheelbase / maxf(radius - half_track, 0.1))
	var direction := signf(center_angle)
	if direction > 0.0:
		result[0] = outer_angle
		result[1] = inner_angle
	else:
		result[0] = -inner_angle
		result[1] = -outer_angle
	return result
