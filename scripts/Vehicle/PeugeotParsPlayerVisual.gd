extends Node3D
class_name PeugeotParsPlayerVisual

const MODEL_PATH := "res://Assets/Vehicles/PeugeotParsLX/Models/Peugeot_Pars_LX.fbx"
const WHEEL_RUNTIME_PATH := "res://Assets/Vehicles/PeugeotParsLX/Models/Peugeot_LX_Wheel.glb"
const TEXTURE_ROOT := "res://Assets/Vehicles/PeugeotParsLX/Textures/"

const MODEL_SCALE := Vector3(0.979, 1.0, 0.938)
const MODEL_OFFSET := Vector3(0.0, -0.505966, 0.034273)

var _initialized := false
var _model_root: Node3D
var _imported_model: Node3D
var _rubber_material: StandardMaterial3D
var _rim_material: StandardMaterial3D
var _hub_material: StandardMaterial3D
var _paint_material: StandardMaterial3D
var _glass_material: StandardMaterial3D
var _surface_material_cache: Dictionary = {}


func setup(vehicle_config: Resource) -> bool:
	if _initialized:
		return true
	if vehicle_config == null:
		push_error("PEUGEOT_PLAYER_FAIL missing vehicle configuration.")
		return false
	if not ResourceLoader.exists(MODEL_PATH):
		push_error("PEUGEOT_PLAYER_FAIL imported Peugeot FBX is missing: " + MODEL_PATH)
		return false

	var packed_scene := load(MODEL_PATH) as PackedScene
	if packed_scene == null:
		push_error("PEUGEOT_PLAYER_FAIL Peugeot FBX did not load as a PackedScene.")
		return false

	_model_root = Node3D.new()
	_model_root.name = "PeugeotModelRoot"
	_model_root.scale = MODEL_SCALE
	_model_root.position = MODEL_OFFSET
	add_child(_model_root)

	_imported_model = packed_scene.instantiate() as Node3D
	if _imported_model == null:
		push_error("PEUGEOT_PLAYER_FAIL imported Peugeot scene root is not Node3D.")
		_model_root.queue_free()
		return false
	_imported_model.name = "PeugeotParsLXImported"
	_model_root.add_child(_imported_model)

	_create_shared_materials()
	_apply_rebuilt_materials(_imported_model)
	if not _build_physics_driven_wheels(vehicle_config):
		push_error("PEUGEOT_PLAYER_FAIL could not construct all four wheel visuals.")
		_model_root.queue_free()
		return false

	_initialized = true
	var meshes := _imported_model.find_children("*", "MeshInstance3D", true, false)
	var skeletons := _imported_model.find_children("*", "Skeleton3D", true, false)
	var bone_count := 0
	if not skeletons.is_empty():
		bone_count = (skeletons[0] as Skeleton3D).get_bone_count()
	print("PEUGEOT_PLAYER_READY meshes=%d skeleton_bones=%d wheel_assemblies=4 scale=%s offset=%s" % [
		meshes.size(), bone_count, str(MODEL_SCALE), str(MODEL_OFFSET)
	])
	return true


func _create_shared_materials() -> void:
	_paint_material = StandardMaterial3D.new()
	_paint_material.resource_name = "Pishtaz_Peugeot_Metallic_Blue_Paint"
	_paint_material.albedo_color = Color(0.075, 0.22, 0.36, 1.0)
	_paint_material.metallic = 0.64
	_paint_material.roughness = 0.24
	_paint_material.clearcoat = 0.9
	_paint_material.clearcoat_roughness = 0.22

	_glass_material = StandardMaterial3D.new()
	_glass_material.resource_name = "Pishtaz_Peugeot_Tinted_Glass"
	_glass_material.albedo_color = Color(0.055, 0.10, 0.14, 0.36)
	_glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass_material.metallic = 0.22
	_glass_material.roughness = 0.12

	_rubber_material = StandardMaterial3D.new()
	_rubber_material.resource_name = "Pishtaz_Peugeot_Tire_Rubber"
	_rubber_material.albedo_color = Color(0.018, 0.021, 0.024, 1.0)
	_rubber_material.roughness = 0.96

	_rim_material = StandardMaterial3D.new()
	_rim_material.resource_name = "Pishtaz_Peugeot_Alloy"
	_rim_material.albedo_color = Color(0.48, 0.52, 0.56, 1.0)
	_rim_material.metallic = 0.82
	_rim_material.roughness = 0.27

	_hub_material = StandardMaterial3D.new()
	_hub_material.resource_name = "Pishtaz_Peugeot_Hub_Cap"
	_hub_material.albedo_color = Color(0.20, 0.23, 0.26, 1.0)
	_hub_material.metallic = 0.72
	_hub_material.roughness = 0.3


