extends Control

const GAME_SCENE_PATH := "res://scenes/main.tscn"
const SPLASH_IMAGE_PATHS := [
	"res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png",
	"res://Assets/Splash/file_000000006a8c91f4afdec8c63b01ac0c.png",
	"res://Assets/Splash/file_000000007e2c9246bb335c9c6c892050.png",
	"res://Assets/Splash/file_00000000ce1c9246a481ccd1e072b249.png"
]

const DEFAULT_ACCENT_COLOR := Color(0.28, 0.76, 0.96)

var _load_requested := false
var _transition_started := false
var _splash_background: TextureRect
var _splash_tint: ColorRect
var _loading_panel: PanelContainer
var _spinner: CircularSpinner
var _loading_label: Label
var _progress_bar: ProgressBar
var _selected_splash_path := ""
var _accent_color: Color = DEFAULT_ACCENT_COLOR


class CircularSpinner extends Control:
	var accent_color: Color = Color(0.28, 0.76, 0.96)
	var _angle := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(38.0, 38.0)
		set_process(true)

	func _process(delta: float) -> void:
		_angle = fposmod(_angle + delta * 4.2, TAU)
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.34
		draw_arc(center, radius, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.20), 2.8, true)
		draw_arc(center, radius, _angle, _angle + TAU * 0.70, 48, accent_color, 3.5, true)
		var dot_angle := _angle + TAU * 0.70
		var dot_position := center + Vector2(cos(dot_angle), sin(dot_angle)) * radius
		draw_circle(dot_position, 2.4, accent_color)
		draw_circle(center, 1.4, Color(1.0, 1.0, 1.0, 0.86))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_on_viewport_size_changed)

	_validate_boot_splash_configuration()
	_build_splash_background()
	_build_loading_indicator()
	_on_viewport_size_changed()
	_start_intro_animation()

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
	if not _load_requested or _transition_started:
		return

	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(GAME_SCENE_PATH, progress)
	if not progress.is_empty() and is_instance_valid(_progress_bar):
		var ratio := clampf(float(progress[0]), 0.0, 1.0)
		_progress_bar.value = ratio * 100.0
		if is_instance_valid(_loading_label):
			_loading_label.text = "LOADING  %02d%%" % roundi(ratio * 100.0)

	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_load_requested = false
		var game_scene := ResourceLoader.load_threaded_get(GAME_SCENE_PATH) as PackedScene
		if game_scene == null:
			_fail_loading("The main game scene was loaded as an invalid resource.")
			return

		if is_instance_valid(_progress_bar):
			_progress_bar.value = 100.0
		if is_instance_valid(_loading_label):
			_loading_label.text = "READY"
		print("PISHTAZ_LOADING_SCREEN_COMPLETE target=%s" % GAME_SCENE_PATH)
		call_deferred("_transition_to_game", game_scene)
	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_fail_loading("Godot could not load the main game scene (status %d)." % status)


func _validate_boot_splash_configuration() -> void:
	var show_boot_image := bool(ProjectSettings.get_setting("application/boot_splash/show_image", false))
	var boot_image_path := String(ProjectSettings.get_setting("application/boot_splash/image", ""))
	var stretch_mode := int(ProjectSettings.get_setting("application/boot_splash/stretch_mode", 0))
	if show_boot_image and not boot_image_path.is_empty() and ResourceLoader.exists(boot_image_path):
		print("PISHTAZ_BOOT_SPLASH_CONFIG_OK image=%s stretch=%d" % [boot_image_path, stretch_mode])
	else:
		push_warning("PISHTAZ_BOOT_SPLASH_CONFIG_INVALID: the branded Godot boot image is not configured.")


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

	_accent_color = _extract_accent_color(splash_texture)

	_splash_background = TextureRect.new()
	_splash_background.name = "SplashBackground"
	_splash_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_splash_background.texture = splash_texture
	_splash_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_splash_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_splash_background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_splash_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash_background.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_splash_background.scale = Vector2(1.055, 1.055)
	add_child(_splash_background)
	move_child(_splash_background, 0)

	_splash_tint = ColorRect.new()
	_splash_tint.name = "SplashContrastOverlay"
	_splash_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_splash_tint.color = Color(0.012, 0.022, 0.034, 0.0)
	_splash_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_splash_tint)

	print("PISHTAZ_LOADING_SCREEN_READY image=%s" % _selected_splash_path.get_file())
	print("PISHTAZ_SPLASH_LAYOUT_READY viewport=%s image=%s" % [
		str(get_viewport_rect().size),
		_selected_splash_path.get_file()
	])


func _extract_accent_color(texture: Texture2D) -> Color:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return DEFAULT_ACCENT_COLOR

	var best_color := DEFAULT_ACCENT_COLOR
	var best_score := -1.0
	var image_width := image.get_width()
	var image_height := image.get_height()

	# Sample a small grid rather than scanning the full-resolution image.
	for y_index in range(1, 8):
		for x_index in range(1, 8):
			var sample_x := clampi(roundi(float(image_width) * float(x_index) / 8.0), 0, image_width - 1)
			var sample_y := clampi(roundi(float(image_height) * float(y_index) / 8.0), 0, image_height - 1)
			var sample := image.get_pixel(sample_x, sample_y)
			if sample.a < 0.5:
				continue

			var saturation := sample.s
			var brightness := sample.v
			if saturation < 0.24 or brightness < 0.28:
				continue

			var score := saturation * 0.72 + minf(brightness, 0.92) * 0.28
			if score > best_score:
				best_score = score
				best_color = sample

	if best_score < 0.0:
		return DEFAULT_ACCENT_COLOR

	return best_color.lerp(Color.WHITE, 0.16)


