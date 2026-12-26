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
	var hit := chassis.get_world_3d().direct_space_state.intersect_ray(query)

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
	var distance := mount_world.distance_to(contact)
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
