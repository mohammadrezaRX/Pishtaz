extends RefCounted
class_name VehicleStabilityControl

func get_yaw_correction_torque(
	chassis: RigidBody3D,
	steering_angle: float,
	forward_speed: float,
	config: VehicleConfig,
	grounded_wheels: int
) -> Vector3:
	if not config.stability_control_enabled or grounded_wheels < 2 or absf(forward_speed) < 4.0:
		return Vector3.ZERO

	var expected_yaw_rate := -forward_speed * tan(steering_angle) / maxf(config.wheelbase, 0.1)
	var actual_yaw_rate := chassis.angular_velocity.dot(Vector3.UP)
	var yaw_error := expected_yaw_rate - actual_yaw_rate
	var correction := clampf(yaw_error * config.stability_yaw_gain, -2200.0, 2200.0)
	return Vector3.UP * correction