func _build_loading_indicator() -> void:
	_loading_panel = PanelContainer.new()
	_loading_panel.name = "LoadingIndicator"
	_loading_panel.anchor_left = 1.0
	_loading_panel.anchor_top = 1.0
	_loading_panel.anchor_right = 1.0
	_loading_panel.anchor_bottom = 1.0
	_loading_panel.offset_left = -270.0
	_loading_panel.offset_top = -106.0
	_loading_panel.offset_right = -18.0
	_loading_panel.offset_bottom = -18.0
	_loading_panel.custom_minimum_size = Vector2(252.0, 88.0)
	_loading_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_loading_panel.scale = Vector2(0.96, 0.96)
	_loading_panel.pivot_offset = Vector2(126.0, 44.0)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.012, 0.022, 0.035, 0.76)
	panel_style.set_corner_radius_all(17)
	panel_style.set_border_width_all(1)
	panel_style.border_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.76)
	panel_style.content_margin_left = 14.0
	panel_style.content_margin_right = 14.0
	panel_style.content_margin_top = 10.0
	panel_style.content_margin_bottom = 10.0
	_loading_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_loading_panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	_loading_panel.add_child(content)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 11)
	content.add_child(top_row)

	_spinner = CircularSpinner.new()
	_spinner.accent_color = _accent_color
	top_row.add_child(_spinner)

	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	labels.add_theme_constant_override("separation", 3)
	top_row.add_child(labels)

	var title_label := Label.new()
	title_label.text = "PISHTAZ"
	title_label.add_theme_font_size_override("font_size", 14)
	title_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	labels.add_child(title_label)

	_loading_label = Label.new()
	_loading_label.text = "LOADING  00%"
	_loading_label.add_theme_font_size_override("font_size", 10)
	_loading_label.add_theme_color_override("font_color", _accent_color)
	labels.add_child(_loading_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.value = 0.0
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(0.0, 4.0)
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = Color(1.0, 1.0, 1.0, 0.15)
	track_style.set_corner_radius_all(3)
	_progress_bar.add_theme_stylebox_override("background", track_style)

	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = _accent_color
	fill_style.set_corner_radius_all(3)
	_progress_bar.add_theme_stylebox_override("fill", fill_style)
	content.add_child(_progress_bar)


func _start_intro_animation() -> void:
	if is_instance_valid(_splash_background):
		var intro := create_tween().set_parallel(true)
		intro.tween_property(_splash_background, "modulate:a", 1.0, 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		intro.tween_property(_splash_background, "scale", Vector2.ONE, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if is_instance_valid(_splash_tint):
			intro.tween_property(_splash_tint, "color:a", 0.075, 0.9)
		intro.finished.connect(_start_background_drift)

	if is_instance_valid(_loading_panel):
		var panel_intro := create_tween().set_parallel(true)
		panel_intro.tween_property(_loading_panel, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		panel_intro.tween_property(_loading_panel, "scale", Vector2.ONE, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _start_background_drift() -> void:
	if not is_instance_valid(_splash_background) or _transition_started:
		return
	var drift := create_tween()
	drift.set_loops()
	drift.tween_property(_splash_background, "scale", Vector2(1.035, 1.035), 12.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	drift.tween_property(_splash_background, "scale", Vector2.ONE, 12.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _on_viewport_size_changed() -> void:
	if is_instance_valid(_splash_background):
		_splash_background.pivot_offset = get_viewport_rect().size * 0.5
	if is_instance_valid(_loading_panel):
		var viewport_width := get_viewport_rect().size.x
		var panel_width := minf(252.0, maxf(190.0, viewport_width - 32.0))
		_loading_panel.offset_left = -panel_width - 18.0
		_loading_panel.offset_right = -18.0
		_loading_panel.pivot_offset = Vector2(panel_width * 0.5, 44.0)


func _transition_to_game(game_scene: PackedScene) -> void:
	if _transition_started:
		return
	_transition_started = true

	var transition_layer := CanvasLayer.new()
	transition_layer.name = "PishtazSceneTransition"
	transition_layer.layer = 100
	get_tree().root.add_child(transition_layer)

	var fade_cover := ColorRect.new()
	fade_cover.name = "FadeCover"
	fade_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_cover.color = Color(0.0, 0.0, 0.0, 0.0)
	fade_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transition_layer.add_child(fade_cover)

	var fade_to_black := transition_layer.create_tween()
	fade_to_black.tween_property(fade_cover, "color:a", 1.0, 0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fade_to_black.finished.connect(_complete_scene_transition.bind(game_scene, transition_layer, fade_cover))


func _complete_scene_transition(game_scene: PackedScene, transition_layer: CanvasLayer, fade_cover: ColorRect) -> void:
	var change_error := get_tree().change_scene_to_packed(game_scene)
	if change_error != OK:
		var recover_tween := transition_layer.create_tween()
		recover_tween.tween_property(fade_cover, "color:a", 0.0, 0.45)
		recover_tween.finished.connect(transition_layer.queue_free)
		_fail_loading("Could not open the main game scene (error %d)." % change_error)
		return

	# The CanvasLayer is attached to the SceneTree root, so its reveal tween survives scene replacement.
	var reveal_game := transition_layer.create_tween()
	reveal_game.tween_interval(0.12)
	reveal_game.tween_property(fade_cover, "color:a", 0.0, 0.72).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	reveal_game.finished.connect(transition_layer.queue_free)
	print("PISHTAZ_TRANSITION_REVEAL_STARTED")


func _fail_loading(message: String) -> void:
	_load_requested = false
	push_error(message)
	if is_instance_valid(_spinner):
		_spinner.visible = false
	if is_instance_valid(_loading_label):
		_loading_label.text = "LOAD FAILED"
	if is_instance_valid(_progress_bar):
		_progress_bar.value = 0.0
