extends SceneTree

const VEHICLE_SCRIPT = preload("res://scripts/Vehicle/VehicleController.gd")
const BRAKE_SCRIPT = preload("res://scripts/Vehicle/Physics/BrakeSystem.gd")
const DIFFERENTIAL_SCRIPT = preload("res://scripts/Vehicle/Physics/Differential.gd")
const TIRE_SCRIPT = preload("res://scripts/Vehicle/Physics/TireModel.gd")
const ABS_SCRIPT = preload("res://scripts/Vehicle/Physics/ABS.gd")
const TCS_SCRIPT = preload("res://scripts/Vehicle/Physics/TractionControl.gd")
const CLUTCH_SCRIPT = preload("res://scripts/Vehicle/Physics/Clutch.gd")
const ENGINE_SCRIPT = preload("res://scripts/Vehicle/Physics/Engine.gd")
const TRANSMISSION_SCRIPT = preload("res://scripts/Vehicle/Physics/Transmission.gd")
const WHEEL_STATE_SCRIPT = preload("res://scripts/Vehicle/Physics/WheelState.gd")
const STABILITY_SCRIPT = preload("res://scripts/Vehicle/Physics/StabilityControl.gd")
const STEERING_SCRIPT = preload("res://scripts/Vehicle/Physics/Steering.gd")
const PARS_TU5_CONFIG = preload("res://scripts/Vehicle/Configs/peugeot_pars_tu5_be4.tres")
const MAIN_SCRIPT = preload("res://scripts/main.gd")


func _initialize() -> void:
	call_deferred("_run_vehicle_test")

