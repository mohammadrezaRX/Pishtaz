extends RefCounted
class_name VehicleABS

func brake_scale(brake_slip: float, config: VehicleConfig) -> float:
	if not config.abs_enabled or brake_slip <= config.abs_lock_threshold:
		return 1.0
	return clampf(1.0 - (brake_slip - config.abs_lock_threshold) * 3.8, 0.12, 1.0)
