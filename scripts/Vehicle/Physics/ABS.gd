extends RefCounted
class_name VehicleABS

func brake_scale(slip_ratio: float, enabled: bool) -> float:
	if not enabled or slip_ratio >= -0.20:
		return 1.0
	return clampf(1.0 + (slip_ratio + 0.20) * 3.2, 0.18, 1.0)
