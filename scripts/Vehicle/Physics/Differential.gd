extends RefCounted
class_name VehicleDifferential

func get_driven_wheel_indices(config: VehicleConfig) -> Array[int]:
	match config.drive_type:
		0:
			return [0, 1]
		1:
			return [2, 3]
		_:
			return [0, 1, 2, 3]

# Open differential baseline: equal axle torque split; per-wheel tyre limits
# and traction control then determine usable torque.
func distribute_torque(total_torque: float, config: VehicleConfig) -> Array[float]:
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var driven := get_driven_wheel_indices(config)
	if driven.is_empty():
		return result
	var per_wheel := total_torque / float(driven.size())
	for index in driven:
		result[index] = per_wheel
	return result
