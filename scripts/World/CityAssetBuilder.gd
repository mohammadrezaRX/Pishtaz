extends Node3D
class_name CityAssetBuilder

const MODEL_ROOT := "res://Assets/Imported/Models/PolyHaven/"
const APARTMENT_KIT := MODEL_ROOT + "modular_urban_apartments_facade/modular_urban_apartments_facade_1k.gltf"
const FACTORY_KIT := MODEL_ROOT + "modular_factory_facade/modular_factory_facade_1k.gltf"
const TREE_ASSET := MODEL_ROOT + "pachira_aquatica_01/pachira_aquatica_01_1k.gltf"
const SHRUB_ASSET := MODEL_ROOT + "shrub_03/shrub_03_1k.gltf"
const WEED_ASSET := MODEL_ROOT + "weed_plant_02/weed_plant_02_1k.gltf"
const CITY_BATCH_CELL_SIZE := 256.0
const VEGETATION_BATCH_CELL_SIZE := 256.0

const ROOF_COLORS: Array[Color] = [
	Color(0.27, 0.31, 0.34),
	Color(0.39, 0.25, 0.20),
	Color(0.34, 0.36, 0.30),
	Color(0.48, 0.40, 0.30)
]

const FACADE_TINTS: Array[Color] = [
	Color(0.96, 0.91, 0.82), Color(0.82, 0.86, 0.84),
	Color(0.91, 0.84, 0.74), Color(0.79, 0.82, 0.86),
	Color(0.88, 0.89, 0.81), Color(0.93, 0.86, 0.82),
	Color(0.82, 0.78, 0.70)
]

var _terrain: TerrainGenerator
var _apartment_source: Node3D
var _factory_source: Node3D
var _roof_material: StandardMaterial3D
var _roof_mesh: BoxMesh
var _module_batches: Dictionary = {}
var _roof_transforms: Array[Transform3D] = []
var _roof_colors: Array[Color] = []
var _mobile_mode := false
var _building_count := 0
var _residential_count := 0
var _commercial_count := 0
var _warehouse_count := 0
var _module_batch_count := 0
var _module_instance_count := 0
var _crown_module_instance_count := 0
var _reflective_glass_surface_count := 0
var _tree_instance_count := 0
var _tree_variant_instance_counts: Dictionary = {"a": 0, "b": 0, "c": 0, "d": 0}
var _shrub_instance_count := 0
var _weed_instance_count := 0
var _vegetation_batch_count := 0
var _placed_model_count := 0


func build(terrain: TerrainGenerator) -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	_terrain = terrain
	_prepare_city_assets()
	_build_city_layout()
	_flush_module_batches()
	_flush_roof_batch()
	_build_vegetation()
	_build_rocks()
	_release_source_kits()
	_finish_city_build()


func build_async(terrain: TerrainGenerator) -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	_terrain = terrain
	_prepare_city_assets()
	await get_tree().process_frame
	_build_residential_rows()
	await get_tree().process_frame
	_build_apartment_blocks()
	_build_factory_block()
	await get_tree().process_frame
	_flush_module_batches()
	_flush_roof_batch()
	_build_vegetation()
	_build_rocks()
	_release_source_kits()
	await get_tree().process_frame
	_finish_city_build()


func _prepare_city_assets() -> void:
	if _terrain == null:
		push_error("CITY_BUILD_FAIL terrain generator was not supplied.")
		return
	_apartment_source = _load_model_root(APARTMENT_KIT)
	_factory_source = _load_model_root(FACTORY_KIT)
	_roof_material = _make_roof_material()
	_roof_mesh = BoxMesh.new()
	_roof_mesh.size = Vector3.ONE


func _build_city_layout() -> void:
	_build_residential_rows()
	_build_apartment_blocks()
	_build_factory_block()


func _release_source_kits() -> void:
	# Render batches retain mesh/material references; source glTF nodes are no
	# longer needed once the modular library has been sampled.
	if is_instance_valid(_apartment_source):
		_apartment_source.free()
	if is_instance_valid(_factory_source):
		_factory_source.free()
	_apartment_source = null
	_factory_source = null


