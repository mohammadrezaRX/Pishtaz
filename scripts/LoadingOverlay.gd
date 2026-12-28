extends CanvasLayer

const SPINNER_SIZE := 88.0
const RIGHT_MARGIN := 28.0
const BOTTOM_MARGIN := 28.0
const READY_HOLD_SECONDS := 2.0
const FADE_SECONDS := 0.62

var _spinner: Control
var _exit_started := false


class CircularSpinner extends Control:
	var _angle := 0.0
	var _accent := Color(0.35, 0.80, 1.0, 1.0)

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
		draw_arc(center, radius, _angle, _angle + TAU * 0.72, 72, _accent, 7.0, true)
		var dot_angle := _angle + TAU * 0.72
		var dot := center + Vector2(cos(dot_angle), sin(dot_angle)) * radius
		draw_circle(dot, 4.0, _accent)


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var viewport_overlay := Control.new()
	viewport_overlay.name = "SpinnerOverlay"
	viewport_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(viewport_overlay)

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
	viewport_overlay.add_child(spinner)
	_spinner = spinner

	var intro := create_tween().set_parallel(true)
	intro.tween_property(_spinner, "modulate:a", 1.0, 0.48).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	intro.tween_property(_spinner, "scale", Vector2.ONE, 0.58).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	print("PISHTAZ_LOADING_OVERLAY_ACTIVE")


func notify_gameplay_ready() -> void:
	if _exit_started:
		return
	_exit_started = true

	# Let the newly-created world render before starting the minimum visible hold.
	await get_tree().process_frame
	await get_tree().process_frame
	print("PISHTAZ_GAMEPLAY_READY")
	await get_tree().create_timer(READY_HOLD_SECONDS).timeout
	if not is_instance_valid(_spinner):
		return

	var outro := create_tween()
	outro.tween_property(_spinner, "modulate:a", 0.0, FADE_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	outro.parallel().tween_property(_spinner, "scale", Vector2(0.88, 0.88), FADE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	outro.finished.connect(_on_fade_out_finished)


func _on_fade_out_finished() -> void:
	print("PISHTAZ_LOADING_OVERLAY_FADE_OUT")
	queue_free()
