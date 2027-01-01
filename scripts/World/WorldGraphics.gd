extends RefCounted
## Mobile-first world geometry helpers. All repeated architecture is batched through MultiMesh.

const TERRAIN_HALF_EXTENT := 250.0
const TERRAIN_CELLS := 100
const TERRAIN_STEP := (TERRAIN_HALF_EXTENT * 2.0) / float(TERRAIN_CELLS)


static func terrain_height(x: float, z: float) -> float:
	# Keep the complete road/shoulder corridor level, then blend into rolling terrain.
	var blend := clampf((absf(x) - 14.0) / 22.0, 0.0, 1.0)
	blend = blend * blend * (3.0 - 2.0 * blend)
	for intersection_z in [-63.0, 63.0]:
		var z_blend := clampf((absf(z - intersection_z) - 7.5) / 14.0, 0.0, 1.0)
		var x_blend := clampf((absf(x) - 75.0) / 16.0, 0.0, 1.0)
		blend = minf(blend, maxf(z_blend, x_blend))
	var broad_hills := sin(x * 0.027 + sin(z * 0.014) * 1.4) * 1.65
	var cross_slope := cos(z * 0.021 + x * 0.011) * 1.05
	var low_detail := sin((x + z) * 0.061) * 0.22 + cos((x - z) * 0.047) * 0.18
	return (broad_hills + cross_slope + low_detail) * blend


static func build_terrain(parent: Node3D, material: Material) -> StaticBody3D:
	var terrain_body := StaticBody3D.new()
	terrain_body.name = "RollingTerrain"
	terrain_body.set_meta("surface_friction", 0.62)
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.62
	physics_material.rough = true
	terrain_body.physics_material_override = physics_material
	parent.add_child(terrain_body)

	var surface_tool := SurfaceTool.new()
	surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height_data := PackedFloat32Array()
	for z_index in range(TERRAIN_CELLS + 1):
		for x_index in range(TERRAIN_CELLS + 1):
			var grid_x := -TERRAIN_HALF_EXTENT + float(x_index) * TERRAIN_STEP
			var grid_z := -TERRAIN_HALF_EXTENT + float(z_index) * TERRAIN_STEP
			height_data.append(terrain_height(grid_x, grid_z))
	for z_index in range(TERRAIN_CELLS):
		for x_index in range(TERRAIN_CELLS):
			var x0 := -TERRAIN_HALF_EXTENT + float(x_index) * TERRAIN_STEP
			var x1 := x0 + TERRAIN_STEP
			var z0 := -TERRAIN_HALF_EXTENT + float(z_index) * TERRAIN_STEP
			var z1 := z0 + TERRAIN_STEP
			_add_terrain_triangle(surface_tool, x0, z0, x0, z1, x1, z0)
			_add_terrain_triangle(surface_tool, x1, z0, x0, z1, x1, z1)
	surface_tool.index()
	surface_tool.generate_normals()
	var terrain_mesh := surface_tool.commit()
	terrain_mesh.surface_set_name(0, "TerrainSurface")

	var surface := MeshInstance3D.new()
	surface.name = "TerrainPBR"
	surface.mesh = terrain_mesh
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_body.add_child(surface)

	var collision := CollisionShape3D.new()
	var collision_shape := HeightMapShape3D.new()
	collision_shape.map_width = TERRAIN_CELLS + 1
	collision_shape.map_depth = TERRAIN_CELLS + 1
	collision.scale = Vector3(TERRAIN_STEP, 1.0, TERRAIN_STEP)
	collision_shape.map_data = height_data
	collision.shape = collision_shape
	terrain_body.add_child(collision)
	return terrain_body


static func _add_terrain_triangle(
	surface_tool: SurfaceTool,
	ax: float, az: float,
	bx: float, bz: float,
	cx: float, cz: float
) -> void:
	for point in [Vector2(ax, az), Vector2(bx, bz), Vector2(cx, cz)]:
		surface_tool.set_uv(Vector2(
			(point.x + TERRAIN_HALF_EXTENT) / (TERRAIN_HALF_EXTENT * 2.0),
			(point.y + TERRAIN_HALF_EXTENT) / (TERRAIN_HALF_EXTENT * 2.0)
		))
		surface_tool.add_vertex(Vector3(point.x, terrain_height(point.x, point.y), point.y))


