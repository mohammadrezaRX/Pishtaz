extends Resource
class_name VehicleConfig

@export_group("Identity")
@export var vehicle_id: String = "generic_vehicle"
@export var vehicle_display_name: String = "Generic Vehicle"
@export var engine_code: String = "CUSTOM"
@export var gearbox_code: String = "CUSTOM"
@export_multiline var calibration_notes: String = "Generic tunable vehicle profile. Replace all provisional values with measured vehicle data."

@export_group("Chassis")
@export_range(500.0, 3500.0, 1.0) var mass: float = 1450.0
@export var center_of_mass_offset: Vector3 = Vector3(0.0, -0.18, 0.04)
@export_range(0.45, 0.75, 0.005) var static_front_weight_fraction: float = 0.60
@export var derive_longitudinal_center_of_mass_from_weight_distribution: bool = true
@export_range(0.5, 5.0, 0.01) var wheelbase: float = 2.62
@export_range(1.0, 2.0, 0.01) var track_width: float = 1.50

@export_group("Wheel Layout")
# Wheel order is always front-left, front-right, rear-left, rear-right.
@export var wheel_positions: Array[Vector3] = [
	Vector3(-0.75, -0.10, -1.31), Vector3(0.75, -0.10, -1.31),
	Vector3(-0.75, -0.10, 1.31), Vector3(0.75, -0.10, 1.31)
]
@export_range(0.20, 0.60, 0.001) var wheel_radius: float = 0.31
@export_range(0.5, 3.0, 0.01) var wheel_inertia: float = 1.25

@export_group("Suspension")
@export_range(0.15, 0.75, 0.001) var suspension_rest_length: float = 0.42
@export_range(0.05, 0.35, 0.001) var suspension_droop: float = 0.16
@export_range(0.05, 0.30, 0.001) var suspension_max_compression: float = 0.18
@export_range(10000.0, 60000.0, 10.0) var spring_stiffness: float = 30000.0
@export_range(500.0, 9000.0, 10.0) var compression_damping: float = 3900.0
@export_range(500.0, 9000.0, 10.0) var rebound_damping: float = 4700.0
@export var wheel_spring_rates: PackedFloat32Array = PackedFloat32Array()
@export var wheel_compression_damping: PackedFloat32Array = PackedFloat32Array()
@export var wheel_rebound_damping: PackedFloat32Array = PackedFloat32Array()
@export_range(5000.0, 40000.0, 10.0) var anti_roll_front: float = 11000.0
@export_range(3000.0, 30000.0, 10.0) var anti_roll_rear: float = 7500.0
@export_range(8000.0, 50000.0, 10.0) var maximum_suspension_force: float = 28000.0
@export_range(0.0, 0.35, 0.005) var wheel_step_height: float = 0.18
@export_range(0.0, 0.60, 0.005) var wheel_step_probe_distance: float = 0.22
# Lightweight kinematic alignment changes. Values are tuning inputs, not factory measurements.
@export var wheel_camber_static_rad: PackedFloat32Array = PackedFloat32Array()
@export var wheel_camber_gain_rad_per_m: PackedFloat32Array = PackedFloat32Array()
@export var wheel_toe_static_rad: PackedFloat32Array = PackedFloat32Array()
@export var wheel_toe_gain_rad_per_m: PackedFloat32Array = PackedFloat32Array()
@export var wheel_lateral_shift_per_m: PackedFloat32Array = PackedFloat32Array()

@export_group("Tyres")
@export_range(0.5, 2.0, 0.001) var tire_peak_friction: float = 1.00
@export_range(10000.0, 180000.0, 10.0) var longitudinal_stiffness: float = 70000.0
@export_range(10000.0, 120000.0, 10.0) var cornering_stiffness: float = 56000.0
@export_range(0.0, 0.2, 0.001) var tire_load_sensitivity: float = 0.065
@export_range(500.0, 4000.0, 1.0) var tire_reference_load: float = 3000.0
@export_range(0.2, 4.0, 0.01) var tire_slip_reference_speed: float = 1.5
@export_range(0.1, 2.0, 0.01) var tire_relaxation_length: float = 0.45
@export_range(1.0, 10.0, 0.1) var tire_low_speed_lateral_transition_speed: float = 4.0
@export_range(0.0, 0.08, 0.0001) var rolling_resistance: float = 0.014

