extends RefCounted
class_name VehicleStabilityControl

func get_yaw_correction_torque(chassis: RigidBody3D, steering_angle: float, forward_speed: float, config: VehicleConfig, grounded_wheels: int) -> Vector3:
	if not config.stability_control_enabled or grounded_wheels < 2 or absf(forward_speed) < 4.0:
		return Vector3.ZERO
	var up := chassis.global_transform.basis.y.normalized()
	var expected := -forward_speed * tan(steering_angle) / maxf(config.wheelbase, 0.1)
	var actual := chassis.angular_velocity.dot(up)
	var correction := clampf((expected - actual) * config.stability_yaw_gain, -2200.0, 2200.0)
	return up * correction
