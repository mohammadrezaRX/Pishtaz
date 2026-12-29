extends SceneTree

# CI inspection for the imported production player-vehicle asset.
# Retains a headless validation route independent of the Blender authoring application.
# The raw Blender source is archived under a non-imported source suffix.

const MODEL_PATH := "res://Assets/Vehicles/PeugeotParsLX/Models/Peugeot_Pars_LX.fbx"

func _initialize() -> void:
	call_deferred("_inspect_model")


func _inspect_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		push_error("PEUGEOT_IMPORT_AUDIT_FAIL missing model: " + MODEL_PATH)
		quit(1)
		return

	var packed := load(MODEL_PATH) as PackedScene
	if packed == null:
		push_error("PEUGEOT_IMPORT_AUDIT_FAIL FBX did not import as PackedScene.")
		quit(1)
		return

	var instance := packed.instantiate() as Node3D
	if instance == null:
		push_error("PEUGEOT_IMPORT_AUDIT_FAIL imported root is not Node3D.")
		quit(1)
		return

	instance.name = "PeugeotParsLXImported"
	root.add_child(instance)
	await process_frame

	print("PEUGEOT_IMPORT_AUDIT_ROOT name=%s children=%d" % [instance.name, instance.get_child_count()])
	var meshes := instance.find_children("*", "MeshInstance3D", true, false)
	var skeletons := instance.find_children("*", "Skeleton3D", true, false)
	print("PEUGEOT_IMPORT_AUDIT_COUNTS meshes=%d skeletons=%d" % [meshes.size(), skeletons.size()])

	var aggregate := AABB()
	var has_bounds := false
	for node in meshes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var world_bounds: AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
		aggregate = world_bounds if not has_bounds else aggregate.merge(world_bounds)
		has_bounds = true
		var mesh_bounds := mesh_instance.get_aabb()
		print("PEUGEOT_MESH name=%s surfaces=%d local_origin=%s aabb_position=%s size=%s global_origin=%s skeleton_path=%s skin=%s" % [
			str(mesh_instance.name),
			mesh_instance.mesh.get_surface_count(),
			str(mesh_instance.position),
			str(mesh_bounds.position),
			str(mesh_bounds.size),
			str(mesh_instance.global_position),
			str(mesh_instance.skeleton),
			str(mesh_instance.skin != null)
		])
		if mesh_instance.skin != null:
			var mesh_skin := mesh_instance.skin
			for bind_index in range(mesh_skin.get_bind_count()):
				var bind_bone := mesh_skin.get_bind_bone(bind_index)
				print("PEUGEOT_SKIN_BIND mesh=%s index=%d bone=%d name=%s" % [
					str(mesh_instance.name), bind_index, bind_bone,
					str(mesh_skin.get_bind_name(bind_index))
				])
		for surface_index in range(mesh_instance.mesh.get_surface_count()):
			var surface_material := mesh_instance.get_surface_override_material(surface_index)
			if surface_material == null:
				surface_material = mesh_instance.mesh.surface_get_material(surface_index)
			var material_label := "null"
			var albedo_path := ""
			var normal_path := ""
			if surface_material != null:
				material_label = surface_material.get_class() + ":" + str(surface_material.resource_name)
				if surface_material is StandardMaterial3D:
					var standard := surface_material as StandardMaterial3D
					if standard.albedo_texture != null:
						albedo_path = standard.albedo_texture.resource_path
					if standard.normal_texture != null:
						normal_path = standard.normal_texture.resource_path
			print("PEUGEOT_SURFACE mesh=%s index=%d material=%s albedo=%s normal=%s" % [
				str(mesh_instance.name), surface_index, material_label, albedo_path, normal_path
			])

	if has_bounds:
		print("PEUGEOT_IMPORT_AUDIT_BOUNDS origin=%s size=%s" % [str(aggregate.position), str(aggregate.size)])
	else:
		push_error("PEUGEOT_IMPORT_AUDIT_FAIL no mesh bounds were found.")
		quit(1)
		return

	for node in skeletons:
		var skeleton := node as Skeleton3D
		if skeleton == null:
			continue
		print("PEUGEOT_SKELETON name=%s bones=%d" % [skeleton.name, skeleton.get_bone_count()])
		for bone_index in range(skeleton.get_bone_count()):
			var bone_name := skeleton.get_bone_name(bone_index)
			print("PEUGEOT_BONE index=%d name=%s parent=%d" % [
				bone_index, bone_name, skeleton.get_bone_parent(bone_index)
			])
			if bone_name in [
				"chassis", "wheel_lf", "wheel_rf", "wheel_lr", "wheel_rr",
				"hub_lf", "hub_rf", "hub_lr", "hub_rr", "steeringwheel",
				"bonnet", "boot", "door_dside_f", "door_pside_f"
			]:
				var global_rest := skeleton.get_bone_global_rest(bone_index)
				print("PEUGEOT_BONE_REST name=%s origin=%s euler=%s" % [
					bone_name, str(global_rest.origin), str(global_rest.basis.get_euler())
				])

	var required_tokens := ["bodyshell", "bonnet", "boot", "steeringwheel", "wheel_lf", "wheel_rf", "wheel_lr", "wheel_rr"]
	var discovered_names := PackedStringArray()
	for node in instance.find_children("*", "", true, false):
		discovered_names.append(str(node.name).to_lower())
	var missing_tokens: Array[String] = []
	for token in required_tokens:
		var found := false
		for node_name in discovered_names:
			if node_name.contains(token):
				found = true
				break
		if not found:
			missing_tokens.append(token)
	print("PEUGEOT_IMPORT_AUDIT_REQUIRED_PARTS missing=%s" % [str(missing_tokens)])
	print("PEUGEOT_IMPORT_AUDIT_COMPLETE")
	quit(0)