func _texture(file_name: String) -> Texture2D:
	var path := TEXTURE_ROOT + file_name
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _make_textured_material(
	material_name: String,
	texture_name: String,
	roughness_value: float = 0.55,
	metallic_value: float = 0.0,
	emissive: bool = false
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "Pishtaz_Peugeot_" + material_name
	material.albedo_texture = _texture(texture_name)
	material.roughness = roughness_value
	material.metallic = metallic_value
	if emissive:
		material.emission_enabled = true
		material.emission = Color(1.0, 1.0, 1.0)
		material.emission_texture = _texture(texture_name)
	return material


func _material_for_source(source_name: String) -> StandardMaterial3D:
	var key := source_name.strip_edges().to_lower()
	if _surface_material_cache.has(key):
		return _surface_material_cache[key] as StandardMaterial3D

	var material: StandardMaterial3D
	if key.begins_with("vehicle_generic_smallspecmap"):
		material = _paint_material
	elif key.contains("glasswindows") or key.contains("glassdirt"):
		material = _glass_material
	elif key.contains("tyrewall"):
		material = _rubber_material
	elif key.begins_with("black") or key.contains("carbon_mesh"):
		material = StandardMaterial3D.new()
		material.albedo_color = Color(0.025, 0.031, 0.037, 1.0)
		material.roughness = 0.72
	elif key.begins_with("vehicle_generic_detail2"):
		material = StandardMaterial3D.new()
		material.albedo_color = Color(0.075, 0.085, 0.095, 1.0)
		material.metallic = 0.18
		material.roughness = 0.48
	elif key.begins_with("vehicle_generic_doorshut"):
		material = StandardMaterial3D.new()
		material.albedo_color = Color(0.032, 0.039, 0.045, 1.0)
		material.roughness = 0.82
	elif key.begins_with("vehiclelights128"):
		material = _make_textured_material("Vehicle_Light_Atlas", "vehiclelights128.png", 0.3)
	elif key.begins_with("grill"):
		material = _make_textured_material("Front_Grille", "grill.png", 0.54, 0.25)
	elif key.begins_with("maintexture"):
		material = _make_textured_material("Interior_Atlas", "maintexture.png", 0.62)
	elif key.begins_with("carpet"):
		material = _make_textured_material("Interior_Carpet", "carpet.png", 0.95)
	elif key.begins_with("steering"):
		material = _make_textured_material("Steering_Wheel", "steering.png", 0.55)
	elif key.begins_with("script_rt_dials"):
		material = _make_textured_material("Instrument_Cluster", "script_rt_dials_gen_taxi.png", 0.4)
	elif key.begins_with("emis"):
		material = _make_textured_material("Lamp_Emission", "emis.png", 0.24, 0.0, true)
	elif key.begins_with("xd"):
		material = _make_textured_material("Lamp_Detail", "xd.png", 0.28)
	elif key.begins_with("backlight"):
		material = _make_textured_material("Rear_Lamp", "Backlight.png", 0.28, 0.0, true)
	elif key.contains("licenseplate") or key.contains("plate01"):
		material = StandardMaterial3D.new()
		material.albedo_color = Color(0.82, 0.83, 0.80, 1.0)
		material.roughness = 0.5
	else:
		material = StandardMaterial3D.new()
		material.albedo_color = Color(0.13, 0.15, 0.17, 1.0)
		material.roughness = 0.62

	material.resource_name = "Pishtaz_Peugeot_Surface_" + key
	_surface_material_cache[key] = material
	return material


func _apply_rebuilt_materials(root: Node) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		for surface_index in range(mesh_instance.mesh.get_surface_count()):
			var source_material := mesh_instance.get_active_material(surface_index)
			if source_material == null:
				continue
			var replacement := _material_for_source(source_material.resource_name)
			mesh_instance.set_surface_override_material(surface_index, replacement)


func _find_mesh_by_prefix(root: Node, name_prefix: String) -> MeshInstance3D:
	var prefix := name_prefix.to_lower()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance != null and str(mesh_instance.name).to_lower().begins_with(prefix):
			return mesh_instance
	return null


func _load_runtime_wheel_resource() -> Dictionary:
	if not ResourceLoader.exists(WHEEL_RUNTIME_PATH):
		push_error("PEUGEOT_PLAYER_FAIL generated Sollumz wheel resource is missing: " + WHEEL_RUNTIME_PATH)
		return {}

	var wheel_scene := load(WHEEL_RUNTIME_PATH) as PackedScene
	if wheel_scene == null:
		push_error("PEUGEOT_PLAYER_FAIL generated wheel GLB did not import as a PackedScene.")
		return {}

	var wheel_root := wheel_scene.instantiate()
	if wheel_root == null:
		push_error("PEUGEOT_PLAYER_FAIL generated wheel GLB could not be instantiated.")
		return {}

	var wheel_mesh_nodes := wheel_root.find_children("*", "MeshInstance3D", true, false)
	if wheel_root is MeshInstance3D:
		wheel_mesh_nodes.push_front(wheel_root)
	if wheel_mesh_nodes.size() != 1:
		push_error("PEUGEOT_PLAYER_FAIL expected one shared mesh in the generated wheel GLB; got %d." % wheel_mesh_nodes.size())
		wheel_root.free()
		return {}

	var wheel_mesh_instance := wheel_mesh_nodes[0] as MeshInstance3D
	if wheel_mesh_instance == null or wheel_mesh_instance.mesh == null:
		push_error("PEUGEOT_PLAYER_FAIL generated wheel GLB contains no usable mesh.")
		wheel_root.free()
		return {}

	# Preserve the complete GLB node transform relative to its scene root while
	# extracting the shared Mesh resource for four independent vehicle pivots.
	var local_transform := wheel_mesh_instance.transform
	var parent := wheel_mesh_instance.get_parent()
	while parent != null:
		if parent is Node3D:
			local_transform = (parent as Node3D).transform * local_transform
		if parent == wheel_root:
			break
		parent = parent.get_parent()

	var result := {
		"mesh": wheel_mesh_instance.mesh,
		"transform": local_transform
	}
	wheel_root.free()
	return result


func _build_physics_driven_wheels(vehicle_config: Resource) -> bool:
	var wheel_positions: Array = vehicle_config.get("wheel_positions")
	var suspension_rest_length := float(vehicle_config.get("suspension_rest_length"))
	if wheel_positions.size() != 4:
		push_error("PEUGEOT_PLAYER_FAIL expected four wheel positions.")
		return false

	var runtime_wheel := _load_runtime_wheel_resource()
	var tire_mesh_resource := runtime_wheel.get("mesh") as Mesh
	if tire_mesh_resource == null:
		return false
	var tire_mesh_transform: Transform3D = runtime_wheel.get("transform", Transform3D.IDENTITY)
	# Keep the imported source Mesh as a scene-global resource. Four MeshInstance3D
	# nodes share this exact object; only their Node3D pivots and transforms differ.
	tire_mesh_resource.resource_local_to_scene = false

	# The original FBX wheel object is retained in the imported source hierarchy
	# for inspection, but the runtime visual comes from the Sollumz-generated,
	# pivot-centred GLB. No second copy of its vertex data is created.
	var source_tire := _find_mesh_by_prefix(_imported_model, "wheel_lf_child")
	if source_tire == null or source_tire.mesh == null:
		push_error("PEUGEOT_PLAYER_FAIL original source wheel_lf_child is missing from the imported Peugeot FBX.")
		return false
	source_tire.visible = false

	var geometry_inverse := global_transform.affine_inverse()
	var hub_prefixes := ["hub_lf", "hub_rf", "hub_lr", "hub_rr"]
	var hub_sources: Array[MeshInstance3D] = []
	for hub_prefix in hub_prefixes:
		var hub_source := _find_mesh_by_prefix(_imported_model, hub_prefix)
		if hub_source == null or hub_source.mesh == null:
			push_error("PEUGEOT_PLAYER_FAIL missing imported wheel hub: " + hub_prefix)
			return false
		hub_sources.append(hub_source)
		hub_source.visible = false

	var labels := ["FL", "FR", "RL", "RR"]
	for index in range(4):
		var mount: Vector3 = wheel_positions[index]
		var wheel_center := Vector3(mount.x, mount.y - suspension_rest_length, mount.z)

		var pivot := Node3D.new()
		pivot.name = "Wheel_" + labels[index]
		pivot.position = wheel_center
		add_child(pivot)

		var tilt := Node3D.new()
		tilt.name = "WheelTilt"
		pivot.add_child(tilt)

		var spin := Node3D.new()
		spin.name = "WheelSpin"
		tilt.add_child(spin)

		# The generated GLB is authored in wheel-bone pivot space with a
		# 0.3075 m radius. Flip the shared mesh on the right side so its outer
		# wheel face points outward; the controller applies the matching
		# opposite spin sign for those mirrored instances.
		var tire := MeshInstance3D.new()
		tire.name = "TireMesh"
		tire.mesh = tire_mesh_resource
		var side_transform := Transform3D.IDENTITY
		if index == 1 or index == 3:
			side_transform.basis = Basis().rotated(Vector3.UP, PI)
		tire.transform = side_transform * tire_mesh_transform
		tire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		spin.add_child(tire)

		# Hub meshes are separate armature-driven source parts, not part of the
		# generated spinning tyre GLB. Keep the four actual source hubs as
		# independent submeshes, positioned and rotated from their FBX transforms.
		var hub_source := hub_sources[index]
		var hub_source_transform: Transform3D = geometry_inverse * hub_source.global_transform
		var rim := MeshInstance3D.new()
		rim.name = "RimMesh"
		rim.mesh = hub_source.mesh
		rim.material_override = _rim_material
		rim.transform = Transform3D(
			hub_source_transform.basis,
			hub_source_transform.origin - wheel_center
		)
		spin.add_child(rim)

		var hub := MeshInstance3D.new()
		hub.name = "WheelHub"
		var hub_mesh := CylinderMesh.new()
		hub_mesh.top_radius = 0.078
		hub_mesh.bottom_radius = 0.078
		hub_mesh.height = 0.10
		hub_mesh.radial_segments = 24
		hub.mesh = hub_mesh
		hub.rotation.z = PI * 0.5
		hub.material_override = _hub_material
		spin.add_child(hub)

	return true
