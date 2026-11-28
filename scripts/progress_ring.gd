class_name ProgressRing
extends Control
## Anel de progresso ao lado de "UMA PERGUNTA DE CADA VEZ".

var track_color := Color.GRAY
var value_color := Color.GREEN
var progress := 0.0:
	set(value):
		progress = value
		queue_redraw()
var _shown_progress := 0.0
var _label: Label


func _init() -> void:
	custom_minimum_size = Vector2(48, 48)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_label)


func setup(text: String, font: Font, font_size: int, start_progress: float, target_progress: float) -> void:
	_label.text = text
	_label.add_theme_font_override("font", font)
	_label.add_theme_font_size_override("font_size", font_size)
	_label.add_theme_color_override("font_color", value_color)
	_shown_progress = start_progress
	progress = target_progress
	if not is_equal_approx(start_progress, target_progress):
		var tween := create_tween()
		tween.tween_method(func(v: float): _shown_progress = v; queue_redraw(), start_progress, target_progress, 0.5) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	var scale := minf(size.x, size.y) / 44.0
	var center := size / 2.0
	var radius := 18.0 * scale
	var width := 3.2 * scale
	draw_arc(center, radius, 0, TAU, 64, track_color, width, true)
	if _shown_progress > 0.001:
		var start := -PI / 2.0
		draw_arc(center, radius, start, start + TAU * clampf(_shown_progress, 0, 1), 64, value_color, width, true)
		draw_circle(center + Vector2(cos(start), sin(start)) * radius, width / 2.0, value_color, true, -1.0, true)
		var end := start + TAU * clampf(_shown_progress, 0, 1)
		draw_circle(center + Vector2(cos(end), sin(end)) * radius, width / 2.0, value_color, true, -1.0, true)
