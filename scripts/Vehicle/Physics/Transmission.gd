extends RefCounted
class_name VehicleTransmission

var gear_index: int = 0
var reverse_selected: bool = false
var shift_cooldown: float = 0.0

func update(engine_rpm: float, delta: float, config: VehicleConfig) -> void:
	shift_cooldown = maxf(0.0, shift_cooldown - delta)
	if not config.automatic_transmission or reverse_selected or shift_cooldown > 0.0:
		return
	if config.gear_ratios.is_empty():
		return

	if engine_rpm >= config.redline_rpm * 0.88 and gear_index < config.gear_ratios.size() - 1:
		gear_index += 1
		shift_cooldown = 0.32
	elif engine_rpm <= config.redline_rpm * 0.34 and gear_index > 0:
		gear_index -= 1
		shift_cooldown = 0.24

func get_ratio(config: VehicleConfig) -> float:
	if reverse_selected:
		return -config.reverse_ratio
	if config.gear_ratios.is_empty():
		return 1.0
	gear_index = clampi(gear_index, 0, config.gear_ratios.size() - 1)
	return config.gear_ratios[gear_index]

func select_reverse(enabled: bool) -> void:
	reverse_selected = enabled

func shift_up(config: VehicleConfig) -> void:
	if not reverse_selected and gear_index < config.gear_ratios.size() - 1:
		gear_index += 1
		shift_cooldown = 0.25

func shift_down() -> void:
	if gear_index > 0:
		gear_index -= 1
		shift_cooldown = 0.25
