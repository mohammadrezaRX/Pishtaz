extends RefCounted
class_name VehicleClutch

var engagement: float = 0.0

func update(vehicle_speed: float, config: VehicleConfig, delta: float, driver_pedal: float = 1.0) -> float:
	var speed_blend := clampf(absf(vehicle_speed) / 5.0, 0.0, 1.0)
	var target := lerpf(config.clutch_launch_engagement, 1.0, speed_blend) * clampf(driver_pedal, 0.0, 1.0)
	var rate := config.clutch_engage_rate if target > engagement else config.clutch_release_rate
	engagement = move_toward(engagement, target, rate * maxf(delta, 0.0))
	return engagement

func transmit_torque(engine_torque: float, config: VehicleConfig) -> float:
	var capacity := config.clutch_max_torque * engagement
	return clampf(engine_torque * engagement, -capacity, capacity)
