extends RefCounted
class_name VehicleBrakeSystem

# x = hydraulic service brake torque, y = rear parking-brake torque.
func get_wheel_brake_torques(brake_input: float, handbrake_input: float, wheel_index: int, config: VehicleConfig) -> Vector2:
	var bias := config.front_brake_bias if wheel_index < 2 else 1.0 - config.front_brake_bias
	var service := config.service_brake_torque * 2.0 * bias * clampf(brake_input, 0.0, 1.0)
	var parking := 0.0
	if wheel_index >= 2:
		parking = config.handbrake_torque * clampf(handbrake_input, 0.0, 1.0)
	return Vector2(service, parking)

func get_wheel_brake_torque(brake_input: float, handbrake_input: float, wheel_index: int, config: VehicleConfig) -> float:
	var split := get_wheel_brake_torques(brake_input, handbrake_input, wheel_index, config)
	return split.x + split.y
