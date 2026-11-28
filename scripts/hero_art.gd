class_name HeroArt
extends Control
## Ilustração animada do topo (sol, órbita, coração, brilhos e pétalas).

var accent := Color("187b62")
var coral := Color("e46b58")
var compact := 0   # 0 = largo, 1 = médio (≤760px), 2 = estreito (≤560px)
var _time := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(300, 275)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false


func configure(accent_color: Color, coral_color: Color, compact_level: int) -> void:
	accent = accent_color
	coral = coral_color
	compact = compact_level
	custom_minimum_size = Vector2(230 if compact == 1 else 300, 210 if compact == 2 else 275)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


static func _float_gentle(t: float, period: float) -> float:
	# translateY(0) → translateY(-8px) → translateY(0), ease-in-out.
	return -8.0 * (0.5 - 0.5 * cos(TAU * t / period))


func _gradient_circle(center: Vector2, radius: float, from: Color, to: Color, angle_deg: float) -> void:
	var points := Drawings.ellipse(center, Vector2(radius, radius), 0.0, 64)
	var colors := PackedColorArray()
	var direction := Vector2.UP.rotated(deg_to_rad(angle_deg))
	for p in points:
		var t := ((p - center).dot(direction) / radius + 1.0) / 2.0
		colors.append(from.lerp(to, t))
	draw_polygon(points, colors)


func _soft_ellipse(center: Vector2, radii: Vector2, color: Color, blur: float) -> void:
	var layers := 6
	for i in layers:
		var grow := blur * (1.0 - float(i) / layers)
		var c := Color(color, color.a / layers * 1.6)
		draw_colored_polygon(Drawings.ellipse(center, radii + Vector2(grow, grow)), c)


func _draw() -> void:
	var sun_size: float = [230.0, 190.0, 170.0][compact]
	var orbit_size: float = [164.0, 138.0, 124.0][compact]
	var heart_size: float = [105.0, 89.0, 80.0][compact]
	var heart_font: int = [94, 80, 72][compact]
	var ground_width: float = [260.0, 215.0, 200.0][compact]
	var center := size / 2.0
	var w := size.x
	var h := size.y

	# Chão (sombra difusa).
	var ground_bottom := 8.0 if compact == 2 else 23.0
	_soft_ellipse(Vector2(center.x, h - ground_bottom - 15), Vector2(ground_width / 2.0, 15), Color(0.21, 0.32, 0.24, 0.08), 7)

	# Pétalas.
	var petal_one := Vector2(w * (1.0 - (0.24 if compact == 2 else 0.17)) - 18, h - (32.0 if compact == 2 else 56.0) - 8)
	draw_colored_polygon(_petal(petal_one, Vector2(36, 16), deg_to_rad(-24)), Color("8eaf83"))
	var petal_two := Vector2(w * (0.22 if compact == 2 else 0.12) + 13, (22.0 if compact == 2 else 55.0) + 8)
	draw_colored_polygon(_petal(petal_two, Vector2(26, 16), deg_to_rad(42)), Color("e9a47f"))

	# Sol.
	var sun_center := center + Vector2(0, _float_gentle(_time, 6.0))
	_gradient_circle(sun_center, sun_size / 2.0, Color("fdebc9"), Color("f8d49e"), 145)

	# Órbita com sombra.
	var orbit_center := center + Vector2(0, _float_gentle(_time + 2.5, 5.0))
	for i in 6:
		draw_circle(orbit_center + Vector2(0, 24), orbit_size / 2.0 + 18 - i * 3, Color(0.38, 0.28, 0.17, 0.02), true, -1, true)
	_gradient_circle(orbit_center, orbit_size / 2.0, Color("fffdfa"), Color("f5ebe0"), 150)
	draw_arc(orbit_center, orbit_size / 2.0, 0, TAU, 64, Color(1, 1, 1, 0.84), 1.0, true)

	# Coração.
	var heart_radius: float = heart_size / 2.0
	draw_circle(orbit_center + Vector2(0, 13), heart_radius + 4, Color(0.51, 0.2, 0.2, 0.08), true, -1, true)
	_gradient_circle(orbit_center, heart_radius, Color("e98672"), Color("d95f59"), 145)
	var font := UiKit.symbol_font(400)
	var glyph_size := font.get_string_size("♡", HORIZONTAL_ALIGNMENT_LEFT, -1, heart_font)
	var ascent := font.get_ascent(heart_font)
	var descent := font.get_descent(heart_font)
	var baseline: float = orbit_center.y + (ascent - descent) / 2.0 - heart_font * 0.04
	draw_string(font, Vector2(orbit_center.x - glyph_size.x / 2.0, baseline), "♡", HORIZONTAL_ALIGNMENT_LEFT, -1, heart_font, Color("fff3e9"))

	# Ponto verde na borda da órbita.
	var orbit_rotation := deg_to_rad(-8.0 + 4.0 * (0.5 - 0.5 * cos(TAU * (_time + 2.5) / 5.0)))
	var dot_offset := Vector2(orbit_size / 2.0 - 21, -(orbit_size / 2.0 - 22)).rotated(orbit_rotation)
	draw_circle(orbit_center + dot_offset, 8, Color.WHITE, true, -1, true)
	draw_circle(orbit_center + dot_offset, 4, Color("77aa7c"), true, -1, true)

	# Brilhos.
	var sparkle_t := 0.5 - 0.5 * cos(TAU * _time / 4.0)
	var sparkle_one_pos := Vector2(w * (1.0 - (0.19 if compact == 2 else (0.08 if compact == 1 else 0.14))) - 12, (0.0 if compact == 2 else 27.0) + 20)
	_draw_sparkle("✳", sparkle_one_pos, 31, accent, sparkle_t)
	var sparkle_t2 := 0.5 - 0.5 * cos(TAU * (_time - 1.0) / 4.0)
	var sparkle_two_pos := Vector2(w * (0.19 if compact == 2 else 0.13) + 9, h - (30.0 if compact == 2 else 44.0) - 14)
	_draw_sparkle("✦", sparkle_two_pos, 23, coral, sparkle_t2)


func _draw_sparkle(glyph: String, position: Vector2, font_size: int, color: Color, t: float) -> void:
	var font := UiKit.symbol_font(700)
	var scale := lerpf(0.92, 1.08, t)
	var angle := deg_to_rad(18.0 * t)
	var glyph_size := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_set_transform(position, angle, Vector2(scale, scale))
	draw_string(font, Vector2(-glyph_size.x / 2.0, font.get_ascent(font_size) / 2.0 - 2), glyph,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(color, lerpf(0.7, 1.0, t)))
	draw_set_transform(Vector2.ZERO)


## Folha com cantos opostos arredondados (border-radius: 100% 0 100% 0).
func _petal(center: Vector2, petal_size: Vector2, rotation: float) -> PackedVector2Array:
	var half := petal_size / 2.0
	var result := PackedVector2Array()
	var steps := 12
	# Arco superior esquerdo (centro no canto inferior direito) e arco inferior direito (centro no canto superior esquerdo).
	for i in range(steps):
		var a := PI + PI / 2.0 * i / steps
		var p := petal_size + Vector2(cos(a) * petal_size.x, sin(a) * petal_size.y)
		result.append(center + (p - half).rotated(rotation))
	for i in range(steps):
		var a := PI / 2.0 * i / steps
		var p := Vector2(cos(a) * petal_size.x, sin(a) * petal_size.y)
		result.append(center + (p - half).rotated(rotation))
	return result
