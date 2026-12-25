extends RefCounted
class_name VehicleTractionControl

func torque_scale(slip_ratio: float, enabled: bool) -> float:
	if not enabled or slip_ratio <= 0.22:
		return 1.0
	return clampf(1.0 - (slip_ratio - 0.22) * 2.4, 0.25, 1.0)
