extends CanvasLayer

const BAR_WIDTH := 320.0
const BAR_HEIGHT := 7.0
const BAR_BOTTOM_MARGIN := 44.0
const MAX_LOADING_PROGRESS := 100.0
const SPLASH_FALLBACK_PATH := "res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png"

var splash_image_path: String = SPLASH_FALLBACK_PATH
var initial_progress: float = MAX_LOADING_PROGRESS
var _composition: Control
var _progress_bar: ProgressBar
var _exit_started := false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_composition = Control.new()
	_composition.name = "LoadingComposition"
	_composition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_composition.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_composition.clip_contents = true
	add_child(_composition)

	var splash_texture := load(splash_image_path) as Texture2D
	if splash_texture == null:
		splash_texture = load(SPLASH_FALLBACK_PATH) as Texture2D
	if splash_texture == null:
		push_error("PISHTAZ_LOADING_OVERLAY_IMAGE_MISSING path=%s" % splash_image_path)
		return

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
	_progress_bar.value = clampf(initial_progress, 0.0, MAX_LOADING_PROGRESS)
	_composition.add_child(_progress_bar)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	print("PISHTAZ_LOADING_OVERLAY_ACTIVE")
	print("PISHTAZ_LOADING_OVERLAY_BACKGROUND_ACTIVE image=%s" % splash_image_path.get_file())
	print("PISHTAZ_LOADING_BAR_OVERLAY_ACTIVE progress=%.1f" % _progress_bar.value)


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


func _on_viewport_size_changed() -> void:
	if is_instance_valid(_composition):
		_composition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func set_loading_progress(progress: float) -> void:
	if is_instance_valid(_progress_bar):
		_progress_bar.value = clampf(progress, 0.0, MAX_LOADING_PROGRESS)


func notify_gameplay_ready() -> void:
	if _exit_started or not is_instance_valid(_composition):
		return
	_exit_started = true
	_progress_bar.value = 100.0
	await get_tree().process_frame
	if not is_instance_valid(_composition):
		return
	print("PISHTAZ_GAMEPLAY_READY")
	print("PISHTAZ_LOADING_OVERLAY_DISMISSED")
	queue_free()
