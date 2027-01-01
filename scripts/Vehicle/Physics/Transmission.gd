extends RefCounted
class_name VehicleTransmission

var gear_index: int = 0
var neutral_selected: bool = false
var reverse_selected: bool = false
var direction_change_pending: bool = false
var shift_cooldown: float = 0.0
var shift_remaining: float = 0.0

# Stable shift events let the audio layer react to manual and automatic shifts.
var shift_sequence: int = 0
var last_shift_from: int = 0
var last_shift_to: int = 0
var last_shift_was_automatic: bool = false

var _gear_before_reverse: int = 0
var _neutral_before_reverse: bool = false


func get_display_gear() -> int:
	if reverse_selected:
		return -1
	if neutral_selected:
		return 0
	return gear_index + 1


func update(engine_rpm: float, delta: float, config: VehicleConfig, throttle: float = 0.0) -> void:
	shift_cooldown = maxf(0.0, shift_cooldown - delta)
	shift_remaining = maxf(0.0, shift_remaining - delta)
	if (
		direction_change_pending
		or not config.automatic_transmission
		or neutral_selected
		or reverse_selected
		or config.gear_ratios.is_empty()
		or shift_cooldown > 0.0
	):
		return

	if engine_rpm >= config.shift_up_rpm and gear_index < config.gear_ratios.size() - 1:
		_begin_shift(1, config, true)
	elif engine_rpm <= config.shift_down_rpm and gear_index > 0:
		_begin_shift(-1, config, true)
	elif throttle > 0.88 and gear_index > 0:
		var current_ratio: float = config.gear_ratios[gear_index]
		var lower_ratio: float = config.gear_ratios[gear_index - 1]
		var projected_rpm := engine_rpm * lower_ratio / maxf(current_ratio, 0.001)
		if projected_rpm < config.redline_rpm * 0.92:
			_begin_shift(-1, config, true)


func _begin_shift(direction: int, config: VehicleConfig, automatic: bool = false) -> void:
	if config.gear_ratios.is_empty():
		return
	var previous_gear := get_display_gear()
	if direction > 0:
		if neutral_selected:
			neutral_selected = false
			gear_index = 0
		elif gear_index < config.gear_ratios.size() - 1:
			gear_index += 1
	else:
		if neutral_selected:
			return
		if gear_index > 0:
			gear_index -= 1
		else:
			neutral_selected = true

	var next_gear := get_display_gear()
	if previous_gear == next_gear:
		return
	last_shift_from = previous_gear
	last_shift_to = next_gear
	last_shift_was_automatic = automatic
	shift_sequence += 1
	shift_remaining = config.gear_shift_duration
	shift_cooldown = config.gear_shift_duration + 0.12


func get_ratio(config: VehicleConfig) -> float:
	if reverse_selected:
		return -config.reverse_ratio
	if neutral_selected or config.gear_ratios.is_empty():
		return 0.0
	gear_index = clampi(gear_index, 0, config.gear_ratios.size() - 1)
	return config.gear_ratios[gear_index]


func get_torque_scale(config: VehicleConfig) -> float:
	if shift_remaining <= 0.0:
		return 1.0
	var progress := 1.0 - shift_remaining / maxf(config.gear_shift_duration, 0.01)
	# With the clutch disengaged, a manual shift briefly interrupts wheel torque.
	return smoothstep(0.0, 1.0, progress)


func select_reverse(enabled: bool, vehicle_speed: float, _clutch_engagement: float, config: VehicleConfig) -> void:
	if enabled == reverse_selected:
		direction_change_pending = false
		return

	if enabled and not direction_change_pending:
		_gear_before_reverse = gear_index
		_neutral_before_reverse = neutral_selected

	if absf(vehicle_speed) <= 0.18:
		var previous_gear := get_display_gear()
		reverse_selected = enabled
		if enabled:
			neutral_selected = false
		else:
			gear_index = _gear_before_reverse
			neutral_selected = _neutral_before_reverse
		direction_change_pending = false
		var next_gear := get_display_gear()
		if previous_gear != next_gear:
			last_shift_from = previous_gear
			last_shift_to = next_gear
			last_shift_was_automatic = config.automatic_transmission
			shift_sequence += 1
			shift_remaining = maxf(shift_remaining, config.gear_shift_duration * 0.55)
			shift_cooldown = maxf(shift_cooldown, config.gear_shift_duration)
	else:
		direction_change_pending = true


func shift_up(
	config: VehicleConfig,
	clutch_engagement: float,
	driven_wheel_angular_speed: float = 0.0
) -> bool:
	if config.automatic_transmission:
		return false
	if config.clutch_required_for_manual_shift and clutch_engagement > 0.25:
		return false
	if direction_change_pending or reverse_selected or config.gear_ratios.is_empty() or shift_cooldown > 0.0:
		return false
	if not neutral_selected and gear_index >= config.gear_ratios.size() - 1:
		return false
	# Engaging first from neutral at road speed can over-rev the engine too.
	if neutral_selected:
		var first_gear_ratio: float = config.gear_ratios[0]
		var predicted_engine_rpm := (
			absf(driven_wheel_angular_speed)
			* config.final_drive
			* first_gear_ratio
			* 60.0
			/ TAU
		)
		if predicted_engine_rpm >= config.redline_rpm * 0.98:
			return false
	var previous_gear := get_display_gear()
	_begin_shift(1, config)
	return get_display_gear() != previous_gear


func shift_down(
	config: VehicleConfig,
	clutch_engagement: float,
	driven_wheel_angular_speed: float = 0.0
) -> bool:
	if config.automatic_transmission:
		return false
	if config.clutch_required_for_manual_shift and clutch_engagement > 0.25:
		return false
	if direction_change_pending or reverse_selected or neutral_selected or config.gear_ratios.is_empty() or shift_cooldown > 0.0:
		return false
	# Refuse a downshift if reconnecting the clutch at the current road speed
	# would mechanically over-rev the engine. The driver must brake first.
	if gear_index > 0:
		var lower_gear_ratio: float = config.gear_ratios[gear_index - 1]
		var predicted_engine_rpm := (
			absf(driven_wheel_angular_speed)
			* config.final_drive
			* lower_gear_ratio
			* 60.0
			/ TAU
		)
		if predicted_engine_rpm >= config.redline_rpm * 0.98:
			return false
	var previous_gear := get_display_gear()
	_begin_shift(-1, config)
	return get_display_gear() != previous_gear