func _check_static_systems(config: VehicleConfig) -> bool:
	var touch_actions := ["left", "right", "handbrake", "reverse", "clutch", "brake", "gas"]
	for viewport_width in [720.0, 873.0, 959.0, 960.0, 1280.0]:
		var touch_layout: Dictionary = MAIN_SCRIPT.get_touch_control_layout(viewport_width)
		if touch_layout.size() != touch_actions.size():
			push_error("Vehicle test failed: responsive touch layout is missing controls at width %.0f." % viewport_width)
			return false
		var touch_rects: Array[Vector2] = []
		for action in touch_actions:
			var control_layout: Dictionary = touch_layout[action]
			var left_edge: float = float(control_layout["anchor"]) * viewport_width + float(control_layout["left"])
			var right_edge: float = float(control_layout["anchor"]) * viewport_width + float(control_layout["right"])
			touch_rects.append(Vector2(left_edge, right_edge))
		for first_index in range(touch_rects.size()):
			for second_index in range(first_index + 1, touch_rects.size()):
				var first_rect: Vector2 = touch_rects[first_index]
				var second_rect: Vector2 = touch_rects[second_index]
				var horizontal_overlap := first_rect.x < second_rect.y - 0.01 and second_rect.x < first_rect.y - 0.01
				if horizontal_overlap:
					push_error("Vehicle test failed: touch controls overlap at width %.0f (indices %d and %d)." % [viewport_width, first_index, second_index])
					return false
	print("TOUCH_LAYOUT_PASS no_horizontal_overlap=true widths=720,873,959,960,1280")
	var brakes = BRAKE_SCRIPT.new()
	var differential = DIFFERENTIAL_SCRIPT.new()
	var tyre = TIRE_SCRIPT.new()
	var abs_system = ABS_SCRIPT.new()
	var tcs = TCS_SCRIPT.new()
	var clutch = CLUTCH_SCRIPT.new()
	var engine = ENGINE_SCRIPT.new()
	var transmission = TRANSMISSION_SCRIPT.new()
	var stability = STABILITY_SCRIPT.new()
	var steering = STEERING_SCRIPT.new()

	if differential.get_driven_wheel_indices(config) != [0, 1]:
		push_error("Vehicle test failed: selected Peugeot Pars profile must be FWD.")
		return false
	var rwd_config := VehicleConfig.new()
	rwd_config.drive_type = 1
	var awd_config := VehicleConfig.new()
	awd_config.drive_type = 2
	if differential.get_driven_wheel_indices(rwd_config) != [2, 3]:
		push_error("Vehicle test failed: RWD layout is not independently configurable.")
		return false
	if differential.get_driven_wheel_indices(awd_config) != [0, 1, 2, 3]:
		push_error("Vehicle test failed: AWD layout is not independently configurable.")
		return false

	if config.automatic_transmission or config.gear_ratios.size() != 5:
		push_error("Vehicle test failed: Peugeot Pars TU5 profile must be five-speed manual.")
		return false

	var expected_ratios := PackedFloat32Array([3.445, 1.85, 1.28, 0.968, 0.756])
	for gear_index in range(expected_ratios.size()):
		if absf(config.gear_ratios[gear_index] - expected_ratios[gear_index]) > 0.0001:
			push_error("Vehicle test failed: Peugeot Pars BE4 gear ratio %d does not match the documented set." % (gear_index + 1))
			return false
	if absf(config.final_drive - 4.529) > 0.0001:
		push_error("Vehicle test failed: Peugeot Pars BE4 final drive does not match the documented set.")
		return false
	if absf(config.get_gear_speed_kmh(1, 5600.0) - 41.6) > 0.5:
		push_error("Vehicle test failed: first-gear speed at the 5600 rpm power peak is incorrect.")
		return false
	if absf(config.get_gear_speed_kmh(1, config.redline_rpm) - 48.3) > 0.8:
		push_error("Vehicle test failed: first-gear redline speed must come from gearing and tyre radius, not a separate cap.")
		return false
	if absf(config.get_gear_speed_kmh(5, 5600.0) - 189.6) > 0.4:
		push_error("Vehicle test failed: fifth-gear speed derivation does not match the 5600 rpm reference.")
		return false
	var shift_cut_test := TRANSMISSION_SCRIPT.new()
	shift_cut_test.gear_index = 0
	if not shift_cut_test.shift_up(config, 0.0):
		push_error("Vehicle test failed: valid clutch-disengaged upshift was rejected.")
		return false
	if shift_cut_test.get_torque_scale(config) > 0.001:
		push_error("Vehicle test failed: manual gear change did not interrupt driveline torque.")
		return false
	shift_cut_test.update(3000.0, config.gear_shift_duration, config)
	if shift_cut_test.get_torque_scale(config) < 0.999:
		push_error("Vehicle test failed: driveline torque did not recover after the shift interval.")
		return false

	var neutral_transmission := TRANSMISSION_SCRIPT.new()
	neutral_transmission.neutral_selected = true
	if neutral_transmission.get_display_gear() != 0 or neutral_transmission.get_ratio(config) != 0.0:
		push_error("Vehicle test failed: neutral must display N and transmit no wheel torque.")
		return false
	if not neutral_transmission.shift_up(config, 0.0) or neutral_transmission.get_display_gear() != 1:
		push_error("Vehicle test failed: shifting up from neutral did not engage first gear.")
		return false

	var neutral_speed_lock := TRANSMISSION_SCRIPT.new()
	neutral_speed_lock.neutral_selected = true
	var first_gear_redline_omega := config.redline_rpm * TAU / (60.0 * config.final_drive * config.gear_ratios[0])
	if neutral_speed_lock.shift_up(config, 0.0, first_gear_redline_omega * 1.05):
		push_error("Vehicle test failed: first gear engaged from neutral at an engine over-rev road speed.")
		return false
	var overrev_lock := TRANSMISSION_SCRIPT.new()
	overrev_lock.gear_index = 4
	var fourth_gear_redline_omega := config.redline_rpm * TAU / (60.0 * config.final_drive * config.gear_ratios[3])
	if overrev_lock.shift_down(config, 0.0, fourth_gear_redline_omega * 1.05):
		push_error("Vehicle test failed: downshift would over-rev the engine.")
		return false
	if not overrev_lock.shift_down(config, 0.0, fourth_gear_redline_omega * 0.80):
		push_error("Vehicle test failed: safe downshift was incorrectly blocked.")
		return false
	var automatic_config := VehicleConfig.new()
	automatic_config.automatic_transmission = true
	automatic_config.gear_ratios = PackedFloat32Array([3.50, 1.90, 1.30, 1.00])
	var automatic_transmission := TRANSMISSION_SCRIPT.new()
	automatic_transmission.update(5800.0, 0.016, automatic_config, 1.0)
	if automatic_transmission.get_display_gear() != 2 or not automatic_transmission.last_shift_was_automatic:
		push_error("Vehicle test failed: automatic upshift did not report the correct gear event.")
		return false
	automatic_transmission.update(1500.0, 0.6, automatic_config, 0.0)
	if automatic_transmission.get_display_gear() != 1 or not automatic_transmission.last_shift_was_automatic:
		push_error("Vehicle test failed: automatic coast-down shift did not return to first gear.")
		return false
	var parking_steer: float = steering.get_max_steering_angle(0.0, config)
	var highway_steer: float = steering.get_max_steering_angle(25.0, config)
	var highway_lateral_g := 25.0 * 25.0 * tan(highway_steer) / config.wheelbase / 9.81
	if parking_steer < config.max_steering_angle - 0.001 or highway_steer >= parking_steer * 0.1:
		push_error("Vehicle test failed: steering lock is not reduced enough with speed.")
		return false
	if highway_lateral_g > config.max_lateral_acceleration_g + 0.001:
		push_error("Vehicle test failed: maximum steering request exceeds the configured lateral-g envelope.")
		return false
	if not is_equal_approx(engine.evaluate_torque(1.0, 4000.0, config), 142.0):
		push_error("Vehicle test failed: TU5 torque curve must reproduce 142 Nm at 4000 rpm.")
		return false

	# Closed throttle must create wheel-coupled negative torque in tall and low gears.
	var coast_engine := ENGINE_SCRIPT.new()
	var road_speed_mps := 50.0 / 3.6
	var road_wheel_omega := road_speed_mps / config.wheel_radius
	coast_engine.set_gear_ratio(config.gear_ratios[4])
	coast_engine.update(0.0, road_wheel_omega, 1.0, config, 1.0)
	var fifth_gear_drag_nm: float = coast_engine.engine_braking_torque_nm
	var fifth_gear_braking_force := (
		absf(coast_engine.output_torque) * config.gear_ratios[4]
		* config.final_drive * config.drivetrain_efficiency / config.wheel_radius
	)
	if coast_engine.output_torque >= -7.0:
		push_error("Vehicle test failed: fifth-gear closed-throttle overrun did not produce engine braking.")
		return false
	var below_idle_engine := ENGINE_SCRIPT.new()
	below_idle_engine.set_gear_ratio(config.gear_ratios[4])
	var low_speed_wheel_omega := (10.0 / 3.6) / config.wheel_radius
	below_idle_engine.update(0.0, low_speed_wheel_omega, 1.0, config, 1.0)
	if below_idle_engine.rpm >= config.idle_rpm or below_idle_engine.output_torque >= -5.0:
		push_error("Vehicle test failed: coupled engine RPM was clamped at idle or did not resist below-idle overrun.")
		return false
	var backward_roll_engine := ENGINE_SCRIPT.new()
	backward_roll_engine.set_gear_ratio(config.gear_ratios[4])
	backward_roll_engine.update(0.0, -road_wheel_omega, 1.0, config, 1.0, -1.0)
	if backward_roll_engine.output_torque <= 7.0:
		push_error("Vehicle test failed: engine drag did not reverse sign when the wheels rotated backward in a forward gear.")
		return false
	coast_engine.set_gear_ratio(config.gear_ratios[2])
	coast_engine.update(0.0, road_wheel_omega, 1.0, config, 1.0)
	var third_gear_braking_force := (
		absf(coast_engine.output_torque) * config.gear_ratios[2]
		* config.final_drive * config.drivetrain_efficiency / config.wheel_radius
	)
	if third_gear_braking_force <= fifth_gear_braking_force * 2.5:
		push_error("Vehicle test failed: lower gears do not provide substantially stronger engine braking than fifth gear.")
		return false
	var stationary_drag := ENGINE_SCRIPT.new()
	if stationary_drag.evaluate_engine_braking_torque(0.0, config) > 0.01:
		push_error("Vehicle test failed: a stopped engine must not create continuous driveline braking torque.")
		return false
	if stationary_drag.evaluate_engine_braking_torque(250.0, config) < 5.0:
		push_error("Vehicle test failed: engine drag did not rise from zero as the engine begins rotating.")
		return false
	var five_degree_grade_force := config.mass * 9.81 * sin(deg_to_rad(5.0))
	var representative_engine_drag := stationary_drag.evaluate_engine_braking_torque(1500.0, config)
	var first_gear_braking_force := (
		representative_engine_drag * config.gear_ratios[0]
		* config.final_drive * config.drivetrain_efficiency / config.wheel_radius
	)
	var representative_fifth_gear_braking_force := (
		representative_engine_drag * config.gear_ratios[4]
		* config.final_drive * config.drivetrain_efficiency / config.wheel_radius
	)
	if five_degree_grade_force <= 0.0 or first_gear_braking_force <= representative_fifth_gear_braking_force * 4.0:
		push_error("Vehicle test failed: incline gravity or gear-dependent engine braking comparison is invalid.")
		return false
	print("VEHICLE_ENGINE_BRAKING_PASS fifth_drag=%.1fNm fifth_force=%.1fN third_force=%.1fN" % [
		fifth_gear_drag_nm, representative_fifth_gear_braking_force, third_gear_braking_force
	])

	var left_bump := config.get_wheel_geometry_effects(0, 0.12)
	var right_bump := config.get_wheel_geometry_effects(1, 0.12)
	var left_rest := config.get_wheel_geometry_effects(0, 0.0)
	if absf(left_bump.x) < 0.005 or absf(left_bump.y) < 0.0005 or absf(left_bump.z) < 0.005:
		push_error("Vehicle test failed: suspension kinematics did not produce camber/toe/track changes.")
		return false
	if absf(left_bump.x + right_bump.x) > 0.0001 or absf(left_bump.y + right_bump.y) > 0.0001 or absf(left_bump.z + right_bump.z) > 0.0001:
		push_error("Vehicle test failed: left/right suspension kinematics are not mirrored.")
		return false
	if absf(left_rest.z) > 0.0001:
		push_error("Vehicle test failed: lateral wheel shift should be zero at reference ride travel.")
		return false

	var locked_shift := transmission.shift_up(config, 1.0)
	if locked_shift or transmission.gear_index != 0:
		push_error("Vehicle test failed: manual transmission shifted without clutch disengagement.")
		return false
	var valid_shift := transmission.shift_up(config, 0.0)
	if not valid_shift or transmission.gear_index != 1:
		push_error("Vehicle test failed: manual shift was rejected with clutch disengaged.")
		return false

	var touch_reset_root = MAIN_SCRIPT.new()
	var touch_reset_state: Dictionary = touch_reset_root.get("touch_state")
	for action in ["left", "right", "gas", "brake", "handbrake", "clutch"]:
		touch_reset_state[action] = true
	touch_reset_state["reverse"] = true
	touch_reset_root.set("touch_state", touch_reset_state)
	touch_reset_root.call("_reset_momentary_touch_controls")
	touch_reset_state = touch_reset_root.get("touch_state")
	for action in ["left", "right", "gas", "brake", "handbrake", "clutch"]:
		if bool(touch_reset_state[action]):
			push_error("Vehicle test failed: touch action %s remained held after focus loss." % action)
			touch_reset_root.free()
			return false
	if not bool(touch_reset_state["reverse"]):
		push_error("Vehicle test failed: focus reset discarded the selected reverse gear.")
		touch_reset_root.free()
		return false
	touch_reset_root.free()
	print("VEHICLE_TOUCH_FOCUS_RESET_PASS momentary_inputs_cleared=true reverse_selection_preserved=true")

	if absf(VEHICLE_SCRIPT.apply_gamepad_stick_deadzone(0.08)) > 0.0001:
		push_error("Vehicle test failed: gamepad steering noise inside the deadzone was not removed.")
		return false
	var expected_axis := (0.64 - 0.14) / (1.0 - 0.14)
	if absf(VEHICLE_SCRIPT.apply_gamepad_stick_deadzone(0.64) - expected_axis) > 0.001:
		push_error("Vehicle test failed: gamepad steering deadzone did not preserve the remaining axis range.")
		return false
	if absf(VEHICLE_SCRIPT.apply_gamepad_stick_deadzone(-1.0) + 1.0) > 0.001:
		push_error("Vehicle test failed: gamepad full-left steering was not preserved.")
		return false
	if absf(VEHICLE_SCRIPT.apply_gamepad_stick_deadzone(-0.08)) > 0.0001:
		push_error("Vehicle test failed: camera stick drift inside the deadzone was not removed.")
		return false
	print("VEHICLE_GAMEPAD_DEADZONE_PASS steering=true camera=true full_range=true")

	var reverse_input_state: Dictionary = {
		"touch_previous": false,
		"requested": false,
		"key_previous": false,
		"pad_previous": false
	}
	if not VEHICLE_SCRIPT.resolve_reverse_request(true, false, false, reverse_input_state):
		push_error("Vehicle test failed: keyboard reverse press did not enable reverse.")
		return false
	if not VEHICLE_SCRIPT.resolve_reverse_request(true, false, false, reverse_input_state):
		push_error("Vehicle test failed: holding reverse toggled the request more than once.")
		return false
	if not VEHICLE_SCRIPT.resolve_reverse_request(false, false, false, reverse_input_state):
		push_error("Vehicle test failed: releasing the keyboard key cancelled the selected reverse gear.")
		return false
	if VEHICLE_SCRIPT.resolve_reverse_request(true, false, false, reverse_input_state):
		push_error("Vehicle test failed: a second keyboard press did not toggle back to forward.")
		return false
	if not VEHICLE_SCRIPT.resolve_reverse_request(false, true, false, reverse_input_state) or not VEHICLE_SCRIPT.resolve_reverse_request(false, false, false, reverse_input_state):
		push_error("Vehicle test failed: gamepad reverse request did not latch.")
		return false
	if not VEHICLE_SCRIPT.resolve_reverse_request(false, false, true, reverse_input_state):
		push_error("Vehicle test failed: mobile reverse toggle did not enable reverse.")
		return false
	if VEHICLE_SCRIPT.resolve_reverse_request(false, false, false, reverse_input_state):
		push_error("Vehicle test failed: mobile reverse toggle did not disable reverse.")
		return false
	print("VEHICLE_REVERSE_INPUT_PASS keyboard_toggle=true gamepad_latch=true mobile_toggle=true")
	

	var direction_test := TRANSMISSION_SCRIPT.new()
	direction_test.select_reverse(true, 4.0, 0.0, config)
	if not direction_test.direction_change_pending or direction_test.reverse_selected:
		push_error("Vehicle test failed: reverse engaged before the car stopped.")
		return false
	if direction_test.shift_up(config, 0.0):
		push_error("Vehicle test failed: manual shifting was allowed during a direction change.")
		return false
	direction_test.select_reverse(true, 0.10, 0.0, config)
	if direction_test.direction_change_pending or not direction_test.reverse_selected or direction_test.get_ratio(config) >= 0.0:
		push_error("Vehicle test failed: reverse gear did not engage at standstill with a negative ratio.")
		return false
	direction_test.select_reverse(false, -2.0, 0.0, config)
	if not direction_test.direction_change_pending or not direction_test.reverse_selected:
		push_error("Vehicle test failed: forward gear engaged while the car was still rolling backward.")
		return false
	direction_test.select_reverse(false, 0.10, 0.0, config)
	if direction_test.direction_change_pending or direction_test.reverse_selected or direction_test.get_ratio(config) <= 0.0:
		push_error("Vehicle test failed: forward gear did not return after a complete stop.")
		return false

	var front_service := brakes.get_wheel_brake_torques(1.0, 0.0, 0, config)
	var rear_service := brakes.get_wheel_brake_torques(1.0, 0.0, 2, config)
	var front_handbrake := brakes.get_wheel_brake_torques(0.0, 1.0, 0, config)
	var rear_handbrake := brakes.get_wheel_brake_torques(0.0, 1.0, 2, config)
	if front_service.x <= 0.0 or rear_service.x <= 0.0 or front_handbrake.y != 0.0 or rear_handbrake.y <= 0.0:
		push_error("Vehicle test failed: service brake / rear handbrake axle split is invalid.")
		return false

	var dry: Vector2 = tyre.calculate_forces(0.22, 0.12, 2900.0, config, 1.0)
	var wet: Vector2 = tyre.calculate_forces(0.22, 0.12, 2900.0, config, 0.45)
	if dry.length() <= wet.length() or dry.length() > config.tire_peak_friction * 2900.0 * 1.02:
		push_error("Vehicle test failed: combined-slip tyre friction envelope is invalid.")
		return false
	if abs_system.brake_scale(0.65, config) >= 1.0 or abs_system.brake_scale(0.0, config) != 1.0:
		push_error("Vehicle test failed: ABS lock-slip modulation is invalid.")
		return false
	if tcs.torque_scale(0.75, config) >= 1.0 or tcs.torque_scale(0.0, config) != 1.0:
		push_error("Vehicle test failed: TCS torque modulation is invalid.")
		return false

	clutch.update(0.0, config, 0.1, 1.0, 0.70)
	var launch: float = clutch.engagement
	clutch.update(8.0, config, 0.5, 1.0, 0.70)
	if launch <= 0.0 or clutch.engagement <= launch:
		push_error("Vehicle test failed: launch clutch engagement progression is invalid.")
		return false
	var coast_clutch := CLUTCH_SCRIPT.new()
	coast_clutch.update(1.0, config, 0.20, 1.0, 0.0)
	if coast_clutch.engagement < 0.99:
		push_error("Vehicle test failed: closed-throttle coasting did not fully reconnect the clutch.")
		return false
	var released_clutch := CLUTCH_SCRIPT.new()
	released_clutch.update(4.0, config, 0.20, 0.0, 0.0)
	if released_clutch.engagement > 0.01:
		push_error("Vehicle test failed: a pressed clutch pedal did not disengage the clutch while coasting.")
		return false

	if not VehiclePhysics.should_apply_idle_clutch_assist(0.10, 1.0, 0.0, 0.0, config):
		push_error("Vehicle test failed: brake-held near-stop clutch assistance was not available.")
		return false
	if VehiclePhysics.should_apply_idle_clutch_assist(0.50, 1.0, 0.0, 0.0, config):
		push_error("Vehicle test failed: clutch assistance disconnected the engine while the vehicle was still rolling.")
		return false
	if VehiclePhysics.should_apply_idle_clutch_assist(0.0, 0.0, 0.0, 0.0, config):
		push_error("Vehicle test failed: clutch assistance disconnected the engine without a brake input.")
		return false

	var driven_wheel_test_indices: Array[int] = [0, 1]
	var airborne_wheels: Array = []
	for angular_speed in [12.0, 8.0]:
		var airborne_wheel = WHEEL_STATE_SCRIPT.new()
		airborne_wheel.is_grounded = false
		airborne_wheel.angular_velocity = angular_speed
		airborne_wheels.append(airborne_wheel)
	var airborne_driveline_speed := VehiclePhysics.average_driven_wheel_speeds(airborne_wheels, driven_wheel_test_indices)
	if absf(airborne_driveline_speed.x - 10.0) > 0.001 or absf(airborne_driveline_speed.y - 10.0) > 0.001:
		push_error("Vehicle test failed: airborne driven-wheel spin was excluded from engine coupling or gear safety.")
		return false

	var counter_rotating_wheels: Array = []
	var positive_wheel = WHEEL_STATE_SCRIPT.new()
	positive_wheel.angular_velocity = 12.0
	var negative_wheel = WHEEL_STATE_SCRIPT.new()
	negative_wheel.angular_velocity = -8.0
	counter_rotating_wheels.append(positive_wheel)
	counter_rotating_wheels.append(negative_wheel)
	var signed_driveline_speed := VehiclePhysics.average_driven_wheel_speeds(counter_rotating_wheels, driven_wheel_test_indices)
	if absf(signed_driveline_speed.x - 2.0) > 0.001 or absf(signed_driveline_speed.y - 2.0) > 0.001:
		push_error("Vehicle test failed: open differential did not use mean signed axle speed for engine RPM.")
		return false

	var reverse_spin_braked := VehiclePhysics.apply_wheel_brake_torque(-10.0, 12.0, 1.0, 0.5, -8.0, 1.0)
	if absf(reverse_spin_braked - -4.0) > 0.001:
		push_error("Vehicle test failed: braking did not oppose the post-drive wheel rotation after its direction changed.")
		return false
	var wheel_braked_to_stop := VehiclePhysics.apply_wheel_brake_torque(-2.0, 12.0, 1.0, 0.5, -1.0, -2.0)
	if not is_zero_approx(wheel_braked_to_stop):
		push_error("Vehicle test failed: wheel brake integration crossed through zero instead of stopping the wheel.")
		return false

	# Oversteer on a right-hand turn brakes the outside front-left wheel.
	var oversteer_brakes: Array[float] = stability.get_selective_brake_torques(-0.5, -1.0, 0.35, 0.0, config, 4)
	if oversteer_brakes[0] <= 0.0 or oversteer_brakes[1] > 0.0 or oversteer_brakes[2] > 0.0 or oversteer_brakes[3] > 0.0:
		push_error("Vehicle test failed: ESC oversteer wheel selection is invalid.")
		return false
	# Understeer must not receive an artificial inside-rear yaw-assist brake.
	var understeer_brakes: Array[float] = stability.get_selective_brake_torques(-0.5, -0.1, 0.04, 0.0, config, 4)
	for brake_torque in understeer_brakes:
		if brake_torque > 0.01:
			push_error("Vehicle test failed: ESC added an extra yaw impulse during understeer.")
			return false
	var handbrake_override: Array[float] = stability.get_selective_brake_torques(-0.5, -1.0, 0.35, 1.0, config, 4)
	if handbrake_override[0] != 0.0 or handbrake_override[1] != 0.0 or handbrake_override[2] != 0.0 or handbrake_override[3] != 0.0:
		push_error("Vehicle test failed: ESC is fighting intentional handbrake input.")
		return false

	print("VEHICLE_STATIC_SYSTEMS_PASS profiles=FWD_RWD_AWD engine_curve=TU5_142Nm gearbox=manual_5MT suspension_kinematics=camber_toe_track ESC=selective ABS=TCS=combined_slip")
	return true

