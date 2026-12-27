extends RefCounted
class_name VehicleStabilityControl

# Selective braking creates a correcting yaw moment through tyre forces.
# Positive steering in this project corresponds to a negative yaw rate (right turn).
func get_selective_brake_torques(
	expected_yaw_rate: float,
	actual_yaw_rate: float,
	rear_slip_angle: float,
	handbrake_input: float,
	config: VehicleConfig,
	grounded_wheels: int
) -> Array[float]:
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	if not config.stability_control_enabled or not config.rear_slip_control_enabled or grounded_wheels < 3:
		return result
	# Do not disable yaw correction just because requested yaw is small: a low-speed
	# spin can still produce excessive actual yaw while expected yaw is near zero.
	if absf(expected_yaw_rate) < config.esc_yaw_rate_threshold and absf(actual_yaw_rate) < config.esc_yaw_rate_threshold:
		return result
	# Handbrake slip is intentional; ESC must not fight the driver's rear-axle input.
	if handbrake_input >= config.esc_handbrake_override_threshold:
		return result

	var yaw_error := expected_yaw_rate - actual_yaw_rate
	var oversteer := (
		absf(actual_yaw_rate) > absf(expected_yaw_rate) + config.esc_yaw_rate_threshold
		or (
			absf(rear_slip_angle) > config.rear_slip_angle_threshold
			and signf(actual_yaw_rate) == signf(expected_yaw_rate)
		)
	)
	var understeer := (
		signf(actual_yaw_rate) == signf(expected_yaw_rate)
		and absf(actual_yaw_rate) + config.esc_yaw_rate_threshold < absf(expected_yaw_rate)
	)
	var wheel_index := -1
	if oversteer:
		# Brake the outside front wheel relative to the actual spin direction.
		var spin_direction := signf(actual_yaw_rate)
		if spin_direction == 0.0:
			spin_direction = signf(expected_yaw_rate)
		wheel_index = 0 if spin_direction < 0.0 else 1
	elif understeer:
		# Brake the inside rear wheel to help the car rotate into the requested turn.
		wheel_index = 3 if expected_yaw_rate < 0.0 else 2
	if wheel_index >= 0:
		var slip_excess := maxf(0.0, absf(rear_slip_angle) - config.rear_slip_angle_threshold)
		var requested := absf(yaw_error) * config.esc_yaw_gain + slip_excess * config.esc_yaw_gain * 0.35
		result[wheel_index] = clampf(requested, 0.0, config.esc_max_brake_torque)
	return result
