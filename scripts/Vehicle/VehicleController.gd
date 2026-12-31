extends RigidBody3D
class_name VehicleController

signal gear_shifted(previous_gear: int, new_gear: int, automatic: bool)

const WHEEL_VISUAL_SPIN_SIGNS := [1.0, -1.0, 1.0, -1.0]

static func get_wheel_visual_spin_sign(index: int) -> float:
	if index < 0 or index >= WHEEL_VISUAL_SPIN_SIGNS.size():
		return 0.0
	return WHEEL_VISUAL_SPIN_SIGNS[index]


static func get_wheel_visual_spin_angle(index: int, spin_angle: float) -> float:
	return spin_angle * get_wheel_visual_spin_sign(index)

@export var vehicle_config: VehicleConfig = preload("res://scripts/Vehicle/Configs/peugeot_pars_tu5_be4.tres")

var _physics_system: VehiclePhysics
var _touch_steering := 0.0
var _touch_throttle := 0.0
var _touch_brake := 0.0
var _touch_handbrake := 0.0
var _touch_clutch := 0.0
var _touch_reverse := false
var _reverse_input_state: Dictionary = {
	"touch_previous": false,
	"requested": false,
	"key_previous": false,
	"pad_previous": false
}
var _shift_up_was_pressed := false
var _shift_down_was_pressed := false
var _wheel_visual_pivots: Array[Node3D] = []
var _wheel_visual_tilts: Array[Node3D] = []
var _wheel_visual_spins: Array[Node3D] = []
var _wheel_visual_sync_usec := 0
var _active_joypad_id: int = -1

static func apply_gamepad_stick_deadzone(axis_value: float) -> float:
	const DEADZONE := 0.14
	var magnitude := absf(clampf(axis_value, -1.0, 1.0))
	if magnitude <= DEADZONE:
		return 0.0
	return signf(axis_value) * clampf((magnitude - DEADZONE) / (1.0 - DEADZONE), 0.0, 1.0)


static func resolve_reverse_request(
	key_pressed: bool,
	pad_pressed: bool,
	touch_pressed: bool,
	state: Dictionary
) -> bool:
	# Keyboard/gamepad are edge-trigger toggles; releasing a key doesn't cancel
	# an engaged reverse gear while the car is still moving backward.
	var touch_changed: bool = touch_pressed != bool(state.get("touch_previous", false))
	var toggle_pressed: bool = (
		(key_pressed and not bool(state.get("key_previous", false)))
		or (pad_pressed and not bool(state.get("pad_previous", false)))
	)
	if touch_changed:
		state["requested"] = touch_pressed
	elif toggle_pressed:
		state["requested"] = not bool(state.get("requested", false))
	state["touch_previous"] = touch_pressed
	state["key_previous"] = key_pressed
	state["pad_previous"] = pad_pressed
	return bool(state.get("requested", false))


func _ready() -> void:
	if vehicle_config == null:
		vehicle_config = VehicleConfig.new()
	_refresh_connected_joypad()
	var joypad_callback := Callable(self, "_on_joy_connection_changed")
	if not Input.joy_connection_changed.is_connected(joypad_callback):
		Input.joy_connection_changed.connect(joypad_callback)
	mass = vehicle_config.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	var configured_center_of_mass := vehicle_config.center_of_mass_offset
	if vehicle_config.derive_longitudinal_center_of_mass_from_weight_distribution:
		# In local coordinates forward is -Z. A measured front axle load fraction
		# defines the static longitudinal centre-of-mass location relative to axle midspan.
		configured_center_of_mass.z = (
			0.5 - vehicle_config.static_front_weight_fraction
		) * vehicle_config.wheelbase
	center_of_mass = configured_center_of_mass
	linear_damp = 0.025
	angular_damp = 1.0
	can_sleep = false
	continuous_cd = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_physics_system = VehiclePhysics.new()
	_physics_system.name = "VehiclePhysics"
	_physics_system.configure(self, vehicle_config)
	_physics_system.gear_shifted.connect(_on_gear_shifted)
	add_child(_physics_system)

func _refresh_connected_joypad() -> void:
	var connected_joypads: Array[int] = Input.get_connected_joypads()
	_active_joypad_id = connected_joypads[0] if not connected_joypads.is_empty() else -1

func _on_joy_connection_changed(device_id: int, connected: bool) -> void:
	if connected:
		if _active_joypad_id < 0:
			_active_joypad_id = device_id
	elif device_id == _active_joypad_id:
		_refresh_connected_joypad()

func set_touch_input(
	steering: float,
	throttle: float,
	brake: float,
	handbrake: float = 0.0,
	clutch: float = 0.0,
	reverse: bool = false
) -> void:
	_touch_steering = clampf(steering, -1.0, 1.0)
	_touch_throttle = clampf(throttle, 0.0, 1.0)
	_touch_brake = clampf(brake, 0.0, 1.0)
	_touch_handbrake = clampf(handbrake, 0.0, 1.0)
	_touch_clutch = clampf(clutch, 0.0, 1.0)
	_touch_reverse = reverse

func get_speed_kmh() -> float:
	# Exclude chassis heave/bounce from the speedometer; only ground-plane motion is road speed.
	var chassis_up := global_transform.basis.y.normalized()
	return linear_velocity.slide(chassis_up).length() * 3.6

func get_physics_debug_data() -> Dictionary:
	return {} if _physics_system == null else _physics_system.get_debug_data()

func shift_up() -> bool:
	return false if _physics_system == null else _physics_system.shift_up()

