extends SceneTree

const REMOVED_VEHICLE_MODELS := [
	"res://Assets/Imported/Models/Vehicles/GenericCC0/beige-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/gray-station-wagon.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/orange-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/red-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/white-sedan.glb",
	"res://Assets/Imported/Models/Vehicles/GenericCC0/yellow-sedan.glb"
]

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
	await process_frame

	var player := scene.get_node_or_null("PlayerCar")
	var geometry: Node3D = null
	if player != null:
		geometry = player.get_node_or_null("PlayerCarGeometry") as Node3D
	if geometry == null:
		push_error("VEHICLE_ASSET_AUDIT_FAIL player geometric body is missing.")
		failed = true
	else:
		var wheel_count := 0
		var tire_count := 0
		var rim_count := 0
		for child in geometry.get_children():
			if child is Node3D and str(child.name).begins_with("Wheel_"):
				wheel_count += 1
				if child.get_node_or_null("TireMesh") is MeshInstance3D:
					tire_count += 1
				if child.get_node_or_null("RimMesh") is MeshInstance3D:
					rim_count += 1
		if wheel_count != 4 or tire_count != 4 or rim_count != 4:
			push_error(
				"VEHICLE_ASSET_AUDIT_FAIL expected four independent wheel/tire/rim assemblies; got wheels=%d tires=%d rims=%d"
				% [wheel_count, tire_count, rim_count]
			)
			failed = true
		else:
			print(
				"VEHICLE_ASSET_AUDIT_PASS player_body=procedural wheel_assemblies=%d tire_meshes=%d rim_meshes=%d"
				% [wheel_count, tire_count, rim_count]
			)

	var parked_cubes := scene.find_children(
		"ParkedCarPlaceholderCube", "MeshInstance3D", true, false
	)
	if parked_cubes.size() != 12:
		push_error(
			"VEHICLE_ASSET_AUDIT_FAIL expected 12 parked-car placeholder cubes, found %d"
			% parked_cubes.size()
		)
		failed = true
	else:
		print("VEHICLE_ASSET_AUDIT_PASS parked_car_placeholder_cubes=%d" % parked_cubes.size())

	if failed:
		quit(1)
	else:
		print("VEHICLE_ASSET_AUDIT_COMPLETE")
		quit(0)
