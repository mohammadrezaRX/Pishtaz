extends Node3D
class_name TerrainGenerator

const WORLD_SIZE := 512.0
const CHUNK_SIZE := 128.0
const GRID_RESOLUTION := 65
const CHUNK_COUNT := 4

var _broad_noise := FastNoiseLite.new()
var _detail_noise := FastNoiseLite.new()
var _ridge_noise := FastNoiseLite.new()
var _terrain_material: ShaderMaterial
var _flatten_pads: Array[Vector3] = [
	Vector3(66.0, -104.0, 25.0),
	Vector3(-78.0, 82.0, 29.0)
]

func set_texture_scale(tile_size_m: float) -> void:
	if _terrain_material == null:
		return
	_terrain_material.set_shader_parameter("texture_scale", 1.0 / maxf(tile_size_m, 0.1))


func build() -> void:
	_configure_noise()
	_terrain_material = _create_terrain_material()
	var chunk_total := 0
	for chunk_x in range(CHUNK_COUNT):
		for chunk_z in range(CHUNK_COUNT):
			_build_chunk(chunk_x, chunk_z)
			chunk_total += 1
	print("PISHTAZ_TERRAIN_READY chunks=%d grid=%dx%d world=%.0fm" % [
		chunk_total, GRID_RESOLUTION, GRID_RESOLUTION, WORLD_SIZE
	])


func height_at(world_x: float, world_z: float) -> float:
	var height := _raw_height_at(world_x, world_z)
	for pad in _flatten_pads:
		var distance := Vector2(world_x - pad.x, world_z - pad.y).length()
		var fade := _smoothstep(pad.z - 7.0, pad.z, distance)
		var pad_height := _raw_height_at(pad.x, pad.y)
		height = lerpf(pad_height, height, fade)
	return height


func _raw_height_at(world_x: float, world_z: float) -> float:
	var broad := _broad_noise.get_noise_2d(world_x, world_z) * 7.8
	var detail := _detail_noise.get_noise_2d(world_x, world_z) * 1.35
	var ridge_value := 1.0 - absf(_ridge_noise.get_noise_2d(world_x, world_z))
	var ridges := (ridge_value - 0.52) * 2.3
	var hills := broad + detail + ridges
	# Keep the original vehicle test road and its shoulders level. Terrain rises
	# naturally outside the roadside corridor instead of intersecting the road.
	var road_fade := _smoothstep(15.0, 31.0, absf(world_x))
	return hills * road_fade


