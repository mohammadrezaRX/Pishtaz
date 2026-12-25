extends RigidBody3D
class_name VehicleController

@export var vehicle_config: VehicleConfig = preload("res://scripts/Vehicle/Configs/default_vehicle.tres")

var _physics_system: VehiclePhysics
var _touch_steering: float = 0.0
var _touch_throttle: float = 0.0
var _touch_brake: float = 0.0
var _touch_handbrake: float = 0.0
var _shift_up_was_pressed: bool = false
var _shift_down_was_pressed: bool = false

func _ready() -> void:
	if vehicle_config == null:
		vehicle_config = VehicleConfig.new()
	mass = vehicle_config.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = vehicle_config.center_of_mass_offset
	linear_damp = 0.06
	angular_damp = 1.35
	can_sleep = false
	continuous_cd = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON

	_physics_system = VehiclePhysics.new()
	_physics_system.name = "VehiclePhysics"
	_physics_system.configure(self, vehicle_config)
	add_child(_physics_system)

func set_touch_input(
	steering: float,
	throttle: float,
	brake: float,
	handbrake: float = 0.0
) -> void:
	_touch_steering = clampf(steering, -1.0, 1.0)
	_touch_throttle = clampf(throttle, 0.0, 1.0)
	_touch_brake = clampf(brake, 0.0, 1.0)
	_touch_handbrake = clampf(handbrake, 0.0, 1.0)

func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6

func get_physics_debug_data() -> Dictionary:
	if _physics_system == null:
		return {}
	return _physics_system.get_debug_data()

func shift_up() -> void:
	if _physics_system != null:
		_physics_system.shift_up()

func shift_down() -> void:
	if _physics_system != null:
		_physics_system.shift_down()

func _physics_process(_delta: float) -> void:
	if _physics_system == null:
		return

	var keyboard_steering := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		keyboard_steering -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		keyboard_steering += 1.0

	var keyboard_throttle := 1.0 if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) else 0.0
	var keyboard_brake := 1.0 if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) else 0.0
	var handbrake := 1.0 if Input.is_key_pressed(KEY_SPACE) else _touch_handbrake
	var reverse := Input.is_key_pressed(KEY_R)

	var gamepad_steering := 0.0
	var gamepad_throttle := 0.0
	var gamepad_brake := 0.0
	if not Input.get_connected_joypads().is_empty():
		var joypad_id: int = Input.get_connected_joypads()[0]
		gamepad_steering = Input.get_joy_axis(joypad_id, JOY_AXIS_LEFT_X)
		gamepad_throttle = maxf(0.0, (Input.get_joy_axis(joypad_id, JOY_AXIS_TRIGGER_RIGHT) + 1.0) * 0.5)
		gamepad_brake = maxf(0.0, (Input.get_joy_axis(joypad_id, JOY_AXIS_TRIGGER_LEFT) + 1.0) * 0.5)
		handbrake = maxf(handbrake, 1.0 if Input.is_joy_button_pressed(joypad_id, JOY_BUTTON_RIGHT_SHOULDER) else 0.0)
		reverse = reverse or Input.is_joy_button_pressed(joypad_id, JOY_BUTTON_B)

	var steering := clampf(keyboard_steering + gamepad_steering + _touch_steering, -1.0, 1.0)
	var throttle := maxf(keyboard_throttle, maxf(gamepad_throttle, _touch_throttle))
	var brake := maxf(keyboard_brake, maxf(gamepad_brake, _touch_brake))

	var shift_up_pressed := Input.is_key_pressed(KEY_E)
	var shift_down_pressed := Input.is_key_pressed(KEY_Q)
	if shift_up_pressed and not _shift_up_was_pressed:
		shift_up()
	if shift_down_pressed and not _shift_down_was_pressed:
		shift_down()
	_shift_up_was_pressed = shift_up_pressed
	_shift_down_was_pressed = shift_down_pressed

	_physics_system.set_inputs(steering, throttle, brake, handbrake, reverse)
