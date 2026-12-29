extends Camera3D
class_name PishtazChaseCamera

@export var target: Node3D
@export_range(7.0, 20.0, 0.1) var base_distance: float = 10.8
@export_range(2.0, 9.0, 0.1) var base_height: float = 4.4
@export_range(0.5, 3.0, 0.05) var target_height: float = 0.95
@export_range(1.0, 12.0, 0.1) var position_damping: float = 5.0
@export_range(1.0, 16.0, 0.1) var rotation_damping: float = 7.5
@export_range(1.0, 14.0, 0.1) var roll_damping: float = 5.0
@export_range(55.0, 90.0, 1.0) var base_fov: float = 66.0
@export_range(0.0, 14.0, 0.1) var speed_fov_gain: float = 8.0
@export_range(0.0, 0.4, 0.01) var drift_follow_weight: float = 0.18
@export_range(0.0, 8.0, 0.1) var look_ahead_distance: float = 2.2
@export_range(0.0, 5.0, 0.1) var look_ahead_speed_gain: float = 2.0
@export_range(0.0, 0.15, 0.005) var lateral_look_gain: float = 0.045
@export_range(0.0, 0.12, 0.005) var camera_roll_gain: float = 0.035
@export_range(0.0, 10.0, 0.1) var max_camera_roll_degrees: float = 4.5
@export_flags_3d_physics var collision_mask: int = 1

var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.12
var _look_input := Vector2.ZERO
var _initialized: bool = false
var _last_velocity := Vector3.ZERO
var _filtered_acceleration := Vector3.ZERO
var _physics_velocity_initialized := false
var _camera_ray_query: PhysicsRayQueryParameters3D
var _active_joypad_id: int = -1
var _camera_roll: float = 0.0

func set_target(value: Node3D) -> void:
	target = value
	_initialized = false
	_last_velocity = Vector3.ZERO
	_filtered_acceleration = Vector3.ZERO
	_physics_velocity_initialized = false
	_camera_roll = 0.0
	if is_instance_valid(target):
		target.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_configure_camera_ray_query()

func _configure_camera_ray_query() -> void:
	if _camera_ray_query == null:
		_camera_ray_query = PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, collision_mask)
	_camera_ray_query.collision_mask = collision_mask
	var excluded: Array[RID] = []
	if is_instance_valid(target) and target is CollisionObject3D:
		excluded.append((target as CollisionObject3D).get_rid())
	_camera_ray_query.exclude = excluded

func _ready() -> void:
	current = true
	near = 0.1
	far = 480.0
	# The camera is updated per rendered frame; interpolate only its physics target.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if is_instance_valid(target):
		target.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_configure_camera_ray_query()
	_refresh_connected_joypad()
	var joypad_callback := Callable(self, "_on_joy_connection_changed")
	if not Input.joy_connection_changed.is_connected(joypad_callback):
		Input.joy_connection_changed.connect(joypad_callback)

func _refresh_connected_joypad() -> void:
	var connected_joypads: Array[int] = Input.get_connected_joypads()
	_active_joypad_id = connected_joypads[0] if not connected_joypads.is_empty() else -1

func _on_joy_connection_changed(device_id: int, connected: bool) -> void:
	if connected:
		if _active_joypad_id < 0:
			_active_joypad_id = device_id
	elif device_id == _active_joypad_id:
		_refresh_connected_joypad()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(target) or delta <= 0.0 or not (target is RigidBody3D):
		return
	var body := target as RigidBody3D
	var current_velocity := body.linear_velocity
	if _physics_velocity_initialized:
		var raw_acceleration := (current_velocity - _last_velocity) / delta
		raw_acceleration = raw_acceleration.limit_length(28.0)
		var acceleration_weight := 1.0 - exp(-7.0 * delta)
		_filtered_acceleration = _filtered_acceleration.lerp(raw_acceleration, acceleration_weight)
	else:
		_filtered_acceleration = Vector3.ZERO
		_physics_velocity_initialized = true
	_last_velocity = current_velocity