static func build_city(parent: Node3D, concrete_material: Material) -> void:
	var city_root := Node3D.new()
	city_root.name = "ProceduralCityBlocks"
	parent.add_child(city_root)

	var wall_materials: Array[StandardMaterial3D] = []
	var wall_colors := [
		Color(0.72, 0.66, 0.56),
		Color(0.79, 0.76, 0.68),
		Color(0.57, 0.59, 0.57),
		Color(0.68, 0.57, 0.47)
	]
	var plaster_base := "res://Assets/Imported/Textures/Plaster001/Plaster001_1K-JPG_"
	var plaster_color: Texture2D
	var plaster_normal: Texture2D
	var plaster_roughness: Texture2D
	if ResourceLoader.exists(plaster_base + "Color.jpg"):
		plaster_color = load(plaster_base + "Color.jpg") as Texture2D
	if ResourceLoader.exists(plaster_base + "NormalGL.jpg"):
		plaster_normal = load(plaster_base + "NormalGL.jpg") as Texture2D
	if ResourceLoader.exists(plaster_base + "Roughness.jpg"):
		plaster_roughness = load(plaster_base + "Roughness.jpg") as Texture2D
	for color in wall_colors:
		var wall := StandardMaterial3D.new()
		wall.albedo_color = color
		wall.albedo_texture = plaster_color
		wall.normal_texture = plaster_normal
		wall.normal_enabled = plaster_normal != null
		wall.roughness_texture = plaster_roughness
		wall.roughness = 0.88
		wall.uv1_scale = Vector3(4.0, 4.0, 1.0)
		wall_materials.append(wall)

	var window_material := StandardMaterial3D.new()
	window_material.albedo_color = Color(0.055, 0.105, 0.145)
	window_material.metallic = 0.22
	window_material.roughness = 0.24

	var roof_material := StandardMaterial3D.new()
	roof_material.albedo_color = Color(0.39, 0.37, 0.33)
	roof_material.roughness = 0.94

	var door_material := StandardMaterial3D.new()
	door_material.albedo_color = Color(0.19, 0.15, 0.12)
	door_material.roughness = 0.78

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	var window_mesh := BoxMesh.new()
	window_mesh.size = Vector3(0.10, 1.12, 1.35)
	var balcony_mesh := BoxMesh.new()
	balcony_mesh.size = Vector3(1.05, 0.16, 2.7)
	var door_mesh := BoxMesh.new()
	door_mesh.size = Vector3(0.12, 2.15, 1.12)
	var roof_tank_mesh := CylinderMesh.new()
	roof_tank_mesh.top_radius = 0.48
	roof_tank_mesh.bottom_radius = 0.54
	roof_tank_mesh.height = 1.15
	var tank_material := StandardMaterial3D.new()
	tank_material.albedo_color = Color(0.49, 0.53, 0.55)
	tank_material.metallic = 0.28
	tank_material.roughness = 0.56

	var wall_batches: Array = [[], [], [], []]
	var roof_transforms: Array[Transform3D] = []
	var window_transforms: Array[Transform3D] = []
	var balcony_transforms: Array[Transform3D] = []
	var door_transforms: Array[Transform3D] = []
	var tank_transforms: Array[Transform3D] = []
	var collision_body := StaticBody3D.new()
	collision_body.name = "BuildingCollision"
	city_root.add_child(collision_body)

	var rng := RandomNumberGenerator.new()
	rng.seed = 740218
	for block_index in range(9):
		var z := -160.0 + float(block_index) * 40.0
		for side in [-1.0, 1.0]:
			var width := rng.randf_range(9.0, 13.5)
			var depth := rng.randf_range(12.0, 17.0)
			var height := rng.randf_range(10.5, 23.0)
			var center_x: float = side * (29.0 + width * 0.5 + rng.randf_range(0.0, 2.0))
			var center_z := z + rng.randf_range(-5.0, 5.0)
			var base_y := terrain_height(center_x, center_z)
			var material_index := rng.randi_range(0, wall_materials.size() - 1)

			var wall_basis := Basis().scaled(Vector3(width, height, depth))
			wall_batches[material_index].append(Transform3D(
				wall_basis,
				Vector3(center_x, base_y + height * 0.5, center_z)
			))
			roof_transforms.append(Transform3D(
				Basis().scaled(Vector3(width * 1.035, 0.42, depth * 1.035)),
				Vector3(center_x, base_y + height + 0.19, center_z)
			))

			var floors := maxi(2, floori(height / 2.9))
			for floor_index in range(floors):
				var floor_y := base_y + 1.75 + float(floor_index) * 2.75
				for window_index in range(3):
					var window_z := center_z + (float(window_index) - 1.0) * depth * 0.29
					var facade_x: float = center_x - side * (width * 0.5 + 0.065)
					window_transforms.append(Transform3D(
						Basis(),
						Vector3(facade_x, floor_y, window_z)
					))
				if floor_index > 0 and rng.randf() < 0.38:
					var balcony_x: float = center_x - side * (width * 0.5 + 0.48)
					balcony_transforms.append(Transform3D(
						Basis(),
						Vector3(balcony_x, floor_y - 0.72, center_z)
					))

			door_transforms.append(Transform3D(
				Basis(),
				Vector3(center_x - side * (width * 0.5 + 0.075), base_y + 1.08, center_z)
			))
			if rng.randf() < 0.62:
				tank_transforms.append(Transform3D(
					Basis().scaled(Vector3.ONE),
					Vector3(center_x + rng.randf_range(-width * 0.2, width * 0.2),
						base_y + height + 1.0, center_z + rng.randf_range(-depth * 0.2, depth * 0.2))
				))

			var building_shape := BoxShape3D.new()
			building_shape.size = Vector3(width, height, depth)
			var building_collider := CollisionShape3D.new()
			building_collider.shape = building_shape
			building_collider.position = Vector3(center_x, base_y + height * 0.5, center_z)
			collision_body.add_child(building_collider)

	for index in range(wall_batches.size()):
		_add_multimesh(city_root, "BuildingFacadeBatch%d" % index, unit_box, wall_materials[index], wall_batches[index])
	_add_multimesh(city_root, "BuildingRooflineBatch", unit_box, roof_material, roof_transforms)
	_add_multimesh(city_root, "BuildingWindowBatch", window_mesh, window_material, window_transforms)
	_add_multimesh(city_root, "BuildingBalconyBatch", balcony_mesh, concrete_material, balcony_transforms)
	_add_multimesh(city_root, "BuildingEntranceBatch", door_mesh, door_material, door_transforms)
	_add_multimesh(city_root, "RooftopWaterTankBatch", roof_tank_mesh, tank_material, tank_transforms)


