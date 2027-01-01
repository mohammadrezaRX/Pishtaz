extends Node
class_name PishtazGraphicsManager

enum QualityProfile {
	AUTO,
	PERFORMANCE,
	BALANCED,
	HIGH,
	ULTRA
}

const SETTINGS_PATH := "user://pishtaz_graphics.cfg"
const PROFILE_NAMES := [
	"Auto · adaptive",
	"Performance",
	"Balanced",
	"High quality",
	"Ultra quality"
]

const PROFILE_DATA := {
	QualityProfile.PERFORMANCE: {
		"render_scale": 0.78,
		"msaa": 1,
		"anisotropy": 1,
		"shadow_distance": 48.0,
		"glow": false,
		"glow_intensity": 0.0
	},
	QualityProfile.BALANCED: {
		"render_scale": 0.86,
		"msaa": 1,
		"anisotropy": 2,
		"shadow_distance": 64.0,
		"glow": true,
		"glow_intensity": 0.35
	},
	QualityProfile.HIGH: {
		"render_scale": 0.96,
		"msaa": 1,
		"anisotropy": 4,
		"shadow_distance": 84.0,
		"glow": true,
		"glow_intensity": 0.52
	},
	QualityProfile.ULTRA: {
		"render_scale": 1.0,
		"msaa": 2,
		"anisotropy": 8,
		"shadow_distance": 104.0,
		"glow": true,
		"glow_intensity": 0.66
	}
}

var _viewport: Viewport
var _environment: Environment
var _sun: DirectionalLight3D
var _mobile := false
var _quality_index := QualityProfile.AUTO
var _render_scale := 1.0
var _shadow_distance := 84.0
var _average_fps := 0.0
var _average_cpu_ms := 0.0
var _average_frame_ms := 0.0
var _p95_frame_ms := 0.0
var _worst_frame_ms := 0.0
var _frame_time_samples := PackedFloat32Array()
var _window_seconds := 0.0
var _window_frames := 0
var _cpu_time_sum := 0.0
var _slow_windows := 0
var _stable_windows := 0
var _warmup_remaining := 7.0
var _adaptive_status := "warming up"


func configure(
	target_viewport: Viewport,
	target_environment: Environment,
	target_sun: DirectionalLight3D,
	mobile_target: bool
) -> void:
	_viewport = target_viewport
	_environment = target_environment
	_sun = target_sun
	_mobile = mobile_target
	var settings := ConfigFile.new()
	if settings.load(SETTINGS_PATH) == OK:
		_quality_index = clampi(
			int(settings.get_value("graphics", "quality_profile", QualityProfile.AUTO)),
			QualityProfile.AUTO,
			QualityProfile.ULTRA
		)
	_apply_profile()


func get_profile_names() -> PackedStringArray:
	return PackedStringArray(PROFILE_NAMES)


func get_profile_index() -> int:
	return _quality_index


func set_quality_profile(profile_index: int) -> void:
	_quality_index = clampi(profile_index, QualityProfile.AUTO, QualityProfile.ULTRA)
	_slow_windows = 0
	_stable_windows = 0
	_adaptive_status = "adaptive" if _quality_index == QualityProfile.AUTO else "manual"
	_apply_profile()
	var settings := ConfigFile.new()
	settings.set_value("graphics", "quality_profile", _quality_index)
	var error := settings.save(SETTINGS_PATH)
	if error != OK:
		push_warning("PISHTAZ_GRAPHICS_SETTINGS_SAVE_FAILED code=%d" % error)
	print("PISHTAZ_GRAPHICS_PROFILE_CHANGED profile=%s" % PROFILE_NAMES[_quality_index])


func apply_mobile_runtime_profile(force_mobile: bool = false) -> void:
	if not _mobile and not force_mobile:
		return
	_mobile = true
	_apply_profile()


func _process(delta: float) -> void:
	if not _mobile or _quality_index != QualityProfile.AUTO or delta <= 0.0:
		return
	if _warmup_remaining > 0.0:
		_warmup_remaining = maxf(0.0, _warmup_remaining - delta)
		return
	_window_seconds += delta
	_window_frames += 1
	_frame_time_samples.append(delta * 1000.0)
	_cpu_time_sum += (
		Performance.get_monitor(Performance.TIME_PROCESS)
		+ Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	)
	if _window_seconds < 2.0:
		return
	_average_fps = float(_window_frames) / maxf(_window_seconds, 0.001)
	_average_frame_ms = 1000.0 / maxf(_average_fps, 0.001)
	_average_cpu_ms = _cpu_time_sum * 1000.0 / maxf(float(_window_frames), 1.0)
	if not _frame_time_samples.is_empty():
		var sorted_frame_times: PackedFloat32Array = _frame_time_samples.duplicate()
		sorted_frame_times.sort()
		var p95_index := clampi(
			ceili(float(sorted_frame_times.size() - 1) * 0.95),
			0,
			sorted_frame_times.size() - 1
		)
		_p95_frame_ms = sorted_frame_times[p95_index]
		_worst_frame_ms = sorted_frame_times[sorted_frame_times.size() - 1]
	_evaluate_adaptive_quality()
	_window_seconds = 0.0
	_window_frames = 0
	_cpu_time_sum = 0.0
	_frame_time_samples.clear()


