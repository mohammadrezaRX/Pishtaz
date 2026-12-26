extends RefCounted
class_name VehicleTractionControl

func torque_scale(driven_slip: float, config: VehicleConfig) -> float:
	if not config.traction_control_enabled or driven_slip <= config.tcs_slip_threshold:
		return 1.0
	return clampf(1.0 - (driven_slip - config.tcs_slip_threshold) * 2.8, 0.18, 1.0)
