class_name BrandMark
extends Control
## Logotipo: coração com linha de batimento.

var color := Color("187b62")


func _init(mark_color: Color = Color("187b62"), mark_size := 43.0) -> void:
	color = mark_color
	custom_minimum_size = Vector2(mark_size, mark_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y) / 42.0
	var offset := (size - Vector2(42, 42) * s) / 2.0
	draw_colored_polygon(Drawings.brand_heart(s, offset), color)
	var pulse := PackedVector2Array([
		Vector2(11, 21), Vector2(17, 21), Vector2(20, 15), Vector2(24.2, 27), Vector2(27.3, 21), Vector2(32, 21),
	])
	for i in pulse.size():
		pulse[i] = pulse[i] * s + offset
	draw_polyline(pulse, Color.WHITE, 2.4 * s, true)
	for point in [pulse[0], pulse[pulse.size() - 1]]:
		draw_circle(point, 1.2 * s, Color.WHITE, true, -1.0, true)
