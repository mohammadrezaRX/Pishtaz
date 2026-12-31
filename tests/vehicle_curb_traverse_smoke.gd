extends SceneTree

const VEHICLE_SCRIPT = preload("res://scripts/Vehicle/VehicleController.gd")
const PARS_TU5_CONFIG = preload("res://scripts/Vehicle/Configs/peugeot_pars_tu5_be4.tres")

const CURB_CENTER_Z := -3.8
const CURB_DEPTH := 0.6
const CURB_HEIGHT := 0.2

func _initialize() -> void:
	call_deferred("_run_curb_traversal_test")

func _run_curb_traversal_test() -> void:
	var world := Node3D.new()
	world.name = "VehicleCurbTraversalWorld"
	root.add_child(world)

	var floor := StaticBody3D.new()
	floor.name = "CurbTestRoad"
	floor.set_meta("surface_friction", 1.0)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(80.0, 0.2, 200.0)
	floor_shape.shape = floor_box
	floor.add_child(floor_shape)
	floor.position = Vector3(0.0, -0.1, -15.0)
	world.add_child(floor)

	var curb := StaticBody3D.new()
	curb.name = "TestCurb"
	curb.set_meta("surface_friction", 1.0)
	var curb_shape := CollisionShape3D.new()
	var curb_box := BoxShape3D.new()
	curb_box.size = Vector3(8.0, CURB_HEIGHT, CURB_DEPTH)
	curb_shape.shape = curb_box
	curb.add_child(curb_shape)
	curb.position = Vector3(0.0, CURB_HEIGHT * 0.5, CURB_CENTER_Z)
	world.add_child(curb)

	var vehicle := RigidBody3D.new()
	vehicle.name = "CurbTraversalVehicle"
	vehicle.set_script(VEHICLE_SCRIPT)
	vehicle.position = Vector3(0.0, 0.96, 0.0)
	var chassis_shape := CollisionShape3D.new()
	var chassis_box := BoxShape3D.new()
	chassis_box.size = Vector3(1.95, 0.62, 4.15)
	chassis_shape.shape = chassis_box
	vehicle.add_child(chassis_shape)
	world.add_child(vehicle)

	for frame in range(180):
		await physics_frame

	var resting: Dictionary = vehicle.call("get_physics_debug_data")
	if int(resting.get("grounded_wheels", 0)) != 4:
		push_error("Vehicle curb test failed: car did not settle on four tyres before the run.")
		quit(1)
		return

	var physics_system: Object = vehicle.get("_physics_system")
	if physics_system == null:
		push_error("Vehicle curb test failed: vehicle physics system is missing.")
		quit(1)
		return
	var wheel_states: Array = physics_system.get("_wheels")
	if wheel_states.size() != 4:
		push_error("Vehicle curb test failed: four wheel states are not available.")
		quit(1)
		return
	# The Pars configuration uses a manual gearbox and starts in neutral.
	# Depress the clutch, let the clutch state update, select first, then
	# release the pedal before applying throttle.
	vehicle.call("set_touch_input", 0.0, 0.0, 0.0, 0.0, 1.0)
	for frame in range(40):
		await physics_frame
	if not bool(vehicle.call("shift_up")):
		push_error("Vehicle curb test failed: could not select first gear from neutral with clutch depressed.")
		quit(1)
		return
	for frame in range(24):
		await physics_frame
	vehicle.call("set_touch_input", 0.0, 0.70, 0.0, 0.0, 0.0)
	var saw_front_on_curb := false
	var saw_rear_on_curb := false
	var max_front_contacts := 0
	var max_rear_contacts := 0
	var max_front_contact_y := -INF
	var max_rear_contact_y := -INF
	var min_speed_kmh := 0.0
	var completed := false
	var curb_min_z := CURB_CENTER_Z - CURB_DEPTH * 0.5
	var curb_max_z := CURB_CENTER_Z + CURB_DEPTH * 0.5

	for frame in range(600):
		await physics_frame
		var front_contacts := 0
		var rear_contacts := 0
		for wheel_index in range(4):
			var wheel = wheel_states[wheel_index]
			if not bool(wheel.get("is_grounded")):
				continue
			var contact: Vector3 = wheel.get("contact_position")
			if contact.y >= CURB_HEIGHT - 0.03 and contact.z >= curb_min_z - 0.02 and contact.z <= curb_max_z + 0.02:
				if wheel_index < 2:
					front_contacts += 1
				else:
					rear_contacts += 1
		max_front_contacts = maxi(max_front_contacts, front_contacts)
		max_rear_contacts = maxi(max_rear_contacts, rear_contacts)
		if front_contacts > 0:
			for wheel_index in range(2):
				var wheel = wheel_states[wheel_index]
				if bool(wheel.get("is_grounded")):
					var contact: Vector3 = wheel.get("contact_position")
					if contact.y >= CURB_HEIGHT - 0.03:
						max_front_contact_y = maxf(max_front_contact_y, contact.y)
		if rear_contacts > 0:
			for wheel_index in range(2, 4):
				var wheel = wheel_states[wheel_index]
				if bool(wheel.get("is_grounded")):
					var contact: Vector3 = wheel.get("contact_position")
					if contact.y >= CURB_HEIGHT - 0.03:
						max_rear_contact_y = maxf(max_rear_contact_y, contact.y)
		if front_contacts == 2:
			saw_front_on_curb = true
		if rear_contacts == 2:
			saw_rear_on_curb = true
		min_speed_kmh = float(vehicle.call("get_speed_kmh"))
		if saw_front_on_curb and saw_rear_on_curb and vehicle.global_position.z < CURB_CENTER_Z - 3.0:
			completed = true
			break

	vehicle.call("set_touch_input", 0.0, 0.0, 1.0)
	for frame in range(30):
		await physics_frame

	if not saw_front_on_curb:
		var front_diagnostics: Array[Dictionary] = []
		for wheel_index in range(2):
			var wheel = wheel_states[wheel_index]
			front_diagnostics.append({
				"grounded": wheel.get("is_grounded"),
				"contact": wheel.get("contact_position"),
				"suspension": wheel.get("suspension_length"),
				"normal_load": wheel.get("normal_load"),
				"slip": wheel.get("filtered_slip_ratio")
			})
		push_error("Vehicle curb test failed: front axle never established contact on the curb top. max_contacts=%d max_top_y=%.3f final_z=%.2f speed=%.2f wheels=%s" % [
			max_front_contacts, max_front_contact_y, vehicle.global_position.z, min_speed_kmh, str(front_diagnostics)
		])
		quit(1)
		return
	if not saw_rear_on_curb:
		push_error("Vehicle curb test failed: rear axle never established contact on the curb top. max_contacts=%d max_top_y=%.3f final_z=%.2f speed=%.2f" % [
			max_rear_contacts, max_rear_contact_y, vehicle.global_position.z, min_speed_kmh
		])
		quit(1)
		return
	if not completed:
		push_error("Vehicle curb test failed: full vehicle did not clear the curb. final_z=%.2f speed=%.2fkmh" % [
			vehicle.global_position.z,
			min_speed_kmh
		])
		quit(1)
		return
	if min_speed_kmh < 2.0:
		push_error("Vehicle curb test failed: vehicle lost nearly all road speed while traversing the curb.")
		quit(1)
		return

	print("VEHICLE_CURB_TRAVERSE_PASS front_axle=true rear_axle=true final_z=%.2f speed=%.2fkmh curb_height=%.2fm" % [
		vehicle.global_position.z,
		min_speed_kmh,
		CURB_HEIGHT
	])
	quit(0)
