class_name Drawings
extends RefCounted
## Utilitários de desenho vetorial (curvas de Bézier, elipses).


static func cubic(p0: Vector2, c1: Vector2, c2: Vector2, p1: Vector2, steps := 16) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(1, steps + 1):
		var t := float(i) / steps
		points.append(p0.bezier_interpolate(c1, c2, p1, t))
	return points


static func ellipse(center: Vector2, radii: Vector2, rotation := 0.0, segments := 48) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y).rotated(rotation))
	return points


## Coração da marca (SVG 42×42 do original): "M21 36S5 26.4 5 15.6C5 6 17 4 21 12c4-8 16-6 16 3.6C37 26.4 21 36 21 36Z".
static func brand_heart(scale: float, offset: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(21, 36)])
	pts.append_array(cubic(Vector2(21, 36), Vector2(21, 36), Vector2(5, 26.4), Vector2(5, 15.6)))
	pts.append_array(cubic(Vector2(5, 15.6), Vector2(5, 6), Vector2(17, 4), Vector2(21, 12)))
	pts.append_array(cubic(Vector2(21, 12), Vector2(25, 4), Vector2(37, 6), Vector2(37, 15.6)))
	pts.append_array(cubic(Vector2(37, 15.6), Vector2(37, 26.4), Vector2(21, 36), Vector2(21, 36)))
	pts.remove_at(pts.size() - 1)
	for i in pts.size():
		pts[i] = pts[i] * scale + offset
	return pts