static func build_crossroads(parent: Node3D, asphalt_material: Material, concrete_material: Material) -> void:
	var line_material := StandardMaterial3D.new()
	line_material.albedo_color = Color(0.91, 0.88, 0.73)
	line_material.roughness = 0.82

	var road_mesh := PlaneMesh.new()
	road_mesh.size = Vector2(150.0, 10.0)
	var center_dash_mesh := BoxMesh.new()
	center_dash_mesh.size = Vector3(4.2, 0.026, 0.14)
	var edge_line_mesh := BoxMesh.new()
	edge_line_mesh.size = Vector3(150.0, 0.026, 0.12)
	var dash_transforms: Array[Transform3D] = []
	for x in range(-69, 70, 10):
		dash_transforms.append(Transform3D(Basis(), Vector3(float(x), 0.139, 0.0)))
	var edge_transforms: Array[Transform3D] = []
	for side in [-1.0, 1.0]:
		edge_transforms.append(Transform3D(Basis(), Vector3(0.0, 0.139, side * 4.42)))

	for intersection_z in [-63.0, 63.0]:
		var road_body := StaticBody3D.new()
		road_body.name = "CrossStreet_%d" % int(intersection_z)
		road_body.position.z = intersection_z
		road_body.set_meta("surface_friction", 1.08)
		var road_physics := PhysicsMaterial.new()
		road_physics.friction = 1.0
		road_body.physics_material_override = road_physics
		parent.add_child(road_body)

		var road_collision := CollisionShape3D.new()
		var road_shape := BoxShape3D.new()
		road_shape.size = Vector3(150.0, 0.24, 10.0)
		road_collision.shape = road_shape
		road_body.add_child(road_collision)

		var road_surface := MeshInstance3D.new()
		road_surface.name = "AsphaltSurface"
		road_surface.mesh = road_mesh
		road_surface.position.y = 0.125
		road_surface.material_override = asphalt_material
		road_body.add_child(road_surface)

		for side in [-1.0, 1.0]:
			var curb_body := StaticBody3D.new()
			curb_body.name = "CrossStreetCurb"
			curb_body.position = Vector3(0.0, 0.16, side * 5.24 + intersection_z)
			parent.add_child(curb_body)
			var curb_collision := CollisionShape3D.new()
			var curb_shape := BoxShape3D.new()
			curb_shape.size = Vector3(150.0, 0.32, 0.42)
			curb_collision.shape = curb_shape
			curb_body.add_child(curb_collision)
			var curb_visual := MeshInstance3D.new()
			var curb_mesh := BoxMesh.new()
			curb_mesh.size = curb_shape.size
			curb_visual.mesh = curb_mesh
			curb_visual.material_override = concrete_material
			curb_body.add_child(curb_visual)

			var sidewalk := MeshInstance3D.new()
			sidewalk.name = "CrossStreetSidewalk"
			var sidewalk_mesh := PlaneMesh.new()
			sidewalk_mesh.size = Vector2(150.0, 1.8)
			sidewalk.mesh = sidewalk_mesh
			sidewalk.position = Vector3(0.0, 0.012, side * 6.45 + intersection_z)
			sidewalk.material_override = concrete_material
			parent.add_child(sidewalk)

		_add_multimesh(road_body, "CrossStreetCenterDashes", center_dash_mesh, line_material, dash_transforms)
		_add_multimesh(road_body, "CrossStreetEdgeLines", edge_line_mesh, line_material, edge_transforms)


static func _add_multimesh(
	parent: Node3D,
	batch_name: String,
	mesh: Mesh,
	material: Material,
	transforms: Array
) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	var combined_bounds := AABB()
	var mesh_bounds := mesh.get_aabb()
	for index in range(transforms.size()):
		var instance_transform: Transform3D = transforms[index]
		multimesh.set_instance_transform(index, instance_transform)
		var bounds := instance_transform * mesh_bounds
		combined_bounds = bounds if index == 0 else combined_bounds.merge(bounds)
	multimesh.custom_aabb = combined_bounds.grow(0.5)

	var instance := MultiMeshInstance3D.new()
	instance.name = batch_name
	instance.multimesh = multimesh
	instance.material_override = material
	parent.add_child(instance)
