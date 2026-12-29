extends RefCounted
class_name VehicleSuspension

func update_wheel(chassis: RigidBody3D, config: VehicleConfig, wheel: VehicleWheelState, delta: float) -> void:
	var chassis_up := chassis.global_transform.basis.y.normalized()
	var mount_world: Vector3 = chassis.global_transform * config.wheel_positions[wheel.index]
	# Apply the previous step's small lateral migration before sampling this step's road contact.
	mount_world += chassis.global_transform.basis.x.normalized() * wheel.lateral_offset
	var ray_length := config.suspension_rest_length + config.suspension_droop + config.wheel_radius
	var query := PhysicsRayQueryParameters3D.create(mount_world, mount_world - chassis_up * ray_length)
	query.collision_mask = chassis.collision_mask
	query.exclude = [chassis.get_rid()]
	query.collide_with_areas = false
	var space_state := chassis.get_world_3d().direct_space_state
	var hit: Dictionary = space_state.intersect_ray(query)

	# A vertical ray can miss the top of a kerb while the wheel is still just
	# behind its edge. Probe a short distance in the actual rolling direction,
	# from slightly above the tyre, so small raised surfaces become suspension
	# contacts before the chassis collider reaches the vertical face.
	var step_height := maxf(config.wheel_step_height, 0.0)
	var probe_distance := maxf(config.wheel_step_probe_distance, 0.0)
	if step_height > 0.0 and probe_distance > 0.0:
		var wheel_forward := -chassis.global_transform.basis.z
		wheel_forward = wheel_forward.rotated(chassis_up, -wheel.steer_angle)
		wheel_forward = (wheel_forward - chassis_up * wheel_forward.dot(chassis_up)).normalized()
		var travel_sign := signf(chassis.linear_velocity.dot(wheel_forward))
		if absf(chassis.linear_velocity.dot(wheel_forward)) < 0.2:
			travel_sign = -1.0 if wheel.angular_velocity < -0.5 else 1.0
		wheel_forward *= travel_sign
		var probe_start := mount_world + wheel_forward * probe_distance + chassis_up * step_height
		var probe_end := probe_start - chassis_up * (ray_length + step_height)
		var probe_query := PhysicsRayQueryParameters3D.create(probe_start, probe_end)
		probe_query.collision_mask = chassis.collision_mask
		probe_query.exclude = [chassis.get_rid()]
		probe_query.collide_with_areas = false
		var probe_hit: Dictionary = space_state.intersect_ray(probe_query)
		if not probe_hit.is_empty():
			var probe_contact: Vector3 = probe_hit["position"]
			var probe_suspension_distance := maxf((mount_world - probe_contact).dot(chassis_up), 0.0)
			var probe_suspension_length := probe_suspension_distance - config.wheel_radius
			var probe_in_range := (
				probe_suspension_length >= -0.02
				and probe_suspension_length <= config.suspension_rest_length + config.suspension_droop + 0.02
			)
			var use_probe := hit.is_empty()
			if not hit.is_empty():
				var primary_contact: Vector3 = hit["position"]
				var height_gain := (probe_contact - primary_contact).dot(chassis_up)
				use_probe = height_gain > 0.025 and height_gain <= step_height + 0.025
			if use_probe and probe_in_range:
				hit = probe_hit

	wheel.is_grounded = not hit.is_empty()
	wheel.normal_load = 0.0
	wheel.surface_friction_scale = 1.0
	wheel.suspension_velocity = 0.0
	if hit.is_empty():
		wheel.previous_compression = move_toward(wheel.previous_compression, -config.suspension_droop, delta * 4.0)
		wheel.suspension_compression = -config.suspension_droop
		wheel.suspension_length = config.suspension_rest_length + config.suspension_droop
		var droop_geometry := config.get_wheel_geometry_effects(wheel.index, -config.suspension_droop)
		wheel.camber_angle = droop_geometry.x
		wheel.toe_angle = droop_geometry.y
		wheel.lateral_offset = droop_geometry.z
		return

	var contact: Vector3 = hit["position"]
	# Suspension travel is measured along the strut axis. Step-probe contacts are
	# intentionally ahead of the wheel, so Euclidean distance would add the probe
	# offset and falsely report extra droop.
	var distance := maxf((mount_world - contact).dot(chassis_up), 0.0)
	var suspension_length := clampf(distance - config.wheel_radius, 0.0, config.suspension_rest_length + config.suspension_droop)
	var compression := clampf(config.suspension_rest_length - suspension_length, -config.suspension_droop, config.suspension_max_compression)
	var compression_velocity := (compression - wheel.previous_compression) / maxf(delta, 0.0001)
	wheel.suspension_velocity = clampf(compression_velocity, -12.0, 12.0)
	var damping := config.get_wheel_compression_damping(wheel.index) if compression_velocity >= 0.0 else config.get_wheel_rebound_damping(wheel.index)
	# The suspension's zero-compression position is its calibrated ride height.
	# Static preload is derived from this vehicle's own axle-weight distribution.
	# Compression/extension and damper velocity then create real dynamic load transfer.
	var gravity_strength := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var static_preload := config.get_static_wheel_load(wheel.index, gravity_strength)
	var spring_component := (
		static_preload
		+ config.get_wheel_spring_rate(wheel.index) * compression
	)
	var spring_force := clampf(
		spring_component + damping * wheel.suspension_velocity,
		0.0,
		config.maximum_suspension_force
	)

	var contact_normal: Vector3 = hit["normal"].normalized()
	var collider: Object = hit["collider"]
	if collider is Node and collider.has_meta("surface_friction"):
		wheel.surface_friction_scale = clampf(float(collider.get_meta("surface_friction")), 0.2, 1.8)
	var force_direction := chassis_up
	if force_direction.dot(contact_normal) < 0.15:
		force_direction = contact_normal
	chassis.apply_force(force_direction * spring_force, contact - chassis.global_position)

	wheel.previous_compression = compression
	wheel.suspension_compression = compression
	wheel.suspension_length = suspension_length
	var geometry_effects := config.get_wheel_geometry_effects(wheel.index, compression)
	wheel.camber_angle = geometry_effects.x
	wheel.toe_angle = geometry_effects.y
	wheel.lateral_offset = geometry_effects.z
	wheel.normal_load = spring_force
	wheel.contact_position = contact
	wheel.contact_normal = contact_normal
