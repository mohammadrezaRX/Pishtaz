extends RefCounted
class_name VehicleInputState

const GAMEPAD_DEADZONE := 0.14

var touch_reverse_previous := false
var reverse_requested := false
var reverse_key_was_pressed := false
var reverse_pad_was_pressed := false


static func apply_gamepad_stick_deadzone(axis_value: float) -> float:
	var magnitude := absf(clampf(axis_value, -1.0, 1.0))
	if magnitude <= GAMEPAD_DEADZONE:
		return 0.0
	return signf(axis_value) * clampf(
		(magnitude - GAMEPAD_DEADZONE) / (1.0 - GAMEPAD_DEADZONE),
		0.0,
		1.0
	)


func resolve_reverse_request(key_pressed: bool, pad_pressed: bool, touch_pressed: bool) -> bool:
	# Keyboard and gamepad are edge-triggered toggles: releasing the button must
	# not silently cancel reverse while the car is already moving backward.
	var touch_changed := touch_pressed != touch_reverse_previous
	var toggle_pressed := (
		(key_pressed and not reverse_key_was_pressed)
		or (pad_pressed and not reverse_pad_was_pressed)
	)
	if touch_changed:
		reverse_requested = touch_pressed
	elif toggle_pressed:
		reverse_requested = not reverse_requested
	touch_reverse_previous = touch_pressed
	reverse_key_was_pressed = key_pressed
	reverse_pad_was_pressed = pad_pressed
	return reverse_requested
