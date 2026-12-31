extends Control

const GAME_SCENE_PATH := "res://scenes/main.tscn"
# Match the native Godot boot splash exactly so the image never changes after startup.
const SPLASH_IMAGE_PATH := "res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png"
const BAR_WIDTH := 320.0
const BAR_HEIGHT := 7.0
const BAR_BOTTOM_MARGIN := 44.0
const MAX_LOADING_PROGRESS := 70.0

var _load_requested := false
var _transition_started := false
var _selected_splash_path := SPLASH_IMAGE_PATH
var _composition: Control
var _progress_bar: ProgressBar


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_splash_composition()
	if not is_instance_valid(_composition):
		return
	get_viewport().size_changed.connect(_layout_loading_composition)
	print("PISHTAZ_LOADING_SCREEN_READY")
	print("PISHTAZ_LOADING_BACKGROUND_READY image=%s" % _selected_splash_path.get_file())

	var request_error := ResourceLoader.load_threaded_request(GAME_SCENE_PATH, "PackedScene", true)
	if request_error != OK:
		_fail_loading("Could not start loading the main game scene (error %d)." % request_error)
		return
	_load_requested = true


func _build_splash_composition() -> void:
	var splash_texture := load(_selected_splash_path) as Texture2D
	if splash_texture == null:
		_fail_loading("The configured full-screen splash image could not be loaded.")
		return

	_composition = Control.new()
	_composition.name = "LoadingComposition"
	_composition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_composition.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.clip_contents = true
	add_child(_composition)

	var background := TextureRect.new()
	background.name = "SplashBackground"
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.texture = splash_texture
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.add_child(background)

	var tint := ColorRect.new()
	tint.name = "SplashTint"
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.color = Color(0.012, 0.022, 0.034, 0.08)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.add_child(tint)

	_progress_bar = _create_loading_bar()
	_progress_bar.value = 0.0
	_composition.add_child(_progress_bar)
	print("PISHTAZ_LOADING_BAR_READY resource_stage_max=70 gameplay_stage_max=100")


func _create_loading_bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = "LoadingProgress"
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.anchor_left = 0.5
	bar.anchor_top = 1.0
	bar.anchor_right = 0.5
	bar.anchor_bottom = 1.0
	bar.offset_left = -BAR_WIDTH * 0.5
	bar.offset_top = -BAR_BOTTOM_MARGIN - BAR_HEIGHT
	bar.offset_right = BAR_WIDTH * 0.5
	bar.offset_bottom = -BAR_BOTTOM_MARGIN
	bar.custom_minimum_size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.015, 0.035, 0.052, 0.82)
	track.set_corner_radius_all(5)
	track.set_border_width_all(1)
	track.border_color = Color(0.70, 0.84, 0.94, 0.28)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.28, 0.78, 1.0, 0.96)
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _layout_loading_composition() -> void:
	# Anchors keep both the background and the bar fitted to the current viewport.
	if is_instance_valid(_composition):
		_composition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _set_progress(value: float) -> void:
	if is_instance_valid(_progress_bar):
		_progress_bar.value = clampf(value, 0.0, MAX_LOADING_PROGRESS)


func _process(_delta: float) -> void:
	if not _load_requested or _transition_started:
		return

	var load_progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(GAME_SCENE_PATH, load_progress)
	var ratio := 0.0
	if not load_progress.is_empty():
		ratio = clampf(float(load_progress[0]), 0.0, 1.0)
	_set_progress(ratio * MAX_LOADING_PROGRESS)

	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_load_requested = false
		_set_progress(MAX_LOADING_PROGRESS)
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

	var overlay_script := load("res://scripts/LoadingOverlay.gd") as Script
	if overlay_script == null:
		_transition_started = false
		_fail_loading("The persistent loading overlay script could not be loaded.")
		return

	var persistent_overlay := overlay_script.new() as CanvasLayer
	persistent_overlay.name = "PishtazLoadingOverlay"
	persistent_overlay.splash_image_path = _selected_splash_path
	persistent_overlay.initial_progress = _progress_bar.value if is_instance_valid(_progress_bar) else MAX_LOADING_PROGRESS
	get_tree().root.add_child(persistent_overlay)

	var change_error := get_tree().change_scene_to_packed(game_scene)
	if change_error != OK:
		persistent_overlay.queue_free()
		_transition_started = false
		_fail_loading("Could not open the main game scene (error %d)." % change_error)
		return
	print("PISHTAZ_LOADING_OVERLAY_HANDOFF image=%s progress=%.1f" % [
		_selected_splash_path.get_file(), persistent_overlay.initial_progress
	])


func _fail_loading(message: String) -> void:
	_load_requested = false
	push_error(message)
	if is_instance_valid(_progress_bar):
		_progress_bar.visible = false
