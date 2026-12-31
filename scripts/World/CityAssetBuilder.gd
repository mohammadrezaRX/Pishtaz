extends Node3D
class_name CityAssetBuilder

const MODEL_ROOT := "res://Assets/Imported/Models/PolyHaven/"
const APARTMENT_KIT := MODEL_ROOT + "modular_urban_apartments_facade/modular_urban_apartments_facade_1k.gltf"
const FACTORY_KIT := MODEL_ROOT + "modular_factory_facade/modular_factory_facade_1k.gltf"

var _terrain: TerrainGenerator
var _apartment_source: Node3D
var _factory_source: Node3D
var _concrete_material: StandardMaterial3D
var _placed_model_count := 0
var _mobile_mode := false


func build(terrain: TerrainGenerator) -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	_terrain = terrain
	_apartment_source = _load_model_root(APARTMENT_KIT)
	_factory_source = _load_model_root(FACTORY_KIT)
	_concrete_material = _make_roof_material()
	_build_apartment_block()
	_build_factory_block()
	_release_source_kits()
	_build_vegetation()
	_build_rocks()
	_finish_city_build()


func build_async(terrain: TerrainGenerator) -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	_terrain = terrain
	_apartment_source = _load_model_root(APARTMENT_KIT)
	_factory_source = _load_model_root(FACTORY_KIT)
	_concrete_material = _make_roof_material()
	await get_tree().process_frame
	_build_apartment_block()
	await get_tree().process_frame
	_build_factory_block()
	_release_source_kits()
	await get_tree().process_frame
	_build_vegetation()
	_build_rocks()
	await get_tree().process_frame
	_finish_city_build()


func _release_source_kits() -> void:
	# Modular kit roots are temporary source libraries; assembled meshes keep
	# their own mesh/material references after the source nodes are freed.
	if is_instance_valid(_apartment_source):
		_apartment_source.free()
	if is_instance_valid(_factory_source):
		_factory_source.free()
	_apartment_source = null
	_factory_source = null


func _finish_city_build() -> void:
	print("PISHTAZ_CITY_ASSETS_READY buildings=2 placed_models=%d" % _placed_model_count)


