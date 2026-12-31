extends RefCounted
class_name VehicleClutch

var engagement: float = 0.0


func update(
	vehicle_speed: float,
	config: VehicleConfig,
	delta: float,
	driver_pedal: float = 1.0,
	throttle: float = 0.0
) -> float:
	var pedal_engagement := clampf(driver_pedal, 0.0, 1.0)
	var coasting := throttle <= 0.03
	var target := pedal_engagement
	if not coasting:
		var speed_blend := clampf(absf(vehicle_speed) / 5.0, 0.0, 1.0)
		var launch_target := lerpf(config.clutch_launch_engagement, 1.0, speed_blend)
		target = launch_target * pedal_engagement

	# With the accelerator released and the clutch pedal up, reconnect the engine
	# promptly. Do not let the launch-bite limiter keep the clutch slipping while
	# coasting downhill; that would suppress engine braking at low road speeds.
	var rate := config.clutch_coast_engage_rate if coasting and target > engagement else (
		config.clutch_engage_rate if target > engagement else config.clutch_release_rate
	)
	engagement = move_toward(engagement, target, rate * maxf(delta, 0.0))
	return engagement


func transmit_torque(engine_torque: float, config: VehicleConfig) -> float:
	var capacity := config.clutch_max_torque * engagement
	return clampf(engine_torque * engagement, -capacity, capacity)