func _load_model_root(path: String, required: bool = true) -> Node3D:
	if not ResourceLoader.exists(path):
		if required:
			push_error("Missing required city asset: " + path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		if required:
			push_error("Could not import city glTF as PackedScene: " + path)
		return null
	var instance := packed.instantiate() as Node3D
	if instance == null and required:
		push_error("City glTF root must be Node3D: " + path)
	return instance


func _source_mesh(root: Node3D, node_name: String) -> MeshInstance3D:
	if root == null:
		return null
	var source := root.find_child(node_name, true, false) as MeshInstance3D
	if source == null or source.mesh == null:
		push_error("Missing modular building part: " + node_name)
		return null
	return source


func _queue_module(building: Node3D, kit_key: String, source_root: Node3D,
		source_name: String, local_position: Vector3, yaw: float = 0.0) -> void:
	var source := _source_mesh(source_root, source_name)
	if source == null:
		return
	# Keep each mesh type in spatially bounded MultiMesh batches. A single
	# city-wide AABB prevents useful frustum culling and forces every facade
	# instance to be submitted even when the whole building row is behind camera.
	# Driving view is primarily aligned with the avenue, so Z-axis cells
	# provide useful front/back culling without multiplying draw calls across
	# the two roadside rows.
	var cell_z := floori(building.position.z / CITY_BATCH_CELL_SIZE)
	var batch_key := "%s:%s:%d" % [kit_key, source_name, cell_z]
	if not _module_batches.has(batch_key):
		var batch_mesh := source.mesh.duplicate(true) as Mesh
		for surface in range(source.mesh.get_surface_count()):
			var active_material := source.get_active_material(surface)
			if active_material == null:
				continue
			var material_copy := active_material.duplicate() as Material
			if material_copy is StandardMaterial3D:
				var standard := material_copy as StandardMaterial3D
				standard.vertex_color_use_as_albedo = true
				var material_hint := (active_material.resource_name + " " + active_material.resource_path).to_lower()
				var is_named_glass := material_hint.contains("glass")
				# The official glTF kits place glazing as the second primitive on
				# window/entry meshes. This fallback is stable even when an importer
				# does not preserve the original material resource name.
				var is_known_glass_surface := (
					source_name in [
						"window_centered_large_01", "window_centered_double_01",
						"window_centered_medium_01", "door_centered_large_01"
					]
					and surface == 1
				)
				if is_named_glass or is_known_glass_surface:
					# Opaque reflective glazing hides the unmodelled hollow interior.
					standard.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
					standard.albedo_color = Color(0.34, 0.46, 0.56, 1.0)
					# Do not let the source ORM map attenuate the reflective glass factor.
					standard.metallic_texture = null
					standard.roughness_texture = null
					standard.metallic = 0.86
					standard.metallic_specular = 0.95
					standard.roughness = 0.10
					_reflective_glass_surface_count += 1
			batch_mesh.surface_set_material(surface, material_copy)
		_module_batches[batch_key] = {
			"mesh": batch_mesh,
			"transforms": [],
			"colors": []
		}
	var batch_data: Dictionary = _module_batches[batch_key]
	var transforms: Array = batch_data["transforms"]
	var colors: Array = batch_data["colors"]
	var module_transform := Transform3D(Basis(Vector3.UP, yaw), local_position)
	transforms.append(building.transform * module_transform)
	colors.append(building.get_meta("facade_tint", Color.WHITE))
	batch_data["transforms"] = transforms
	batch_data["colors"] = colors
	_module_batches[batch_key] = batch_data


func _queue_crown_module(building: Node3D, local_position: Vector3, yaw: float = 0.0) -> void:
	_queue_module(building, "apartment", _apartment_source,
		"crown_standard_standard_01", local_position, yaw)
	_crown_module_instance_count += 1


func _queue_apartment_panel(building: Node3D, source_name: String,
		local_position: Vector3, yaw: float = 0.0) -> void:
	_queue_module(building, "apartment", _apartment_source, source_name, local_position, yaw)
	if source_name.begins_with("wall_window_"):
		# Window openings and matching glazing are separate kit meshes.
		var window_mesh_name := source_name.substr(5)
		_queue_module(building, "apartment", _apartment_source,
			window_mesh_name, local_position, yaw)
	elif source_name == "wall_door_centered_large_01":
		_queue_module(building, "apartment", _apartment_source,
			"door_centered_large_01", local_position, yaw)


func _random_apartment_window(rng: RandomNumberGenerator) -> String:
	var window_options := [
		"wall_window_centered_double_01",
		"wall_window_centered_double_02",
		"wall_window_centered_large_01",
		"wall_window_centered_large_02",
		"wall_window_centered_large_03",
		"wall_window_centered_small_01",
		"wall_window_centered_small_02",
		"wall_window_centered_small_03"
	]
	return window_options[rng.randi_range(0, window_options.size() - 1)]


func _queue_factory_panel(building: Node3D, source_name: String,
		local_position: Vector3, yaw: float = 0.0) -> void:
	_queue_module(building, "factory", _factory_source, source_name, local_position, yaw)
	if source_name == "wall_window_centered_medium_01":
		_queue_module(building, "factory", _factory_source,
			"window_centered_medium_01", local_position, yaw)
	elif source_name == "wall_door_garage_centered_01":
		_queue_module(building, "factory", _factory_source,
			"door_garage_centered_01", local_position, yaw)


func _flush_module_batches() -> void:
	for batch_key in _module_batches:
		var batch_data: Dictionary = _module_batches[batch_key]
		var source_mesh := batch_data["mesh"] as Mesh
		var transforms: Array = batch_data["transforms"]
		var colors: Array = batch_data["colors"]
		if source_mesh == null or transforms.is_empty():
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = source_mesh
		multimesh.instance_count = transforms.size()
		var mesh_bounds := source_mesh.get_aabb()
		var combined_bounds := AABB()
		for index in range(transforms.size()):
			var instance_transform: Transform3D = transforms[index]
			multimesh.set_instance_transform(index, instance_transform)
			multimesh.set_instance_color(index, colors[index])
			var instance_bounds: AABB = instance_transform * mesh_bounds
			combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
		multimesh.custom_aabb = combined_bounds.grow(0.45)
		var batch_instance := MultiMeshInstance3D.new()
		batch_instance.name = "CityModuleBatch_" + str(batch_key).replace(":", "_")
		batch_instance.multimesh = multimesh
		# Buildings provide the large-scale depth cues missing from the old flat
		# mobile look. Batches are split into 256m cells to keep shadow-pass culling useful.
		batch_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		batch_instance.add_to_group("pishtaz_city_shadow_casters")
		add_child(batch_instance)
		_module_batch_count += 1
		_module_instance_count += transforms.size()
	_module_batches.clear()


func _queue_roof(building: Node3D, width: float, depth: float,
		wall_height: float, color: Color) -> void:
	var roof_basis := Basis().scaled(Vector3(width + 0.72, 0.28, depth + 0.72))
	var roof_transform := Transform3D(roof_basis, Vector3(0.0, wall_height + 0.14, 0.0))
	_roof_transforms.append(building.transform * roof_transform)
	_roof_colors.append(color)


func _flush_roof_batch() -> void:
	if _roof_transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _roof_mesh
	multimesh.instance_count = _roof_transforms.size()
	var combined_bounds := AABB()
	for index in range(_roof_transforms.size()):
		var instance_transform: Transform3D = _roof_transforms[index]
		multimesh.set_instance_transform(index, instance_transform)
		multimesh.set_instance_color(index, _roof_colors[index])
		var instance_bounds: AABB = instance_transform * _roof_mesh.get_aabb()
		combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
	multimesh.custom_aabb = combined_bounds.grow(0.35)
	var roof_batch := MultiMeshInstance3D.new()
	roof_batch.name = "CityRoofBatch"
	roof_batch.multimesh = multimesh
	roof_batch.material_override = _roof_material
	roof_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	roof_batch.add_to_group("pishtaz_city_shadow_casters")
	add_child(roof_batch)


func _build_residential_rows() -> void:
	if _apartment_source == null:
		return
	var west_z_positions := [-140.0, -105.0, -70.0, -35.0, 0.0, 35.0, 70.0, 105.0, 140.0]
	var east_z_positions := [-123.0, -88.0, -53.0, -18.0, 17.0, 52.0, 87.0, 122.0, 157.0]
	var widths := [3, 2, 4, 3, 2, 4, 3, 2, 3]
	var depths := [3, 2, 2, 3, 3, 2, 3, 2, 3]
	var floors := [2, 1, 3, 2, 1, 2, 3, 1, 2]
	for index in range(west_z_positions.size()):
		_build_residential_building(
			"WestHome_%02d" % index,
			Vector2(-42.0, west_z_positions[index]),
			widths[index], depths[index], floors[index], -PI * 0.5,
			100 + index, index % 3 != 1, ROOF_COLORS[index % ROOF_COLORS.size()]
		)
		_build_residential_building(
			"EastHome_%02d" % index,
			Vector2(42.0, east_z_positions[index]),
			widths[(index + 3) % widths.size()],
			depths[(index + 5) % depths.size()],
			floors[(index + 2) % floors.size()],
			PI * 0.5,
			200 + index, index % 4 != 2,
			ROOF_COLORS[(index + 2) % ROOF_COLORS.size()]
		)
	_build_collector_street_rows()


func _build_collector_street_rows() -> void:
	# The collector roads have their own residential frontage, creating real
	# city blocks instead of terminating at two identical rows along the avenue.
	var z_positions := [-140.0, -70.0, 15.0, 90.0, 155.0]
	var widths := [3, 4, 2, 3, 4]
	var depths := [2, 3, 3, 2, 3]
	var floors := [1, 2, 3, 1, 2]
	for index in range(z_positions.size()):
		_build_residential_building(
			"WestCollectorHome_%02d" % index,
			Vector2(-122.0, z_positions[index]),
			widths[index], depths[index], floors[index], -PI * 0.5,
			500 + index, index % 2 == 0, ROOF_COLORS[(index + 1) % ROOF_COLORS.size()]
		)
		_build_residential_building(
			"EastCollectorHome_%02d" % index,
			Vector2(122.0, z_positions[index] + (4.0 if index % 2 == 0 else -4.0)),
			widths[(index + 2) % widths.size()],
			depths[(index + 1) % depths.size()],
			floors[(index + 1) % floors.size()], PI * 0.5,
			600 + index, index % 3 != 1, ROOF_COLORS[(index + 3) % ROOF_COLORS.size()]
		)


func _build_residential_building(building_name: String, center: Vector2,
		width_units: int, depth_units: int, floor_count: int, yaw: float,
		seed_value: int, include_door: bool, roof_color: Color,
		building_type: String = "residential") -> void:
	var width := float(width_units) * 3.0
	var depth := float(depth_units) * 3.0
	var wall_height := float(floor_count) * 3.0
	var building := Node3D.new()
	building.name = building_name
	building.position = Vector3(center.x, _terrain.height_at(center.x, center.y), center.y)
	building.rotation.y = yaw
	building.set_meta("building_type", building_type)
	building.set_meta("footprint", Vector2(width, depth))
	building.set_meta("facade_tint", FACADE_TINTS[posmod(seed_value, FACADE_TINTS.size())])
	add_child(building)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var primary_window_options := [
		"wall_window_centered_double_01",
		"wall_window_centered_large_01",
		"wall_window_centered_large_02",
		"wall_window_centered_large_03",
		"wall_window_centered_small_01"
	]
	var primary_window_piece: String = primary_window_options[posmod(seed_value, primary_window_options.size())]
	var half_width := width * 0.5
	var half_depth := depth * 0.5
	for floor_index in range(floor_count):
		var y := float(floor_index) * 3.0
		for column in range(width_units):
			var front_piece := "wall_standard_standard_01"
			if floor_index == 0 and include_door and column == int(width_units / 2):
				front_piece = "wall_door_centered_large_01"
			elif column == 0:
				# Guarantee one front window and alternate the building's primary style.
				front_piece = primary_window_piece
			elif rng.randf() < 0.64:
				front_piece = _random_apartment_window(rng)
			_queue_apartment_panel(building, front_piece,
				Vector3(-half_width + float(column + 1) * 3.0, y, -half_depth))

			var back_piece := _random_apartment_window(rng) if rng.randf() < 0.28 else "wall_standard_standard_01"
			_queue_apartment_panel(building, back_piece,
				Vector3(-half_width + float(column) * 3.0, y, half_depth), PI)

		for side_column in range(depth_units):
			var left_piece := _random_apartment_window(rng) if rng.randf() < 0.18 else "wall_standard_standard_01"
			var right_piece := _random_apartment_window(rng) if rng.randf() < 0.18 else "wall_standard_standard_01"
			_queue_apartment_panel(building, left_piece,
				Vector3(-half_width, y, -half_depth + float(side_column) * 3.0), PI * 0.5)
			_queue_apartment_panel(building, right_piece,
				Vector3(half_width, y, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)


	for column in range(width_units):
		_queue_module(building, "apartment", _apartment_source, "base_standard_01",
			Vector3(-half_width + float(column + 1) * 3.0, 0.0, -half_depth - 0.035))
		_queue_module(building, "apartment", _apartment_source, "base_standard_01",
			Vector3(-half_width + float(column) * 3.0, 0.0, half_depth + 0.035), PI)
	for side_column in range(depth_units):
		_queue_module(building, "apartment", _apartment_source, "base_standard_01",
			Vector3(-half_width - 0.035, 0.0, -half_depth + float(side_column) * 3.0), PI * 0.5)
		_queue_module(building, "apartment", _apartment_source, "base_standard_01",
			Vector3(half_width + 0.035, 0.0, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)

	var cornice_y := wall_height - 0.20
	for column in range(width_units):
		_queue_module(building, "apartment", _apartment_source, "cornice_standard_standard_01",
			Vector3(-half_width + float(column + 1) * 3.0, cornice_y, -half_depth))
		_queue_module(building, "apartment", _apartment_source, "cornice_standard_standard_01",
			Vector3(-half_width + float(column) * 3.0, cornice_y, half_depth), PI)
	for side_column in range(depth_units):
		_queue_module(building, "apartment", _apartment_source, "cornice_standard_standard_01",
			Vector3(-half_width, cornice_y, -half_depth + float(side_column) * 3.0), PI * 0.5)
		_queue_module(building, "apartment", _apartment_source, "cornice_standard_standard_01",
			Vector3(half_width, cornice_y, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)

	# A subset of homes uses the kit's real 0.75m crown module to vary the
	# roofline silhouette. Its lower edge overlaps the roof cap as a parapet.
	if posmod(seed_value, 3) == 0:
		for column in range(width_units):
			_queue_crown_module(building,
				Vector3(-half_width + float(column + 1) * 3.0, cornice_y, -half_depth))
			_queue_crown_module(building,
				Vector3(-half_width + float(column) * 3.0, cornice_y, half_depth), PI)
		for side_column in range(depth_units):
			_queue_crown_module(building,
				Vector3(-half_width, cornice_y, -half_depth + float(side_column) * 3.0), PI * 0.5)
			_queue_crown_module(building,
				Vector3(half_width, cornice_y, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)

	_add_building_shell_collision(building, width, depth, wall_height)
	_queue_roof(building, width, depth, wall_height, roof_color)
	_building_count += 1
	if building_type == "commercial":
		_commercial_count += 1
	else:
		_residential_count += 1


func _build_apartment_blocks() -> void:
	if _apartment_source == null:
		return
	_build_residential_building(
		"ResidentialApartmentBlock", Vector2(77.0, -22.0),
		5, 4, 3, PI * 0.5, 301, true, Color(0.24, 0.28, 0.33)
	)
	_build_residential_building(
		"EastApartmentBlock", Vector2(-77.0, 31.0),
		4, 4, 3, -PI * 0.5, 302, true, Color(0.38, 0.30, 0.24)
	)
	_build_residential_building(
		"WestShopfront", Vector2(-61.0, -7.0),
		3, 2, 2, -PI * 0.5, 401, true, Color(0.30, 0.35, 0.31), "commercial"
	)
	_build_residential_building(
		"EastShopfront", Vector2(61.0, 15.0),
		3, 2, 2, PI * 0.5, 402, true, Color(0.47, 0.38, 0.28), "commercial"
	)
	

func _build_factory_block() -> void:
	if _factory_source == null:
		return
	var center := Vector2(-94.0, 132.0)
	var width_units := 8
	var depth_units := 4
	var floor_count := 2
	var width := float(width_units) * 3.0
	var depth := float(depth_units) * 3.0
	var wall_height := float(floor_count) * 3.0
	var building := Node3D.new()
	building.name = "IndustrialFactoryBlock"
	building.position = Vector3(center.x, _terrain.height_at(center.x, center.y), center.y)
	building.rotation.y = -PI * 0.5
	building.set_meta("building_type", "industrial")
	building.set_meta("facade_tint", Color(0.78, 0.81, 0.79))
	add_child(building)

	var half_width := width * 0.5
	var half_depth := depth * 0.5
	# Two six-metre loading doors give the industrial edge a distinct silhouette.
	_queue_factory_panel(building, "wall_door_garage_centered_01",
		Vector3(-6.0, 0.0, -half_depth))
	_queue_factory_panel(building, "wall_door_garage_centered_01",
		Vector3(12.0, 0.0, -half_depth))
	for column in range(width_units):
		var front_piece := "wall_standard_standard_01"
		if column >= 2 and column <= 5:
			front_piece = "wall_window_centered_medium_01"
		if column < 2 or column > 5:
			if column == 0 or column == 1 or column == 6 or column == 7:
				continue
		_queue_factory_panel(building, front_piece,
			Vector3(-half_width + float(column + 1) * 3.0, 0.0, -half_depth))
	for column in range(width_units):
		var upper_piece := "wall_window_centered_medium_01" if column % 2 == 0 else "wall_standard_standard_01"
		_queue_factory_panel(building, upper_piece,
			Vector3(-half_width + float(column + 1) * 3.0, 3.0, -half_depth))
		_queue_module(building, "factory", _factory_source, "wall_standard_standard_01",
			Vector3(-half_width + float(column) * 3.0, 3.0, half_depth), PI)
		_queue_module(building, "factory", _factory_source, "wall_standard_standard_01",
			Vector3(-half_width + float(column) * 3.0, 0.0, half_depth), PI)

	for side_column in range(depth_units):
		for floor_index in range(floor_count):
			var y := float(floor_index) * 3.0
			var side_piece := "wall_window_centered_medium_01" if floor_index == 1 and side_column % 2 == 0 else "wall_standard_standard_01"
			_queue_factory_panel(building, side_piece,
				Vector3(-half_width, y, -half_depth + float(side_column) * 3.0), PI * 0.5)
			_queue_factory_panel(building, side_piece,
				Vector3(half_width, y, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)

	for column in range(width_units):
		_queue_module(building, "factory", _factory_source, "base_standard_standard_01",
			Vector3(-half_width + float(column + 1) * 3.0, 0.0, -half_depth - 0.04))
		_queue_module(building, "factory", _factory_source, "base_standard_standard_01",
			Vector3(-half_width + float(column) * 3.0, 0.0, half_depth + 0.04), PI)
		_queue_module(building, "factory", _factory_source, "cornice01_standard_standard_01",
			Vector3(-half_width + float(column + 1) * 3.0, wall_height - 0.16, -half_depth))
		_queue_module(building, "factory", _factory_source, "cornice01_standard_standard_01",
			Vector3(-half_width + float(column) * 3.0, wall_height - 0.16, half_depth), PI)
	for side_column in range(depth_units):
		_queue_module(building, "factory", _factory_source, "base_standard_standard_01",
			Vector3(-half_width - 0.04, 0.0, -half_depth + float(side_column) * 3.0), PI * 0.5)
		_queue_module(building, "factory", _factory_source, "base_standard_standard_01",
			Vector3(half_width + 0.04, 0.0, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)
		_queue_module(building, "factory", _factory_source, "cornice01_standard_standard_01",
			Vector3(-half_width, wall_height - 0.16, -half_depth + float(side_column) * 3.0), PI * 0.5)
		_queue_module(building, "factory", _factory_source, "cornice01_standard_standard_01",
			Vector3(half_width, wall_height - 0.16, -half_depth + float(side_column + 1) * 3.0), -PI * 0.5)

	_add_building_shell_collision(building, width, depth, wall_height)
	_queue_roof(building, width, depth, wall_height, Color(0.27, 0.29, 0.30))
	_building_count += 1
	_warehouse_count += 1


func _add_building_shell_collision(parent: Node3D, width: float, depth: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.name = "BuildingCollision"
	var thickness := 0.38
	_add_collision_box(body, Vector3(width, height, thickness), Vector3(0.0, height * 0.5, -depth * 0.5))
	_add_collision_box(body, Vector3(width, height, thickness), Vector3(0.0, height * 0.5, depth * 0.5))
	_add_collision_box(body, Vector3(thickness, height, depth), Vector3(-width * 0.5, height * 0.5, 0.0))
	_add_collision_box(body, Vector3(thickness, height, depth), Vector3(width * 0.5, height * 0.5, 0.0))
	# Close the unmodelled shell physically from above as well.
	_add_collision_box(body, Vector3(width + 0.72, 0.28, depth + 0.72),
		Vector3(0.0, height + 0.14, 0.0))
	parent.add_child(body)


func _add_collision_box(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position = position
	parent.add_child(collision)


func _build_vegetation() -> void:
	var tree_points: Array[Vector2] = []
	for index in range(9):
		var z := -150.0 + float(index) * 38.0
		tree_points.append(Vector2(-24.5, z))
		tree_points.append(Vector2(24.5, z + 13.0))
	for side in [-1.0, 1.0]:
		for z in [-118.0, -48.0, 36.0, 108.0]:
			tree_points.append(Vector2(side * 105.0, z))
	# Remove any tree candidate that intersects a carriageway or junction.
	var clear_tree_points: Array[Vector2] = []
	for point in tree_points:
		if not _is_near_road_corridor(point, 8.0):
			clear_tree_points.append(point)
	var fringe_rng := RandomNumberGenerator.new()
	fringe_rng.seed = 82034
	for side in [-1.0, 1.0]:
		for index in range(11):
			var z := -170.0 + float(index) * 34.0 + fringe_rng.randf_range(-10.0, 10.0)
			var x: float = float(side) * fringe_rng.randf_range(162.0, 178.0)
			clear_tree_points.append(Vector2(x, z))
	var tree_placements := _make_vegetation_transforms(clear_tree_points, 82031, 0.94, 1.06)
	var tree_transforms := _add_pachira_tree_variant_batches(tree_placements)
	_tree_instance_count = tree_transforms.size()
	_add_tree_trunk_collisions(tree_transforms)

	var shrub_points: Array[Vector2] = [
		Vector2(-31.0, -129.0), Vector2(-33.0, -88.0), Vector2(-31.0, -45.0),
		Vector2(-33.0, 39.0), Vector2(-31.0, 82.0), Vector2(-33.0, 126.0),
		Vector2(31.0, -111.0), Vector2(33.0, -67.0), Vector2(31.0, -23.0),
		Vector2(33.0, 61.0), Vector2(31.0, 105.0), Vector2(33.0, 149.0),
		Vector2(-61.0, -50.0), Vector2(61.0, 58.0), Vector2(-102.0, 87.0),
		Vector2(103.0, -88.0), Vector2(-107.0, -35.0), Vector2(108.0, 35.0)
	]
	for side in [-1.0, 1.0]:
		for z in [-168.0, -112.0, -56.0, 20.0, 84.0, 148.0]:
			shrub_points.append(Vector2(side * 166.0, z + fringe_rng.randf_range(-12.0, 12.0)))
	var shrub_transforms := _make_vegetation_transforms(shrub_points, 82032, 0.72, 1.18)
	_shrub_instance_count = _add_vegetation_asset_batches("shrub_03", SHRUB_ASSET, shrub_transforms)

	# The weed asset is a five-tuft grass strip. Scale the strip enough to
	# read from the chase camera, then distribute strips along both town verges.
	# Leave the two cross-street carriageways clear.
	var weed_points: Array[Vector2] = []
	for index in range(25):
		var z := -160.0 + float(index) * 13.0
		var west_point := Vector2(-18.5, z)
		if not _is_near_road_corridor(west_point, 5.0):
			weed_points.append(west_point)
		var east_point := Vector2(18.5, z + 6.5)
		if not _is_near_road_corridor(east_point, 5.0):
			weed_points.append(east_point)
	# Add irregular natural grass patches on the outer hills; the road verge
	# strips remain sparse and carefully clear of the carriageways.
	for side in [-1.0, 1.0]:
		for index in range(40):
			var grass_x: float = float(side) * fringe_rng.randf_range(138.0, 224.0)
			var grass_z := fringe_rng.randf_range(-224.0, 224.0)
			var grass_point := Vector2(grass_x, grass_z)
			if not _is_near_road_corridor(grass_point, 6.0):
				weed_points.append(grass_point)
	var weed_transforms := _make_grass_strip_transforms(weed_points, 82033, 2.0, 2.9)
	_weed_instance_count = _add_vegetation_asset_batches("weed_plant_02", WEED_ASSET, weed_transforms)


func _is_near_road_corridor(point: Vector2, margin: float = 0.0) -> bool:
	if absf(point.x) <= 11.0 + margin:
		return true
	for road_x in [-82.0, 82.0]:
		if absf(point.x - float(road_x)) <= 4.0 + margin:
			return true
	for junction_z in [-96.5, -26.5, 43.5, 113.5]:
		if absf(point.y - float(junction_z)) <= 4.0 + margin and absf(point.x) <= 150.0 + margin:
			return true
	return false


func _make_grass_strip_transforms(points: Array[Vector2], seed_value: int,
		minimum_scale: float, maximum_scale: float) -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for point in points:
		var scale_value := rng.randf_range(minimum_scale, maximum_scale)
		# The five tufts form a local +X strip. Face it away from the avenue so
		# the expanded grass clump stays on the verge rather than over asphalt.
		var yaw := PI if point.x < 0.0 else 0.0
		var origin := Vector3(point.x, _terrain.height_at(point.x, point.y), point.y)
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale_value)
		transforms.append(Transform3D(basis, origin))
	return transforms


func _make_vegetation_transforms(points: Array[Vector2], seed_value: int,
		minimum_scale: float, maximum_scale: float) -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for point in points:
		var scale_value := rng.randf_range(minimum_scale, maximum_scale)
		var yaw := rng.randf_range(0.0, TAU)
		var origin := Vector3(point.x, _terrain.height_at(point.x, point.y), point.y)
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale_value)
		transforms.append(Transform3D(basis, origin))
	return transforms


func _add_vegetation_asset_batches(asset_name: String, asset_path: String,
		placements: Array[Transform3D]) -> int:
	if placements.is_empty() or not ResourceLoader.exists(asset_path):
		push_warning("Skipping unavailable vegetation asset: " + asset_path)
		return 0
	var packed := load(asset_path) as PackedScene
	if packed == null:
		push_warning("Could not load vegetation glTF: " + asset_path)
		return 0
	var asset_root := packed.instantiate() as Node3D
	if asset_root == null:
		return 0

	# Split instances into 128-metre cells. A single world-sized MultiMesh
	# keeps far-away grass inside its AABB and defeats most frustum culling.
	var placements_by_cell: Dictionary = {}
	for placement in placements:
		var cell := Vector2i(
			floori(placement.origin.x / VEGETATION_BATCH_CELL_SIZE),
			floori(placement.origin.z / VEGETATION_BATCH_CELL_SIZE)
		)
		if not placements_by_cell.has(cell):
			placements_by_cell[cell] = []
		var cell_placements: Array = placements_by_cell[cell]
		cell_placements.append(placement)
		placements_by_cell[cell] = cell_placements

	var mesh_nodes := asset_root.find_children("*", "MeshInstance3D", true, false)
	if asset_root is MeshInstance3D:
		mesh_nodes.push_front(asset_root)
	var created_batches := 0
	for mesh_node in mesh_nodes:
		var source := mesh_node as MeshInstance3D
		if source == null or source.mesh == null:
			continue
		var relative_transform := _relative_transform_to_root(source, asset_root)
		for cell in placements_by_cell:
			var cell_placements: Array = placements_by_cell[cell]
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.mesh = source.mesh
			multimesh.instance_count = cell_placements.size()
			var mesh_bounds := source.mesh.get_aabb()
			var combined_bounds := AABB()
			for index in range(cell_placements.size()):
				var instance_transform: Transform3D = cell_placements[index] * relative_transform
				multimesh.set_instance_transform(index, instance_transform)
				var instance_bounds: AABB = instance_transform * mesh_bounds
				combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
			multimesh.custom_aabb = combined_bounds.grow(0.7)
			var batch := MultiMeshInstance3D.new()
			batch.name = "CityVegetation_%s_%s_%d_%d" % [
				asset_name, str(source.name), cell.x, cell.y
			]
			batch.multimesh = multimesh
			batch.cast_shadow = (
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if not _mobile_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)
			add_child(batch)
			created_batches += 1
	asset_root.free()
	_vegetation_batch_count += created_batches
	return placements.size()


func _relative_transform_to_root(node: Node3D, model_root: Node3D) -> Transform3D:
	var result := node.transform
	var parent := node.get_parent()
	while parent != null and parent != model_root:
		if parent is Node3D:
			result = (parent as Node3D).transform * result
		parent = parent.get_parent()
	return result


func _add_pachira_tree_variant_batches(placements: Array[Transform3D]) -> Array[Transform3D]:
	# Each location selects one of four real tree variants. The resulting
	# MultiMeshes are additionally spatially partitioned for useful frustum culling.
	var final_placements: Array[Transform3D] = []
	var variant_names := ["a", "b", "c", "d"]
	var variant_scales := [3.30, 5.20, 3.90, 2.80]
	var variant_sources: Dictionary = {"a": [], "b": [], "c": [], "d": []}
	var variant_roots: Dictionary = {}
	if placements.is_empty() or not ResourceLoader.exists(TREE_ASSET):
		push_warning("Pachira tree asset is unavailable; skipping tree placement.")
		return final_placements

	var packed := load(TREE_ASSET) as PackedScene
	if packed == null:
		push_warning("Could not load Pachira glTF; skipping tree placement.")
		return final_placements
	var asset_root := packed.instantiate() as Node3D
	if asset_root == null:
		return final_placements

	var mesh_nodes := asset_root.find_children("*", "MeshInstance3D", true, false)
	for mesh_node in mesh_nodes:
		var source := mesh_node as MeshInstance3D
		if source == null or source.mesh == null:
			continue
		var source_name := str(source.name)
		for variant_name in variant_names:
			if not source_name.ends_with("_" + variant_name):
				continue
			var variant_list: Array = variant_sources[variant_name]
			variant_list.append(source)
			variant_sources[variant_name] = variant_list
			if source_name.contains("_bark_"):
				variant_roots[variant_name] = _relative_transform_to_root(source, asset_root)
			break

	for variant_name in variant_names:
		var variant_meshes: Array = variant_sources[variant_name]
		if not variant_roots.has(variant_name) or variant_meshes.size() < 2:
			push_error("CITY_TREE_VARIANT_FAIL incomplete Pachira mesh pair: " + variant_name)
			asset_root.free()
			return []

	var grouped_placements: Dictionary = {"a": {}, "b": {}, "c": {}, "d": {}}
	for index in range(placements.size()):
		var variant_index := index % variant_names.size()
		var variant_name: String = variant_names[variant_index]
		var source_placement: Transform3D = placements[index]
		var scale_value := float(variant_scales[variant_index])
		var final_transform := Transform3D(
			source_placement.basis.scaled(Vector3.ONE * scale_value),
			source_placement.origin
		)
		final_placements.append(final_transform)
		var cell := Vector2i(
			floori(final_transform.origin.x / VEGETATION_BATCH_CELL_SIZE),
			floori(final_transform.origin.z / VEGETATION_BATCH_CELL_SIZE)
		)
		var variant_cells: Dictionary = grouped_placements[variant_name]
		if not variant_cells.has(cell):
			variant_cells[cell] = []
		var cell_placements: Array = variant_cells[cell]
		cell_placements.append(final_transform)
		variant_cells[cell] = cell_placements
		grouped_placements[variant_name] = variant_cells
		_tree_variant_instance_counts[variant_name] = int(_tree_variant_instance_counts[variant_name]) + 1

	for variant_name in variant_names:
		var variant_root: Transform3D = variant_roots[variant_name]
		var inverse_variant_root := variant_root.affine_inverse()
		var variant_cells: Dictionary = grouped_placements[variant_name]
		for cell in variant_cells:
			var cell_placements: Array = variant_cells[cell]
			for mesh_node in variant_sources[variant_name]:
				var source := mesh_node as MeshInstance3D
				var relative_transform := inverse_variant_root * _relative_transform_to_root(source, asset_root)
				var multimesh := MultiMesh.new()
				multimesh.transform_format = MultiMesh.TRANSFORM_3D
				multimesh.mesh = source.mesh
				multimesh.instance_count = cell_placements.size()
				var mesh_bounds := source.mesh.get_aabb()
				var combined_bounds := AABB()
				for index in range(cell_placements.size()):
					var placement: Transform3D = cell_placements[index]
					var instance_transform := placement * relative_transform
					multimesh.set_instance_transform(index, instance_transform)
					var instance_bounds: AABB = instance_transform * mesh_bounds
					combined_bounds = instance_bounds if index == 0 else combined_bounds.merge(instance_bounds)
				multimesh.custom_aabb = combined_bounds.grow(0.7)
				var batch := MultiMeshInstance3D.new()
				batch.name = "CityTree_%s_%s_%d_%d" % [
					variant_name, str(source.name), cell.x, cell.y
				]
				batch.multimesh = multimesh
				batch.cast_shadow = (
					GeometryInstance3D.SHADOW_CASTING_SETTING_ON
					if not _mobile_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				)
				add_child(batch)
				_vegetation_batch_count += 1
	asset_root.free()
	return final_placements


func _add_tree_trunk_collisions(placements: Array[Transform3D]) -> void:
	# One compact trunk proxy per visible tree; the broad canopy stays non-solid.
	var body := StaticBody3D.new()
	body.name = "CityTreeTrunkCollisions"
	var trunk_heights := [0.84, 0.58, 1.02, 1.62]
	var trunk_radii := [0.15, 0.11, 0.17, 0.20]
	for index in range(placements.size()):
		var variant_index := index % 4
		var scale_value := placements[index].basis.get_scale().y
		var trunk_height := float(trunk_heights[variant_index]) * scale_value
		var trunk_radius := float(trunk_radii[variant_index]) * scale_value
		_add_tree_trunk_shape(body, placements[index].origin, trunk_height, trunk_radius)
	add_child(body)


func _add_tree_trunk_shape(parent: Node3D, base_position: Vector3,
		trunk_height: float, trunk_radius: float) -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = trunk_radius
	capsule.height = maxf(trunk_height, trunk_radius * 2.0)
	collision.shape = capsule
	collision.position = base_position + Vector3(0.0, capsule.height * 0.5, 0.0)
	parent.add_child(collision)


func _add_approximate_static_collision(model_root: Node3D) -> int:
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
		var relative_transform := _relative_transform_to_root(mesh_instance, model_root)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = relative_transform
		collision_body.add_child(collision)
		shape_count += 1
	if shape_count == 0:
		collision_body.queue_free()
		push_warning("CITY_ROCK_COLLISION_SKIP no convex mesh shapes for %s." % model_root.name)
	return shape_count


func _place_model(asset_name: String, x: float, z: float, scale_value: float,
		yaw: float = 0.0, far_distance: float = 150.0,
		cast_shadows: bool = false, solid_collision: bool = false) -> Node3D:
	var path := MODEL_ROOT + asset_name + "/" + asset_name + "_1k.gltf"
	var instance := _load_model_root(path, false)
	if instance == null:
		push_warning("Optional city model is not imported; skipping: " + asset_name)
		return null
	instance.name = asset_name
	instance.position = Vector3(x, _terrain.height_at(x, z), z)
	instance.rotation.y = yaw
	instance.scale = Vector3.ONE * scale_value
	for node in instance.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		geometry.visibility_range_end = maxf(far_distance, 480.0) if solid_collision else far_distance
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


func _build_rocks() -> void:
	_place_model("rock_moss_set_01", -158.0, -89.0, 0.92, 0.6, 220.0, true, true)
	_place_model("boulder_01", 160.0, 96.0, 0.78, 1.8, 220.0, true, true)
	_place_model("rock_moss_set_01", -166.0, 107.0, 0.64, 2.4, 210.0, true, true)
	_place_model("boulder_01", 152.0, -112.0, 0.58, 0.3, 210.0, true, true)


func _make_roof_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.roughness = 0.88
	material.metallic = 0.04
	material.vertex_color_use_as_albedo = true
	# Reuse the project's compact 1K concrete PBR set for textured flat roofs.
	# Per-instance vertex colors keep the silhouettes varied without new materials.
	var texture_base := "res://Assets/Imported/Textures/Concrete034/Concrete034_1K-JPG_"
	var color_path := texture_base + "Color.jpg"
	var normal_path := texture_base + "NormalGL.jpg"
	var roughness_path := texture_base + "Roughness.jpg"
	if ResourceLoader.exists(color_path):
		material.albedo_texture = load(color_path) as Texture2D
	if ResourceLoader.exists(normal_path):
		material.normal_texture = load(normal_path) as Texture2D
		material.normal_enabled = material.normal_texture != null
	if ResourceLoader.exists(roughness_path):
		material.roughness_texture = load(roughness_path) as Texture2D
	material.normal_scale = 0.42
	material.uv1_scale = Vector3(7.0, 7.0, 7.0)
	return material


func _finish_city_build() -> void:
	print("PISHTAZ_CITY_ASSETS_READY buildings=%d residential=%d commercial=%d warehouse=%d module_batches=%d module_instances=%d crown_modules=%d trees=%d shrub_clusters=%d grass_strips=%d vegetation_batches=%d rock_props=%d" % [
		_building_count, _residential_count, _commercial_count, _warehouse_count,
		_module_batch_count, _module_instance_count, _crown_module_instance_count, _tree_instance_count,
		_shrub_instance_count, _weed_instance_count, _vegetation_batch_count,
		_placed_model_count
	])


func get_city_audit_data() -> Dictionary:
	return {
		"building_count": _building_count,
		"residential_count": _residential_count,
		"commercial_count": _commercial_count,
		"warehouse_count": _warehouse_count,
		"module_batch_count": _module_batch_count,
		"module_instance_count": _module_instance_count,
		"crown_module_instance_count": _crown_module_instance_count,
		"roof_instance_count": _roof_transforms.size(),
		"reflective_glass_surface_count": _reflective_glass_surface_count,
		"tree_instance_count": _tree_instance_count,
		"tree_variant_instance_counts": _tree_variant_instance_counts.duplicate(),
		"shrub_cluster_count": _shrub_instance_count,
		"grass_strip_count": _weed_instance_count,
		"vegetation_batch_count": _vegetation_batch_count,
		"rock_prop_count": _placed_model_count
	}
