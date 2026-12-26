extends Resource
class_name VehicleConfig

@export_group("Chassis")
@export_range(500.0, 3500.0, 10.0) var mass: float = 1450.0
@export var center_of_mass_offset: Vector3 = Vector3(0.0, -0.18, 0.04)
@export var wheelbase: float = 2.62
@export var track_width: float = 1.58

@export_group("Wheel Layout")
# Order: front-left, front-right, rear-left, rear-right.
@export var wheel_positions: Array[Vector3] = [
	Vector3(-0.79, -0.10, -1.31), Vector3(0.79, -0.10, -1.31),
	Vector3(-0.79, -0.10, 1.31), Vector3(0.79, -0.10, 1.31)
]
@export_range(0.20, 0.60, 0.01) var wheel_radius: float = 0.34
@export_range(0.5, 3.0, 0.05) var wheel_inertia: float = 1.45

@export_group("Suspension")
@export_range(0.15, 0.75, 0.01) var suspension_rest_length: float = 0.42
@export_range(0.05, 0.35, 0.01) var suspension_droop: float = 0.16
@export_range(0.05, 0.30, 0.01) var suspension_max_compression: float = 0.18
@export_range(10000.0, 60000.0, 500.0) var spring_stiffness: float = 30000.0
@export_range(500.0, 9000.0, 100.0) var compression_damping: float = 3900.0
@export_range(500.0, 9000.0, 100.0) var rebound_damping: float = 4700.0
@export_range(5000.0, 40000.0, 500.0) var anti_roll_front: float = 11000.0
@export_range(3000.0, 30000.0, 500.0) var anti_roll_rear: float = 7500.0
@export_range(8000.0, 50000.0, 500.0) var maximum_suspension_force: float = 28000.0

@export_group("Tyres")
@export_range(0.5, 2.0, 0.01) var tire_peak_friction: float = 1.08
@export_range(10000.0, 180000.0, 1000.0) var longitudinal_stiffness: float = 82000.0
@export_range(10000.0, 120000.0, 1000.0) var cornering_stiffness: float = 66000.0
@export_range(0.0, 0.2, 0.005) var tire_load_sensitivity: float = 0.065
@export_range(500.0, 4000.0, 50.0) var tire_reference_load: float = 3600.0
@export_range(0.2, 4.0, 0.1) var tire_slip_reference_speed: float = 1.5
@export_range(0.1, 2.0, 0.05) var tire_relaxation_length: float = 0.45
@export_range(0.0, 0.08, 0.001) var rolling_resistance: float = 0.014

@export_group("Aerodynamics")
@export_range(0.5, 1.5, 0.01) var air_density: float = 1.225
@export_range(0.15, 0.8, 0.01) var drag_coefficient: float = 0.32
@export_range(1.0, 3.5, 0.05) var frontal_area: float = 2.15
@export_range(0.0, 1.0, 0.01) var downforce_coefficient: float = 0.0

@export_group("Steering")
@export_range(0.15, 0.8, 0.01) var max_steering_angle: float = 0.53
@export_range(0.08, 0.55, 0.01) var high_speed_steering_angle: float = 0.22
@export_range(0.1, 8.0, 0.1) var steering_response: float = 3.2
@export_range(10.0, 70.0, 1.0) var steering_speed_reference: float = 42.0

@export_group("Drivetrain")
@export_enum("FWD", "RWD", "AWD") var drive_type: int = 0
@export_range(80.0, 700.0, 5.0) var peak_engine_torque: float = 265.0
@export_range(500.0, 1800.0, 25.0) var idle_rpm: float = 850.0
@export_range(3500.0, 8500.0, 50.0) var redline_rpm: float = 6800.0
@export_range(0.05, 1.5, 0.01) var engine_inertia: float = 0.28
@export_range(1000.0, 16000.0, 250.0) var engine_rpm_rise_rate: float = 7800.0
@export_range(1000.0, 12000.0, 250.0) var engine_rpm_fall_rate: float = 6200.0
@export_range(0.5, 8.0, 0.1) var throttle_response: float = 4.0
@export_range(0.0, 100.0, 1.0) var engine_braking_torque: float = 28.0
@export_range(0.0, 100.0, 1.0) var idle_control_torque: float = 38.0
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.55, 2.12, 1.48, 1.12, 0.86, 0.68])
@export_range(2.0, 6.0, 0.05) var final_drive: float = 3.92
@export_range(0.65, 1.0, 0.01) var drivetrain_efficiency: float = 0.88
@export_range(2.0, 5.0, 0.05) var reverse_ratio: float = 3.15

@export_group("Clutch and Transmission")
@export_range(0.05, 0.5, 0.01) var clutch_launch_engagement: float = 0.20
@export_range(0.5, 8.0, 0.1) var clutch_engage_rate: float = 2.4
@export_range(1.0, 12.0, 0.1) var clutch_release_rate: float = 5.0
@export_range(100.0, 1000.0, 10.0) var clutch_max_torque: float = 420.0
@export var automatic_transmission: bool = true
@export_range(2500.0, 6500.0, 50.0) var shift_up_rpm: float = 5900.0
@export_range(900.0, 3500.0, 50.0) var shift_down_rpm: float = 2200.0
@export_range(0.1, 1.0, 0.05) var gear_shift_duration: float = 0.38

@export_group("Brakes and Driver Aids")
@export_range(800.0, 5000.0, 50.0) var service_brake_torque: float = 2650.0
@export_range(800.0, 6500.0, 50.0) var handbrake_torque: float = 3600.0
@export_range(0.5, 0.75, 0.01) var front_brake_bias: float = 0.62
@export var abs_enabled: bool = true
@export_range(0.05, 0.5, 0.01) var abs_lock_threshold: float = 0.18
@export var traction_control_enabled: bool = true
@export_range(0.05, 0.5, 0.01) var tcs_slip_threshold: float = 0.18
@export var stability_control_enabled: bool = true
@export_range(100.0, 5000.0, 50.0) var stability_yaw_gain: float = 1250.0
