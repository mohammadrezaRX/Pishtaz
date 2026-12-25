extends SceneTree

const MODEL_PATHS := [
	"res://Assets/Imported/Models/Vehicles/GenericCC0/beige-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/gray-station-wagon.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/orange-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/red-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/white-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/yellow-sedan.glb"
]

func _texture_info(texture: Texture2D) -> String:
	if texture == null:
		return "-"
	return "%s:%dx%d" % [texture.resource_path.get_file(), texture.get_width(), texture.get_height()]

func _initialize() -> void:
	call_deferred("_audit_models")

func _audit_models() -> void:
	var holder := Node3D.new()
	holder.name = "AssetAuditHolder"
	root.add_child(holder)
	await process_frame

	var failed := false
	for path in MODEL_PATHS:
		var packed := ResourceLoader.load(path) as PackedScene
		if packed == null:
			push_error("ASSET_AUDIT_FAIL missing or unimported GLB: " + path)
			failed = true
			continue

		var model := packed.instantiate() as Node3D
		if model == null:
			push_error("ASSET_AUDIT_FAIL GLB root is not Node3D: " + path)
			failed = true
			continue
		holder.add_child(model)
		await process_frame

		var mesh_nodes := model.find_children("*", "MeshInstance3D", true, false)
		if model is MeshInstance3D:
			mesh_nodes.push_front(model)

		var mesh_count := 0
		var surface_count := 0
		var triangle_count := 0
		var material_keys: Dictionary = {}
		var wheel_node_names: Array[String] = []
		var bounds := AABB()
		var has_bounds := false
		var model_inverse := model.global_transform.affine_inverse()

		for node in mesh_nodes:
			var mesh_instance := node as MeshInstance3D
			if mesh_instance == null or mesh_instance.mesh == null:
				continue
			mesh_count += 1
			var mesh := mesh_instance.mesh
			var mesh_bounds := mesh_instance.get_aabb()
			var mesh_to_model := model_inverse * mesh_instance.global_transform
			for corner_index in range(8):
				var corner := Vector3(
					mesh_bounds.position.x if (corner_index & 1) == 0 else mesh_bounds.end.x,
					mesh_bounds.position.y if (corner_index & 2) == 0 else mesh_bounds.end.y,
					mesh_bounds.position.z if (corner_index & 4) == 0 else mesh_bounds.end.z
				)
				var point := mesh_to_model * corner
				if has_bounds:
					bounds = bounds.expand(point)
				else:
					bounds = AABB(point, Vector3.ZERO)
					has_bounds = true

			surface_count += mesh.get_surface_count()
			var faces := mesh.get_faces()
			triangle_count += int(faces.size() / 3)
			if node.name.to_lower().contains("wheel"):
				wheel_node_names.append(node.name)

			for surface_index in range(mesh.get_surface_count()):
				var material := mesh.surface_get_material(surface_index)
				if material == null:
					continue
				var key := material.resource_path if not material.resource_path.is_empty() else material.resource_name
				material_keys[key] = true
				if material is BaseMaterial3D:
					var base_material := material as BaseMaterial3D
					print(
						"ASSET_MATERIAL path=%s node=%s surface=%d type=%s metallic=%.2f roughness=%.2f albedo=%s"
						% [
							path.get_file(),
							node.name,
							surface_index,
							material.get_class(),
							base_material.metallic,
							base_material.roughness,
							str(base_material.albedo_color)
						]
					)
					print(
						"ASSET_TEXTURES file=%s albedo=%s normal=%s metallic=%s roughness=%s ao=%s"
						% [
							path.get_file(),
							_texture_info(base_material.albedo_texture),
							_texture_info(base_material.normal_texture),
							_texture_info(base_material.metallic_texture),
							_texture_info(base_material.roughness_texture),
							_texture_info(base_material.ao_texture)
						]
					)

		if not has_bounds or mesh_count == 0 or triangle_count == 0:
			push_error("ASSET_AUDIT_FAIL no usable triangle mesh data: " + path)
			failed = true
		else:
			var size := bounds.size
			var length_axis := "Z" if size.z >= size.x else "X"
			print(
				"ASSET_AUDIT_PASS file=%s meshes=%d surfaces=%d triangles=%d materials=%d bounds=(%.3f,%.3f,%.3f) length_axis=%s wheel_nodes=%s"
				% [
					path.get_file(),
					mesh_count,
					surface_count,
					triangle_count,
					material_keys.size(),
					size.x,
					size.y,
					size.z,
					length_axis,
					str(wheel_node_names)
				]
			)
		model.queue_free()

	if failed:
		quit(1)
	else:
		print("ASSET_AUDIT_COMPLETE models=%d" % MODEL_PATHS.size())
		quit(0)
