extends Control

const GAME_SCENE_PATH := "res://scenes/main.tscn"
const SPLASH_IMAGE_PATHS := [
	"res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png",
	"res://Assets/Splash/file_000000006a8c91f4afdec8c63b01ac0c.png",
	"res://Assets/Splash/file_000000007e2c9246bb335c9c6c892050.png",
	"res://Assets/Splash/file_00000000ce1c9246a481ccd1e072b249.png"
]

var _load_requested := false
var _spinner: CircularSpinner
var _loading_label: Label
var _selected_splash_path := ""

class CircularSpinner extends Control:
	var _angle := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(32.0, 32.0)
		set_process(true)

	func _process(delta: float) -> void:
		_angle = fposmod(_angle + delta * 4.6, TAU)
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.34
		draw_arc(center, radius, 0.0, TAU, 48, Color(0.76, 0.88, 0.96, 0.22), 2.6, true)
		draw_arc(center, radius, _angle, _angle + TAU * 0.70, 48, Color(0.28, 0.78, 1.0, 1.0), 3.2, true)
		draw_circle(center, 1.5, Color(0.90, 0.97, 1.0, 0.95))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_splash_background()
	_build_loading_indicator()

	var request_error := ResourceLoader.load_threaded_request(
		GAME_SCENE_PATH,
		"PackedScene",
		true
	)
	if request_error != OK:
		_fail_loading("Could not start loading the main game scene (error %d)." % request_error)
		return

	_load_requested = true


func _process(_delta: float) -> void:
	if not _load_requested:
		return

	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(GAME_SCENE_PATH, progress)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_load_requested = false
		var game_scene := ResourceLoader.load_threaded_get(GAME_SCENE_PATH) as PackedScene
		if game_scene == null:
			_fail_loading("The main game scene was loaded as an invalid resource.")
			return

		print("PISHTAZ_LOADING_SCREEN_COMPLETE target=%s" % GAME_SCENE_PATH)
		var change_error := get_tree().change_scene_to_packed(game_scene)
		if change_error != OK:
			_fail_loading("Could not open the main game scene (error %d)." % change_error)
	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_fail_loading("Godot could not load the main game scene (status %d)." % status)


func _build_splash_background() -> void:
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

	var background := TextureRect.new()
	background.name = "SplashBackground"
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.texture = splash_texture
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	move_child(background, 0)

	var tint := ColorRect.new()
	tint.name = "ImageTint"
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.color = Color(0.008, 0.016, 0.028, 0.14)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tint)

	print("PISHTAZ_LOADING_SCREEN_READY image=%s" % _selected_splash_path.get_file())


func _build_loading_indicator() -> void:
	var panel := PanelContainer.new()
	panel.name = "LoadingIndicator"
	panel.anchor_left = 1.0
	panel.anchor_top = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -188.0
	panel.offset_top = -80.0
	panel.offset_right = -24.0
	panel.offset_bottom = -24.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.012, 0.025, 0.04, 0.78)
	panel_style.set_corner_radius_all(18)
	panel_style.set_border_width_all(1)
	panel_style.border_color = Color(0.28, 0.70, 0.90, 0.48)
	panel_style.content_margin_left = 12.0
	panel_style.content_margin_right = 14.0
	panel_style.content_margin_top = 8.0
	panel_style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", panel_style)
	add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	_spinner = CircularSpinner.new()
	row.add_child(_spinner)

	_loading_label = Label.new()
	_loading_label.text = "LOADING"
	_loading_label.custom_minimum_size = Vector2(84.0, 30.0)
	_loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading_label.add_theme_font_size_override("font_size", 13)
	_loading_label.add_theme_color_override("font_color", Color(0.91, 0.97, 1.0))
	_loading_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	row.add_child(_loading_label)


func _fail_loading(message: String) -> void:
	_load_requested = false
	push_error(message)
	if is_instance_valid(_spinner):
		_spinner.visible = false
	if is_instance_valid(_loading_label):
		_loading_label.text = "LOAD FAILED"
