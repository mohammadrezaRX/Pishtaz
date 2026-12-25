extends RefCounted
class_name VehicleSteering

func get_wheel_angles(input_value: float, speed: float, config: VehicleConfig) -> Array[float]:
	var speed_ratio := clampf(absf(speed) / 42.0, 0.0, 1.0)
	var max_angle := lerpf(config.max_steering_angle, config.high_speed_steering_angle, speed_ratio)
	var steering_angle := clampf(input_value, -1.0, 1.0) * max_angle
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	if absf(steering_angle) < 0.0001:
		return result

	var radius := config.wheelbase / maxf(absf(tan(steering_angle)), 0.0001)
	var half_track := config.track_width * 0.5
	var outer_angle := atan(config.wheelbase / (radius + half_track))
	var inner_angle := atan(config.wheelbase / maxf(radius - half_track, 0.1))
	var direction := signf(steering_angle)
	if steering_angle > 0.0:
		result[0] = direction * outer_angle
		result[1] = direction * inner_angle
	else:
		result[0] = direction * inner_angle
		result[1] = direction * outer_angle
	return result