func shift_down() -> bool:
	return false if _physics_system == null else _physics_system.shift_down()


func get_drivetrain_audio_state() -> Dictionary:
	return {} if _physics_system == null else _physics_system.get_drivetrain_audio_state()


func _on_gear_shifted(previous_gear: int, new_gear: int, automatic: bool) -> void:
	gear_shifted.emit(previous_gear, new_gear, automatic)

func _physics_process(_delta: float) -> void:
	if _physics_system == null:
		return
	var keyboard_steering := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		keyboard_steering -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		keyboard_steering += 1.0
	var keyboard_throttle := 1.0 if Input.is_key_pressed(KEY_W) else 0.0
	var keyboard_brake := 1.0 if Input.is_key_pressed(KEY_S) else 0.0
	var handbrake := maxf(_touch_handbrake, 1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0)
	var clutch := maxf(_touch_clutch, 1.0 if Input.is_key_pressed(KEY_C) else 0.0)
	var reverse_key_pressed := Input.is_key_pressed(KEY_R)
	var reverse_pad_pressed := false
	var gamepad_steering := 0.0
	var gamepad_throttle := 0.0
	var gamepad_brake := 0.0
	if _active_joypad_id >= 0:
		var pad := _active_joypad_id
		gamepad_steering = VehicleController.apply_gamepad_stick_deadzone(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		gamepad_throttle = maxf(0.0, (Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) + 1.0) * 0.5)
		gamepad_brake = maxf(0.0, (Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) + 1.0) * 0.5)
		handbrake = maxf(handbrake, 1.0 if Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER) else 0.0)
		reverse_pad_pressed = Input.is_joy_button_pressed(pad, JOY_BUTTON_B)
	var steering := clampf(keyboard_steering + gamepad_steering + _touch_steering, -1.0, 1.0)
	var throttle := maxf(keyboard_throttle, maxf(gamepad_throttle, _touch_throttle))
	var brake := maxf(keyboard_brake, maxf(gamepad_brake, _touch_brake))
	var up_pressed := Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_E)
	var down_pressed := Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_Q)
	if up_pressed and not _shift_up_was_pressed:
		shift_up()
	if down_pressed and not _shift_down_was_pressed:
		shift_down()
	_shift_up_was_pressed = up_pressed
	_shift_down_was_pressed = down_pressed
	var reverse := VehicleController.resolve_reverse_request(reverse_key_pressed, reverse_pad_pressed, _touch_reverse, _reverse_input_state)
	_physics_system.set_inputs(steering, throttle, brake, handbrake, reverse, clutch)

func _process(_delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_sync_wheel_visuals()
	_wheel_visual_sync_usec = Time.get_ticks_usec() - started_usec


func get_runtime_performance_data() -> Dictionary:
	var result: Dictionary = _physics_system.get_performance_data() if _physics_system != null else {}
	result["wheel_visual_sync_ms"] = float(_wheel_visual_sync_usec) / 1000.0
	return result

func _sync_wheel_visuals() -> void:
	if vehicle_config == null or _physics_system == null:
		return
	if _wheel_visual_pivots.size() != 4:
		_cache_wheel_visual_nodes()
		if _wheel_visual_pivots.size() != 4:
			return
	for i in range(mini(4, vehicle_config.wheel_positions.size())):
		var pivot := _wheel_visual_pivots[i]
		var tilt := _wheel_visual_tilts[i]
		if not is_instance_valid(pivot) or not is_instance_valid(tilt):
			continue
		var values: Vector3 = _physics_system.get_wheel_visual_values(i)
		var geometry: Vector2 = _physics_system.get_wheel_visual_geometry(i)
		var mount: Vector3 = vehicle_config.wheel_positions[i]
		pivot.position = Vector3(mount.x + geometry.y, mount.y - values.x, mount.z)
		pivot.rotation.y = -values.y
		tilt.rotation.z = geometry.x
		var spin_pivot := _wheel_visual_spins[i]
		if is_instance_valid(spin_pivot):
			spin_pivot.rotation.x = get_wheel_visual_spin_angle(i, values.z)

func _cache_wheel_visual_nodes() -> void:
	var geometry := get_node_or_null("PlayerCarGeometry") as Node3D
	if geometry == null:
		return
	var labels := ["FL", "FR", "RL", "RR"]
	_wheel_visual_pivots.clear()
	_wheel_visual_tilts.clear()
	_wheel_visual_spins.clear()
	for label in labels:
		var pivot := geometry.get_node_or_null("Wheel_" + label) as Node3D
		_wheel_visual_pivots.append(pivot)
		var tilt: Node3D = null
		var spin_pivot: Node3D = null
		if pivot != null:
			tilt = pivot.get_node_or_null("WheelTilt") as Node3D
		_wheel_visual_tilts.append(tilt)
		if tilt != null:
			spin_pivot = tilt.get_node_or_null("WheelSpin") as Node3D
			if spin_pivot == null:
				spin_pivot = Node3D.new()
				spin_pivot.name = "WheelSpin"
				tilt.add_child(spin_pivot)
				for mesh_name in ["TireMesh", "RimMesh", "WheelHub"]:
					var mesh := tilt.get_node_or_null(mesh_name) as MeshInstance3D
					if mesh != null:
						var saved_transform := mesh.transform
						tilt.remove_child(mesh)
						spin_pivot.add_child(mesh)
						mesh.transform = saved_transform
		_wheel_visual_spins.append(spin_pivot)