func _load_model_root(path: String, required: bool = true) -> Node3D:
	if not ResourceLoader.exists(path):
		if required:
			push_error("Missing required city asset: " + path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		if required:
			push_error("Could not import glTF as PackedScene: " + path)
		return null
	var instance := packed.instantiate() as Node3D
	if instance == null and required:
		push_error("Imported glTF scene root must be Node3D: " + path)
	return instance


func _source_mesh(root: Node3D, node_name: String) -> MeshInstance3D:
	var source := root.find_child(node_name, true, false) as MeshInstance3D
	assert(source != null, "Missing modular building part: " + node_name)
	assert(source.mesh != null, "Building part has no mesh: " + node_name)
	return source


func _add_module(parent: Node3D, source_root: Node3D, source_name: String,
		local_position: Vector3, yaw: float = 0.0) -> void:
	var source := _source_mesh(source_root, source_name)
	var batches: Dictionary = parent.get_meta("_module_batches", {})
	if not batches.has(source_name):
		# Each unique modular piece gets one MultiMesh batch. The imported source
		# mesh and every one of its surface materials are retained unchanged.
		var batch_mesh := source.mesh.duplicate(true) as Mesh
		for surface in range(source.mesh.get_surface_count()):
			batch_mesh.surface_set_material(surface, source.get_active_material(surface))
		batches[source_name] = {
			"mesh": batch_mesh,
			"transforms": []
		}
	var batch_data: Dictionary = batches[source_name]
	var transforms: Array = batch_data["transforms"]
	transforms.append(Transform3D(Basis(Vector3.UP, yaw), local_position))
	batch_data["transforms"] = transforms
	batches[source_name] = batch_data
	parent.set_meta("_module_batches", batches)


func _flush_module_batches(parent: Node3D) -> void:
	var batches: Dictionary = parent.get_meta("_module_batches", {})
	for source_name in batches:
		var batch_data: Dictionary = batches[source_name]
		var source_mesh := batch_data["mesh"] as Mesh
		var transforms: Array = batch_data["transforms"]
		if source_mesh == null or transforms.is_empty():
			continue

		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = source_mesh
		multimesh.instance_count = transforms.size()
		var mesh_bounds := source_mesh.get_aabb()
		var combined_bounds := AABB()
		for index in range(transforms.size()):
			var instance_transform: Transform3D = transforms[index]
			multimesh.set_instance_transform(index, instance_transform)
			var instance_bounds: AABB = instance_transform * mesh_bounds
			combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
		multimesh.custom_aabb = combined_bounds.grow(0.35)

		var batch_instance := MultiMeshInstance3D.new()
		batch_instance.name = "ModuleBatch_" + str(source_name)
		batch_instance.multimesh = multimesh
		batch_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(batch_instance)
	parent.remove_meta("_module_batches")

func _add_roof(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var roof := MeshInstance3D.new()
	roof.name = "RoofSlab"
	var mesh := BoxMesh.new()
	mesh.size = size
	roof.mesh = mesh
	roof.position = position
	roof.material_override = _concrete_material
	parent.add_child(roof)


func _add_building_shell_collision(parent: Node3D, width: float, depth: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.name = "BuildingCollision"
	var thickness := 0.35
	_add_collision_box(body, Vector3(width, height, thickness), Vector3(width * 0.5, height * 0.5, -depth * 0.5))
	_add_collision_box(body, Vector3(width, height, thickness), Vector3(width * 0.5, height * 0.5, depth * 0.5))
	_add_collision_box(body, Vector3(thickness, height, depth), Vector3(0.0, height * 0.5, 0.0))
	_add_collision_box(body, Vector3(thickness, height, depth), Vector3(width, height * 0.5, 0.0))
	parent.add_child(body)


func _add_collision_box(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position = position
	parent.add_child(collision)


func _build_apartment_block() -> void:
	var center := Vector2(66.0, -104.0)
	var building := Node3D.new()
	building.name = "ResidentialApartmentBlock"
	building.position = Vector3(center.x, _terrain.height_at(center.x, center.y), center.y)
	# The front facade faces west toward the main road.
	building.rotation.y = PI * 0.5
	add_child(building)

	var floor_count := 3
	var module_count := 6
	for floor_index in range(floor_count):
		var y := float(floor_index) * 3.0
		for column in range(module_count):
			var front_piece := "wall_standard_standard_01"
			if floor_index == 0 and column == 2:
				front_piece = "wall_door_centered_large_01"
			elif (column + floor_index) % 3 != 0:
				front_piece = "wall_window_centered_large_01"
			_add_module(building, _apartment_source, front_piece,
				Vector3(float(column + 1) * 3.0, y, -9.0))

			var back_piece := "wall_standard_standard_01"
			if (column + floor_index) % 2 == 0:
				back_piece = "wall_window_centered_large_01"
			_add_module(building, _apartment_source, back_piece,
				Vector3(float(column) * 3.0, y, 9.0), PI)

			var left_piece := "wall_standard_standard_01"
			var right_piece := "wall_standard_standard_01"
			if (column + floor_index) % 2 == 1:
				left_piece = "wall_window_centered_large_01"
			if (column + floor_index) % 3 == 1:
				right_piece = "wall_window_centered_large_01"
			_add_module(building, _apartment_source, left_piece,
				Vector3(0.0, y, -9.0 + float(column) * 3.0), PI * 0.5)
			_add_module(building, _apartment_source, right_piece,
				Vector3(18.0, y, -6.0 + float(column) * 3.0), -PI * 0.5)

	_flush_module_batches(building)
	_add_roof(building, Vector3(18.0, 0.35, 18.0), Vector3(9.0, 9.0, 0.0))
	_add_roof(building, Vector3(18.6, 0.35, 18.6), Vector3(9.0, -0.2, 0.0))
	_add_building_shell_collision(building, 18.0, 18.0, 9.0)


func _build_factory_block() -> void:
	var center := Vector2(-78.0, 82.0)
	var building := Node3D.new()
	building.name = "IndustrialFactoryBlock"
	building.position = Vector3(center.x, _terrain.height_at(center.x, center.y), center.y)
	# Factory loading bays face east toward the road connection.
	building.rotation.y = -PI * 0.5
	add_child(building)

	# Ground floor: two 6 m loading bays and four 3 m wall sections.
	_add_module(building, _factory_source, "wall_door_garage_centered_01", Vector3(6.0, 0.0, -6.0))
	for column in range(2, 6):
		var part := "wall_standard_standard_01"
		if column == 3 or column == 4:
			part = "wall_window_centered_large_01"
		_add_module(building, _factory_source, part,
			Vector3(float(column + 1) * 3.0, 0.0, -6.0))
	_add_module(building, _factory_source, "wall_door_garage_centered_01", Vector3(24.0, 0.0, -6.0))

	# Upper storey is assembled from complete factory wall modules.
	for column in range(8):
		var front_piece := "wall_standard_standard_01"
		if column % 2 == 0:
			front_piece = "wall_window_centered_large_01"
		_add_module(building, _factory_source, front_piece,
			Vector3(float(column + 1) * 3.0, 3.0, -6.0))
		_add_module(building, _factory_source, "wall_standard_standard_01",
			Vector3(float(column) * 3.0, 3.0, 6.0), PI)

	# End walls use four modular 3 m panels per storey.
	for floor_index in range(2):
		for column in range(4):
			var piece := "wall_standard_standard_01"
			if floor_index == 1 and column % 2 == 0:
				piece = "wall_window_centered_large_01"
			var y := float(floor_index) * 3.0
			_add_module(building, _factory_source, piece,
				Vector3(0.0, y, -6.0 + float(column) * 3.0), PI * 0.5)
			_add_module(building, _factory_source, piece,
				Vector3(24.0, y, -3.0 + float(column) * 3.0), -PI * 0.5)

	_flush_module_batches(building)
	_add_roof(building, Vector3(24.0, 0.4, 12.0), Vector3(12.0, 6.0, 0.0))
	_add_roof(building, Vector3(24.6, 0.35, 12.6), Vector3(12.0, -0.2, 0.0))
	_add_building_shell_collision(building, 24.0, 12.0, 6.0)


func _add_approximate_static_collision(model_root: Node3D) -> int:
	# Solid rock meshes receive convex physics proxies. Foliage remains non-solid.
	var collision_body := StaticBody3D.new()
	collision_body.name = "ApproximateStaticCollision"
	model_root.add_child(collision_body)
	var shape_count := 0
	var mesh_nodes := model_root.find_children("*", "MeshInstance3D", true, false)
	if model_root is MeshInstance3D:
		mesh_nodes.push_front(model_root)
	for node in mesh_nodes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var shape := mesh_instance.mesh.create_convex_shape(true, false)
		if shape == null:
			continue
		var relative_transform := Transform3D.IDENTITY if mesh_instance == model_root else mesh_instance.transform
		var parent := mesh_instance.get_parent()
		while parent != null and parent != model_root:
			if parent is Node3D:
				relative_transform = (parent as Node3D).transform * relative_transform
			parent = parent.get_parent()
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = relative_transform
		collision_body.add_child(collision)
		shape_count += 1
	if shape_count == 0:
		collision_body.queue_free()
		push_warning("CITY_ROCK_COLLISION_SKIP no convex mesh shapes could be generated for %s." % model_root.name)
	return shape_count


func _place_model(asset_name: String, x: float, z: float, scale_value: float,
		yaw: float = 0.0, far_distance: float = 150.0, cast_shadows: bool = false,
		solid_collision: bool = false) -> Node3D:
	var path := MODEL_ROOT + asset_name + "/" + asset_name + "_1k.gltf"
	var instance := _load_model_root(path, false)
	if instance == null:
		push_warning("Optional city model is not imported yet; skipping: " + asset_name)
		return null
	instance.name = asset_name
	instance.position = Vector3(x, _terrain.height_at(x, z), z)
	instance.rotation.y = yaw
	instance.scale = Vector3.ONE * scale_value
	for node in instance.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		geometry.visibility_range_end = maxf(far_distance, 480.0) if solid_collision else far_distance
		# Keep all foliage/rocks in the scene on mobile, but avoid rendering their
		# costly shadow maps. Buildings retain their normal shadow casting.
		geometry.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if cast_shadows and not _mobile_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
	add_child(instance)
	if solid_collision:
		var collision_shapes := _add_approximate_static_collision(instance)
		if collision_shapes == 0:
			push_error("CITY_ROCK_COLLISION_FAIL solid asset has no collision shapes: " + asset_name)
	_placed_model_count += 1
	return instance


func _build_vegetation() -> void:
	# Trees are intentionally excluded from this experimental lightweight build;
	# shrubs and ground plants provide the remaining vegetation.

	var shrub_positions := [
		Vector2(-42.0, -24.0), Vector2(-52.0, 16.0), Vector2(-36.0, 54.0),
		Vector2(52.0, -42.0), Vector2(48.0, 24.0), Vector2(112.0, -88.0)
	]
	for index in range(shrub_positions.size()):
		var point: Vector2 = shrub_positions[index]
		_place_model("shrub_03", point.x, point.y, 0.75 + float(index % 3) * 0.12,
			float(index) * 0.87, 105.0, false)

	var weed_positions := [
		Vector2(-31.0, -30.0), Vector2(-39.0, 8.0), Vector2(-47.0, 39.0),
		Vector2(30.0, -18.0), Vector2(47.0, -8.0), Vector2(58.0, 15.0),
		Vector2(82.0, 64.0), Vector2(105.0, -38.0)
	]
	for index in range(weed_positions.size()):
		var point: Vector2 = weed_positions[index]
		_place_model("weed_plant_02", point.x, point.y, 0.78 + float(index % 2) * 0.16,
			float(index) * 1.3, 75.0, false)


func _build_rocks() -> void:
	_place_model("rock_moss_set_01", -122.0, -92.0, 0.9, 0.6, 190.0, true, true)
	_place_model("boulder_01", 112.0, 144.0, 0.72, 1.8, 190.0, true, true)


func _make_roof_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.22, 0.25, 0.27)
	material.roughness = 0.88
	return material
