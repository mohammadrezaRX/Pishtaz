extends Node3D
class_name TerrainGenerator

const WORLD_SIZE := 512.0
const CHUNK_SIZE := 128.0
const LOW_DETAIL_GRID_RESOLUTION := 65
const HIGH_DETAIL_GRID_RESOLUTION := 129
const COLLISION_GRID_RESOLUTION := int(CHUNK_SIZE) + 1
const CHUNK_COUNT := 4
const TOWN_PAD_FADE_WIDTH := 30.0
const DRIVABLE_SURFACE_FRICTION := 0.92

var _broad_noise := FastNoiseLite.new()
var _detail_noise := FastNoiseLite.new()
var _ridge_noise := FastNoiseLite.new()
var _terrain_material: ShaderMaterial
var _mobile_mode := false
var _pad_heights: Array[float] = []
# A broad, level town footprint keeps every modular building upright while
# the terrain outside it rises into the surrounding hills.
var _flatten_pads: Array[Vector3] = [
	Vector3(0.0, 0.0, 205.0)
]

func set_texture_scale(tile_size_m: float) -> void:
	if _terrain_material == null:
		return
	_terrain_material.set_shader_parameter("texture_scale", 1.0 / maxf(tile_size_m, 0.1))


func build() -> void:
	_prepare_terrain_build()
	var chunk_total := 0
	for chunk_x in range(CHUNK_COUNT):
		for chunk_z in range(CHUNK_COUNT):
			_build_chunk(chunk_x, chunk_z)
			chunk_total += 1
	_finish_terrain_build(chunk_total)


func build_async() -> void:
	_prepare_terrain_build()
	var chunk_total := 0
	for chunk_x in range(CHUNK_COUNT):
		for chunk_z in range(CHUNK_COUNT):
			_build_chunk(chunk_x, chunk_z)
			chunk_total += 1
			# Yield between chunks so the full-screen loading bar and OS event loop keep running.
			await get_tree().process_frame
	_finish_terrain_build(chunk_total)


func _prepare_terrain_build() -> void:
	_mobile_mode = OS.has_feature("android") or OS.has_feature("ios")
	_configure_noise()
	_terrain_material = _create_terrain_material()


func _finish_terrain_build(chunk_total: int) -> void:
	print("PISHTAZ_TERRAIN_READY chunks=%d high_detail_chunks=4 high_grid=%dx%d low_grid=%dx%d world=%.0fm" % [
		chunk_total, HIGH_DETAIL_GRID_RESOLUTION, HIGH_DETAIL_GRID_RESOLUTION,
		LOW_DETAIL_GRID_RESOLUTION, LOW_DETAIL_GRID_RESOLUTION, WORLD_SIZE
	])


func height_at(world_x: float, world_z: float) -> float:
	var height := _raw_height_at(world_x, world_z)
	for index in range(_flatten_pads.size()):
		var pad: Vector3 = _flatten_pads[index]
		var offset := Vector2(world_x - pad.x, world_z - pad.y)
		if offset.length_squared() >= pad.z * pad.z:
			continue
		var fade := _smoothstep(pad.z - TOWN_PAD_FADE_WIDTH, pad.z, offset.length())
		height = lerpf(_pad_heights[index], height, fade)
	return height


func _raw_height_at(world_x: float, world_z: float) -> float:
	var broad := _broad_noise.get_noise_2d(world_x, world_z) * 7.8
	var detail := _detail_noise.get_noise_2d(world_x, world_z) * 1.35
	var ridge_value := 1.0 - absf(_ridge_noise.get_noise_2d(world_x, world_z))
	var ridges := (ridge_value - 0.52) * 2.3
	var hills := broad + detail + ridges
	# A few soft macro-hills sit beyond the town perimeter; the central town
	# remains a smooth driving area and the distant skyline is not a flat plane.
	var east_hill := exp(-pow((world_x - 172.0) / 46.0, 2.0) - pow((world_z - 108.0) / 64.0, 2.0)) * 15.0
	var west_hill := exp(-pow((world_x + 172.0) / 50.0, 2.0) - pow((world_z + 106.0) / 66.0, 2.0)) * 13.0
	var far_ridge := exp(-pow((world_x + 188.0) / 44.0, 2.0) - pow((world_z - 132.0) / 58.0, 2.0)) * 10.0
	# Keep the original vehicle test road and its shoulders level. Terrain rises
	# naturally outside the roadside corridor instead of intersecting the road.
	var road_fade := _smoothstep(15.0, 31.0, absf(world_x))
	return (hills + east_hill + west_hill + far_ridge) * road_fade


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

	# Cache the flattened-pad elevation once; recomputing this noise sample
	# for every terrain vertex was multiplying startup work by five per vertex.
	_pad_heights.clear()
	for pad in _flatten_pads:
		_pad_heights.append(_raw_height_at(pad.x, pad.y))


