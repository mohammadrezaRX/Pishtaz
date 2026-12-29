extends CanvasLayer

const SPINNER_SIZE := 94.0
const RIGHT_MARGIN := 28.0
const BOTTOM_MARGIN := 28.0
const READY_HOLD_SECONDS := 5.0
const FADE_SECONDS := 0.78
const SPLASH_FALLBACK_PATH := "res://Assets/Splash/file_0000000024a8924696a8c1d9bb1b0c10.png"

var splash_image_path: String = SPLASH_FALLBACK_PATH
var initial_alpha: float = 1.0
var initial_scale: Vector2 = Vector2.ONE
var _composition: Control
var _exit_started := false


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
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var viewport_overlay := Control.new()
	viewport_overlay.name = "LoadingComposition"
	viewport_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport_overlay.modulate.a = clampf(initial_alpha, 0.0, 1.0)
	viewport_overlay.scale = initial_scale
	viewport_overlay.pivot_offset = get_viewport().get_visible_rect().size * 0.5
	add_child(viewport_overlay)
	_composition = viewport_overlay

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
	viewport_overlay.add_child(background)

	var tint := ColorRect.new()
	tint.name = "SplashTint"
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.color = Color(0.012, 0.022, 0.034, 0.10)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport_overlay.add_child(tint)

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
	viewport_overlay.add_child(spinner)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	print("PISHTAZ_LOADING_OVERLAY_ACTIVE")
	print("PISHTAZ_LOADING_OVERLAY_BACKGROUND_ACTIVE image=%s" % splash_image_path.get_file())


func _on_viewport_size_changed() -> void:
	if not is_instance_valid(_composition):
		return
	_composition.pivot_offset = get_viewport().get_visible_rect().size * 0.5


func notify_gameplay_ready() -> void:
	if _exit_started or not is_instance_valid(_composition):
		return
	_exit_started = true
	# Main scene sends this only after its full _ready() construction and first frames.
	await get_tree().process_frame
	await get_tree().process_frame
	print("PISHTAZ_GAMEPLAY_READY")
	await get_tree().create_timer(READY_HOLD_SECONDS).timeout
	if not is_instance_valid(_composition):
		return

	# One parent tween fades the background, tint, and spinner as a single unit.
	var outro := create_tween()
	outro.tween_property(_composition, "modulate:a", 0.0, FADE_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	outro.parallel().tween_property(_composition, "scale", initial_scale + Vector2(0.012, 0.012), FADE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	outro.finished.connect(_on_fade_out_finished)


func _on_fade_out_finished() -> void:
	print("PISHTAZ_LOADING_OVERLAY_FADE_OUT")
	queue_free()
