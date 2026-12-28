extends Control

const GAME_SCENE_PATH := "res://scenes/main.tscn"
const SPINNER_SIZE := 88.0
const RIGHT_MARGIN := 28.0
const BOTTOM_MARGIN := 28.0

var _load_requested := false
var _transition_started := false
var _spinner: Control


class CircularSpinner extends Control:
	var _angle := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(true)

	func _process(delta: float) -> void:
		_angle = fposmod(_angle + delta * 4.6, TAU)
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.39
		draw_arc(center, radius, 0.0, TAU, 72, Color(1.0, 1.0, 1.0, 0.18), 6.0, true)
		draw_arc(center, radius, _angle, _angle + TAU * 0.72, 72, Color(0.35, 0.80, 1.0), 7.0, true)
		var dot_angle := _angle + TAU * 0.72
		draw_circle(center + Vector2(cos(dot_angle), sin(dot_angle)) * radius, 4.0, Color(0.35, 0.80, 1.0))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_loading_indicator()
	print("PISHTAZ_LOADING_SCREEN_READY")

	var request_error := ResourceLoader.load_threaded_request(GAME_SCENE_PATH, "PackedScene", true)
	if request_error != OK:
		_fail_loading("Could not start loading the main game scene (error %d)." % request_error)
		return
	_load_requested = true


func _build_loading_indicator() -> void:
	var spinner := CircularSpinner.new()
	spinner.name = "LoadingSpinner"
	spinner.custom_minimum_size = Vector2(SPINNER_SIZE, SPINNER_SIZE)
	spinner.anchor_left = 1.0
	spinner.anchor_top = 1.0
	spinner.anchor_right = 1.0
	spinner.anchor_bottom = 1.0
	spinner.offset_left = -SPINNER_SIZE - RIGHT_MARGIN
	spinner.offset_top = -SPINNER_SIZE - BOTTOM_MARGIN
	spinner.offset_right = -RIGHT_MARGIN
	spinner.offset_bottom = -BOTTOM_MARGIN
	spinner.pivot_offset = Vector2(SPINNER_SIZE * 0.5, SPINNER_SIZE * 0.5)
	spinner.modulate.a = 0.0
	spinner.scale = Vector2(0.82, 0.82)
	add_child(spinner)
	_spinner = spinner

	var intro := create_tween().set_parallel(true)
	intro.tween_property(_spinner, "modulate:a", 1.0, 0.48).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	intro.tween_property(_spinner, "scale", Vector2.ONE, 0.58).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(_delta: float) -> void:
	if not _load_requested or _transition_started:
		return
	var status := ResourceLoader.load_threaded_get_status(GAME_SCENE_PATH)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_load_requested = false
		var game_scene := ResourceLoader.load_threaded_get(GAME_SCENE_PATH) as PackedScene
		if game_scene == null:
			_fail_loading("The main game scene was loaded as an invalid resource.")
			return
		print("PISHTAZ_LOADING_SCREEN_COMPLETE target=%s" % GAME_SCENE_PATH)
		call_deferred("_transition_to_game", game_scene)
	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_fail_loading("Godot could not load the main game scene (status %d)." % status)


func _transition_to_game(game_scene: PackedScene) -> void:
	if _transition_started:
		return
	_transition_started = true

	# This layer is parented to SceneTree.root, so it survives change_scene_to_packed().
	var overlay_script := load("res://scripts/LoadingOverlay.gd") as Script
	if overlay_script == null:
		_transition_started = false
		_fail_loading("The persistent loading overlay script could not be loaded.")
		return
	var persistent_overlay := overlay_script.new() as CanvasLayer
	persistent_overlay.name = "PishtazLoadingOverlay"
	get_tree().root.add_child(persistent_overlay)

	var change_error := get_tree().change_scene_to_packed(game_scene)
	if change_error != OK:
		persistent_overlay.queue_free()
		_transition_started = false
		_fail_loading("Could not open the main game scene (error %d)." % change_error)
		return
	print("PISHTAZ_LOADING_OVERLAY_HANDOFF")


func _fail_loading(message: String) -> void:
	_load_requested = false
	push_error(message)
	if is_instance_valid(_spinner):
		_spinner.visible = false
