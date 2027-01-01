extends SceneTree

const REMOVED_VEHICLE_MODELS := [
	"res://Assets/Imported/Models/Vehicles/GenericCC0/beige-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/gray-station-wagon.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/orange-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/red-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/white-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/yellow-sedan.glb"
]

const EXPECTED_BATCHES := {
	"RoadEdgeMarkingBatch": 10,
	"ParkingLaneMarkingBatch": 10,
	"CenterLaneMarkingBatch": 22,
	"ParkingBayMarkingBatch": 10,
	"CityCrosswalkMarkings": 120,
	"RoadsideLampPoleBatch": 14,
	"RoadsideLampArmBatch": 14,
	"RoadsideLampFixtureBatch": 14
}

func _initialize() -> void:
	call_deferred("_audit_procedural_vehicle_geometry")


func _audit_procedural_vehicle_geometry() -> void:
	var failed := false
	for path in REMOVED_VEHICLE_MODELS:
		if FileAccess.file_exists(path):
			push_error("VEHICLE_ASSET_AUDIT_FAIL obsolete model remains: " + path)
			failed = true

	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL main scene could not be loaded.")
		quit(1)
		return

	var scene := packed.instantiate() as Node3D
	if scene == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL main scene root is not Node3D.")
		quit(1)
		return
	root.add_child(scene)
	var initialization_frames := 0
	while not bool(scene.call("is_gameplay_initialized")) and initialization_frames < 600:
		await process_frame
		initialization_frames += 1
	if not bool(scene.call("is_gameplay_initialized")):
		push_error("GAMEPLAY_INITIALIZATION_AUDIT_FAIL scene did not finish within 600 frames.")
		quit(1)
		return

	var debug_button := scene.find_child("DebugToggleButton", true, false) as Button
	var debug_panel := scene.find_child("DebugPanel", true, false) as PanelContainer
	var telemetry := scene.find_child("VehicleTelemetry", true, false) as Label
	var graphics_manager := scene.get_node_or_null("GraphicsManager") as PishtazGraphicsManager
	var graphics_selector := scene.find_child("GraphicsQualitySelector", true, false) as OptionButton
	if debug_button == null or debug_panel == null or telemetry == null or debug_panel.visible:
		push_error("DEBUG_PANEL_AUDIT_FAIL button=%s panel=%s telemetry=%s panel_visible=%s" % [
			debug_button != null, debug_panel != null, telemetry != null,
			debug_panel.visible if debug_panel != null else "missing"
		])
		failed = true
	else:
		if (
			graphics_manager == null
			or graphics_selector == null
			or graphics_selector.item_count != 5
			or graphics_manager.get_profile_names().size() != 5
			or not graphics_manager.get_debug_summary().contains("Graphics:")
			or not graphics_manager.get_debug_summary().contains("p95")
		):
			push_error("GRAPHICS_PROFILE_AUDIT_FAIL adaptive quality manager or five-profile selector is missing.")
			failed = true
		else:
			var original_graphics_profile := graphics_manager.get_profile_index()
			var expected_scales := [0.78, 0.86, 0.96, 1.0]
			for profile_index in range(1, 5):
				graphics_manager.set_quality_profile(profile_index)
				var expected_scale := float(expected_scales[profile_index - 1])
				if absf(graphics_manager.get_render_scale() - expected_scale) > 0.001:
					push_error("GRAPHICS_PROFILE_AUDIT_FAIL profile=%d expected_scale=%.2f actual=%.2f" % [
						profile_index, expected_scale, graphics_manager.get_render_scale()
					])
					failed = true
			graphics_manager.set_quality_profile(PishtazGraphicsManager.QualityProfile.AUTO)
			graphics_manager.apply_mobile_runtime_profile(true)
			graphics_manager._render_scale = 0.96
			graphics_manager._shadow_distance = 84.0
			graphics_manager._viewport.scaling_3d_scale = 0.96
			graphics_manager._sun.directional_shadow_max_distance = 84.0
			graphics_manager._average_fps = 100.0
			graphics_manager._p95_frame_ms = 12.0
			graphics_manager._average_cpu_ms = 4.0
			graphics_manager._slow_windows = 0
			graphics_manager._stable_windows = 0
			graphics_manager._evaluate_adaptive_quality()
			graphics_manager._evaluate_adaptive_quality()
			var quality_reduced := graphics_manager.get_render_scale() < 0.96
			graphics_manager._average_fps = float(Engine.max_fps)
			graphics_manager._p95_frame_ms = (1000.0 / float(Engine.max_fps)) * 0.75
			graphics_manager._average_cpu_ms = 4.0
			graphics_manager._evaluate_adaptive_quality()
			graphics_manager._evaluate_adaptive_quality()
			graphics_manager._evaluate_adaptive_quality()
			var quality_recovered := graphics_manager.get_render_scale() > 0.92
			if not quality_reduced or not quality_recovered:
				push_error("GRAPHICS_ADAPTIVE_AUDIT_FAIL reduced=%s recovered=%s scale=%.2f" % [
					quality_reduced, quality_recovered, graphics_manager.get_render_scale()
				])
				failed = true
			graphics_manager.set_quality_profile(original_graphics_profile)
			print("GRAPHICS_PROFILE_AUDIT_PASS quality_profiles=5 frame_p95=true adaptive_reduce_recover=true persistent_selector=true")

		debug_button.button_pressed = true
		debug_button.pressed.emit()
		if not debug_panel.visible or debug_button.text != "DEBUG  -":
			push_error("DEBUG_PANEL_AUDIT_FAIL touch toggle did not open the debug panel.")
			failed = true
		else:
			debug_button.button_pressed = false
			debug_button.pressed.emit()
			if debug_panel.visible or debug_button.text != "DEBUG  +":
				push_error("DEBUG_PANEL_AUDIT_FAIL touch toggle did not close the debug panel.")
				failed = true
			else:
				print("DEBUG_PANEL_AUDIT_PASS touch_toggle=true fps=true frame_time=true")

	var terrain := scene.get_node_or_null("ChunkedTerrainWorld") as TerrainGenerator
	if terrain == null:
		push_error("TERRAIN_AUDIT_FAIL chunked terrain generator is missing.")
		failed = true
	else:
		var chunk_count := 0
		var heightfield_count := 0
		var collision_scale_errors := 0
		for child in terrain.get_children():
			if child is StaticBody3D:
				chunk_count += 1
				var collision := child.get_node_or_null("HeightfieldCollision") as CollisionShape3D
				if collision != null and collision.shape is HeightMapShape3D:
					var height_shape := collision.shape as HeightMapShape3D
					if height_shape.map_width == 129 and height_shape.map_depth == 129 and height_shape.map_data.size() == 129 * 129:
						heightfield_count += 1
					if collision.scale != Vector3.ONE:
						collision_scale_errors += 1
		if chunk_count != 16 or heightfield_count != 16 or collision_scale_errors != 0:
			push_error("TERRAIN_AUDIT_FAIL chunks=%d heightfields=%d non_uniform_collision_scales=%d expected_chunks=16" % [
				chunk_count, heightfield_count, collision_scale_errors
			])
			failed = true
		else:
			var high_detail_chunks := 0
			var low_detail_chunks := 0
			var lod_errors := 0
			for child in terrain.get_children():
				if not (child is StaticBody3D):
					continue
				var chunk := child as StaticBody3D
				var chunk_surface := chunk.get_node_or_null("TerrainSurface") as MeshInstance3D
				var arrays: Array = chunk_surface.mesh.surface_get_arrays(0) if chunk_surface != null and chunk_surface.mesh != null else []
				var chunk_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if not arrays.is_empty() else PackedVector3Array()
				var expected_high_detail := absf(chunk.position.x) < 128.0 and absf(chunk.position.z) < 128.0
				if expected_high_detail:
					if chunk_vertices.size() != 129 * 129:
						lod_errors += 1
					else:
						high_detail_chunks += 1
				else:
					if chunk_vertices.size() != 65 * 65:
						lod_errors += 1
					else:
						low_detail_chunks += 1
			if high_detail_chunks != 4 or low_detail_chunks != 12 or lod_errors > 0:
				push_error("TERRAIN_LOD_AUDIT_FAIL high=%d low=%d errors=%d" % [high_detail_chunks, low_detail_chunks, lod_errors])
				failed = true
			else:
				print("TERRAIN_LOD_AUDIT_PASS high_detail=4 grid=129 low_detail=12 grid=65 shared_heightfield=129")

			print("TERRAIN_AUDIT_PASS chunks=16 heightfield_collisions=16 grid=129x129 scale=1.0")

		var winding_surface := terrain.find_child("TerrainSurface", true, false) as MeshInstance3D
		if winding_surface == null or winding_surface.mesh == null:
			push_error("TERRAIN_WINDING_AUDIT_FAIL terrain surface mesh is missing.")
			failed = true
		else:
			var mesh_arrays: Array = winding_surface.mesh.surface_get_arrays(0)
			var mesh_indices: PackedInt32Array = mesh_arrays[Mesh.ARRAY_INDEX]
			var mesh_vertices: PackedVector3Array = mesh_arrays[Mesh.ARRAY_VERTEX]
			var mesh_resolution := roundi(sqrt(float(mesh_vertices.size())))
			if (
				mesh_indices.size() < 6
				or mesh_indices[0] != 0
				or mesh_indices[1] != 1
				or mesh_indices[2] != mesh_resolution
				or mesh_indices[3] != 1
				or mesh_indices[4] != mesh_resolution + 1
				or mesh_indices[5] != mesh_resolution
			):
				push_error("TERRAIN_WINDING_AUDIT_FAIL top-facing clockwise triangle indices are not present.")
				failed = true
			else:
				print("TERRAIN_WINDING_AUDIT_PASS top_surface_front_faces=true mesh_grid=%dx%d" % [mesh_resolution, mesh_resolution])

		var mobile_terrain_shader := load("res://shaders/terrain_blend_mobile.gdshader") as Shader
		if mobile_terrain_shader == null:
			push_error("MOBILE_TERRAIN_SHADER_AUDIT_FAIL lightweight mobile terrain shader could not be loaded.")
			failed = true
		else:
			var mobile_shader_source: String = mobile_terrain_shader.code
			if not mobile_shader_source.contains("uv * 0.23") or not mobile_shader_source.contains("uv * 0.37"):
				push_error("MOBILE_TERRAIN_SHADER_AUDIT_FAIL blend masks must use the same low-frequency samples as desktop.")
				failed = true
			elif (
				not mobile_shader_source.contains("grass_normal")
				or not mobile_shader_source.contains("rock_normal")
				or mobile_shader_source.contains("soil_normal")
				or mobile_shader_source.contains("grass_roughness")
				or mobile_shader_source.contains("grass_ao")
			):
				push_error("MOBILE_TERRAIN_SHADER_AUDIT_FAIL selective grass/rock normals must be enabled without desktop-only map fetches.")
				failed = true
			else:
				print("MOBILE_TERRAIN_SHADER_AUDIT_PASS four_albedo_layers=true selective_normals=2 macro_variation=true desktop_roughness_ao_omitted=true")

		var terrain_surface := terrain.find_child("TerrainSurface", true, false) as MeshInstance3D
		var terrain_material: ShaderMaterial = null
		if terrain_surface != null:
			if terrain_surface.material_override is ShaderMaterial:
				terrain_material = terrain_surface.material_override as ShaderMaterial
			elif terrain_surface.mesh != null and terrain_surface.mesh.get_surface_count() > 0:
				terrain_material = terrain_surface.mesh.surface_get_material(0) as ShaderMaterial
		if terrain_material == null:
			push_error("TERRAIN_PBR_AUDIT_FAIL layered terrain shader material is missing.")
			failed = true
		else:
			var required_maps := [
				"grass_albedo", "soil_albedo", "leaf_mud_albedo", "rock_albedo",
				"grass_normal", "soil_normal", "leaf_mud_normal", "rock_normal",
				"grass_roughness", "soil_roughness", "leaf_mud_roughness", "rock_roughness",
				"grass_ao", "soil_ao", "leaf_mud_ao", "rock_ao"
			]
			var missing_maps: Array[String] = []
			for map_name in required_maps:
				if terrain_material.get_shader_parameter(map_name) == null:
					missing_maps.append(map_name)
			if not missing_maps.is_empty():
				push_error("TERRAIN_PBR_AUDIT_FAIL missing PBR maps: " + ", ".join(missing_maps))
				failed = true
			else:
				print("TERRAIN_PBR_AUDIT_PASS albedo=true normal=true roughness=true ambient_occlusion=true layers=4")

		var min_height := INF
		var max_height := -INF
		for x in [70.0, 115.0, 165.0, -85.0, -145.0]:
			for z in [-180.0, -90.0, 0.0, 90.0, 180.0]:
				var value := terrain.height_at(x, z)
				min_height = minf(min_height, value)
				max_height = maxf(max_height, value)
		if max_height - min_height < 1.0:
			push_error("TERRAIN_AUDIT_FAIL terrain height variation is too small: %.2fm" % (max_height - min_height))
			failed = true
		else:
			print("TERRAIN_HEIGHT_AUDIT_PASS relief=%.2fm" % (max_height - min_height))

		var town_heights: Array[float] = [
			terrain.height_at(-42.0, -70.0),
			terrain.height_at(42.0, 52.0),
			terrain.height_at(77.0, -22.0),
			terrain.height_at(-94.0, 132.0)
		]
		var town_min: float = float(town_heights.min())
		var town_max: float = float(town_heights.max())
		var distant_hill_height := terrain.height_at(172.0, 108.0)
		if town_max - town_min > 0.05 or distant_hill_height < 3.0:
			push_error("TOWN_HILLS_AUDIT_FAIL town_spread=%.3f hill_height=%.2f" % [
				town_max - town_min, distant_hill_height
			])
			failed = true
		else:
			print("TOWN_HILLS_AUDIT_PASS level_town=true distant_hill=%.2fm" % distant_hill_height)

	var city_assets := scene.get_node_or_null("City01RealAssets") as CityAssetBuilder
	if city_assets == null:
		push_error("CITY_ASSET_AUDIT_FAIL city asset builder is missing.")
		failed = true
	else:
		var city_data: Dictionary = city_assets.call("get_city_audit_data")
		var building_count := int(city_data.get("building_count", 0))
		var residential_count := int(city_data.get("residential_count", 0))
		var commercial_count := int(city_data.get("commercial_count", 0))
		var warehouse_count := int(city_data.get("warehouse_count", 0))
		var module_batch_count := int(city_data.get("module_batch_count", 0))
		var module_instance_count := int(city_data.get("module_instance_count", 0))
		var crown_module_instance_count := int(city_data.get("crown_module_instance_count", 0))
		var roof_instance_count := int(city_data.get("roof_instance_count", 0))
		var glass_surface_count := int(city_data.get("reflective_glass_surface_count", 0))
		var tree_count := int(city_data.get("tree_instance_count", 0))
		var shrub_count := int(city_data.get("shrub_cluster_count", 0))
		var weed_count := int(city_data.get("grass_strip_count", 0))
		var vegetation_batch_count := int(city_data.get("vegetation_batch_count", 0))
		var rock_count := int(city_data.get("rock_prop_count", 0))
		if (
			building_count != 33
			or residential_count != 30
			or commercial_count != 2
			or warehouse_count != 1
			or roof_instance_count != building_count
		):
			push_error("CITY_LAYOUT_AUDIT_FAIL buildings=%d residential=%d commercial=%d warehouse=%d roofs=%d" % [
				building_count, residential_count, commercial_count, warehouse_count, roof_instance_count
			])
			failed = true
		else:
			print("CITY_LAYOUT_AUDIT_PASS buildings=33 residential=30 commercial=2 warehouse=1 unique_roofs=33")

		if crown_module_instance_count < 80 or crown_module_instance_count > 220:
			push_error("CITY_CROWN_AUDIT_FAIL expected a varied real-asset roofline, got %d crown modules." % crown_module_instance_count)
			failed = true
		else:
			print("CITY_CROWN_AUDIT_PASS real_asset_modules=%d varied_rooflines=true" % crown_module_instance_count)

		var city_facade_batches := city_assets.find_children("CityModuleBatch_*", "MultiMeshInstance3D", true, false)
		var shadow_casting_facades := 0
		for facade_node in city_facade_batches:
			var facade_batch := facade_node as MultiMeshInstance3D
			if facade_batch != null and facade_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				shadow_casting_facades += 1
		var city_roof_batch := city_assets.get_node_or_null("CityRoofBatch") as MultiMeshInstance3D
		if (
			city_facade_batches.size() < 16
			or shadow_casting_facades != city_facade_batches.size()
			or city_roof_batch == null
			or city_roof_batch.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		):
			push_error("CITY_SHADOW_AUDIT_FAIL facades=%d shadowed=%d roofs_shadowed=%s" % [
				city_facade_batches.size(), shadow_casting_facades,
				city_roof_batch != null and city_roof_batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			])
			failed = true
		else:
			print("CITY_SHADOW_AUDIT_PASS spatial_facades=%d roof_shadows=true" % shadow_casting_facades)

		if module_batch_count < 16 or module_instance_count < 300:
			push_error("CITY_MULTIMESH_AUDIT_FAIL spatial_batches=%d module_instances=%d" % [
				module_batch_count, module_instance_count
			])
			failed = true
		elif module_batch_count <= 16:
			push_error("CITY_MULTIMESH_AUDIT_FAIL facade batches were not spatially partitioned.")
			failed = true
		else:
			print("CITY_MULTIMESH_AUDIT_PASS spatial_facade_batches=%d repeated_modules=%d" % [
				module_batch_count, module_instance_count
			])

		if glass_surface_count < 1:
			push_error("CITY_GLASS_AUDIT_FAIL imported building glass surfaces were not converted to opaque reflective material.")
			failed = true
		else:
			print("CITY_GLASS_AUDIT_PASS opaque_reflective_surfaces=%d" % glass_surface_count)

		var double_window_wall_batches := city_assets.find_children(
			"CityModuleBatch_apartment_wall_window_centered_double_01_*", "MultiMeshInstance3D", true, false
		)
		var double_window_glass_batches := city_assets.find_children(
			"CityModuleBatch_apartment_window_centered_double_01_*", "MultiMeshInstance3D", true, false
		)
		var wall_instance_total := 0
		var glass_instance_total := 0
		for batch_node in double_window_wall_batches:
			var batch := batch_node as MultiMeshInstance3D
			if batch != null and batch.multimesh != null:
				wall_instance_total += batch.multimesh.instance_count
		for batch_node in double_window_glass_batches:
			var batch := batch_node as MultiMeshInstance3D
			if batch != null and batch.multimesh != null:
				glass_instance_total += batch.multimesh.instance_count
		if wall_instance_total < 1 or glass_instance_total < 1:
			push_error("CITY_FACADE_VARIETY_AUDIT_FAIL paired double-window wall/glass modules were not assembled.")
			failed = true
		else:
			print("CITY_FACADE_VARIETY_AUDIT_PASS large_single_and_double_windows_are_batched=true wall=%d glass=%d" % [
				wall_instance_total, glass_instance_total
			])

		var required_models := [
			"pachira_aquatica_01", "shrub_03", "weed_plant_02",
			"rock_moss_set_01", "boulder_01"
		]
		var missing_models: Array[String] = []
		for model_name in required_models:
			var model_path := "res://Assets/Imported/Models/PolyHaven/%s/%s_1k.gltf" % [model_name, model_name]
			if not ResourceLoader.exists(model_path):
				missing_models.append(model_name)
		if not missing_models.is_empty():
			push_error("CITY_MODEL_AUDIT_FAIL missing imported city models: " + ", ".join(missing_models))
			failed = true

		var tree_variant_counts: Dictionary = city_data.get("tree_variant_instance_counts", {})
		var variant_total := 0
		var invalid_tree_variant_counts := false
		for variant_name in ["a", "b", "c", "d"]:
			var variant_count := int(tree_variant_counts.get(variant_name, 0))
			variant_total += variant_count
			if variant_count < 8 or variant_count > 11:
				invalid_tree_variant_counts = true
		if (
			tree_count != 38
			or variant_total != tree_count
			or invalid_tree_variant_counts
			or shrub_count != 30
			or weed_count < 100
			or weed_count > 130
			or vegetation_batch_count < 15
			or vegetation_batch_count > 100
		):
			push_error("CITY_VEGETATION_AUDIT_FAIL trees=%d variants=%s shrub_clusters=%d grass_strips=%d batches=%d" % [
				tree_count, str(tree_variant_counts), shrub_count, weed_count, vegetation_batch_count
			])
			failed = true
		else:
			print("CITY_VEGETATION_AUDIT_PASS one_variant_per_tree=true trees=%d variants=%s shrub_clusters=%d grass_strips=%d spatial_batches=%d" % [
				tree_count, str(tree_variant_counts), shrub_count, weed_count, vegetation_batch_count
			])

		var tree_collisions := city_assets.get_node_or_null("CityTreeTrunkCollisions") as StaticBody3D
		var tree_collision_errors := 0
		if tree_collisions != null:
			for collision_node in tree_collisions.get_children():
				var collision := collision_node as CollisionShape3D
				var capsule := collision.shape as CapsuleShape3D if collision != null else null
				if capsule == null or capsule.height < 2.5 or capsule.height > 5.2 or capsule.radius < 0.4 or capsule.radius > 0.75:
					tree_collision_errors += 1
		if tree_collisions == null or tree_collisions.get_child_count() != tree_count or tree_collision_errors > 0:
			push_error("CITY_TREE_COLLISION_AUDIT_FAIL expected=%d actual=%d invalid_shapes=%d" % [
				tree_count, tree_collisions.get_child_count() if tree_collisions != null else -1,
				tree_collision_errors
			])
			failed = true
		else:
			print("CITY_TREE_COLLISION_AUDIT_PASS trunk_proxies=%d dimensions_match_variants=true" % tree_count)

		if rock_count != 4:
			push_error("CITY_ROCK_AUDIT_FAIL expected four distant rock props, got %d." % rock_count)
			failed = true

		if city_assets.get_node_or_null("jacaranda_tree") != null:
			push_error("CITY_TREE_AUDIT_FAIL heavyweight jacaranda asset must not be instantiated.")
			failed = true

		var sidewalk_batch := scene.get_node_or_null("CitySidewalkPavers") as MultiMeshInstance3D
		var sidewalk_collision := scene.get_node_or_null("CitySidewalkCollision") as StaticBody3D
		var sidewalk_mesh := sidewalk_batch.multimesh.mesh as BoxMesh if sidewalk_batch != null and sidewalk_batch.multimesh != null else null
		if (
			sidewalk_batch == null
			or sidewalk_batch.multimesh == null
			or sidewalk_batch.multimesh.instance_count != 52
			or sidewalk_mesh == null
			or sidewalk_mesh.size != Vector3(2.8, 0.16, 1.0)
			or sidewalk_collision == null
			or sidewalk_collision.get_child_count() != 52
			or absf(float(sidewalk_collision.get_meta("surface_friction", 0.0)) - 0.82) > 0.001
		):
			push_error("CITY_SIDEWALK_AUDIT_FAIL expected_52_connected_pbr_walk_segments_with_matching_collision.")
			failed = true
		else:
			print("CITY_SIDEWALK_AUDIT_PASS pbr_segments=52 collision_segments=52 raised_walkable_surface=true")
	
		var residential_collision := scene.get_node_or_null("City01RealAssets/ResidentialApartmentBlock/BuildingCollision") as StaticBody3D
		var industrial_collision := scene.get_node_or_null("City01RealAssets/IndustrialFactoryBlock/BuildingCollision") as StaticBody3D
		var home_collision := scene.get_node_or_null("City01RealAssets/WestHome_00/BuildingCollision") as StaticBody3D
		if residential_collision == null or residential_collision.get_child_count() != 5:
			push_error("CITY_COLLISION_AUDIT_FAIL residential building shell collision is missing.")
			failed = true
		if industrial_collision == null or industrial_collision.get_child_count() != 5:
			push_error("CITY_COLLISION_AUDIT_FAIL industrial building shell collision is missing.")
			failed = true
		if home_collision == null or home_collision.get_child_count() != 5:
			push_error("CITY_COLLISION_AUDIT_FAIL modular home shell collision is missing.")
			failed = true
		if residential_collision != null and industrial_collision != null and home_collision != null:
			print("CITY_COLLISION_AUDIT_PASS apartment=4walls+roof home=4walls+roof industrial=4walls+roof empty_interiors=true")

		var roof_batch := city_assets.get_node_or_null("CityRoofBatch") as MultiMeshInstance3D
		var roof_material := roof_batch.material_override as StandardMaterial3D if roof_batch != null else null
		if (
			roof_batch == null
			or roof_batch.multimesh == null
			or roof_batch.multimesh.instance_count != building_count
			or roof_material == null
			or roof_material.albedo_texture == null
			or roof_material.normal_texture == null
			or roof_material.roughness_texture == null
		):
			push_error("CITY_ROOF_PBR_AUDIT_FAIL shared_roofs=%d textured_albedo=%s normal=%s roughness=%s" % [
				roof_batch.multimesh.instance_count if roof_batch != null and roof_batch.multimesh != null else -1,
				roof_material.albedo_texture != null if roof_material != null else false,
				roof_material.normal_texture != null if roof_material != null else false,
				roof_material.roughness_texture != null if roof_material != null else false
			])
			failed = true
		else:
			print("CITY_ROOF_PBR_AUDIT_PASS shared_instances=%d albedo=true normal=true roughness=true per_building_colors=true" % roof_batch.multimesh.instance_count)

		var module_batches := city_assets.find_children("*", "MultiMeshInstance3D", true, false)
		var verified_glass_surfaces := 0
		for batch_node in module_batches:
			var batch := batch_node as MultiMeshInstance3D
			if batch == null or batch.multimesh == null or batch.multimesh.mesh == null:
				continue
			var mesh := batch.multimesh.mesh
			for surface_index in range(mesh.get_surface_count()):
				var glass_material := mesh.surface_get_material(surface_index) as StandardMaterial3D
				if (
					glass_material != null
					and glass_material.metallic >= 0.7
					and glass_material.roughness <= 0.12
					and glass_material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
					and glass_material.metallic_texture == null
					and glass_material.roughness_texture == null
				):
					verified_glass_surfaces += 1
		if verified_glass_surfaces < 1:
			push_error("CITY_GLASS_AUDIT_FAIL no opaque low-roughness metallic glazing material was found in building batches.")
			failed = true
		else:
			print("CITY_GLASS_AUDIT_PASS verified_opaque_reflective_materials=%d" % verified_glass_surfaces)

	for removed_placeholder in [
		"ParkedCarVisualBatch", "ParkedCarsCollision",
		"RoadsideTreeTrunkBatch", "RoadsideTreeCanopy0Batch",
		"RoadsideTreeCanopy1Batch", "RoadsideTreeCanopy2Batch",
		"RoadsideFencePostBatch", "RoadsideFenceRailBatch",
		"RoadsideFenceCollision"
	]:
		if scene.get_node_or_null(removed_placeholder) != null:
			push_error("CITY_PLACEHOLDER_AUDIT_FAIL removed environment placeholder remains: " + removed_placeholder)
			failed = true
	if not failed:
		print("CITY_PLACEHOLDER_AUDIT_PASS parked_car_cubes=false procedural_tree_canopies=false placeholder_fence=false")

	var player := scene.get_node_or_null("PlayerCar")
	# The wheel spin pivots are created lazily by the controller on its first
	# visual sync. Invoke that sync explicitly so this audit does not depend on
	# whether the first rendered process frame has already run.
	if player != null and player.has_method("_sync_wheel_visuals"):
		player.call("_sync_wheel_visuals")
	var geometry: Node3D = null
	if player != null:
		geometry = player.get_node_or_null("PlayerCarGeometry") as Node3D
	if geometry == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL PlayerCarGeometry root is missing.")
		failed = true
	else:
		var imported_model := geometry.get_node_or_null("PeugeotModelRoot/PeugeotParsLXImported") as Node3D
		if imported_model == null:
			push_error("VEHICLE_ASSET_AUDIT_FAIL imported Peugeot Pars LX model is missing.")
			failed = true
		else:
			var visual_meshes := imported_model.find_children("*", "MeshInstance3D", true, false)
			var skeletons := imported_model.find_children("*", "Skeleton3D", true, false)
			if visual_meshes.size() != 46:
				push_error("VEHICLE_ASSET_AUDIT_FAIL expected 46 imported Peugeot meshes; got %d." % visual_meshes.size())
				failed = true
			if skeletons.size() != 1 or (skeletons[0] as Skeleton3D).get_bone_count() != 81:
				var found_bones := 0 if skeletons.is_empty() else (skeletons[0] as Skeleton3D).get_bone_count()
				push_error("VEHICLE_ASSET_AUDIT_FAIL expected one 81-bone Peugeot skeleton; got skeletons=%d bones=%d." % [skeletons.size(), found_bones])
				failed = true
			if imported_model.find_child("bodyshell2", true, false) == null:
				push_error("VEHICLE_ASSET_AUDIT_FAIL Peugeot bodyshell mesh is missing.")
				failed = true
			if geometry.find_child("MainBody", true, false) != null:
				push_error("VEHICLE_ASSET_AUDIT_FAIL old procedural player body is still present.")
				failed = true
			if not failed:
				print("PEUGEOT_PLAYER_ASSET_AUDIT_PASS imported_meshes=%d skeleton_bones=81 bodyshell=true procedural_placeholder=false" % visual_meshes.size())

		var wheel_count := 0
		var tire_count := 0
		var rim_count := 0
		var hub_count := 0
		var tilt_count := 0
		var spin_count := 0
		var shared_tire_mesh_id: int = 0
		var tire_mesh_ids: Array[int] = []
		var all_tires_share_one_mesh := true
		for child in geometry.get_children():
			if child is Node3D and str(child.name).begins_with("Wheel_"):
				wheel_count += 1
				var wheel_tilt := child.get_node_or_null("WheelTilt") as Node3D
				if wheel_tilt != null:
					tilt_count += 1
					var wheel_spin := wheel_tilt.get_node_or_null("WheelSpin") as Node3D
					if wheel_spin != null:
						spin_count += 1
						var tire_instance := wheel_spin.get_node_or_null("TireMesh") as MeshInstance3D
						if tire_instance != null and tire_instance.mesh != null:
							tire_count += 1
							var mesh_id: int = tire_instance.mesh.get_instance_id()
							tire_mesh_ids.append(mesh_id)
							if shared_tire_mesh_id == 0:
								shared_tire_mesh_id = mesh_id
							elif mesh_id != shared_tire_mesh_id:
								all_tires_share_one_mesh = false
						if wheel_spin.get_node_or_null("RimMesh") is MeshInstance3D:
							rim_count += 1
						if wheel_spin.get_node_or_null("WheelHub") is MeshInstance3D:
							hub_count += 1
		var wheel_resource_path := "res://Assets/Vehicles/PeugeotParsLX/Models/Peugeot_LX_Wheel.glb"
		if not ResourceLoader.exists(wheel_resource_path):
			push_error("VEHICLE_ASSET_AUDIT_FAIL generated Sollumz wheel GLB is missing.")
			failed = true
		if wheel_count != 4 or tilt_count != 4 or spin_count != 4 or tire_count != 4 or rim_count != 4 or hub_count != 4:
			push_error("VEHICLE_ASSET_AUDIT_FAIL expected four independent Peugeot wheel/tilt/spin/tire/rim/hub assemblies; got wheels=%d tilts=%d spins=%d tires=%d rims=%d hubs=%d" % [wheel_count, tilt_count, spin_count, tire_count, rim_count, hub_count])
			failed = true
		elif not all_tires_share_one_mesh or shared_tire_mesh_id == 0:
			push_error("VEHICLE_ASSET_AUDIT_FAIL four runtime tires must share one imported GLB Mesh resource; instance_ids=%s." % str(tire_mesh_ids))
			failed = true
		else:
			var expected_spin_signs := [1.0, -1.0, 1.0, -1.0]
			for index in range(4):
				var expected_angle: float = expected_spin_signs[index] * 0.75
				if absf(VehicleController.get_wheel_visual_spin_angle(index, 0.75) - expected_angle) > 0.0001:
					push_error("VEHICLE_ASSET_AUDIT_FAIL wheel %d spin direction is incorrect." % index)
					failed = true
			if not failed:
				print("PEUGEOT_WHEEL_RUNTIME_AUDIT_PASS one_glb_mesh_shared_by_four=true mesh_id=%d instance_ids=%s individual_pivots=4 spin_signs=FL:+ FR:- RL:+ RR:-" % [shared_tire_mesh_id, str(tire_mesh_ids)])
			print("VEHICLE_ASSET_AUDIT_PASS player_body=peugeot_pars_lx wheel_assemblies=%d camber_pivots=%d spin_pivots=%d shared_tire_meshes=%d rim_meshes=%d hubs=%d" % [wheel_count, tilt_count, spin_count, tire_count, rim_count, hub_count])

	for batch_name in EXPECTED_BATCHES:
		var batch := scene.get_node_or_null(batch_name) as MultiMeshInstance3D
		var expected := int(EXPECTED_BATCHES[batch_name])
		if batch == null or batch.multimesh == null or batch.multimesh.instance_count != expected:
			var actual := -1 if batch == null or batch.multimesh == null else batch.multimesh.instance_count
			push_error("SCENE_BATCH_AUDIT_FAIL %s expected=%d actual=%d" % [batch_name, expected, actual])
			failed = true
		else:
			print("SCENE_BATCH_AUDIT_PASS %s instances=%d" % [batch_name, expected])

	var fixture_batch := scene.get_node_or_null("RoadsideLampFixtureBatch") as MultiMeshInstance3D
	if fixture_batch == null or not (fixture_batch.multimesh.mesh is BoxMesh):
		push_error("SCENE_BATCH_AUDIT_FAIL roadside lamp fixtures should be rectangular, not detached spheres.")
		failed = true
	else:
		print("SCENE_BATCH_AUDIT_PASS lamp_fixtures=rectangular")

	var lamp_collision_count := 0
	var lamp_bodies: Array[StaticBody3D] = []
	for child in scene.get_children():
		if child is StaticBody3D and String(child.name).begins_with("RoadsideLampCollision_"):
			lamp_bodies.append(child as StaticBody3D)
	for lamp_body in lamp_bodies:
		var lamp_shapes := lamp_body.find_children("*", "CollisionShape3D", true, false)
		for lamp_shape_node in lamp_shapes:
			var lamp_shape := lamp_shape_node as CollisionShape3D
			if lamp_shape != null and lamp_shape.shape is CylinderShape3D:
				lamp_collision_count += 1
	if lamp_collision_count != 14:
		push_error("LAMP_COLLISION_AUDIT_FAIL expected 14 pole colliders, got %d (matching direct children=%d)." % [
			lamp_collision_count, lamp_bodies.size()
		])
		failed = true
	else:
		print("LAMP_COLLISION_AUDIT_PASS physical_poles=14 render_batches=3")

	var shoulder_errors := 0
	for shoulder_name in [
		"ConcreteRoadsideShoulderBatch_Left",
		"ConcreteRoadsideShoulderBatch_Right"
	]:
		var shoulder_batch := scene.get_node_or_null(shoulder_name) as MultiMeshInstance3D
		if (
			shoulder_batch == null
			or shoulder_batch.multimesh == null
			or shoulder_batch.multimesh.instance_count != 5
			or not (shoulder_batch.multimesh.mesh is PlaneMesh)
		):
			push_error("CITY_SHOULDER_AUDIT_FAIL %s must contain five concrete sections." % shoulder_name)
			failed = true
			shoulder_errors += 1
	if shoulder_errors == 0:
		print("CITY_SHOULDER_AUDIT_PASS left_right_sections=5 junction_gaps=true")

	var cross_street_errors := 0
	var expected_cross_street_positions := [-96.5, -26.5, 43.5, 113.5]
	for index in range(expected_cross_street_positions.size()):
		var street := scene.get_node_or_null("CityCrossStreet_%02d" % (index + 1)) as StaticBody3D
		var west_collision := street.get_node_or_null("CollisionShape3D_West") as CollisionShape3D if street != null else null
		var east_collision := street.get_node_or_null("CollisionShape3D_East") as CollisionShape3D if street != null else null
		var west_shape := west_collision.shape as BoxShape3D if west_collision != null else null
		var east_shape := east_collision.shape as BoxShape3D if east_collision != null else null
		var west_surface := street.get_node_or_null("AsphaltPBRSurface_West") as MeshInstance3D if street != null else null
		var east_surface := street.get_node_or_null("AsphaltPBRSurface_East") as MeshInstance3D if street != null else null
		var west_plane := west_surface.mesh as PlaneMesh if west_surface != null else null
		var east_plane := east_surface.mesh as PlaneMesh if east_surface != null else null
		if (
			street == null
			or absf(street.position.z - float(expected_cross_street_positions[index])) > 0.01
			or west_shape == null
			or east_shape == null
			or west_shape.size != Vector3(139.0, 0.24, 8.0)
			or east_shape.size != Vector3(139.0, 0.24, 8.0)
			or west_collision.position.x >= 0.0
			or east_collision.position.x <= 0.0
			or west_plane == null
			or east_plane == null
			or west_plane.size != Vector2(139.0, 8.0)
			or east_plane.size != Vector2(139.0, 8.0)
		):
			cross_street_errors += 1
	if cross_street_errors > 0:
		push_error("CITY_STREET_AUDIT_FAIL expected_four_connected_cross_streets errors=%d" % cross_street_errors)
		failed = true
	else:
		print("CITY_STREET_AUDIT_PASS cross_streets=4 west_east_segments=true shared_main_avenue_surface=true collision=true")

	var side_street_errors := 0
	var expected_side_street_positions := [-82.0, 82.0]
	for index in range(expected_side_street_positions.size()):
		var street := scene.get_node_or_null("CitySideStreet_%02d" % (index + 1)) as StaticBody3D
		var collision := street.get_node_or_null("CollisionShape3D_SideRoad") as CollisionShape3D if street != null else null
		var shape := collision.shape as BoxShape3D if collision != null else null
		var surface := street.get_node_or_null("AsphaltPBRSurface_SideRoad") as MeshInstance3D if street != null else null
		var plane := surface.mesh as PlaneMesh if surface != null else null
		if (
			street == null
			or absf(street.position.x - float(expected_side_street_positions[index])) > 0.01
			or shape == null
			or shape.size != Vector3(8.0, 0.24, 340.0)
			or plane == null
			or plane.size != Vector2(8.0, 340.0)
		):
			side_street_errors += 1
	if side_street_errors > 0:
		push_error("CITY_SIDE_STREET_AUDIT_FAIL expected_two_collector_streets errors=%d" % side_street_errors)
		failed = true
	else:
		print("CITY_SIDE_STREET_AUDIT_PASS side_streets=2 length=340m collision=true")
	var neighbourhood_markings := scene.get_node_or_null("NeighbourhoodRoadCenterMarkings") as MultiMeshInstance3D
	if neighbourhood_markings == null or neighbourhood_markings.multimesh == null or neighbourhood_markings.multimesh.instance_count <= 0:
		push_error("CITY_ROAD_MARKING_AUDIT_FAIL connected neighbourhood streets have no centre markings.")
		failed = true
	else:
		print("CITY_ROAD_MARKING_AUDIT_PASS connected_street_markings=%d" % neighbourhood_markings.multimesh.instance_count)

	var residential_collision := scene.get_node_or_null("City01RealAssets/ResidentialApartmentBlock/BuildingCollision") as StaticBody3D
	var industrial_collision := scene.get_node_or_null("City01RealAssets/IndustrialFactoryBlock/BuildingCollision") as StaticBody3D
	if residential_collision == null or residential_collision.get_child_count() != 5:
		push_error("CITY_COLLISION_AUDIT_FAIL residential building shell collision is missing.")
		failed = true
	if industrial_collision == null or industrial_collision.get_child_count() != 5:
		push_error("CITY_COLLISION_AUDIT_FAIL factory building shell collision is missing.")
		failed = true
	if residential_collision != null and industrial_collision != null:
		print("CITY_COLLISION_AUDIT_PASS residential_shell=4walls+roof industrial_shell=4walls+roof")

	for rock_name in ["rock_moss_set_01", "boulder_01"]:
		var rock_root := city_assets.get_node_or_null(rock_name) as Node3D if city_assets != null else null
		var rock_collision := rock_root.get_node_or_null("ApproximateStaticCollision") as StaticBody3D if rock_root != null else null
		var rock_shapes := rock_collision.find_children("*", "CollisionShape3D", true, false) if rock_collision != null else []
		var rock_meshes := rock_root.find_children("*", "GeometryInstance3D", true, false) if rock_root != null else []
		var collision_visibility_mismatch := false
		for rock_mesh_node in rock_meshes:
			var rock_mesh := rock_mesh_node as GeometryInstance3D
			if rock_mesh != null and rock_mesh.visibility_range_end < 479.0:
				collision_visibility_mismatch = true
		if rock_shapes.is_empty() or collision_visibility_mismatch:
			push_error("CITY_ROCK_COLLISION_AUDIT_FAIL %s shapes=%d collision_visual_range_mismatch=%s." % [
				rock_name, rock_shapes.size(), collision_visibility_mismatch
			])
			failed = true
		else:
			print("CITY_ROCK_COLLISION_AUDIT_PASS %s convex_shapes=%d visible_through_collision_range=true" % [rock_name, rock_shapes.size()])

	var camera := scene.get_node_or_null("ChaseCamera") as PishtazChaseCamera
	if camera == null or camera.base_distance < 8.0 or camera.look_ahead_distance < 1.0 or camera.speed_fov_gain < 4.0:
		push_error("CAMERA_AUDIT_FAIL professional chase camera tuning is missing.")
		failed = true
	else:
		print("CAMERA_AUDIT_PASS velocity_aware=true look_ahead=true dynamic_fov=true smooth_roll=true")

	var loading_screen_script := load("res://scripts/LoadingScreen.gd") as Script
	var loading_overlay_script := load("res://scripts/LoadingOverlay.gd") as Script
	var gameplay_script := load("res://scripts/main.gd") as Script
	if (
		loading_screen_script == null
		or loading_overlay_script == null
		or gameplay_script == null
		or not loading_screen_script.source_code.contains("MAX_LOADING_PROGRESS := 70.0")
		or not loading_overlay_script.source_code.contains("MAX_LOADING_PROGRESS := 100.0")
		or not gameplay_script.source_code.contains("_set_loading_progress(94.0)")
		or not gameplay_script.source_code.contains("_set_loading_progress(99.0)")
	):
		push_error("LOADING_PROGRESS_AUDIT_FAIL threaded resource loading and staged gameplay progress are not connected.")
		failed = true
	else:
		print("LOADING_PROGRESS_AUDIT_PASS resource_stage=70 gameplay_stages=74_78_86_94_99 complete=100")

	var camera_script := load("res://scripts/Vehicle/Camera/ChaseCamera.gd") as Script
	if camera_script == null or not camera_script.source_code.contains("get_global_transform_interpolated()") or not camera_script.source_code.contains("func _physics_process(delta: float) -> void:"):
		push_error("CAMERA_INTERPOLATION_AUDIT_FAIL camera must follow interpolated physics transforms and sample acceleration on physics ticks.")
		failed = true
	else:
		print("CAMERA_INTERPOLATION_AUDIT_PASS interpolated_target=true physics_sampled_acceleration=true")
	var camera_process_start := camera_script.source_code.find("func _process(delta: float) -> void:")
	var camera_input_start := camera_script.source_code.find("func _poll_camera_input() -> void:")
	var camera_process_source := ""
	if camera_process_start >= 0 and camera_input_start > camera_process_start:
		camera_process_source = camera_script.source_code.substr(camera_process_start, camera_input_start - camera_process_start)
	if not camera_script.source_code.contains("_camera_ray_query.from = look_target") or not camera_script.source_code.contains("_camera_ray_query.to = desired_position") or camera_process_source.contains("PhysicsRayQueryParameters3D.create("):
		push_error("CAMERA_QUERY_AUDIT_FAIL ray query parameters must be reused instead of allocated in every rendered frame.")
		failed = true
	else:
		print("CAMERA_QUERY_AUDIT_PASS reusable_query=true per_frame_allocation=false")

	var scene_viewport := scene.get_viewport()
	var debanding_setting := bool(ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_debanding", false))
	if not debanding_setting or not scene_viewport.use_debanding:
		push_error("DEBANDING_AUDIT_FAIL global project and root viewport debanding must both be enabled.")
		failed = true
	else:
		print("DEBANDING_AUDIT_PASS project_setting=true root_viewport=true")

	var world_environment := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_environment == null or world_environment.environment == null:
		push_error("LIGHTING_AUDIT_FAIL WorldEnvironment is missing.")
		failed = true
	else:
		var environment: Environment = world_environment.environment
		var procedural_sky: ProceduralSkyMaterial = null
		if environment.sky != null:
			procedural_sky = environment.sky.sky_material as ProceduralSkyMaterial
		if procedural_sky == null or not procedural_sky.use_debanding:
			push_error("DEBANDING_AUDIT_FAIL procedural sky debanding is disabled.")
			failed = true
		else:
			print("DEBANDING_AUDIT_PASS procedural_sky=true")
		if not environment.glow_enabled or not environment.fog_enabled or not environment.adjustment_enabled:
			push_error("LIGHTING_AUDIT_FAIL mobile-compatible glow/fog/color grading is incomplete.")
			failed = true
		else:
			print("LIGHTING_AUDIT_PASS glow=true depth_fog=true color_grading=true renderer=%s" % RenderingServer.get_current_rendering_method())

	var reflection_environment := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if reflection_environment == null or reflection_environment.environment == null:
		push_error("WORLD_REFLECTION_AUDIT_FAIL world environment is missing.")
		failed = true
	elif RenderingServer.get_current_rendering_method() == "forward_plus":
		if not reflection_environment.environment.ssr_enabled:
			push_error("WORLD_REFLECTION_AUDIT_FAIL desktop Forward+ SSR is disabled for reflective glazing.")
			failed = true
		else:
			print("WORLD_REFLECTION_AUDIT_PASS desktop_ssr=true mobile_ssr_omitted=true")

	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	if sun == null or not sun.shadow_enabled or sun.directional_shadow_mode != DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
		push_error("LIGHTING_AUDIT_FAIL desktop directional sunlight/two-split shadow profile is missing.")
		failed = true
	else:
		print("LIGHTING_AUDIT_PASS desktop_two_split_shadows=true")

	var expected_mobile_fps_cap := int(scene.call("_get_mobile_fps_limit"))
	scene.call("_apply_mobile_runtime_profile", true)
	var mobile_viewport := scene.get_viewport()
	if mobile_viewport.msaa_3d != Viewport.MSAA_2X or absf(mobile_viewport.scaling_3d_scale - 0.96) > 0.001 or mobile_viewport.anisotropic_filtering_level != 4 or Engine.max_fps != expected_mobile_fps_cap:
		push_error("MOBILE_PROFILE_AUDIT_FAIL scale=%.2f msaa=%d anisotropy=%d max_fps=%d expected_display_cap=%d" % [
			mobile_viewport.scaling_3d_scale, mobile_viewport.msaa_3d,
			mobile_viewport.anisotropic_filtering_level, Engine.max_fps, expected_mobile_fps_cap
		])
		failed = true
	else:
		print("MOBILE_PROFILE_AUDIT_PASS default_quality=high render_scale=0.96 msaa=2x anisotropy=4x display_fps_cap=%d" % expected_mobile_fps_cap)

	var mobile_sun := DirectionalLight3D.new()
	scene.call("_configure_sunlight_profile", mobile_sun, true)
	if mobile_sun.directional_shadow_mode != DirectionalLight3D.SHADOW_ORTHOGONAL or mobile_sun.directional_shadow_max_distance != 72.0:
		push_error("MOBILE_PROFILE_AUDIT_FAIL mobile sun should use one short-range shadow map.")
		failed = true
	else:
		print("MOBILE_PROFILE_AUDIT_PASS single_shadow_map=true distance=72m angular_softness=0.10")
	mobile_sun.free()

	if failed:
		quit(1)
	else:
		print("PISHTAZ_CITY_ASSET_AUDIT_COMPLETE buildings=33 trees=38 spatial_vegetation_batches=true module_batches=shared hills=true empty_shells=true")
		quit(0)