func _create_terrain_material() -> ShaderMaterial:
	var shader_path := "res://shaders/terrain_blend_mobile.gdshader" if _mobile_mode else "res://shaders/terrain_blend.gdshader"
	var shader := load(shader_path) as Shader
	assert(shader != null, "Missing terrain blend shader.")
	var material := ShaderMaterial.new()
	material.shader = shader
	var texture_paths := {
		"grass_albedo": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_Color.jpg",
		"soil_albedo": "res://Assets/Imported/Textures/Ground109/Ground109_1K-JPG_Color.jpg",
		"leaf_mud_albedo": "res://Assets/Imported/Textures/Ground106/Ground106_1K-JPG_Color.jpg",
		"rock_albedo": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_Color.jpg"
	}
	if _mobile_mode:
		texture_paths.merge({
			"grass_normal": "res://Assets/Imported/Textures/Grass003/Grass003_1K-JPG_NormalGL.jpg",
			"rock_normal": "res://Assets/Imported/Textures/Rock058/Rock058_1K-JPG_NormalGL.jpg"
		})
	else:
		texture_paths.merge({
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
		})
	for uniform_name in texture_paths:
		var texture := load(texture_paths[uniform_name]) as Texture2D
		assert(texture != null, "Missing terrain PBR texture: " + texture_paths[uniform_name])
		material.set_shader_parameter(uniform_name, texture)
	material.set_shader_parameter("texture_scale", 0.125)
	return material


func _build_chunk(chunk_x: int, chunk_z: int) -> void:
	var center_x := -WORLD_SIZE * 0.5 + (float(chunk_x) + 0.5) * CHUNK_SIZE
	var center_z := -WORLD_SIZE * 0.5 + (float(chunk_z) + 0.5) * CHUNK_SIZE
	# The four central driving chunks use one-metre visual spacing. Outer chunks
	# remain at two metres; both LODs share the same one-metre height samples,
	# so their borders line up exactly and their vertex normals stay consistent.
	var high_detail := absf(center_x) < CHUNK_SIZE and absf(center_z) < CHUNK_SIZE
	var grid_resolution := HIGH_DETAIL_GRID_RESOLUTION if high_detail else LOW_DETAIL_GRID_RESOLUTION
	var spacing := CHUNK_SIZE / float(grid_resolution - 1)
	var sample_resolution := COLLISION_GRID_RESOLUTION + 2
	var sampled_heights := PackedFloat32Array()
	sampled_heights.resize(sample_resolution * sample_resolution)
	for sample_z in range(sample_resolution):
		for sample_x in range(sample_resolution):
			var world_x := center_x - CHUNK_SIZE * 0.5 + float(sample_x - 1)
			var world_z := center_z - CHUNK_SIZE * 0.5 + float(sample_z - 1)
			sampled_heights[sample_z * sample_resolution + sample_x] = height_at(world_x, world_z)

	var visual_stride := 1 if high_detail else 2
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var collision_heights := PackedFloat32Array()
	vertices.resize(grid_resolution * grid_resolution)
	normals.resize(grid_resolution * grid_resolution)
	uvs.resize(grid_resolution * grid_resolution)
	collision_heights.resize(COLLISION_GRID_RESOLUTION * COLLISION_GRID_RESOLUTION)

	for z in range(grid_resolution):
		for x in range(grid_resolution):
			var local_x := -CHUNK_SIZE * 0.5 + float(x) * spacing
			var local_z := -CHUNK_SIZE * 0.5 + float(z) * spacing
			var world_x := center_x + local_x
			var world_z := center_z + local_z
			var sample_index := (z * visual_stride + 1) * sample_resolution + (x * visual_stride + 1)
			var index := z * grid_resolution + x
			vertices[index] = Vector3(local_x, sampled_heights[sample_index], local_z)
			uvs[index] = Vector2(world_x, world_z) * 0.075

			# A fixed one-metre derivative prevents visible normal seams where
			# the one-metre and two-metre mesh LODs meet.
			var left_height := sampled_heights[sample_index - 1]
			var right_height := sampled_heights[sample_index + 1]
			var back_height := sampled_heights[sample_index - sample_resolution]
			var front_height := sampled_heights[sample_index + sample_resolution]
			normals[index] = Vector3(
				left_height - right_height,
				2.0,
				back_height - front_height
			).normalized()

	for z in range(COLLISION_GRID_RESOLUTION):
		for x in range(COLLISION_GRID_RESOLUTION):
			var sample_index := (z + 1) * sample_resolution + (x + 1)
			collision_heights[z * COLLISION_GRID_RESOLUTION + x] = sampled_heights[sample_index]

	var indices := PackedInt32Array()
	indices.resize((grid_resolution - 1) * (grid_resolution - 1) * 6)
	var cursor := 0
	for z in range(grid_resolution - 1):
		for x in range(grid_resolution - 1):
			var top_left := z * grid_resolution + x
			var top_right := top_left + 1
			var bottom_left := top_left + grid_resolution
			var bottom_right := bottom_left + 1
			# Godot's ArrayMesh front-face winding is clockwise when viewed from above.
			indices[cursor] = top_left
			indices[cursor + 1] = top_right
			indices[cursor + 2] = bottom_left
			indices[cursor + 3] = top_right
			indices[cursor + 4] = bottom_right
			indices[cursor + 5] = bottom_left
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
	terrain_body.set_meta("surface_friction", DRIVABLE_SURFACE_FRICTION)
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = DRIVABLE_SURFACE_FRICTION
	physics_material.rough = true
	terrain_body.physics_material_override = physics_material
	add_child(terrain_body)

	var collision := CollisionShape3D.new()
	collision.name = "HeightfieldCollision"
	var height_shape := HeightMapShape3D.new()
	height_shape.map_width = COLLISION_GRID_RESOLUTION
	height_shape.map_depth = COLLISION_GRID_RESOLUTION
	height_shape.map_data = collision_heights
	collision.shape = height_shape
	collision.scale = Vector3.ONE
	terrain_body.add_child(collision)

	var surface := MeshInstance3D.new()
	surface.name = "TerrainSurface"
	surface.mesh = terrain_mesh
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if _mobile_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	terrain_body.add_child(surface)
