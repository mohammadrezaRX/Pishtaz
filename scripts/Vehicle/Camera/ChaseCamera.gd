extends Camera3D
class_name PishtazChaseCamera

@export var target: Node3D
@export_range(7.0, 20.0, 0.1) var base_distance: float = 11.8
@export_range(2.0, 9.0, 0.1) var base_height: float = 4.7
@export_range(1.0, 12.0, 0.1) var position_damping: float = 4.6
@export_range(1.0, 16.0, 0.1) var rotation_damping: float = 8.0
@export_range(55.0, 90.0, 1.0) var base_fov: float = 68.0
@export_flags_3d_physics var collision_mask: int = 1

var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.16
var _look_input := Vector2.ZERO
var _last_target_position := Vector3.ZERO
var _initialized: bool = false

func set_target(value: Node3D) -> void:
	target = value
	_initialized = false

func _ready() -> void:
	current = true
	far = 650.0

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return

	var velocity := Vector3.ZERO
	if target is RigidBody3D:
		velocity = (target as RigidBody3D).linear_velocity
	var forward_speed := velocity.dot(-target.global_transform.basis.z)
	var speed_ratio := clampf(absf(forward_speed) / 42.0, 0.0, 1.0)
	_orbit_yaw -= _look_input.x * delta * 1.8
	_orbit_pitch = clampf(_orbit_pitch + _look_input.y * delta * 1.2, -0.08, 0.58)

	var up := Vector3.UP
	var forward := -target.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD
	forward = forward.normalized().rotated(up, _orbit_yaw)

	var distance := base_distance + speed_ratio * 2.2
	var height := base_height + speed_ratio * 0.55
	var pitch_height := tan(_orbit_pitch) * distance * 0.45
	var look_target := target.global_position + up * 0.95 + forward * 1.8
	var desired_position := target.global_position - forward * distance + up * (height + pitch_height)

	var query := PhysicsRayQueryParameters3D.create(
		look_target,
		desired_position
	)
	query.collision_mask = collision_mask
	if target is CollisionObject3D:
		query.exclude = [(target as CollisionObject3D).get_rid()]
	var obstruction := get_world_3d().direct_space_state.intersect_ray(query)
	if not obstruction.is_empty():
		desired_position = obstruction["position"] + obstruction["normal"] * 0.28

	var position_weight := 1.0 - exp(-position_damping * delta)
	var rotation_weight := 1.0 - exp(-rotation_damping * delta)
	if not _initialized:
		global_position = desired_position
		look_at(look_target, up)
		_initialized = true
	else:
		global_position = global_position.lerp(desired_position, position_weight)
		var desired_transform := global_transform
		desired_transform = desired_transform.looking_at(look_target, up)
		global_transform = global_transform.interpolate_with(desired_transform, rotation_weight)

	fov = lerpf(base_fov, base_fov + 7.0, speed_ratio)

func set_look_input(value: Vector2) -> void:
	_look_input = value.limit_length(1.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var motion := event as InputEventMouseMotion
		_orbit_yaw -= motion.relative.x * 0.003
		_orbit_pitch = clampf(_orbit_pitch - motion.relative.y * 0.002, -0.08, 0.58)
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index > 0:
		var drag := event as InputEventScreenDrag
		_orbit_yaw -= drag.relative.x * 0.004
		_orbit_pitch = clampf(_orbit_pitch - drag.relative.y * 0.003, -0.08, 0.58)
