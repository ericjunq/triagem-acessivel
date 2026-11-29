class_name Sensory
extends RefCounted
## Painel sensorial ("Cantinho dos sentidos"): atividades curtas para a criança brincar
## enquanto espera o atendimento, e a festinha de estrelas quando ela responde uma pergunta.
## Os sons são gerados aqui mesmo (senoides com envelope), sem arquivos de áudio.

static var sound_on := true
static var _tones := {}
static var _pool: Array[AudioStreamPlayer] = []
static var _next_player := 0

const PENTATONIC: Array[float] = [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 587.33, 659.25]


## Cria os tocadores de som (vários ao mesmo tempo, para as notas se sobreporem).
static func setup_audio(parent: Node) -> void:
	_pool.clear()
	for i in 8:
		var player := AudioStreamPlayer.new()
		player.volume_db = -6.0
		parent.add_child(player)
		_pool.append(player)


static func play(frequency: float, kind := "bell", volume_db := -6.0) -> void:
	if not sound_on or _pool.is_empty():
		return
	var player := _pool[_next_player]
	_next_player = (_next_player + 1) % _pool.size()
	if not is_instance_valid(player):
		return
	player.stream = tone(frequency, kind)
	player.volume_db = volume_db
	player.play()


## Gera (uma vez) um som curto. "bell" = sininho, "pop" = bolha estourando, "soft" = som calmo.
static func tone(frequency: float, kind := "bell") -> AudioStreamWAV:
	var key := "%s:%d" % [kind, int(frequency)]
	if _tones.has(key):
		return _tones[key]
	var rate := 22050
	var duration: float = {"bell": 0.9, "pop": 0.16, "soft": 1.6}.get(kind, 0.8)
	var count := int(rate * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i in count:
		var t := float(i) / rate
		var sample := 0.0
		match kind:
			"pop":
				var f := frequency * (1.0 + 1.6 * t / duration)
				phase += TAU * f / rate
				sample = sin(phase) * exp(-t * 26.0) * minf(1.0, t * 900.0)
			"soft":
				phase += TAU * frequency / rate
				var envelope := sin(PI * t / duration)
				sample = (sin(phase) + 0.25 * sin(phase * 2.0)) * envelope * 0.7
			_:
				phase += TAU * frequency / rate
				var envelope := exp(-t * 4.5) * minf(1.0, t * 400.0)
				sample = (sin(phase) + 0.4 * sin(phase * 2.0) * exp(-t * 8.0) + 0.12 * sin(phase * 3.0)) * envelope
		data.encode_s16(i * 2, int(clampf(sample * 0.32, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	_tones[key] = wav
	return wav


## Cores das atividades; no Alto contraste, amarelo e branco sobre preto.
static func colors_for(pal: Dictionary, hc: bool) -> Array[Color]:
	if hc:
		return [Color("ffe600"), Color.WHITE, Color("ffe600"), Color.WHITE, Color("ffe600"), Color.WHITE, Color("ffe600"), Color.WHITE]
	return [Color("ff6b6b"), Color("ff9f43"), Color("feca57"), Color("1dd1a1"), Color("48dbfb"), Color("54a0ff"), Color("9b7bff"), Color("f368e0")]


static func star_points(center: Vector2, outer: float, inner: float, rotation := 0.0) -> PackedVector2Array:
	var points := PackedVector2Array()
	for k in 10:
		var radius := outer if k % 2 == 0 else inner
		points.append(center + Vector2.from_angle(rotation - PI / 2.0 + k * PI / 5.0) * radius)
	return points


## Toque ou clique "de verdade": ignora o clique que o Godot simula a partir de um toque.
static func is_press(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return event.pressed and event.index == 0
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION
	return false


static func is_release(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return not event.pressed and event.index == 0
	if event is InputEventMouseButton:
		return not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION
	return false


static func is_drag(event: InputEvent) -> bool:
	if event is InputEventScreenDrag:
		return event.index == 0
	if event is InputEventMouseMotion:
		return (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and event.device != InputEvent.DEVICE_ID_EMULATION
	return false


# ---------------------------------------------------------------------------
# Base das atividades
# ---------------------------------------------------------------------------

class Activity extends Control:
	var ink := Color("332957")
	var muted := Color("5e557c")
	var accent := Color("734bd1")
	var card := Color.WHITE
	var palette: Array[Color] = []
	var hc := false
	var text_px := 14

	func _init() -> void:
		custom_minimum_size = Vector2(0, 230)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_ALL
		clip_contents = true

	func configure(pal: Dictionary, high_contrast: bool, font_px: int) -> void:
		ink = pal.ink
		muted = pal.muted
		accent = pal.accent
		card = pal.card
		hc = high_contrast
		text_px = font_px
		palette = Sensory.colors_for(pal, high_contrast)
		queue_redraw()

	func _draw_center_text(text: String, at: Vector2, color: Color, px := -1, weight := 750) -> void:
		var font := UiKit.font(weight)
		var size_px := px if px > 0 else text_px
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		draw_string(font, Vector2(at.x - width / 2.0, at.y + font.get_ascent(size_px) * 0.35), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

	func _draw_corner_text(text: String) -> void:
		var font := UiKit.font(750)
		draw_string(font, Vector2(12, 10 + font.get_ascent(text_px)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, muted)

	func _draw_focus() -> void:
		if has_focus():
			var ring := StyleBoxFlat.new()
			ring.draw_center = false
			ring.border_color = accent
			ring.set_border_width_all(3)
			ring.set_corner_radius_all(14)
			draw_style_box(ring, Rect2(Vector2.ZERO, size).grow(-2))

	func _notification(what: int) -> void:
		if what == NOTIFICATION_FOCUS_ENTER or what == NOTIFICATION_FOCUS_EXIT:
			queue_redraw()


# ---------------------------------------------------------------------------
# Bolhas: toque para estourar; toque no vazio para soprar uma bolha nova.
# ---------------------------------------------------------------------------

class Bubbles extends Activity:
	var _bubbles: Array[Dictionary] = []
	var _pops: Array[Dictionary] = []
	var _spawn := 0.0
	var popped := 0

	func _init() -> void:
		super()
		accessibility_name = "Bolhas. Toque nas bolhas para estourar. Com o teclado, Enter estoura uma bolha."

	func _spawn_bubble(at := Vector2(-1, -1)) -> void:
		if size.x < 40:
			return
		var radius := randf_range(18.0, 38.0)
		var x := at.x if at.x >= 0 else randf_range(radius + 6, size.x - radius - 6)
		var y := at.y if at.y >= 0 else size.y + radius
		_bubbles.append({
			"x": x, "y": y, "r": radius, "phase": randf() * TAU,
			"speed": randf_range(32.0, 58.0), "color": palette[randi() % palette.size()] if not palette.is_empty() else accent,
		})

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_spawn -= delta
		if _spawn <= 0.0 and _bubbles.size() < 11:
			_spawn_bubble()
			_spawn = randf_range(0.55, 1.15)
		for bubble in _bubbles:
			bubble.y -= bubble.speed * delta
			bubble.phase += delta
		_bubbles = _bubbles.filter(func(b): return b.y > -b.r - 4)
		for pop in _pops:
			pop.t += delta
		_pops = _pops.filter(func(p): return p.t < 0.5)
		queue_redraw()

	func _bubble_center(bubble: Dictionary) -> Vector2:
		return Vector2(bubble.x + sin(bubble.phase * 1.7) * 9.0, bubble.y)

	func _pop(index: int) -> void:
		var bubble: Dictionary = _bubbles[index]
		_pops.append({"pos": _bubble_center(bubble), "r": bubble.r, "color": bubble.color, "t": 0.0})
		_bubbles.remove_at(index)
		popped += 1
		Sensory.play(1100.0 - bubble.r * 14.0, "pop", -4.0)
		accessibility_name = "Bolhas. %d estouradas." % popped

	func _gui_input(event: InputEvent) -> void:
		if Sensory.is_press(event):
			grab_focus()
			var position: Vector2 = event.position
			for index in range(_bubbles.size() - 1, -1, -1):
				if _bubble_center(_bubbles[index]).distance_to(position) <= _bubbles[index].r + 8.0:
					_pop(index)
					accept_event()
					return
			_spawn_bubble(position)
			Sensory.play(PENTATONIC[randi() % 4], "soft", -14.0)
			accept_event()
		elif event.is_action_pressed("ui_accept") and not _bubbles.is_empty():
			var lowest := 0
			for index in _bubbles.size():
				if _bubbles[index].y > _bubbles[lowest].y:
					lowest = index
			_pop(lowest)
			accept_event()

	func _draw() -> void:
		for bubble in _bubbles:
			var center := _bubble_center(bubble)
			var radius: float = bubble.r
			var color: Color = bubble.color
			draw_circle(center, radius, Color(color, 0.22 if not hc else 0.0), true, -1, true)
			draw_arc(center, radius, 0, TAU, 48, Color(color, 0.95), 3.0, true)
			draw_circle(center + Vector2(-radius * 0.38, -radius * 0.38), radius * 0.2, Color(1, 1, 1, 0.8), true, -1, true)
			draw_circle(center + Vector2(-radius * 0.12, -radius * 0.55), radius * 0.08, Color(1, 1, 1, 0.7), true, -1, true)
		for pop in _pops:
			var t: float = pop.t / 0.5
			for k in 9:
				var direction := Vector2.from_angle(k * TAU / 9.0)
				var droplet: Vector2 = pop.pos + direction * pop.r * (0.8 + t * 1.4)
				draw_circle(droplet, 5.0 * (1.0 - t), Color(pop.color, 1.0 - t), true, -1, true)
		_draw_corner_text("Estouradas: %d" % popped)
		_draw_focus()


# ---------------------------------------------------------------------------
# Teclado de cores: oito barras, de Dó a Dó. Toque ou arraste o dedo por cima.
# ---------------------------------------------------------------------------

class Xylophone extends Activity:
	const NOTES: Array[float] = [261.63, 293.66, 329.63, 349.23, 392.0, 440.0, 493.88, 523.25]
	const NAMES: Array[String] = ["Dó", "Ré", "Mi", "Fá", "Sol", "Lá", "Si", "Dó"]
	var _glow: Array[float] = [0, 0, 0, 0, 0, 0, 0, 0]
	var _last := -1

	func _init() -> void:
		super()
		accessibility_name = "Teclado de cores. Toque nas barras ou use as teclas de 1 a 8 para tocar notas."

	func _bar_rect(index: int) -> Rect2:
		var gap := 7.0
		var width := (size.x - 24.0 - gap * 7.0) / 8.0
		var full := size.y - 56.0
		var height := full * (1.0 - index * 0.05)
		var x := 12.0 + index * (width + gap)
		var y := 34.0 + (full - height) / 2.0
		return Rect2(x, y, width, height)

	func _bar_at(position: Vector2) -> int:
		for index in 8:
			var rect := _bar_rect(index)
			if position.x >= rect.position.x - 3.5 and position.x <= rect.end.x + 3.5:
				return index
		return -1

	func strike(index: int) -> void:
		if index < 0 or index > 7:
			return
		_glow[index] = 1.0
		Sensory.play(NOTES[index], "bell", -5.0)

	func _process(delta: float) -> void:
		var active := false
		for index in 8:
			if _glow[index] > 0.0:
				_glow[index] = maxf(0.0, _glow[index] - delta * 2.4)
				active = true
		if active:
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if Sensory.is_press(event):
			grab_focus()
			_last = _bar_at(event.position)
			strike(_last)
			accept_event()
		elif Sensory.is_drag(event):
			var index := _bar_at(event.position)
			if index != _last:
				_last = index
				strike(index)
			accept_event()
		elif Sensory.is_release(event):
			_last = -1
		elif event is InputEventKey and event.pressed and not event.echo:
			var key: int = event.keycode
			if key >= KEY_1 and key <= KEY_8:
				strike(key - KEY_1)
				accept_event()
			elif key >= KEY_KP_1 and key <= KEY_KP_8:
				strike(key - KEY_KP_1)
				accept_event()

	func _draw() -> void:
		_draw_corner_text("Toque ou arraste")
		for index in 8:
			var rect := _bar_rect(index)
			var glow := _glow[index]
			rect = rect.grow(glow * 4.0)
			rect.position.y += glow * 3.0
			var color: Color = palette[index] if index < palette.size() else accent
			var style := StyleBoxFlat.new()
			style.bg_color = color.lightened(glow * 0.35)
			style.set_corner_radius_all(int(minf(14.0, rect.size.x / 2.0)))
			style.corner_detail = 8
			style.anti_aliasing = true
			if hc:
				style.bg_color = Color.BLACK if glow < 0.1 else color
				style.border_color = color
				style.set_border_width_all(3)
			style.shadow_color = Color(color, 0.35 + glow * 0.4)
			style.shadow_size = int(4 + glow * 14)
			draw_style_box(style, rect)
			# Pinos que "seguram" a barra.
			var pin := Color(1, 1, 1, 0.75) if not hc else color
			draw_circle(Vector2(rect.get_center().x, rect.position.y + 12), 3.5, pin, true, -1, true)
			draw_circle(Vector2(rect.get_center().x, rect.end.y - 12), 3.5, pin, true, -1, true)
			var label_color := Color.WHITE if not hc else (Color.BLACK if glow >= 0.1 else color)
			_draw_center_text(NAMES[index], Vector2(rect.get_center().x, rect.end.y - 30), label_color, maxi(10, text_px - 2), 800)
		_draw_focus()


# ---------------------------------------------------------------------------
# Respire comigo: o círculo cresce (inspire), para (segure) e diminui (solte).
# ---------------------------------------------------------------------------

class Breathing extends Activity:
	const PHASES := [["Inspire…", 4.0], ["Segure", 1.5], ["Solte devagar…", 4.5]]
	var running := false
	var breaths := 0
	var _t := 0.0
	var _phase := 0
	var _idle := 0.0

	func _init() -> void:
		super()
		accessibility_name = "Respire comigo. Toque ou aperte Enter para começar ou parar."

	func toggle() -> void:
		running = not running
		_t = 0.0
		_phase = 0
		if running:
			Sensory.play(196.0, "soft", -8.0)
		accessibility_name = "Respire comigo. %s" % ("Inspire." if running else "Parado. Toque para começar.")
		queue_redraw()

	func _process(delta: float) -> void:
		_idle += delta
		if running:
			_t += delta
			var length: float = PHASES[_phase][1]
			if _t >= length:
				_t -= length
				_phase = (_phase + 1) % PHASES.size()
				if _phase == 0:
					breaths += 1
				Sensory.play([196.0, 246.94, 164.81][_phase], "soft", -10.0)
				accessibility_name = "Respire comigo. %s" % PHASES[_phase][0]
		if is_visible_in_tree():
			queue_redraw()

	## 0 = vazio, 1 = cheio.
	func _fullness() -> float:
		if not running:
			return 0.35 + 0.05 * sin(_idle * 2.0)
		var t: float = _t / PHASES[_phase][1]
		match _phase:
			0: return 0.5 - 0.5 * cos(PI * t)
			1: return 1.0
			_: return 0.5 + 0.5 * cos(PI * t)

	func _gui_input(event: InputEvent) -> void:
		if Sensory.is_press(event):
			grab_focus()
			toggle()
			accept_event()
		elif event.is_action_pressed("ui_accept"):
			toggle()
			accept_event()

	func _draw() -> void:
		var center := Vector2(size.x / 2.0, size.y / 2.0 + 8)
		var max_radius := minf(size.x, size.y - 40) / 2.0 - 6
		var radius := lerpf(max_radius * 0.38, max_radius, _fullness())
		var color := accent if not hc else Color("ffe600")
		for ring in 4:
			draw_circle(center, radius + ring * 9.0, Color(color, 0.12 - ring * 0.025), true, -1, true)
		draw_circle(center, radius, Color(color, 0.3 if not hc else 0.0), true, -1, true)
		draw_arc(center, radius, 0, TAU, 64, color, 3.0, true)
		var text: String = PHASES[_phase][0] if running else "Toque para começar"
		_draw_center_text(text, center, ink if not hc else Color.WHITE, text_px + 3, 820)
		_draw_corner_text("Respirações: %d" % breaths)
		_draw_focus()


# ---------------------------------------------------------------------------
# Pintura mágica: o dedo deixa um rastro colorido que some sozinho.
# ---------------------------------------------------------------------------

class MagicPaint extends Activity:
	const LIFE := 3.2
	var _points: Array[Dictionary] = []
	var _sparks: Array[Dictionary] = []
	var _stroke := 0
	var _hue := 0.0
	var _drawing := false
	var _last_note := 0.0

	func _init() -> void:
		super()
		accessibility_name = "Pintura mágica. Arraste o dedo ou o mouse para pintar; a tinta some sozinha."

	func _add_point(position: Vector2) -> void:
		_hue = fmod(_hue + 0.012, 1.0)
		_points.append({"pos": position, "age": 0.0, "stroke": _stroke, "hue": _hue})
		if _points.size() > 900:
			_points.pop_front()

	func _sparkle(position: Vector2) -> void:
		for k in 8:
			_sparks.append({"pos": position, "vel": Vector2.from_angle(randf() * TAU) * randf_range(40, 130), "t": 0.0, "hue": randf()})

	func _process(delta: float) -> void:
		_last_note += delta
		for point in _points:
			point.age += delta
		while not _points.is_empty() and _points[0].age > LIFE:
			_points.pop_front()
		for spark in _sparks:
			spark.t += delta
			spark.pos += spark.vel * delta
		_sparks = _sparks.filter(func(s): return s.t < 0.7)
		if is_visible_in_tree():
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if Sensory.is_press(event):
			grab_focus()
			_drawing = true
			_stroke += 1
			_add_point(event.position)
			_sparkle(event.position)
			Sensory.play(PENTATONIC[randi() % PENTATONIC.size()], "bell", -12.0)
			accept_event()
		elif Sensory.is_drag(event) and _drawing:
			_add_point(event.position)
			if _last_note > 0.28:
				_last_note = 0.0
				Sensory.play(PENTATONIC[int(_hue * PENTATONIC.size()) % PENTATONIC.size()], "bell", -16.0)
			accept_event()
		elif Sensory.is_release(event):
			_drawing = false
		elif event.is_action_pressed("ui_accept"):
			_sparkle(size / 2.0)
			Sensory.play(PENTATONIC[randi() % PENTATONIC.size()], "bell", -12.0)
			accept_event()

	func _color(hue: float, alpha: float) -> Color:
		if hc:
			return Color(Color("ffe600") if int(hue * 10) % 2 == 0 else Color.WHITE, alpha)
		return Color.from_hsv(hue, 0.65, 1.0, alpha)

	func _draw() -> void:
		if _points.is_empty():
			_draw_center_text("Arraste o dedo para pintar ✨", size / 2.0, muted, text_px + 1, 750)
		for index in range(1, _points.size()):
			var a: Dictionary = _points[index - 1]
			var b: Dictionary = _points[index]
			if a.stroke != b.stroke:
				continue
			var life: float = 1.0 - b.age / LIFE
			var width: float = 6.0 + 14.0 * life
			draw_line(a.pos, b.pos, _color(b.hue, 0.25 * life), width + 10.0, true)
			draw_line(a.pos, b.pos, _color(b.hue, life), width, true)
			draw_circle(b.pos, width / 2.0, _color(b.hue, life), true, -1, true)
		for spark in _sparks:
			var t: float = spark.t / 0.7
			draw_colored_polygon(Sensory.star_points(spark.pos, 7.0 * (1.0 - t), 3.0 * (1.0 - t), t * 3.0), _color(spark.hue, 1.0 - t))
		_draw_focus()


# ---------------------------------------------------------------------------
# Festinha de estrelas quando uma pergunta é respondida.
# ---------------------------------------------------------------------------

class Burst extends Control:
	var _parts: Array[Dictionary] = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func burst(at: Vector2, colors: Array[Color], amount := 16) -> void:
		for i in amount:
			_parts.append({
				"pos": at, "vel": Vector2.from_angle(randf() * TAU) * randf_range(130, 340) + Vector2(0, -120),
				"t": 0.0, "life": randf_range(0.65, 1.0), "spin": randf_range(-6, 6),
				"color": colors[randi() % colors.size()], "size": randf_range(6, 11),
			})
		queue_redraw()

	func _process(delta: float) -> void:
		if _parts.is_empty():
			return
		for part in _parts:
			part.t += delta
			part.vel.y += 520.0 * delta
			part.pos += part.vel * delta
		_parts = _parts.filter(func(p): return p.t < p.life)
		queue_redraw()

	func _draw() -> void:
		for part in _parts:
			var fade: float = 1.0 - part.t / part.life
			draw_colored_polygon(Sensory.star_points(part.pos, part.size, part.size * 0.45, part.t * part.spin),
				Color(part.color, fade))
