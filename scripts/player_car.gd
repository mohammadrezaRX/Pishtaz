extends CharacterBody3D

const MAX_FORWARD_SPEED := 30.0
const MAX_REVERSE_SPEED := 8.0
const ACCELERATION := 15.0
const BRAKE_FORCE := 27.0
const ROLLING_DRAG := 2.3
const STEERING_RATE := 1.55
const GRAVITY := 24.0

var _speed := 0.0
var _steering_input := 0.0
var _throttle_input := 0.0
var _brake_input := 0.0
var _impact_cooldown := 0.0


func set_drive_input(steering: float, throttle: float, braking: float) -> void:
	_steering_input = clampf(steering, -1.0, 1.0)
	_throttle_input = clampf(throttle, 0.0, 1.0)
	_brake_input = clampf(braking, 0.0, 1.0)


func get_speed_kmh() -> float:
	return absf(_speed) * 3.6


func _physics_process(delta: float) -> void:
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)

	if _throttle_input > 0.0:
		_speed = move_toward(_speed, MAX_FORWARD_SPEED * _throttle_input, ACCELERATION * delta)
	elif _brake_input > 0.0:
		if _speed > 0.0:
			_speed = move_toward(_speed, 0.0, BRAKE_FORCE * delta)
		else:
			_speed = move_toward(_speed, -MAX_REVERSE_SPEED * _brake_input, ACCELERATION * 0.55 * delta)
	else:
		_speed = move_toward(_speed, 0.0, ROLLING_DRAG * delta)

	var speed_ratio := clampf(absf(_speed) / MAX_FORWARD_SPEED, 0.0, 1.0)
	if absf(_speed) > 0.15:
		var steering_strength := maxf(speed_ratio, 0.14)
		rotate_y(-_steering_input * STEERING_RATE * steering_strength * signf(_speed) * delta)

	var forward := -global_transform.basis.z
	velocity.x = forward.x * _speed
	velocity.z = forward.z * _speed

	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta

	move_and_slide()

	var hit_side_obstacle := false
	for collision_index in range(get_slide_collision_count()):
		var collision := get_slide_collision(collision_index)
		if absf(collision.get_normal().y) < 0.65:
			hit_side_obstacle = true
			break

	if hit_side_obstacle and absf(_speed) > 2.0 and _impact_cooldown <= 0.0:
		_speed *= 0.72
		_impact_cooldown = 0.28
