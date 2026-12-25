extends RefCounted
class_name VehicleTireModel

func calculate_forces(
	slip_ratio: float,
	slip_angle: float,
	normal_load: float,
	config: VehicleConfig,
	surface_friction_scale: float = 1.0
) -> Vector2:
	if normal_load <= 0.0:
		return Vector2.ZERO

	var reference_load := 4000.0
	var load_ratio := maxf(normal_load / reference_load, 0.1)
	var effective_friction := config.tire_peak_friction * surface_friction_scale * pow(load_ratio, -config.tire_load_sensitivity)
	var friction_limit := effective_friction * normal_load

	var longitudinal := config.longitudinal_stiffness * slip_ratio
	var lateral := -config.cornering_stiffness * slip_angle
	var combined_force := Vector2(longitudinal, lateral)
	var force_length := combined_force.length()
	if force_length > friction_limit and force_length > 0.001:
		combined_force *= friction_limit / force_length

	return combined_force
