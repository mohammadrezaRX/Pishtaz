extends RefCounted
class_name VehicleStabilityControl

# ESC only intervenes when the chassis is rotating faster than the tyre/steering
# response requests. Understeer is left to the four tyre contact forces: applying
# an inside-rear brake there would add an artificial yaw-assist impulse.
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
	if absf(expected_yaw_rate) < config.esc_yaw_rate_threshold and absf(actual_yaw_rate) < config.esc_yaw_rate_threshold:
		return result
	# Handbrake slip is intentional; ESC must not fight the driver's rear-axle input.
	if handbrake_input >= config.esc_handbrake_override_threshold:
		return result

	var yaw_direction_error := (
		absf(expected_yaw_rate) >= config.esc_yaw_rate_threshold
		and absf(actual_yaw_rate) >= config.esc_yaw_rate_threshold
		and signf(actual_yaw_rate) != signf(expected_yaw_rate)
	)
	var yaw_overshoot := maxf(
		0.0,
		absf(actual_yaw_rate) - absf(expected_yaw_rate) - config.esc_yaw_rate_threshold
	)
	var slip_excess := maxf(0.0, absf(rear_slip_angle) - config.rear_slip_angle_threshold)
	var excessive_rear_slip := slip_excess > 0.0 and absf(actual_yaw_rate) > config.esc_yaw_rate_threshold
	if yaw_overshoot <= 0.0 and not yaw_direction_error and not excessive_rear_slip:
		return result

	# Brake the outside front wheel relative to the actual spin direction.
	var spin_direction := signf(actual_yaw_rate)
	if is_zero_approx(spin_direction):
		spin_direction = signf(expected_yaw_rate)
	if is_zero_approx(spin_direction):
		return result
	var wheel_index := 0 if spin_direction < 0.0 else 1
	var requested := (
		yaw_overshoot * config.esc_yaw_gain
		+ slip_excess * config.esc_yaw_gain * 0.20
	)
	if yaw_direction_error:
		requested += config.esc_yaw_rate_threshold * config.esc_yaw_gain * 0.35
	result[wheel_index] = clampf(requested, 0.0, config.esc_max_brake_torque)
	return result
