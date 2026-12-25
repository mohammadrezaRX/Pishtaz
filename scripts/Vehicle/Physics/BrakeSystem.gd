extends RefCounted
class_name VehicleBrakeSystem

func get_wheel_brake_torque(
	brake_input: float,
	handbrake_input: float,
	wheel_index: int,
	config: VehicleConfig
) -> float:
	var service_bias := config.front_brake_bias if wheel_index < 2 else 1.0 - config.front_brake_bias
	var service_torque := config.service_brake_torque * 2.0 * service_bias * clampf(brake_input, 0.0, 1.0)
	var parking_torque := 0.0
	if wheel_index >= 2:
		parking_torque = config.handbrake_torque * clampf(handbrake_input, 0.0, 1.0)
	return service_torque + parking_torque