func _evaluate_adaptive_quality() -> void:
	# Resolution is adjusted only when the main-thread workload is not already
	# consuming the frame budget. This avoids blurring the whole image to hide
	# a CPU/physics bottleneck that lower resolution cannot solve.
	var target_frame_ms := 1000.0 / maxf(float(Engine.max_fps), 60.0)
	var cpu_headroom_limit := target_frame_ms * 0.70
	var likely_gpu_limited := (
		_average_fps < float(Engine.max_fps) * 0.95
		and _p95_frame_ms > target_frame_ms * 1.12
		and _average_cpu_ms < cpu_headroom_limit
	)
	var comfortably_running := (
		_average_fps >= float(Engine.max_fps) * 0.98
		and _p95_frame_ms < target_frame_ms * 0.92
		and _average_cpu_ms < cpu_headroom_limit
	)
	if likely_gpu_limited:
		_slow_windows += 1
		_stable_windows = 0
	elif comfortably_running:
		_stable_windows += 1
		_slow_windows = 0
	else:
		_slow_windows = 0
		_stable_windows = 0
		_adaptive_status = "CPU-bound or mixed; resolution held"
		return

	if _slow_windows >= 2:
		var previous_scale := _render_scale
		if _render_scale > 0.76:
			_render_scale = maxf(0.76, _render_scale - 0.04)
			_viewport.scaling_3d_scale = _render_scale
			_adaptive_status = "GPU pressure; render scale reduced"
		elif _shadow_distance > 52.0:
			_shadow_distance = maxf(52.0, _shadow_distance - 8.0)
			_sun.directional_shadow_max_distance = _shadow_distance
			_adaptive_status = "GPU pressure; shadow distance reduced"
		if not is_equal_approx(previous_scale, _render_scale) or _shadow_distance > 52.0:
			print("PISHTAZ_ADAPTIVE_QUALITY fps=%.1f p95_ms=%.2f cpu_ms=%.2f scale=%.2f shadows=%.0fm" % [
				_average_fps, _p95_frame_ms, _average_cpu_ms, _render_scale, _shadow_distance
			])
		_slow_windows = 0
	elif _stable_windows >= 3:
		var previous_scale := _render_scale
		if _shadow_distance < float(PROFILE_DATA[QualityProfile.HIGH]["shadow_distance"]):
			_shadow_distance = minf(
				float(PROFILE_DATA[QualityProfile.HIGH]["shadow_distance"]),
				_shadow_distance + 8.0
			)
			_sun.directional_shadow_max_distance = _shadow_distance
		elif _render_scale < float(PROFILE_DATA[QualityProfile.HIGH]["render_scale"]):
			_render_scale = minf(
				float(PROFILE_DATA[QualityProfile.HIGH]["render_scale"]),
				_render_scale + 0.02
			)
			_viewport.scaling_3d_scale = _render_scale
		if not is_equal_approx(previous_scale, _render_scale):
			print("PISHTAZ_ADAPTIVE_QUALITY_RECOVER fps=%.1f p95_ms=%.2f scale=%.2f shadows=%.0fm" % [
				_average_fps, _p95_frame_ms, _render_scale, _shadow_distance
			])
		_stable_windows = 0
		_adaptive_status = "headroom; quality recovering"


func _apply_profile() -> void:
	if _viewport == null or _environment == null or _sun == null:
		return
	var selected_profile := (
		QualityProfile.HIGH
		if _quality_index == QualityProfile.AUTO
		else _quality_index
	)
	var data: Dictionary = PROFILE_DATA[selected_profile]
	_render_scale = float(data["render_scale"])
	_shadow_distance = float(data["shadow_distance"])
	if _mobile:
		_viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		_viewport.scaling_3d_scale = _render_scale
		_viewport.msaa_3d = Viewport.MSAA_4X if int(data["msaa"]) >= 2 else Viewport.MSAA_2X
		_viewport.anisotropic_filtering_level = int(data["anisotropy"])
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = _shadow_distance
		_environment.glow_enabled = bool(data["glow"])
		_environment.glow_intensity = float(data["glow_intensity"])
		_environment.glow_strength = 0.82
		_environment.glow_bloom = 0.025
		_environment.glow_hdr_threshold = 0.92
	_adaptive_status = "adaptive" if _quality_index == QualityProfile.AUTO else "manual"


func get_debug_summary() -> String:
	return "Graphics: %s | scale %.2f | shadows %.0fm\nFPS avg %.1f | frame avg %.2f ms | p95 %.2f ms | max %.2f ms | CPU %.1f ms | %s" % [
		PROFILE_NAMES[_quality_index],
		_render_scale,
		_shadow_distance,
		_average_fps,
		_average_frame_ms,
		_p95_frame_ms,
		_worst_frame_ms,
		_average_cpu_ms,
		_adaptive_status
	]


func get_render_scale() -> float:
	return _render_scale


func get_shadow_distance() -> float:
	return _shadow_distance
