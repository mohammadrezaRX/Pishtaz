extends Control

const GAME_SCENE_PATH := "res://scenes/main.tscn"
const SPLASH_IMAGE_PATHS := [
	"res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png",
	"res://Assets/Splash/file_000000006a8c91f4afdec8c63b01ac0c.png",
	"res://Assets/Splash/file_000000007e2c9246bb335c9c6c892050.png",
	"res://Assets/Splash/file_00000000ce1c9246a481ccd1e072b249.png"
]
const SPINNER_SIZE := 94.0
const RIGHT_MARGIN := 28.0
const BOTTOM_MARGIN := 28.0

var _load_requested := false
var _transition_started := false
var _intro_finished := false
var _selected_splash_path := ""
var _composition: Control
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
	_build_splash_composition()
	if not is_instance_valid(_composition):
		return
	_start_intro_animation()
	get_viewport().size_changed.connect(_layout_loading_composition)
	print("PISHTAZ_LOADING_SCREEN_READY")
	print("PISHTAZ_LOADING_BACKGROUND_READY image=%s" % _selected_splash_path.get_file())

	var request_error := ResourceLoader.load_threaded_request(GAME_SCENE_PATH, "PackedScene", true)
	if request_error != OK:
		_fail_loading("Could not start loading the main game scene (error %d)." % request_error)
		return
	_load_requested = true


func _build_splash_composition() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_selected_splash_path = SPLASH_IMAGE_PATHS[rng.randi_range(0, SPLASH_IMAGE_PATHS.size() - 1)]
	var splash_texture := load(_selected_splash_path) as Texture2D
	if splash_texture == null:
		for fallback_path in SPLASH_IMAGE_PATHS:
			splash_texture = load(fallback_path) as Texture2D
			if splash_texture != null:
				_selected_splash_path = fallback_path
				break
	if splash_texture == null:
			_fail_loading("No splash image could be loaded from Assets/Splash.")
			return

	_composition = Control.new()
	_composition.name = "LoadingComposition"
	_composition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_composition.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.modulate.a = 0.0
	_composition.scale = Vector2(1.025, 1.025)
	_composition.pivot_offset = get_viewport_rect().size * 0.5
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
	tint.color = Color(0.012, 0.022, 0.034, 0.10)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.add_child(tint)

	_spinner = CircularSpinner.new()
	_spinner.name = "LoadingSpinner"
	_spinner.custom_minimum_size = Vector2(SPINNER_SIZE, SPINNER_SIZE)
	_spinner.anchor_left = 1.0
	_spinner.anchor_top = 1.0
	_spinner.anchor_right = 1.0
	_spinner.anchor_bottom = 1.0
	_spinner.offset_left = -SPINNER_SIZE - RIGHT_MARGIN
	_spinner.offset_top = -SPINNER_SIZE - BOTTOM_MARGIN
	_spinner.offset_right = -RIGHT_MARGIN
	_spinner.offset_bottom = -BOTTOM_MARGIN
	_spinner.pivot_offset = Vector2(SPINNER_SIZE * 0.5, SPINNER_SIZE * 0.5)
	_composition.add_child(_spinner)


func _start_intro_animation() -> void:
	var intro := create_tween().set_parallel(true)
	intro.tween_property(_composition, "modulate:a", 1.0, 0.58).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	intro.tween_property(_composition, "scale", Vector2.ONE, 0.72).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	intro.finished.connect(_on_intro_animation_finished)


func _on_intro_animation_finished() -> void:
	_intro_finished = true


func _layout_loading_composition() -> void:
	if is_instance_valid(_composition):
		_composition.pivot_offset = get_viewport_rect().size * 0.5
	if is_instance_valid(_spinner):
		_spinner.offset_left = -SPINNER_SIZE - RIGHT_MARGIN
		_spinner.offset_top = -SPINNER_SIZE - BOTTOM_MARGIN
		_spinner.offset_right = -RIGHT_MARGIN
		_spinner.offset_bottom = -BOTTOM_MARGIN


func _process(_delta: float) -> void:
	if not _load_requested or _transition_started:
		return
	if not _intro_finished:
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

	# The image and spinner are recreated together on the root CanvasLayer using
	# the exact same texture and opacity before the loading scene is replaced.
	var overlay_script := load("res://scripts/LoadingOverlay.gd") as Script
	if overlay_script == null:
		_transition_started = false
		_fail_loading("The persistent loading overlay script could not be loaded.")
		return
	var persistent_overlay := overlay_script.new() as CanvasLayer
	persistent_overlay.name = "PishtazLoadingOverlay"
	persistent_overlay.splash_image_path = _selected_splash_path
	persistent_overlay.initial_alpha = _composition.modulate.a
	persistent_overlay.initial_scale = _composition.scale
	get_tree().root.add_child(persistent_overlay)

	var change_error := get_tree().change_scene_to_packed(game_scene)
	if change_error != OK:
		persistent_overlay.queue_free()
		_transition_started = false
		_fail_loading("Could not open the main game scene (error %d)." % change_error)
		return
	print("PISHTAZ_LOADING_OVERLAY_HANDOFF image=%s" % _selected_splash_path.get_file())


func _fail_loading(message: String) -> void:
	_load_requested = false
	push_error(message)
	if is_instance_valid(_spinner):
		_spinner.visible = false