func _smoothstep(edge_a: float, edge_b: float, value: float) -> float:
	var t := clampf((value - edge_a) / (edge_b - edge_a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _configure_noise() -> void:
	_broad_noise.seed = 24681357
	_broad_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_broad_noise.frequency = 0.0058
	_broad_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_broad_noise.fractal_octaves = 4
	_broad_noise.fractal_lacunarity = 2.0
	_broad_noise.fractal_gain = 0.48

	_detail_noise.seed = 918273
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail_noise.frequency = 0.032
	_detail_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail_noise.fractal_octaves = 3
	_detail_noise.fractal_lacunarity = 2.1
	_detail_noise.fractal_gain = 0.42

	_ridge_noise.seed = 7654321
	_ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_ridge_noise.frequency = 0.009
	_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge_noise.fractal_octaves = 3


func _create_terrain_material() -> ShaderMaterial:
	var shader := load("res://shaders/terrain_blend.gdshader") as Shader
	assert(shader != null, "Missing terrain blend shader.")
	var material := ShaderMaterial.new()
	material.shader = shader
	var texture_paths := {
		"grass_albedo": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_Color.jpg",
		"soil_albedo": "res://Assets/Imported/Textures/Ground109/Ground109_1K-JPG_Color.jpg",
		"leaf_mud_albedo": "res://Assets/Imported/Textures/Ground106/Ground106_1K-JPG_Color.jpg",
		"rock_albedo": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_Color.jpg",
		"grass_normal": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_NormalGL.jpg",
		"soil_normal": "res://Assets/Imported/Textures/Ground109/Ground109_1K-JPG_NormalGL.jpg",
		"leaf_mud_normal": "res://Assets/Imported/Textures/Ground106/Ground106_1K-JPG_NormalGL.jpg",
		"rock_normal": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_NormalGL.jpg",
		"grass_roughness": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_Roughness.jpg",
		"soil_roughness": "res://Assets/Imported/Textures/Ground109/Ground109_1K-JPG_Roughness.jpg",
		"leaf_mud_roughness": "res://Assets/Imported/Textures/Ground106/Ground106_1K-JPG_Roughness.jpg",
		"rock_roughness": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_Roughness.jpg",
		"grass_ao": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_AmbientOcclusion.jpg",
		"soil_ao": "res://Assets/Imported/Textures/Ground109/Ground109_1K-JPG_AmbientOcclusion.jpg",
		"leaf_mud_ao": "res://Assets/Imported/Textures/Ground106/Ground106_1K-JPG_AmbientOcclusion.jpg",
		"rock_ao": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_AmbientOcclusion.jpg"
	}
	for uniform_name in texture_paths:
		var texture := load(texture_paths[uniform_name]) as Texture2D
		assert(texture != null, "Missing terrain PBR texture: " + texture_paths[uniform_name])
		material.set_shader_parameter(uniform_name, texture)
	material.set_shader_parameter("texture_scale", 0.125)
	return material


func _build_chunk(chunk_x: int, chunk_z: int) -> void:
	var spacing := CHUNK_SIZE / float(GRID_RESOLUTION - 1)
	var center_x := -WORLD_SIZE * 0.5 + (float(chunk_x) + 0.5) * CHUNK_SIZE
	var center_z := -WORLD_SIZE * 0.5 + (float(chunk_z) + 0.5) * CHUNK_SIZE

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var heights := PackedFloat32Array()
	vertices.resize(GRID_RESOLUTION * GRID_RESOLUTION)
	normals.resize(GRID_RESOLUTION * GRID_RESOLUTION)
	uvs.resize(GRID_RESOLUTION * GRID_RESOLUTION)
	heights.resize(GRID_RESOLUTION * GRID_RESOLUTION)

	for z in range(GRID_RESOLUTION):
		for x in range(GRID_RESOLUTION):
			var local_x := -CHUNK_SIZE * 0.5 + float(x) * spacing
			var local_z := -CHUNK_SIZE * 0.5 + float(z) * spacing
			var world_x := center_x + local_x
			var world_z := center_z + local_z
			var height := height_at(world_x, world_z)
			var index := z * GRID_RESOLUTION + x
			vertices[index] = Vector3(local_x, height, local_z)
			heights[index] = height
			uvs[index] = Vector2(world_x, world_z) * 0.075

			var left_height := height_at(world_x - spacing, world_z)
			var right_height := height_at(world_x + spacing, world_z)
			var back_height := height_at(world_x, world_z - spacing)
			var front_height := height_at(world_x, world_z + spacing)
			normals[index] = Vector3(
				left_height - right_height,
				spacing * 2.0,
				back_height - front_height
			).normalized()

	var indices := PackedInt32Array()
	indices.resize((GRID_RESOLUTION - 1) * (GRID_RESOLUTION - 1) * 6)
	var cursor := 0
	for z in range(GRID_RESOLUTION - 1):
		for x in range(GRID_RESOLUTION - 1):
			var top_left := z * GRID_RESOLUTION + x
			var top_right := top_left + 1
			var bottom_left := top_left + GRID_RESOLUTION
			var bottom_right := bottom_left + 1
			# Winding is counter-clockwise from above so the terrain faces upward.
			indices[cursor] = top_left
			indices[cursor + 1] = bottom_left
			indices[cursor + 2] = top_right
			indices[cursor + 3] = top_right
			indices[cursor + 4] = bottom_left
			indices[cursor + 5] = bottom_right
			cursor += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var terrain_mesh := ArrayMesh.new()
	terrain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	terrain_mesh.surface_set_material(0, _terrain_material)

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "TerrainChunk_%d_%d" % [chunk_x, chunk_z]
	terrain_body.position = Vector3(center_x, 0.0, center_z)
	terrain_body.set_meta("surface_friction", 0.68)
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.68
	physics_material.rough = true
	terrain_body.physics_material_override = physics_material
	add_child(terrain_body)

	var collision := CollisionShape3D.new()
	collision.name = "HeightfieldCollision"
	var height_shape := HeightMapShape3D.new()
	height_shape.map_width = GRID_RESOLUTION
	height_shape.map_depth = GRID_RESOLUTION
	height_shape.map_data = heights
	collision.shape = height_shape
	collision.scale = Vector3(spacing, 1.0, spacing)
	terrain_body.add_child(collision)

	var surface := MeshInstance3D.new()
	surface.name = "TerrainSurface"
	surface.mesh = terrain_mesh
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	terrain_body.add_child(surface)