@export_group("Aerodynamics")
@export_range(0.5, 1.5, 0.001) var air_density: float = 1.225
@export_range(0.15, 0.8, 0.001) var drag_coefficient: float = 0.32
@export_range(1.0, 3.5, 0.01) var frontal_area: float = 2.15
@export_range(0.0, 1.0, 0.001) var downforce_coefficient: float = 0.0

@export_group("Steering")
@export_range(0.15, 0.8, 0.001) var max_steering_angle: float = 0.53
@export_range(0.08, 0.55, 0.001) var high_speed_steering_angle: float = 0.22
@export_range(0.1, 8.0, 0.01) var steering_response: float = 3.2
@export_range(10.0, 70.0, 0.1) var steering_speed_reference: float = 42.0
@export_range(0.35, 1.2, 0.01) var max_lateral_acceleration_g: float = 0.85

@export_group("Drivetrain")
@export_enum("FWD", "RWD", "AWD") var drive_type: int = 0
@export_range(80.0, 700.0, 0.1) var peak_engine_torque: float = 142.0
@export_range(500.0, 1800.0, 1.0) var idle_rpm: float = 850.0
@export_range(3500.0, 8500.0, 1.0) var redline_rpm: float = 6500.0
@export_range(0.05, 1.5, 0.001) var engine_inertia: float = 0.28
@export_range(1000.0, 16000.0, 1.0) var engine_rpm_rise_rate: float = 7800.0
@export_range(1000.0, 12000.0, 1.0) var engine_rpm_fall_rate: float = 6200.0
@export_range(0.5, 8.0, 0.01) var throttle_response: float = 4.0
# Maximum fallback coast-down drag for profiles without a measured/calibrated curve.
@export_range(0.0, 100.0, 0.1) var engine_braking_torque: float = 45.0
# Approximate compression resistance when the coupled engine is dragged below idle RPM.
@export_range(0.0, 100.0, 0.1) var engine_stall_resistance_torque: float = 24.0
@export_range(0.0, 100.0, 0.1) var idle_control_torque: float = 25.0
@export var engine_torque_curve_rpm: PackedFloat32Array = PackedFloat32Array()
@export var engine_torque_curve_nm: PackedFloat32Array = PackedFloat32Array()
# Closed-throttle pumping/compression drag curve. These are calibration values,
# not factory-published engine torque specifications.
@export var engine_braking_curve_rpm: PackedFloat32Array = PackedFloat32Array()
@export var engine_braking_curve_nm: PackedFloat32Array = PackedFloat32Array()
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.45, 1.87, 1.36, 1.05, 0.85])
@export_range(2.0, 6.0, 0.001) var final_drive: float = 4.20
@export_range(0.65, 1.0, 0.001) var drivetrain_efficiency: float = 0.88
@export_range(2.0, 5.0, 0.001) var reverse_ratio: float = 3.33

@export_group("Clutch and Transmission")
@export_range(0.05, 0.5, 0.001) var clutch_launch_engagement: float = 0.20
@export_range(0.5, 8.0, 0.01) var clutch_engage_rate: float = 2.4
@export_range(1.0, 12.0, 0.01) var clutch_release_rate: float = 5.0
@export_range(1.0, 20.0, 0.1) var clutch_coast_engage_rate: float = 8.0
@export_range(100.0, 1000.0, 0.1) var clutch_max_torque: float = 420.0
@export_range(0.1, 2.5, 0.01) var clutch_idle_hold_speed: float = 1.5
@export_range(0.0, 0.2, 0.005) var clutch_idle_hold_throttle: float = 0.03
@export var automatic_transmission: bool = false
@export var clutch_required_for_manual_shift: bool = true
@export_range(2500.0, 6500.0, 1.0) var shift_up_rpm: float = 5500.0
@export_range(900.0, 3500.0, 1.0) var shift_down_rpm: float = 1900.0
@export_range(0.1, 1.0, 0.001) var gear_shift_duration: float = 0.38

