extends RefCounted
class_name VehicleClutch

var engagement: float = 1.0

func update(vehicle_speed: float, throttle: float) -> float:
	var launch_engagement := lerpf(0.28, 0.48, clampf(throttle, 0.0, 1.0))
	var speed_coupling := clampf(absf(vehicle_speed) / 5.0, 0.0, 1.0)
	engagement = lerpf(launch_engagement, 1.0, speed_coupling)
	return engagement
