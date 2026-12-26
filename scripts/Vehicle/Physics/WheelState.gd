extends RefCounted
class_name VehicleWheelState

var index: int = 0
var angular_velocity: float = 0.0
var spin_angle: float = 0.0
var previous_compression: float = 0.0
var suspension_length: float = 0.0
var suspension_compression: float = 0.0
var suspension_velocity: float = 0.0
var normal_load: float = 0.0
var is_grounded: bool = false
var contact_position: Vector3 = Vector3.ZERO
var contact_normal: Vector3 = Vector3.UP
var surface_friction_scale: float = 1.0
var steer_angle: float = 0.0
var camber_angle: float = 0.0
var toe_angle: float = 0.0
var lateral_offset: float = 0.0
var slip_ratio: float = 0.0
var slip_angle: float = 0.0
var brake_slip: float = 0.0
var longitudinal_force: float = 0.0
var lateral_force: float = 0.0
var longitudinal_speed: float = 0.0
var lateral_speed: float = 0.0
var drive_torque: float = 0.0
var brake_torque: float = 0.0
var service_brake_torque: float = 0.0
var handbrake_torque: float = 0.0
var esc_brake_torque: float = 0.0
var abs_active: bool = false
var tcs_active: bool = false
var esc_active: bool = false
var just_landed: bool = false
var filtered_slip_ratio: float = 0.0
var filtered_slip_angle: float = 0.0