@export_group("Brakes and Driver Aids")
@export_range(300.0, 5000.0, 0.1) var service_brake_torque: float = 950.0
@export_range(300.0, 6500.0, 0.1) var handbrake_torque: float = 1600.0
@export_range(0.5, 0.8, 0.001) var front_brake_bias: float = 0.68
@export_range(0.1, 12.0, 0.01) var handbrake_apply_rate: float = 8.0
@export_range(0.1, 16.0, 0.01) var handbrake_release_rate: float = 10.0
@export var abs_enabled: bool = true
@export var abs_handbrake_enabled: bool = false
@export_range(0.05, 0.5, 0.001) var abs_lock_threshold: float = 0.18
@export var traction_control_enabled: bool = true
@export_range(0.05, 0.5, 0.001) var tcs_slip_threshold: float = 0.18
@export var stability_control_enabled: bool = true
@export var rear_slip_control_enabled: bool = true
@export_range(0.05, 0.8, 0.001) var rear_slip_angle_threshold: float = 0.22
@export_range(0.02, 0.5, 0.001) var esc_yaw_rate_threshold: float = 0.10
@export_range(100.0, 5000.0, 0.1) var esc_yaw_gain: float = 950.0
@export_range(100.0, 2200.0, 0.1) var esc_max_brake_torque: float = 900.0
@export_range(0.0, 1.0, 0.001) var esc_handbrake_override_threshold: float = 0.08

func get_speed_kmh_for_ratio(gear_ratio: float, engine_rpm: float) -> float:
	var total_ratio := absf(gear_ratio) * maxf(final_drive, 0.001)
	if total_ratio <= 0.001:
		return 0.0
	return maxf(engine_rpm, 0.0) * TAU * wheel_radius * 60.0 / (total_ratio * 1000.0)


func get_gear_speed_kmh(gear_number: int, engine_rpm: float) -> float:
	if gear_number < 1 or gear_number > gear_ratios.size():
		return 0.0
	return get_speed_kmh_for_ratio(gear_ratios[gear_number - 1], engine_rpm)


func get_wheel_geometry_effects(index: int, compression: float) -> Vector3:
	# Positive compression means bump travel; negative means suspension droop.
	var travel := clampf(compression, -suspension_droop, suspension_max_compression)
	var camber := _get_wheel_value(wheel_camber_static_rad, index)
	camber += _get_wheel_value(wheel_camber_gain_rad_per_m, index) * travel
	var toe := _get_wheel_value(wheel_toe_static_rad, index)
	toe += _get_wheel_value(wheel_toe_gain_rad_per_m, index) * travel
	var lateral_shift := _get_wheel_value(wheel_lateral_shift_per_m, index) * travel
	return Vector3(camber, toe, lateral_shift)


func _get_wheel_value(values: PackedFloat32Array, index: int, fallback: float = 0.0) -> float:
	if index >= 0 and index < values.size():
		return values[index]
	return fallback


func get_static_wheel_load(index: int, gravity_strength: float) -> float:
	var axle_fraction := static_front_weight_fraction if index < 2 else 1.0 - static_front_weight_fraction
	return mass * gravity_strength * axle_fraction * 0.5

func get_wheel_spring_rate(index: int) -> float:
	if index >= 0 and index < wheel_spring_rates.size():
		return wheel_spring_rates[index]
	return spring_stiffness

func get_wheel_compression_damping(index: int) -> float:
	if index >= 0 and index < wheel_compression_damping.size():
		return wheel_compression_damping[index]
	return compression_damping

func get_wheel_rebound_damping(index: int) -> float:
	if index >= 0 and index < wheel_rebound_damping.size():
		return wheel_rebound_damping[index]
	return rebound_damping
