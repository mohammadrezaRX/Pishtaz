extends RefCounted
class_name VehicleTireModel

# Pacejka-lite Magic Formula with load sensitivity and a combined-slip friction envelope.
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

	var longitudinal_shape := 1.65
	var longitudinal_curvature := 0.97
	var lateral_shape := 1.30
	var lateral_curvature := -1.60
	var bx := config.longitudinal_stiffness / maxf(longitudinal_shape * friction_limit, 1.0)
	var by := config.cornering_stiffness / maxf(lateral_shape * friction_limit, 1.0)

	var longitudinal_x := bx * clampf(slip_ratio, -2.0, 2.0)
	var lateral_x := by * clampf(slip_angle, -1.2, 1.2)
	var longitudinal := friction_limit * sin(
		longitudinal_shape * atan(
			longitudinal_x - longitudinal_curvature * (longitudinal_x - atan(longitudinal_x))
		)
	)
	var lateral := -friction_limit * sin(
		lateral_shape * atan(
			lateral_x - lateral_curvature * (lateral_x - atan(lateral_x))
		)
	)

	var combined_force := Vector2(longitudinal, lateral)
	var force_length := combined_force.length()
	if force_length > friction_limit and force_length > 0.001:
		combined_force *= friction_limit / force_length
	return combined_force
