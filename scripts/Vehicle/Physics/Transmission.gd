extends RefCounted
class_name VehicleTransmission

var gear_index: int = 0
var reverse_selected: bool = false
var shift_cooldown: float = 0.0
var shift_remaining: float = 0.0

func update(engine_rpm: float, delta: float, config: VehicleConfig, throttle: float = 0.0) -> void:
	shift_cooldown = maxf(0.0, shift_cooldown - delta)
	shift_remaining = maxf(0.0, shift_remaining - delta)
	if not config.automatic_transmission or reverse_selected or config.gear_ratios.is_empty() or shift_cooldown > 0.0:
		return
	if engine_rpm >= config.shift_up_rpm and gear_index < config.gear_ratios.size() - 1:
		_begin_shift(1, config)
	elif engine_rpm <= config.shift_down_rpm and throttle > 0.25 and gear_index > 0:
		_begin_shift(-1, config)
	elif throttle > 0.88 and engine_rpm < config.redline_rpm * 0.68 and gear_index > 0:
		_begin_shift(-1, config)

func _begin_shift(direction: int, config: VehicleConfig) -> void:
	gear_index = clampi(gear_index + direction, 0, config.gear_ratios.size() - 1)
	shift_remaining = config.gear_shift_duration
	shift_cooldown = config.gear_shift_duration + 0.12

func get_ratio(config: VehicleConfig) -> float:
	if reverse_selected:
		return -config.reverse_ratio
	if config.gear_ratios.is_empty():
		return 1.0
	gear_index = clampi(gear_index, 0, config.gear_ratios.size() - 1)
	return config.gear_ratios[gear_index]

func get_torque_scale(config: VehicleConfig) -> float:
	if shift_remaining <= 0.0:
		return 1.0
	var progress := 1.0 - shift_remaining / maxf(config.gear_shift_duration, 0.01)
	return lerpf(0.22, 1.0, smoothstep(0.0, 1.0, progress))

func select_reverse(enabled: bool, vehicle_speed: float, clutch_engagement: float, config: VehicleConfig) -> void:
	if not enabled:
		reverse_selected = false
		return
	var clutch_safe := config.automatic_transmission or not config.clutch_required_for_manual_shift or clutch_engagement <= 0.25
	if absf(vehicle_speed) < 0.5 and clutch_safe:
		reverse_selected = true

func shift_up(config: VehicleConfig, clutch_engagement: float) -> bool:
	if config.clutch_required_for_manual_shift and not config.automatic_transmission and clutch_engagement > 0.25:
		return false
	if not reverse_selected and config.gear_ratios.size() > 0 and gear_index < config.gear_ratios.size() - 1 and shift_cooldown <= 0.0:
		_begin_shift(1, config)
		return true
	return false

func shift_down(config: VehicleConfig, clutch_engagement: float) -> bool:
	if config.clutch_required_for_manual_shift and not config.automatic_transmission and clutch_engagement > 0.25:
		return false
	if gear_index > 0 and shift_cooldown <= 0.0:
		_begin_shift(-1, config)
		return true
	return false
