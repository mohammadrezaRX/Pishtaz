extends RefCounted
class_name VehicleTireModel

# Nonlinear Pacejka-style response with a shared friction ellipse.
func calculate_forces(slip_ratio: float, slip_angle: float, normal_load: float, config: VehicleConfig, surface_friction_scale: float = 1.0) -> Vector2:
	if normal_load <= 0.0:
		return Vector2.ZERO
	var load_ratio := maxf(normal_load / maxf(config.tire_reference_load, 1.0), 0.1)
	var mu := config.tire_peak_friction * surface_friction_scale * pow(load_ratio, -config.tire_load_sensitivity)
	var limit := maxf(mu * normal_load, 1.0)
	var bx := config.longitudinal_stiffness / maxf(1.65 * limit, 1.0)
	var by := config.cornering_stiffness / maxf(1.30 * limit, 1.0)
	var x := bx * clampf(slip_ratio, -2.0, 2.0)
	var y := by * clampf(slip_angle, -1.2, 1.2)
	var longitudinal := limit * sin(1.65 * atan(x - 0.97 * (x - atan(x))))
	var lateral := -limit * sin(1.30 * atan(y + 1.60 * (y - atan(y))))
	var forces := Vector2(longitudinal, lateral)
	var demand := forces.length() / limit
	if demand > 1.0:
		forces /= demand
	return forces