func _process(delta: float) -> void:
	if not is_instance_valid(target) or delta <= 0.0:
		return

	var body_velocity := Vector3.ZERO
	var body_angular_velocity := Vector3.ZERO
	if target is RigidBody3D:
		var body := target as RigidBody3D
		body_velocity = body.linear_velocity
		body_angular_velocity = body.angular_velocity

	# Raw global_transform changes only at physics ticks, which makes the camera step.
	var target_transform := target.get_global_transform_interpolated()
	var target_position := target_transform.origin
	var up := Vector3.UP
	var body_forward := -target_transform.basis.z
	body_forward.y = 0.0
	if body_forward.length_squared() < 0.001:
		body_forward = Vector3.FORWARD
	body_forward = body_forward.normalized()

	var planar_velocity := Vector3(body_velocity.x, 0.0, body_velocity.z)
	var speed := planar_velocity.length()
	var speed_ratio := clampf(speed / 42.0, 0.0, 1.0)
	var velocity_forward := body_forward
	if speed > 2.0:
		velocity_forward = planar_velocity / speed
	var drift_weight := clampf(speed_ratio * drift_follow_weight, 0.0, drift_follow_weight)
	var camera_forward := body_forward.lerp(velocity_forward, drift_weight).normalized()
	_poll_camera_input()
	_orbit_yaw = wrapf(_orbit_yaw - _look_input.x * delta * 1.65, -PI, PI)
	_orbit_pitch = clampf(_orbit_pitch + _look_input.y * delta * 1.0, -0.10, 0.52)
	camera_forward = camera_forward.rotated(up, _orbit_yaw)

	# Acceleration is sampled on fixed physics ticks, not differentiated at render FPS.
	var world_acceleration := _filtered_acceleration
	var body_right := target_transform.basis.x
	body_right.y = 0.0
	if body_right.length_squared() < 0.001:
		body_right = camera_forward.cross(up)
	body_right = body_right.normalized()
	var lateral_acceleration := clampf(world_acceleration.dot(body_right), -12.0, 12.0)
	var longitudinal_acceleration := clampf(world_acceleration.dot(body_forward), -16.0, 16.0)

	var surge := clampf(longitudinal_acceleration / 12.0, -1.0, 1.0)
	var distance := base_distance + speed_ratio * 2.0 + maxf(surge, 0.0) * 0.45
	var height := base_height + speed_ratio * 0.45 - maxf(-surge, 0.0) * 0.10
	var pitch_height := tan(_orbit_pitch) * distance * 0.38
	var look_ahead := look_ahead_distance + speed_ratio * look_ahead_speed_gain
	var look_target := target_position + up * target_height + body_forward * look_ahead
	look_target += body_right * clampf(lateral_acceleration * lateral_look_gain, -0.9, 0.9)
	var desired_position := target_position - camera_forward * distance + up * (height + pitch_height)

	_camera_ray_query.from = look_target
	_camera_ray_query.to = desired_position
	var obstruction := get_world_3d().direct_space_state.intersect_ray(_camera_ray_query)
	if not obstruction.is_empty():
		desired_position = obstruction["position"] + obstruction["normal"] * 0.32

	var position_weight := 1.0 - exp(-position_damping * delta)
	var rotation_weight := 1.0 - exp(-rotation_damping * delta)
	var roll_weight := 1.0 - exp(-roll_damping * delta)
	var yaw_rate := body_angular_velocity.dot(up)
	var target_roll := clampf(
		-yaw_rate * camera_roll_gain,
		deg_to_rad(-max_camera_roll_degrees),
		deg_to_rad(max_camera_roll_degrees)
	)
	_camera_roll = lerp_angle(_camera_roll, target_roll, roll_weight)

	if not _initialized:
		global_position = desired_position
		look_at(look_target, up)
		_initialized = true
	else:
		global_position = global_position.lerp(desired_position, position_weight)
		var desired_transform := global_transform
		desired_transform = desired_transform.looking_at(look_target, up)
		desired_transform.basis = desired_transform.basis * Basis(Vector3(0.0, 0.0, 1.0), _camera_roll)
		global_transform = global_transform.interpolate_with(desired_transform, rotation_weight)

	var target_fov := base_fov + speed_ratio * speed_fov_gain + maxf(surge, 0.0) * 1.2
	target_fov = clampf(target_fov, base_fov, 88.0)
	fov = lerpf(fov, target_fov, 1.0 - exp(-3.5 * delta))

func apply_gamepad_stick_deadzone(axis_value: float) -> float:
	const DEADZONE := 0.14
	var magnitude := absf(clampf(axis_value, -1.0, 1.0))
	if magnitude <= DEADZONE:
		return 0.0
	return signf(axis_value) * clampf((magnitude - DEADZONE) / (1.0 - DEADZONE), 0.0, 1.0)


func _poll_camera_input() -> void:
	var keyboard := Vector2.ZERO
	if Input.is_key_pressed(KEY_J):
		keyboard.x -= 1.0
	if Input.is_key_pressed(KEY_L):
		keyboard.x += 1.0
	if Input.is_key_pressed(KEY_I):
		keyboard.y -= 1.0
	if Input.is_key_pressed(KEY_K):
		keyboard.y += 1.0
	var gamepad := Vector2.ZERO
	if _active_joypad_id >= 0:
		gamepad.x = apply_gamepad_stick_deadzone(Input.get_joy_axis(_active_joypad_id, JOY_AXIS_RIGHT_X))
		gamepad.y = apply_gamepad_stick_deadzone(Input.get_joy_axis(_active_joypad_id, JOY_AXIS_RIGHT_Y))
	_look_input = (keyboard + gamepad).limit_length(1.0)

func set_look_input(value: Vector2) -> void:
	_look_input = value.limit_length(1.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var motion := event as InputEventMouseMotion
		_orbit_yaw = wrapf(_orbit_yaw - motion.relative.x * 0.003, -PI, PI)
		_orbit_pitch = clampf(_orbit_pitch - motion.relative.y * 0.002, -0.10, 0.52)
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index >= 0:
		var drag := event as InputEventScreenDrag
		_orbit_yaw = wrapf(_orbit_yaw - drag.relative.x * 0.0035, -PI, PI)
		_orbit_pitch = clampf(_orbit_pitch - drag.relative.y * 0.0025, -0.10, 0.52)