func _run_vehicle_test() -> void:
	var config: VehicleConfig = PARS_TU5_CONFIG
	if config == null or not _check_static_systems(config):
		quit(1)
		return

	var world := Node3D.new()
	world.name = "VehiclePhysicsTestWorld"
	root.add_child(world)
	var floor := StaticBody3D.new()
	floor.name = "TestAsphalt"
	floor.set_meta("surface_friction", 1.0)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(80.0, 0.2, 400.0)
	floor_shape.shape = floor_box
	floor.add_child(floor_shape)
	floor.position.y = -0.1
	world.add_child(floor)

	var vehicle := RigidBody3D.new()
	vehicle.name = "PhysicsTestVehicle"
	vehicle.set_script(VEHICLE_SCRIPT)
	vehicle.position = Vector3(0.0, 0.96, 40.0)
	var chassis_shape := CollisionShape3D.new()
	var chassis_box := BoxShape3D.new()
	chassis_box.size = Vector3(1.95, 0.62, 4.15)
	chassis_shape.shape = chassis_box
	vehicle.add_child(chassis_shape)
	world.add_child(vehicle)

	for i in range(180):
		await physics_frame
	var resting: Dictionary = vehicle.call("get_physics_debug_data")
	var grounded := int(resting.get("grounded_wheels", 0))
	if grounded != 4:
		push_error("Vehicle test failed: expected four grounded tyres, got %d." % grounded)
		quit(1)
		return
	var resting_wheels: Array = resting.get("wheels", [])
	var total_load := 0.0
	for wheel in resting_wheels:
		total_load += float(wheel.get("normal_load", 0.0))
	var weight := config.mass * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	if total_load < weight * 0.95 or total_load > weight * 1.05:
		push_error("Vehicle test failed: dynamic normal load %.0fN does not match vehicle weight %.0fN." % [total_load, weight])
		quit(1)
		return
	var static_front := float(resting.get("front_normal_load", 0.0))
	var static_rear := float(resting.get("rear_normal_load", 0.0))
	var idle_speed_kmh := float(vehicle.call("get_speed_kmh"))
	if idle_speed_kmh > 0.20 or bool(resting.get("idle_clutch_assist", false)):
		push_error("Vehicle test failed: neutral should prevent idle creep without using an in-gear clutch assist (%.3f km/h)." % idle_speed_kmh)
		quit(1)
		return
	for wheel_data in resting.get("wheels", []):
		if absf(float(wheel_data.get("angular_velocity", 0.0))) > 0.5:
			push_error("Vehicle test failed: a wheel is still spinning while the vehicle is stationary.")
			quit(1)
			return
	var expected_com_z := (0.5 - config.static_front_weight_fraction) * config.wheelbase
	if absf(vehicle.center_of_mass.z - expected_com_z) > 0.001:
		push_error("Vehicle test failed: longitudinal centre of mass was not derived from axle load distribution.")
		quit(1)
		return
	print("STATIC_LOAD_DIAGNOSTIC front=%.1f rear=%.1f ratio=%.4f target=%.4f accel_long=%.3f accel_lat=%.3f" % [
		static_front, static_rear, static_front / maxf(total_load, 1.0),
		config.static_front_weight_fraction,
		float(resting.get("longitudinal_acceleration", 0.0)),
		float(resting.get("lateral_acceleration", 0.0))
	])
	if static_front <= static_rear or absf(static_front / maxf(total_load, 1.0) - config.static_front_weight_fraction) > 0.03:
		push_error("Vehicle test failed: static axle load distribution does not match the selected profile.")
		quit(1)
		return

	vehicle.call("set_touch_input", 0.0, 0.0, 0.0, 0.0, 1.0)
	for i in range(40):
		await physics_frame
	if not bool(vehicle.call("shift_up")):
		push_error("Vehicle test failed: manual Peugeot did not engage first gear from neutral with the clutch pedal pressed.")
		quit(1)
		return
	vehicle.call("set_touch_input", 0.0, 0.75, 0.0)
	for i in range(180):
		await physics_frame
	var accelerating: Dictionary = vehicle.call("get_physics_debug_data")
	var accel_front := float(accelerating.get("front_normal_load", 0.0))
	var accel_rear := float(accelerating.get("rear_normal_load", 0.0))
	var acceleration_speed_kmh := float(vehicle.call("get_speed_kmh"))
	if acceleration_speed_kmh < 5.0:
		push_error("Vehicle test failed: throttle did not build road speed (%.2f km/h)." % acceleration_speed_kmh)
		quit(1)
		return
	if accel_front >= static_front - 10.0 or accel_rear <= static_rear + 10.0:
		push_error("Vehicle test failed: acceleration did not transfer load rearward.")
		quit(1)
		return
	var accelerating_wheels: Array = accelerating.get("wheels", [])
	if accelerating_wheels.size() != 4:
		push_error("Vehicle test failed: four wheel states were not reported during motion.")
		quit(1)
		return
	for wheel_index in range(4):
		var wheel_data: Dictionary = accelerating_wheels[wheel_index]
		if not bool(wheel_data.get("grounded", false)) or absf(float(wheel_data.get("angular_velocity", 0.0))) < 0.5:
			push_error("Vehicle test failed: wheel %d is not physically rolling with the moving vehicle." % wheel_index)
			quit(1)
			return

	vehicle.call("set_touch_input", 0.65, 0.35, 0.0)
	for i in range(50):
		await physics_frame
	var cornering: Dictionary = vehicle.call("get_physics_debug_data")
	var cornering_side_delta := absf(
		float(cornering.get("left_normal_load", 0.0))
		- float(cornering.get("right_normal_load", 0.0))
	)
	if absf(float(cornering.get("lateral_acceleration", 0.0))) < 0.05 or cornering_side_delta < 5.0:
		push_error("Vehicle test failed: cornering did not produce measurable lateral load transfer.")
		quit(1)
		return
	if float(cornering.get("left_normal_load", 0.0)) <= float(cornering.get("right_normal_load", 0.0)):
		push_error("Vehicle test failed: a right-hand turn did not load the outside left wheels.")
		quit(1)
		return

	vehicle.call("set_touch_input", 0.0, 0.0, 1.0)
	for i in range(24):
		await physics_frame
	var braking: Dictionary = vehicle.call("get_physics_debug_data")
	if float(braking.get("front_normal_load", 0.0)) <= float(cornering.get("front_normal_load", 0.0)):
		push_error("Vehicle test failed: braking did not transfer load forward.")
		quit(1)
		return
	for i in range(96):
		await physics_frame
	var stopped_speed := float(vehicle.call("get_speed_kmh"))
	if stopped_speed >= float(accelerating.get("speed_mps", 0.0)) * 3.6:
		push_error("Vehicle test failed: service brakes did not reduce speed.")
		quit(1)
		return

	vehicle.call("set_touch_input", 0.0, 0.0, 0.0, 1.0)
	for i in range(18):
		await physics_frame
	var handbrake_data: Dictionary = vehicle.call("get_physics_debug_data")
	var handbrake_wheels: Array = handbrake_data.get("wheels", [])
	if float(handbrake_wheels[0].get("handbrake_torque", 0.0)) > 0.01 or float(handbrake_wheels[2].get("handbrake_torque", 0.0)) <= 0.0:
		push_error("Vehicle test failed: handbrake is not isolated to the rear axle.")
		quit(1)
		return

	# At 1 km/h, full steering must produce a gentle arc, never a near-stationary pivot spin.
	var low_speed_forward := -vehicle.global_transform.basis.z.normalized()
	var crawl_speed_mps := 1.0 / 3.6
	vehicle.linear_velocity = low_speed_forward * crawl_speed_mps
	vehicle.angular_velocity = Vector3.ZERO
	# Keep wheel rotation consistent with the manually seeded chassis road speed.
	# Without this, leftover wheel momentum from the previous brake test contaminates coast-down.
	var physics_system: Object = vehicle.get("_physics_system")
	var wheel_states: Array = physics_system.get("_wheels")
	var crawl_wheel_angular_speed := crawl_speed_mps / config.wheel_radius
	for wheel_state in wheel_states:
		wheel_state.set("angular_velocity", crawl_wheel_angular_speed)
		wheel_state.set("filtered_slip_ratio", 0.0)
		wheel_state.set("filtered_slip_angle", 0.0)
	vehicle.call("set_touch_input", 1.0, 0.0, 0.0)
	var low_speed_start_forward := -vehicle.global_transform.basis.z.normalized()
	for i in range(90):
		await physics_frame
	var low_speed_end_forward := -vehicle.global_transform.basis.z.normalized()
	var low_speed_heading_change := acos(clampf(
		low_speed_start_forward.dot(low_speed_end_forward), -1.0, 1.0
	))
	var low_speed_yaw_rate := absf(vehicle.angular_velocity.dot(Vector3.UP))
	if low_speed_heading_change > deg_to_rad(45.0) or low_speed_yaw_rate > 0.75:
		push_error("Vehicle test failed: low-speed steering caused an excessive pivot spin (heading %.1f deg, yaw %.2f rad/s)." % [rad_to_deg(low_speed_heading_change), low_speed_yaw_rate])
		quit(1)
		return
	vehicle.call("set_touch_input", 0.0, 0.0, 0.0)
	# Let the steering rack return to centre before measuring straight-line coast-down.
	for i in range(90):
		await physics_frame
	var coast_forward := -vehicle.global_transform.basis.z.normalized()
	vehicle.linear_velocity = coast_forward * (1.0 / 3.6)
	vehicle.angular_velocity = Vector3.ZERO
	var coast_physics_system: Object = vehicle.get("_physics_system")
	var coast_wheel_states: Array = coast_physics_system.get("_wheels")
	for wheel_state in coast_wheel_states:
		var wheel_forward: Vector3 = (-vehicle.global_transform.basis.z).rotated(
			vehicle.global_transform.basis.y,
			-float(wheel_state.get("steer_angle"))
		).normalized()
		var wheel_normal: Vector3 = wheel_state.get("contact_normal").normalized()
		wheel_forward = (wheel_forward - wheel_normal * wheel_forward.dot(wheel_normal)).normalized()
		var contact_position: Vector3 = wheel_state.get("contact_position")
		var point_velocity: Vector3 = vehicle.get_velocity_at_local_position(vehicle.to_local(contact_position))
		var longitudinal_speed := point_velocity.dot(wheel_forward)
		wheel_state.set("angular_velocity", longitudinal_speed / config.wheel_radius)
		wheel_state.set("filtered_slip_ratio", 0.0)
		wheel_state.set("filtered_slip_angle", 0.0)
	# A correctly coupled tyre rolling-resistance torque should settle this crawl naturally.
	for i in range(180):
		await physics_frame
	var crawl_coast_speed_kmh := float(vehicle.call("get_speed_kmh"))
	if crawl_coast_speed_kmh > 0.25:
		var coast_data: Dictionary = vehicle.call("get_physics_debug_data")
		var wheel_diagnostics: Array[String] = []
		for wheel_data: Dictionary in coast_data.get("wheels", []):
			wheel_diagnostics.append("W%d vx=%.3f omega=%.3f Fx=%.1f drive=%.1f slip=%.4f filtered=%.4f" % [
				int(wheel_data.get("index", 0)) + 1,
				float(wheel_data.get("longitudinal_speed", 0.0)),
				float(wheel_data.get("angular_velocity", 0.0)),
				float(wheel_data.get("longitudinal_force", 0.0)),
				float(wheel_data.get("drive_torque", 0.0)),
				float(wheel_data.get("slip_ratio", 0.0)),
				float(wheel_data.get("filtered_slip_ratio", 0.0))
			])
		push_error("Vehicle test failed: tyre rolling resistance did not settle a 1 km/h crawl within three seconds (%.2f km/h); engine_torque=%.1f clutch=%.3f idle_assist=%s wheels=%s." % [
			crawl_coast_speed_kmh,
			float(coast_data.get("engine_torque", 0.0)),
			float(coast_data.get("clutch_engagement", 0.0)),
			str(coast_data.get("idle_clutch_assist", false)),
			", ".join(wheel_diagnostics)
		])
		quit(1)
		return

	# Exercise the complete FWD direction-change path: brake, engage reverse,
	# drive backward, then brake again before restoring forward gear.
	vehicle.set_physics_process(false)
	var reverse_system: VehiclePhysics = vehicle.get("_physics_system")
	var reverse_forward := -vehicle.global_transform.basis.z.normalized()
	vehicle.linear_velocity = reverse_forward * 6.0
	vehicle.angular_velocity = Vector3.ZERO
	var reverse_wheels: Array = reverse_system.get("_wheels")
	for wheel_state in reverse_wheels:
		wheel_state.set("angular_velocity", 6.0 / config.wheel_radius)
		wheel_state.set("filtered_slip_ratio", 0.0)
		wheel_state.set("filtered_slip_angle", 0.0)
	reverse_system.set_inputs(0.0, 0.70, 0.0, 0.0, true, 0.0)
	for i in range(6):
		await physics_frame
	var direction_braking: Dictionary = vehicle.call("get_physics_debug_data")
	if not bool(direction_braking.get("direction_change_pending", false)) or int(direction_braking.get("gear", 0)) == -1:
		push_error("Vehicle test failed: reverse shift did not wait for the forward-moving vehicle to stop.")
		quit(1)
		return
	var braking_wheels: Array = direction_braking.get("wheels", [])
	if braking_wheels.size() != 4 or float(braking_wheels[0].get("service_brake_torque", 0.0)) <= 0.0:
		push_error("Vehicle test failed: direction change did not apply service braking.")
		quit(1)
		return

	for i in range(210):
		await physics_frame
	var reverse_drive: Dictionary = vehicle.call("get_physics_debug_data")
	var reverse_speed := float(reverse_drive.get("signed_speed_mps", 0.0))
	var reverse_drive_wheels: Array = reverse_drive.get("wheels", [])
	if int(reverse_drive.get("gear", 0)) != -1 or reverse_speed > -0.5:
		push_error("Vehicle test failed: reverse throttle did not propel the car backward (gear=%s signed_speed=%.2f)." % [str(reverse_drive.get("gear")), reverse_speed])
		quit(1)
		return
	if float(reverse_drive_wheels[0].get("drive_torque", 0.0)) >= 0.0 or float(reverse_drive_wheels[1].get("drive_torque", 0.0)) >= 0.0:
		push_error("Vehicle test failed: reverse FWD torque was not sent to the front axle with a negative sign.")
		quit(1)
		return
	if absf(float(reverse_drive_wheels[2].get("drive_torque", 0.0))) > 0.01 or absf(float(reverse_drive_wheels[3].get("drive_torque", 0.0))) > 0.01:
		push_error("Vehicle test failed: reverse torque leaked to the undriven rear axle.")
		quit(1)
		return

	reverse_system.set_inputs(0.0, 0.65, 0.0, 0.0, false, 0.0)
	for i in range(210):
		await physics_frame
	var forward_drive: Dictionary = vehicle.call("get_physics_debug_data")
	if int(forward_drive.get("gear", 0)) != 1 or float(forward_drive.get("signed_speed_mps", 0.0)) < 0.5:
		push_error("Vehicle test failed: forward drive did not resume after braking to a stop from reverse.")
		quit(1)
		return

	print("VEHICLE_DIRECTION_CHANGE_PASS forward_stop=verified reverse_FWD_torque=verified reverse_to_forward_stop=verified")
	print("VEHICLE_PHYSICS_TEST_PASS grounded=%d weight=%.0fN static_F/R=%.0f/%.0fN accel_F/R=%.0f/%.0fN brake_speed=%.1fkmh" % [
		grounded, total_load, static_front, static_rear,
		accel_front, accel_rear, stopped_speed
	])
	quit(0)
