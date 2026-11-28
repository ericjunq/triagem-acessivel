extends Control
## Tela única e rolável da Triagem Acessível. Equivale a `src/App.tsx` + `src/index.css`.

# Contatos do enfermeiro/equipe de saúde (mesmos do projeto original).
const NURSE_EMAIL := "weltersongabriel.ti@gmail.com"
const NURSE_PHONE := "38998661848"

const LIGHT_ACTIONS := ["SET_ANGLE", "CHANGE_FIGURE_ZOOM", "SET_FIGURE_ZOOM", "SET_GENDER", "SET_SIDE", "TOGGLE_LOCAL", "SET_WHOLE_BODY"]

var state: Dictionary = Domain.initial_state()
var pal: Dictionary = UiKit.LIGHT

var _layout := 0          # 0 = largo, 1 = médio (≤760px), 2 = estreito (≤560px)
var _view_width := 1100.0
var _pad := 34            # padding lateral do cartão da pergunta

var _scroll: ScrollContainer
var _header_bar: PanelContainer
var _page: VBoxContainer
var _urgent_bar: PanelContainer
var _urgent_button: Button
var _overlay: Control
var _overlay_close: Button
var _body_viewer: BodyViewer
var _hero_art: HeroArt
var _question_card: PanelContainer
var _alert_dialog: AcceptDialog
var _resize_timer: Timer

var _refs := {}
var _focus_keys := {}
var _speech: Speech
var _region_picker_open := false
var _rendered_step := -1
var _rendered_progress := 0.0
var _rendered_track := 0.0
var _slider_texture_cache := {}


# ---------------------------------------------------------------------------
# Inicialização
# ---------------------------------------------------------------------------

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	get_window().title = "Triagem Acessível — seu cuidado, no seu tempo"
	get_window().min_size = Vector2i(320, 480)
	get_window().content_scale_factor = _ui_scale()
	theme = Theme.new()

	# Cabeçalho fixo (Voltar, tema, voz e tamanho da letra) acima da área rolável.
	var frame := _vbox(0)
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(frame)
	_header_bar = PanelContainer.new()
	frame.add_child(_header_bar)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	frame.add_child(_scroll)

	_page = VBoxContainer.new()
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 0)
	_page.draw.connect(_draw_page_background)
	_scroll.add_child(_page)

	_body_viewer = BodyViewer.new()
	_body_viewer.angle_committed.connect(func(angle: float): dispatch({"type": "SET_ANGLE", "angle": angle}))
	_body_viewer.region_clicked.connect(_choose_region)
	_body_viewer.zoom_changed.connect(func(zoom: float): dispatch({"type": "SET_FIGURE_ZOOM", "value": zoom}))
	_hero_art = HeroArt.new()

	_urgent_bar = PanelContainer.new()
	_urgent_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE)
	_urgent_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_urgent_bar)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	_alert_dialog = AcceptDialog.new()
	_alert_dialog.title = "Triagem Acessível"
	_alert_dialog.ok_button_text = "OK"
	add_child(_alert_dialog)

	_resize_timer = Timer.new()
	_resize_timer.one_shot = true
	_resize_timer.wait_time = 0.06
	_resize_timer.timeout.connect(_render)
	add_child(_resize_timer)
	get_viewport().size_changed.connect(_on_viewport_resized)

	DisplayServer.set_system_theme_change_callback(_on_system_theme_changed)

	_speech = Speech.new()
	add_child(_speech)
	_render()


## O modelo 3D e a arte do topo são reaproveitados entre renderizações e podem estar
## fora da árvore; liberamos manualmente ao fechar para não vazar recursos de renderização.
func _exit_tree() -> void:
	DisplayServer.set_system_theme_change_callback(Callable())
	_stop_speaking()
	for node in [_body_viewer, _hero_art]:
		if is_instance_valid(node) and not node.is_inside_tree():
			node.free()


## Escala da interface. Em celulares, segue a densidade da tela (160 dpi = 1×), para o texto e os
## botões terem o tamanho físico certo. `--ui-scale=N` (depois de `--`) força um valor para testes.
static func _ui_scale() -> float:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-scale="):
			return maxf(0.5, arg.get_slice("=", 1).to_float())
	if OS.has_feature("mobile"):
		return clampf(DisplayServer.screen_get_dpi() / 160.0, 1.0, 4.0)
	return 1.0


func _on_system_theme_changed() -> void:
	if state.theme == "auto":
		_render.call_deferred()


func _on_viewport_resized() -> void:
	_resize_timer.start()


## Botão/gesto "voltar" do Android: fecha a ajuda, volta um passo ou, no início, sai do app.
## (Requer `application/config/quit_on_go_back = false` no projeto.)
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_back_request()


func handle_back_request() -> void:
	if state.help_open:
		dispatch({"type": "CLOSE_HELP"})
	elif state.step > 0 and not state.history.is_empty():
		dispatch({"type": "BACK"})
	else:
		get_tree().quit()


var _keyboard_height := 0


## Teclado virtual (celular): abre espaço no fim da página e rola até o campo com foco.
func _process(_delta: float) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var height := DisplayServer.virtual_keyboard_get_height()
	if height == _keyboard_height:
		return
	_keyboard_height = height
	var scale := get_window().content_scale_factor
	var logical := int(height / maxf(scale, 0.01))
	_keyboard_spacer_height = logical
	if is_instance_valid(_keyboard_spacer):
		_keyboard_spacer.custom_minimum_size.y = logical
	if logical > 0:
		_reveal_focused_above_keyboard.call_deferred(logical)


var _keyboard_spacer: Control
var _keyboard_spacer_height := 0


func _reveal_focused_above_keyboard(keyboard: int) -> void:
	await get_tree().process_frame
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not _scroll.is_ancestor_of(focused):
		return
	var visible_bottom := _scroll.size.y - keyboard - 16
	var control_bottom := focused.global_position.y - _scroll.global_position.y + focused.size.y
	if control_bottom > visible_bottom:
		_scroll.scroll_vertical += int(control_bottom - visible_bottom)


func _unhandled_input(event: InputEvent) -> void:
	if state.help_open and event.is_action_pressed("ui_cancel"):
		dispatch({"type": "CLOSE_HELP"})
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Estado, efeitos e voz
# ---------------------------------------------------------------------------

func dispatch(action: Dictionary) -> void:
	var previous := state
	state = Domain.reduce(state, action)
	var type: String = action.type
	if type in LIGHT_ACTIONS and state.step == 3 and _refs.has("slider"):
		_refresh_body_step()
	elif type == "SET_NAME":
		_refresh_summary()
	elif type == "OPEN_HELP" or type == "CLOSE_HELP":
		_update_overlay()
	elif type == "SEND_RESULTS":
		pass
	else:
		_render()
	_run_effects(previous)


func _run_effects(previous: Dictionary) -> void:
	if previous.voice_enabled and not state.voice_enabled:
		_stop_speaking()
	if state.help_open:
		if not previous.help_open:
			_focus_later.call_deferred("overlay_close")
			_speak("Preciso de ajuda. Mostre esta tela a um profissional de saúde.")
		return
	if previous.help_open:
		_focus_later.call_deferred("urgent")
	if previous.step != state.step:
		_repeat_question()
		_scroll_to_question()


## Dá foco depois que a tela terminar de ser (re)montada; o botão pode ter sido recriado.
func _focus_later(which: String) -> void:
	var control: Control = _overlay_close if which == "overlay_close" else _urgent_button
	if is_instance_valid(control) and control.is_inside_tree() and control.is_visible_in_tree():
		control.grab_focus()


func _speak(text: String) -> void:
	if not state.voice_enabled:
		return
	_speech.say(text)


func _stop_speaking() -> void:
	if _speech:
		_speech.stop()


func _repeat_question() -> void:
	var prefix: String = state.announcement + " " if state.announcement != "" else ""
	var summary := " " + Domain.summary_spoken_text(state.answers) if state.step == 7 else ""
	_speak(prefix + Domain.question_for_step(state.step) + summary)


func _scroll_to_question() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(_question_card):
		return
	var card_top := _question_card.global_position.y - _page.global_position.y
	var target := card_top - (_scroll.size.y - _question_card.size.y) / 2.0
	target = clampf(target, 0, maxf(0, _page.size.y - _scroll.size.y))
	var tween := create_tween()
	tween.tween_property(_scroll, "scroll_vertical", int(target), 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _choose_region(label: String) -> void:
	var marked: bool = state.answers.local.has(label)
	dispatch({"type": "TOGGLE_LOCAL", "label": label})
	_speak(label + (" desmarcado." if marked else " marcado."))


func _answer(key: String, value: String, next_step: int, spoken: String) -> void:
	dispatch({"type": "ANSWER", "key": key, "value": value, "next_step": next_step, "spoken_label": spoken})


func _send_results(method: String) -> void:
	var text := Domain.generate_results_text(state.answers)
	var subject := "Triagem Acessível - Resumo do Paciente"
	match method:
		"email":
			OS.shell_open("mailto:%s?subject=%s&body=%s" % [NURSE_EMAIL, subject.uri_encode(), text.uri_encode()])
		"sms":
			OS.shell_open("sms:%s?body=%s" % [NURSE_PHONE, text.uri_encode()])
		"copy":
			DisplayServer.clipboard_set(text)
			_alert_dialog.dialog_text = "Resumo copiado para a área de transferência!"
			_alert_dialog.popup_centered()
	dispatch({"type": "SEND_RESULTS", "method": method})


# ---------------------------------------------------------------------------
# Medidas
# ---------------------------------------------------------------------------

## Tamanho em px de um valor em `em` (relativo ao texto base, que segue o A+).
func fs(em: float) -> int:
	return int(round(16.0 * state.zoom * em))


func _content_width() -> float:
	var w := _view_width
	match _layout:
		0: return minf(1010, w - 48)
		1: return minf(w - 30, 620)
		_: return w - 28


func _section_width() -> float:
	return minf(770 if _layout == 0 else 620, _content_width())


func _fmt_num(value: float) -> String:
	if is_equal_approx(value, round(value)):
		return str(int(round(value)))
	return str(snappedf(value, 0.01))


# ---------------------------------------------------------------------------
# Construtores básicos
# ---------------------------------------------------------------------------

func _label(text: String, em: float, color: Color, weight := 400, wrap := true, spacing := 0) -> Label:
	return _label_px(text, fs(em), color, weight, wrap, spacing)


func _label_px(text: String, px: int, color: Color, weight := 400, wrap := true, spacing := 0) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UiKit.font(weight, spacing))
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _symbol(text: String, px: int, color: Color, weight := 700) -> Label:
	var label := _label_px(text, px, color, weight, false)
	label.add_theme_font_override("font", UiKit.symbol_font(weight))
	return label


func _hbox(separation := 0) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	return box


func _vbox(separation := 0) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	return box


func _margin(child: Control, top := 0.0, right := 0.0, bottom := 0.0, left := 0.0) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top", int(top))
	margin.add_theme_constant_override("margin_right", int(right))
	margin.add_theme_constant_override("margin_bottom", int(bottom))
	margin.add_theme_constant_override("margin_left", int(left))
	if child:
		margin.add_child(child)
	return margin


func _panel(style: StyleBox, child: Control = null) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	if child:
		panel.add_child(child)
	return panel


## Quadrado/círculo colorido com um ícone centralizado (ícones de escolha, check etc.).
func _tile(text: String, side: float, bg: Color, radius: float, color: Color, px: int, weight := 400, symbol := false) -> PanelContainer:
	var label := _symbol(text, px, color, weight) if symbol else _label_px(text, px, color, weight, false)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var panel := _panel(UiKit.box(bg, radius, Color.TRANSPARENT, 0, Vector4.ZERO), label)
	panel.custom_minimum_size = Vector2(side, side)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


## Centraliza um bloco com largura fixa (equivale a `width: min(...); margin: 0 auto`).
func _centered(child: Control, width: float) -> Control:
	var row := _hbox()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	child.set_meta("min_w", width)
	child.custom_minimum_size.x = maxf(child.custom_minimum_size.x, width)
	child.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.add_child(child)
	return row


func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)


func _register_focus(control: Control, key: String) -> void:
	if key == "":
		return
	control.set_meta("fkey", key)
	_focus_keys[key] = control


func _focus_ring(radius: float) -> StyleBox:
	return UiKit.focus_ring(pal.coral, radius)


## Botão com conteúdo livre (ícone, texto que quebra linha, check).
## O botão acompanha a altura mínima do conteúdo.
func _rich_button(content: Control, normal: StyleBox, hover: StyleBox, pressed: StyleBox, radius: float,
		on_click: Callable, accessible_name: String, toggle := false, selected := false, focus_key := "") -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.toggle_mode = toggle
	button.set_pressed_no_signal(selected)
	button.accessibility_name = accessible_name
	button.tooltip_text = ""
	UiKit.button_styles(button, normal, hover, pressed, null, _focus_ring(radius))
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ignore_mouse(content)
	button.add_child(content)
	var sync := func():
		if is_instance_valid(button) and is_instance_valid(content):
			var content_min := content.get_combined_minimum_size()
			button.custom_minimum_size = Vector2(maxf(content_min.x, button.get_meta("min_w", 0.0)), content_min.y)
	content.minimum_size_changed.connect(sync)
	sync.call()
	button.pressed.connect(on_click)
	_register_focus(button, focus_key)
	return button


func _text_button(text: String, px: int, color: Color, weight: int, normal: StyleBox, hover: StyleBox, pressed: StyleBox,
		radius: float, on_click: Callable, focus_key := "", toggle := false, selected := false, pressed_color := Color(0, 0, 0, 0)) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.toggle_mode = toggle
	button.set_pressed_no_signal(selected)
	button.add_theme_font_override("font", UiKit.font(weight))
	button.add_theme_font_size_override("font_size", px)
	UiKit.font_colors(button, color, pressed_color)
	UiKit.button_styles(button, normal, hover, pressed, null, _focus_ring(radius))
	button.pressed.connect(on_click)
	_register_focus(button, focus_key)
	return button


# ---------------------------------------------------------------------------
# Componentes de interface
# ---------------------------------------------------------------------------

func _choice(icon: String, label: String, on_click: Callable, focus_key: String, selected := false,
		toggle := false, two_columns := false) -> Button:
	var kid: bool = state.mode == "kid"
	var hc: bool = state.mode == "hc"
	var narrow := _layout == 2
	var radius := 21.0 if kid else (15.0 if narrow else 17.0)
	var border := 2.0 if kid or hc else 1.5
	var hover_border := UiKit.mix(pal.accent, 56, pal.line)
	var normal := UiKit.with_shadow(UiKit.box(pal.card, radius, pal.line, border), pal.key_shadow, Vector2(0, 4))
	var hover := UiKit.with_shadow(UiKit.box(pal.card, radius, hover_border, border), pal.key_shadow, Vector2(0, 6))
	var active := UiKit.with_shadow(UiKit.box(pal.card, radius, hover_border, border), pal.key_shadow, Vector2(0, 1))
	var chosen := UiKit.with_shadow(UiKit.box(pal.accent_soft, radius, pal.accent, border), pal.key_shadow, Vector2(0, 4))
	if selected and not toggle:
		normal = chosen
		hover = chosen

	var icon_side := 52.0 if kid else (42.0 if narrow else 46.0)
	var icon_radius := 18.0 if kid else (13.0 if narrow else 14.0)
	var icon_px := 21 if narrow else 24
	var stacked := two_columns and narrow
	if stacked:
		icon_side = 48.0

	var icon_tile := _tile(icon, icon_side, pal.accent_soft, icon_radius, pal.ink, icon_px)
	var text := _label(label, 1.0, pal.ink, 700)
	var check := _tile("✓", 26, pal.accent, 13, pal.accent_dark, fs(0.9), 850, true)
	check.visible = selected
	check.name = "Check"

	var inner: BoxContainer
	if stacked:
		inner = _vbox(11)
		icon_tile.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	else:
		inner = _hbox(11 if narrow else 15)
		inner.alignment = BoxContainer.ALIGNMENT_BEGIN
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(icon_tile)
	inner.add_child(text)
	if stacked:
		var row := _hbox()
		row.add_child(_spacer())
		row.add_child(check)
		inner.add_child(row)
	else:
		inner.add_child(check)
	var content := _margin(inner, 10 if narrow else 13, 13 if narrow else 18, 10 if narrow else 13, 10 if narrow else 14)
	var min_height := 112.0 if stacked else (65.0 if narrow else (68.0 if _view_width >= 760 else 72.0))
	content.custom_minimum_size.y = min_height

	var button := _rich_button(content, normal, hover, chosen if toggle else active, radius, on_click,
		label, toggle, selected, focus_key)
	button.set_meta("check", check)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button


func _set_choice_selected(button: Button, selected: bool) -> void:
	if not is_instance_valid(button):
		return
	button.set_pressed_no_signal(selected)
	var check: Control = button.get_meta("check", null)
	if check:
		check.visible = selected


func _primary(text: String, on_click: Callable, focus_key: String, disabled := false) -> Button:
	var hc: bool = state.mode == "hc"
	var radius := 16.0
	var shadow := UiKit.mix(pal.accent, 66, Color("174e42"))
	var base := UiKit.box(pal.accent, radius, pal.line if hc else Color.TRANSPARENT, 2.0 if hc else 0.0)
	var normal := UiKit.with_shadow(base, shadow, Vector2(0, 5))
	var hover := UiKit.with_shadow(base, shadow, Vector2(0, 7))
	var active := UiKit.with_shadow(base, shadow, Vector2(0, 2))
	var color: Color = Color.BLACK if hc else pal.accent_dark
	var row := _hbox(12)
	var label := _label(text, 1.0, color, 820)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	var arrow := _label("→", 1.35, color, 820, false)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	var content := _margin(row, 13, 20, 13, 20)
	content.custom_minimum_size.y = 60
	var button := _rich_button(content, normal, hover, active, radius, on_click, text, false, false, focus_key)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_stylebox_override("disabled", base)
	_set_disabled(button, disabled)
	return button


func _set_disabled(button: Button, disabled: bool) -> void:
	button.disabled = disabled
	button.modulate.a = 0.43 if disabled else 1.0
	button.mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN if disabled else Control.CURSOR_POINTING_HAND


func _pill_styles(bg: Color, border: Color, hover_border: Color, padding: Vector4, width := 1.0) -> Array:
	return [
		UiKit.box(bg, 999, border, width, padding),
		UiKit.box(bg, 999, hover_border, width, padding),
	]


func _segmented(options: Array, small := false) -> PanelContainer:
	var row := _hbox(4)
	var px := fs(0.72 if small else 0.8)
	var padding := Vector4(5, 13, 5, 13) if small else Vector4(7, 18, 7, 18)
	var idle := UiKit.box(Color.TRANSPARENT, 999, Color.TRANSPARENT, 0, padding)
	var on := UiKit.with_shadow(UiKit.box(pal.accent, 999, Color.TRANSPARENT, 0, padding), Color(0.086, 0.333, 0.239, 0.15), Vector2(0, 2), 4)
	for option in options:
		var button := _text_button(option.label, px, pal.muted, 760, idle, idle, on, 999, option.on_click,
			option.get("key", ""), true, option.pressed, pal.accent_dark)
		button.custom_minimum_size.y = 34 if small else 40
		row.add_child(button)
		if option.has("ref"):
			_refs[option.ref] = button
	var panel := _panel(UiKit.box(UiKit.mix(pal.page, 58, pal.card), 999, pal.line, 1, Vector4(4, 4, 4, 4)), row)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return panel


func _small_control(text: String, on_click: Callable, focus_key: String, accessible := "") -> Button:
	var width := 2.0 if state.mode == "hc" else 1.0
	var pad := Vector4(5, 9 if _layout == 2 else 12, 5, 9 if _layout == 2 else 12)
	var styles := _pill_styles(pal.card, pal.line, pal.accent, pad, width)
	var button := _text_button(text, fs(0.68 if _layout == 2 else 0.72), pal.ink, 720, styles[0], styles[1], styles[1], 999, on_click, focus_key)
	button.custom_minimum_size.y = 34
	if accessible != "":
		button.accessibility_name = accessible
	return button


func _round_button(text: String, on_click: Callable, focus_key: String, accessible: String) -> Button:
	var width := 2.0 if state.mode == "hc" else 1.0
	var normal := UiKit.box(pal.card, 17, pal.line, width, Vector4.ZERO)
	var hover := UiKit.box(pal.card, 17, pal.accent, width, Vector4.ZERO)
	var button := _text_button(text, fs(1.2), pal.ink, 700, normal, hover, hover, 17, on_click, focus_key)
	button.add_theme_color_override("font_hover_color", pal.accent)
	button.custom_minimum_size = Vector2(34, 34)
	button.accessibility_name = accessible
	return button


func _slider_grabber(color: Color, diameter: int) -> ImageTexture:
	var key := "%s:%d" % [color.to_html(), diameter]
	if _slider_texture_cache.has(key):
		return _slider_texture_cache[key]
	var image := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var r := diameter / 2.0
	for y in diameter:
		for x in diameter:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var alpha := clampf(r - d, 0.0, 1.0)
			var inner := clampf(r - 3.0 - d, 0.0, 1.0)
			var c := Color.WHITE.lerp(color, inner)
			image.set_pixel(x, y, Color(c, alpha))
	var texture := ImageTexture.create_from_image(image)
	_slider_texture_cache[key] = texture
	return texture


# ---------------------------------------------------------------------------
# Renderização completa
# ---------------------------------------------------------------------------

func _render() -> void:
	pal = UiKit.palette_for(state.mode, state.theme)
	_view_width = get_viewport_rect().size.x
	_layout = 2 if _view_width <= 560 else (1 if _view_width <= 760 else 0)
	_pad = 19 if _layout == 2 else 34
	theme.default_font = UiKit.font(400)
	theme.default_font_size = fs(1.0)
	RenderingServer.set_default_clear_color(pal.page)

	var focused := get_viewport().gui_get_focus_owner()
	var focus_key: String = focused.get_meta("fkey", "") if focused else ""
	var scroll_position := _scroll.scroll_vertical

	for persistent in [_body_viewer, _hero_art]:
		if persistent.get_parent():
			persistent.get_parent().remove_child(persistent)
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	_refs.clear()
	_focus_keys.clear()

	_style_scrollbar()
	for child in _header_bar.get_children():
		_header_bar.remove_child(child)
		child.queue_free()
	var header_style := UiKit.box(pal.page, 0, pal.line, 0, Vector4.ZERO)
	header_style.border_width_bottom = 1
	header_style.shadow_color = Color(0, 0, 0, 0.06)
	header_style.shadow_size = 6
	header_style.shadow_offset = Vector2(0, 2)
	_header_bar.add_theme_stylebox_override("panel", header_style)
	_header_bar.add_child(_build_header())
	_page.add_child(_centered(_build_hero(), _content_width()))
	_page.add_child(_centered(_build_triage_section(), _section_width()))
	_page.add_child(_centered(_build_comfort_strip(), _section_width()))
	_page.add_child(_centered(_build_footer(), _section_width()))
	_page.add_child(_gap(112))
	_keyboard_spacer = _gap(_keyboard_spacer_height)
	_page.add_child(_keyboard_spacer)
	_page.queue_redraw()

	_build_urgent_bar()
	_build_overlay()
	_update_overlay()

	if state.step == 3:
		_body_viewer.sync(state)

	var step_changed: bool = _rendered_step != state.step
	if step_changed and _rendered_step != -1:
		_question_card.modulate.a = 0.0
		create_tween().tween_property(_question_card, "modulate:a", 1.0, 0.36).set_ease(Tween.EASE_OUT)
	_rendered_step = state.step

	_restore_view.call_deferred(focus_key, scroll_position, step_changed)


func _restore_view(focus_key: String, scroll_position: int, step_changed: bool) -> void:
	if not step_changed:
		_scroll.scroll_vertical = scroll_position
	if focus_key != "" and _focus_keys.has(focus_key) and is_instance_valid(_focus_keys[focus_key]):
		var control: Control = _focus_keys[focus_key]
		if control.is_visible_in_tree() and not state.help_open:
			control.grab_focus()
			if not step_changed:
				_scroll.scroll_vertical = scroll_position


func _style_scrollbar() -> void:
	var bar := _scroll.get_v_scroll_bar()
	bar.add_theme_stylebox_override("scroll", UiKit.box(Color.TRANSPARENT, 0, Color.TRANSPARENT, 0, Vector4(0, 3, 0, 3)))
	var grabber := UiKit.box(UiKit.mix(pal.muted, 45, pal.page), 4, Color.TRANSPARENT, 0, Vector4(0, 3, 0, 3))
	bar.add_theme_stylebox_override("grabber", grabber)
	bar.add_theme_stylebox_override("grabber_highlight", UiKit.box(pal.muted, 4, Color.TRANSPARENT, 0, Vector4(0, 3, 0, 3)))
	bar.add_theme_stylebox_override("grabber_pressed", UiKit.box(pal.accent, 4, Color.TRANSPARENT, 0, Vector4(0, 3, 0, 3)))


func _draw_page_background() -> void:
	var page_size := _page.size
	_page.draw_rect(Rect2(Vector2.ZERO, page_size), pal.page)
	# radial-gradient(ellipse at 9% 12%, rgb(231 243 234 / 68%), transparent 29rem)
	var center := Vector2(page_size.x * 0.09, page_size.y * 0.12)
	var far := Vector2(page_size.x - center.x, page_size.y - center.y)
	var radii := Vector2(464, 464 * far.y / maxf(far.x, 1.0))
	_draw_radial(center, radii, Color(231 / 255.0, 243 / 255.0, 234 / 255.0, 0.68))
	# Círculos de ambiente.
	_page.draw_circle(Vector2(page_size.x + 144 - 184, 160 + 184), 184, Color(244 / 255.0, 200 / 255.0, 142 / 255.0, 0.12), true, -1, true)
	_page.draw_circle(Vector2(-192 + 200, 736 + 200), 200, Color(102 / 255.0, 175 / 255.0, 143 / 255.0, 0.10), true, -1, true)


var _radial_texture: GradientTexture2D


func _draw_radial(center: Vector2, radii: Vector2, color: Color) -> void:
	if _radial_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color.WHITE)
		gradient.set_color(1, Color(1, 1, 1, 0))
		_radial_texture = GradientTexture2D.new()
		_radial_texture.gradient = gradient
		_radial_texture.fill = GradientTexture2D.FILL_RADIAL
		_radial_texture.fill_from = Vector2(0.5, 0.5)
		_radial_texture.fill_to = Vector2(1.0, 0.5)
		_radial_texture.width = 256
		_radial_texture.height = 256
	_page.draw_texture_rect(_radial_texture, Rect2(center - radii, radii * 2.0), false, color)


# --- Cabeçalho -------------------------------------------------------------

func _build_header() -> Control:
	var header_width := minf(1120, _view_width - 48) if _layout == 0 else minf(_view_width - 30, 600)
	var brand_row := _hbox(7 if _layout >= 1 else 11)
	var mark := BrandMark.new(pal.accent, 37 if _layout >= 1 else 43)
	brand_row.add_child(mark)
	var words := _vbox(0)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(_label_px("triagem", 19, pal.ink, 850, false, -1))
	words.add_child(_label_px("ACESSÍVEL", 8, pal.muted, 850, false, 2))
	brand_row.add_child(words)
	var brand := _rich_button(brand_row, UiKit.empty_box(), UiKit.empty_box(), UiKit.empty_box(), 8,
		func(): create_tween().tween_property(_scroll, "scroll_vertical", 0, 0.35), "Triagem Acessível, início", false, false, "brand")
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var toolbar := HFlowContainer.new()
	toolbar.add_theme_constant_override("h_separation", 6 if _layout >= 1 else 8)
	toolbar.add_theme_constant_override("v_separation", 6)
	toolbar.alignment = FlowContainer.ALIGNMENT_BEGIN if _layout == 2 else FlowContainer.ALIGNMENT_END
	toolbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.accessibility_name = "Preferências de acessibilidade"

	if state.step > 0 and not state.history.is_empty():
		var back := _toolbar_button("←  Voltar", func(): dispatch({"type": "BACK"}), "back")
		UiKit.font_colors(back, pal.accent_dark if pal.dark == false else pal.accent)
		toolbar.add_child(back)
	var display_theme: String = {"light": "☀️ Claro", "dark": "🌙 Escuro"}.get(state.theme, "🌓 Auto")
	var theme_button := _toolbar_button(display_theme, func(): dispatch({"type": "TOGGLE_THEME"}), "theme")
	theme_button.accessibility_name = "Tema: %s. Alternar tema" % display_theme
	toolbar.add_child(theme_button)
	var voice := _toolbar_button("🔊 Voz ligada" if state.voice_enabled else "🔇 Voz desligada",
		func(): dispatch({"type": "TOGGLE_VOICE"}), "voice", true, state.voice_enabled)
	toolbar.add_child(voice)
	var smaller := _toolbar_button("A−", func(): dispatch({"type": "DECREASE_TEXT"}), "text-smaller")
	smaller.add_theme_font_override("font", UiKit.font(900))
	smaller.custom_minimum_size.x = 44
	smaller.accessibility_name = "Diminuir tamanho da letra"
	_set_disabled(smaller, state.zoom <= Domain.MIN_TEXT_ZOOM + 0.001)
	toolbar.add_child(smaller)
	var bigger := _toolbar_button("A+", func(): dispatch({"type": "INCREASE_TEXT"}), "text-bigger")
	bigger.add_theme_font_override("font", UiKit.font(900))
	bigger.custom_minimum_size.x = 44
	bigger.accessibility_name = "Aumentar tamanho da letra"
	_set_disabled(bigger, state.zoom >= Domain.MAX_TEXT_ZOOM - 0.001)
	toolbar.add_child(bigger)

	var header: BoxContainer
	if _layout == 2:
		header = _vbox(10)
	else:
		header = _hbox(20)
		header.alignment = BoxContainer.ALIGNMENT_BEGIN
	header.add_child(brand)
	if _layout == 2:
		brand.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	header.add_child(toolbar)
	var vertical := 10 if _layout >= 1 else 12
	return _centered(_margin(header, vertical, 0, vertical, 0), header_width)


func _toolbar_button(text: String, on_click: Callable, key: String, toggle := false, selected := false) -> Button:
	var hc: bool = state.mode == "hc"
	var pad := Vector4(6, 10, 6, 10) if _layout >= 1 else Vector4(8, 13, 8, 13)
	var width := 2.0 if hc else 1.0
	var normal := UiKit.with_shadow(UiKit.box(pal.card, 999, pal.line, width, pad), Color(0.1, 0.25, 0.2, 0.03), Vector2(0, 2), 3)
	var hover := UiKit.with_shadow(UiKit.box(pal.card, 999, pal.accent, width, pad), Color(0.1, 0.25, 0.2, 0.03), Vector2(0, 2), 3)
	var button := _text_button(text, fs(0.72 if _layout >= 1 else 0.79), pal.ink, 700, normal, hover, hover, 999,
		on_click, key, toggle, selected)
	button.custom_minimum_size.y = [42, 38, 36][_layout]
	return button


# --- Topo (hero) -----------------------------------------------------------

func _build_hero() -> Control:
	var copy := _vbox(0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.size_flags_stretch_ratio = 1.0
	copy.alignment = BoxContainer.ALIGNMENT_CENTER

	var eyebrow := _hbox(9)
	var dot := Control.new()
	dot.custom_minimum_size = Vector2(16, 16)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var coral: Color = pal.coral
	dot.draw.connect(func():
		dot.draw_circle(Vector2(8, 8), 8, Color(coral, 0.14), true, -1, true)
		dot.draw_circle(Vector2(8, 8), 4, coral, true, -1, true))
	eyebrow.add_child(dot)
	eyebrow.add_child(_label("UM JEITO MAIS ACESSÍVEL DE SE CUIDAR", 0.68, pal.accent, 850, true, 1))
	copy.add_child(_margin(eyebrow, 15 if _layout < 2 else 6))

	var h1_px: int
	match _layout:
		0: h1_px = int(clampf(_view_width * 0.052, 41.6, 75.2))
		1: h1_px = int(clampf(_view_width * 0.07, 38.4, 59.2))
		_: h1_px = int(clampf(_view_width * 0.12, 42.4, 64))
	var title := RichTextLabel.new()
	title.bbcode_enabled = true
	title.fit_content = true
	title.scroll_active = false
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_override("normal_font", UiKit.font(850, -int(h1_px * 0.06)))
	title.add_theme_font_size_override("normal_font_size", h1_px)
	title.add_theme_color_override("default_color", pal.ink)
	title.add_theme_constant_override("line_separation", -int(h1_px * 0.36))
	title.text = "Seu bem-estar,\n[color=#%s]no seu tempo.[/color]" % pal.accent.to_html(false)
	title.accessibility_name = "Seu bem-estar, no seu tempo."
	copy.add_child(_margin(title, 15 if _layout == 2 else 18, 0, 14, 0))

	copy.add_child(_label("Conte como você está se sentindo e organize suas respostas para mostrar a um profissional de saúde.",
		0.94 if _layout >= 1 else 1.06, pal.muted))

	var privacy := _hbox(8)
	privacy.add_child(_symbol("✦", fs(0.96), pal.coral))
	privacy.add_child(_label("Suas respostas ficam nesta página.", 0.8, pal.accent_dark if not pal.dark else pal.accent, 750))
	copy.add_child(_margin(privacy, 19))

	_hero_art.configure(pal.accent, pal.coral, _layout)
	_hero_art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_art.size_flags_stretch_ratio = 0.75

	var section: BoxContainer
	if _layout == 2:
		section = _vbox(0)
		section.add_child(copy)
		section.add_child(_hero_art)
		return _margin(section, 22, 0, 18, 0)
	section = _hbox(0)
	section.add_child(copy)
	if _layout == 1:
		_hero_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_hero_art.custom_minimum_size.x = 230
	section.add_child(_hero_art)
	section.custom_minimum_size.y = 290 if _layout == 1 else 330
	return _margin(section, 19 if _layout == 1 else 22, 0, 26 if _layout == 1 else 34, 0)


# --- Seção da triagem ------------------------------------------------------

func _build_triage_section() -> Control:
	var section := _vbox(0)
	section.accessibility_name = "Questionário de triagem"

	var intro := _hbox(18)
	var intro_text := _vbox(4)
	intro_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	intro_text.add_child(_label("UMA PERGUNTA DE CADA VEZ", 0.67, pal.muted, 850, true, 1))
	intro_text.add_child(_label("Você escolhe o ritmo. Suas respostas aparecem no resumo.", 0.78 if _layout == 2 else 0.86, pal.muted))
	intro.add_child(intro_text)
	var ring := ProgressRing.new()
	ring.custom_minimum_size = Vector2(42, 42) if _layout == 2 else Vector2(48, 48)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ring.track_color = pal.line
	ring.value_color = pal.accent
	var step: int = state.step
	var progress := 1.0 if step == 8 else (float(step - 1) / 7.0 if step > 0 and step < 8 else 0.0)
	var ring_text := "0%d" % step if step > 0 and step < 8 else ("✓" if step == 8 else "♡")
	ring.setup(ring_text, UiKit.font(850), fs(0.74), _rendered_progress, progress)
	ring.accessibility_name = "Passo %d de 7" % step if step > 0 and step < 8 else "Início da triagem"
	_rendered_progress = progress
	intro.add_child(ring)
	section.add_child(_margin(intro, 0, 5, 12 if _layout == 2 else 16, 5))

	section.add_child(_build_question_card())
	return _margin(section, 7)


func _build_question_card() -> PanelContainer:
	var radius: float = pal.radius
	var style := UiKit.with_shadow(
		UiKit.box(pal.card, radius, UiKit.mix(pal.line, 75, Color(pal.line, 0)), 1, Vector4(1, 1, 1, 1)),
		Color(0.114, 0.275, 0.208, 0.08), Vector2(0, 22), 30)
	var body := _vbox(0)
	_question_card = _panel(style, body)
	_question_card.accessibility_name = Domain.question_for_step(state.step)

	if not state.history.is_empty():
		body.add_child(_build_journey())
	var step: int = state.step
	if step > 0 and step < 8:
		body.add_child(_build_step_progress())

	var heading := _hbox(11 if _layout == 2 else 15)
	var icon_text := "✦" if step == 0 else ("♡" if step == 7 or step == 8 else "✳")
	var icon_side := 40.0 if _layout == 2 else 46.0
	var icon_radius := 19.0 if state.mode == "kid" else (13.0 if _layout == 2 else 16.0)
	var icon := _tile(icon_text, icon_side, pal.accent_soft, icon_radius, pal.accent, 22, 700, true)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	heading.add_child(icon)
	var titles := _vbox(5)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var kicker := "SEJA BEM-VINDO(A)" if step == 0 else ("RESUMO PRONTO" if step == 8 else "SUA TRIAGEM")
	titles.add_child(_label(kicker, 0.62, pal.accent, 850, true, 1))
	var h2_px := 24 if _layout == 2 else int(clampf(_view_width * 0.032, 23.2, 32))
	var h2 := _label_px(Domain.question_for_step(step), h2_px, pal.ink, 820, true, -int(h2_px * 0.03))
	h2.add_theme_constant_override("line_spacing", -int(h2_px * 0.15))
	h2.accessibility_live = AccessibilityServer.LIVE_POLITE
	titles.add_child(h2)
	heading.add_child(titles)
	if _layout == 2:
		body.add_child(_margin(heading, 23, 19, 19, 19))
	else:
		body.add_child(_margin(heading, 30, 34, 23, 34))

	for control in _build_step_content():
		body.add_child(control)

	# Rodapé do cartão.
	var footer_style := UiKit.box(UiKit.mix(pal.page, 45, pal.card), 0, pal.line, 0, Vector4(13 if _layout == 2 else 15, _pad, 13 if _layout == 2 else 15, _pad))
	footer_style.border_width_top = 1
	footer_style.border_color = pal.line
	footer_style.corner_radius_bottom_left = int(radius) - 1
	footer_style.corner_radius_bottom_right = int(radius) - 1
	var footer_row := _hbox(12)
	var listen := _text_button("◖)))  Ouvir de novo", fs(0.82), pal.accent, 780,
		UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(5, 0, 5, 0)),
		UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(5, 0, 5, 0)),
		UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(5, 0, 5, 0)), 6, _repeat_question, "listen")
	listen.add_theme_font_override("font", UiKit.symbol_font(700))
	listen.accessibility_name = "Ouvir de novo"
	footer_row.add_child(listen)
	footer_row.add_child(_spacer())
	var private := _label("🔒 Sem envio de dados", 0.69, pal.muted, 400, false)
	private.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer_row.add_child(private)
	body.add_child(_panel(footer_style, footer_row))
	return _question_card


func _build_journey() -> Control:
	var list := _vbox(0)
	list.accessibility_name = "Etapas anteriores da triagem"
	var history: Array = state.history
	for index in history.size():
		var visited: int = history[index]
		var is_last := index == history.size() - 1
		var row := _hbox(11)
		row.custom_minimum_size.y = 46
		var rail := Control.new()
		rail.custom_minimum_size = Vector2(23, 23)
		rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var line_color: Color = pal.line
		var soft: Color = pal.accent_soft
		var accent: Color = pal.accent
		var check_px := fs(0.73)
		rail.draw.connect(func():
			if not is_last:
				rail.draw_line(Vector2(11.5, 26), Vector2(11.5, rail.size.y + 12), line_color, 1.0)
			rail.draw_circle(Vector2(11.5, 11.5), 11.5, soft, true, -1, true)
			var font := UiKit.symbol_font(700)
			var w := font.get_string_size("✓", HORIZONTAL_ALIGNMENT_LEFT, -1, check_px).x
			rail.draw_string(font, Vector2(11.5 - w / 2.0, 11.5 + font.get_ascent(check_px) * 0.38), "✓",
				HORIZONTAL_ALIGNMENT_LEFT, -1, check_px, accent))
		row.add_child(rail)
		var copy := _vbox(1)
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.add_child(_label("INÍCIO" if visited == 0 else "PASSO %d DE 7" % visited, 0.58, pal.muted, 850, true, 1))
		copy.add_child(_label(Domain.question_for_step(visited), 0.79, pal.ink, 780))
		copy.add_child(_label(Domain.completed_answer(state, visited), 0.75, pal.accent, 730))
		row.add_child(copy)
		list.add_child(_margin(row, 0, 0, 13, 0))
	return _margin(list, 17 if _layout == 2 else 21, _pad, 0, _pad)


func _build_step_progress() -> Control:
	var box := _vbox(9)
	var copy := _hbox(0)
	copy.add_child(_label("PASSO %d  DE  7" % state.step, 0.65, pal.muted, 850, false, 1))
	copy.add_child(_spacer())
	copy.add_child(_label("%d%%" % roundi(state.step / 7.0 * 100.0), 0.65, pal.muted, 850, false, 1))
	box.add_child(copy)
	var track := Control.new()
	track.custom_minimum_size.y = 7
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var target: float = state.step / 7.0
	var start := _rendered_track
	_rendered_track = target
	var line_color: Color = pal.line
	var accent: Color = pal.accent
	var shown := [start]
	track.draw.connect(func():
		var full := Rect2(Vector2.ZERO, track.size)
		track.draw_style_box(UiKit.box(line_color, 99), full)
		var width: float = track.size.x * shown[0]
		if width > 1:
			var fill := UiKit.box(accent, 99)
			fill.bg_color = accent
			track.draw_style_box(fill, Rect2(Vector2.ZERO, Vector2(width, track.size.y)))
			var tail := UiKit.box(Color("7ebd8b"), 99)
			var tail_width := minf(width, width * 0.5)
			var gradient_points := PackedVector2Array([
				Vector2(width - tail_width, 0), Vector2(width - 3.5, 0), Vector2(width - 3.5, track.size.y), Vector2(width - tail_width, track.size.y)])
			track.draw_polygon(gradient_points, PackedColorArray([Color(Color("7ebd8b"), 0), Color("7ebd8b"), Color("7ebd8b"), Color(Color("7ebd8b"), 0)]))
			track.draw_style_box(tail, Rect2(Vector2(width - 7, 0), Vector2(7, track.size.y))))
	if not is_equal_approx(start, target):
		var tween := track.create_tween()
		tween.tween_method(func(v: float): shown[0] = v; track.queue_redraw(), start, target, 0.45).set_ease(Tween.EASE_OUT)
	else:
		shown[0] = target
	box.add_child(track)
	return _margin(box, 17 if _layout == 2 else 20, _pad, 0, _pad)


func _choice_list(children: Array, two_columns := false, bottom := -1.0) -> Control:
	var container: Container
	var gap := 10 if _layout == 2 else 11
	if two_columns:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", gap)
		grid.add_theme_constant_override("v_separation", gap)
		container = grid
	else:
		container = _vbox(gap)
	for child in children:
		container.add_child(child)
	var pad_bottom := bottom if bottom >= 0 else (23.0 if _layout == 2 else 29.0)
	return _margin(container, 0, _pad, pad_bottom, _pad)


# --- Conteúdo de cada passo ------------------------------------------------

func _build_step_content() -> Array:
	match state.step:
		0:
			return [_choice_list([
				_choice("🙂", "Normal", func(): dispatch({"type": "SELECT_MODE", "mode": "std"}), "mode-std"),
				_choice("🎈", "Criança", func(): dispatch({"type": "SELECT_MODE", "mode": "kid"}), "mode-kid"),
				_choice("🔍", "Letra grande e alto contraste", func(): dispatch({"type": "SELECT_MODE", "mode": "hc"}), "mode-hc"),
			])]
		1:
			return [
				_choice_list([
					_choice("😊", "Sim, estou bem", func(): _answer("bem", "Estou bem", 2, "Sim, estou bem"), "bem-sim"),
					_choice("😟", "Não estou bem", func(): _answer("bem", "Não estou bem", 2, "Não estou bem"), "bem-nao"),
				], false, 17 if _layout < 2 else 16),
				_margin(_label("Responda no seu tempo. Você pode mudar de ideia antes de mostrar o resumo.", 0.83, pal.muted),
					0, _pad, 27 if _layout < 2 else 20, _pad),
			]
		2:
			var items: Array = []
			if state.answers.bem == "Estou bem":
				items.append(_margin(_well_nudge(), 0, _pad, 14 if _layout == 2 else 16, _pad))
			items.append(_choice_list([
				_choice("✅", "Sim", func(): _answer("dor", "Sim", 3, "Sim"), "dor-sim", false, false, true),
				_choice("❌", "Não", func(): _answer("dor", "Não", 6, "Não"), "dor-nao", false, false, true),
			], true))
			return items
		3:
			return [_build_body_step()]
		4:
			return _build_pain_scale()
		5:
			var options := [["🕐", "Hoje"], ["📅", "Há alguns dias"], ["🗓️", "Há semanas ou mais"], ["⌛", "Há muito tempo"], ["🤷", "Não sei"]]
			var choices: Array = []
			for option in options:
				var value: String = option[1]
				choices.append(_choice(option[0], value, func(): _answer("quando", value, 6, value), "quando-" + value))
			return [_choice_list(choices)]
		6:
			var choices: Array = []
			for sign in Domain.warning_signs_for(state.answers):
				var label: String = sign.label
				var marked: bool = state.answers.alertas.has(label)
				choices.append(_choice(sign.icon, label, func():
					var was: bool = state.answers.alertas.has(label)
					dispatch({"type": "TOGGLE_ALERT", "label": label})
					_speak(label + (" desmarcado." if was else " marcado.")), "alert-" + label, marked, true))
			var continue_text := "Continuar" if not state.answers.alertas.is_empty() else "Nenhum desses — continuar"
			choices.append(_primary(continue_text, func(): dispatch({"type": "CONTINUE_ALERTS"}), "alerts-continue"))
			return [_choice_list(choices)]
		7:
			var holder := _vbox(0)
			_refs.summary_holder = holder
			holder.add_child(_summary_card())
			return [
				holder,
				_name_input(),
				_choice_list([
					_primary("Está certo — mostrar ao profissional", func(): dispatch({"type": "SHOW_FINAL"}), "show-final"),
					_choice("↩️", "Corrigir", func(): dispatch({"type": "CORRECT"}), "correct"),
				]),
			]
		8:
			var done := _hbox(12)
			done.add_child(_label_px("💚", 25, pal.ink, 400, false))
			var done_text := _label("Suas respostas estão prontas para serem mostradas ao profissional de saúde.", 0.88,
				pal.accent_dark if not pal.dark else pal.accent, 700)
			done_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			done.add_child(done_text)
			var done_panel := _panel(UiKit.box(pal.accent_soft, 14, Color.TRANSPARENT, 0, Vector4(13, 17, 13, 17)), done)
			done_panel.accessibility_live = AccessibilityServer.LIVE_POLITE
			return [
				_summary_card(),
				_margin(done_panel, 0, _pad, 16 if _layout == 2 else 18, _pad),
				_send_options(),
				_choice_list([_choice("🔄", "Nova triagem", func(): dispatch({"type": "NEW_TRIAGE"}), "new-triage")]),
			]
	return []


func _well_nudge() -> Control:
	var hc: bool = state.mode == "hc"
	var row := _hbox(12)
	row.add_child(_label_px("🌞", 26, pal.ink, 400, false))
	var text := _label("😊 Você informou que está bem.", 1.0, Color.WHITE if hc else Color("215e3b"), 780)
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(text)
	var style := UiKit.box(Color.BLACK if hc else Color("e8f8eb"), 16, Color("ffe600") if hc else Color("a7d8b7"), 2 if hc else 1, Vector4(14, 17, 14, 17))
	var panel := _panel(style, row)
	panel.accessibility_live = AccessibilityServer.LIVE_POLITE
	return panel


func _build_pain_scale() -> Array:
	var grid := GridContainer.new()
	grid.columns = 5
	var gap := 7 if _layout == 2 else 9
	grid.add_theme_constant_override("h_separation", gap)
	grid.add_theme_constant_override("v_separation", gap)
	grid.accessibility_name = "Escala de dor de um a cinco"
	for index in Domain.PAIN_FACES.size():
		var level := index + 1
		var bottom_color := _hsl(120.0 - index * 30.0, 0.65, 0.48)
		var selected: bool = state.answers.intensidade == level
		var box := _vbox(2)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		var face := _label_px(Domain.PAIN_FACES[index], 22 if _layout == 2 else 24, pal.ink, 400, false)
		face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(face)
		var number := _label(str(level), 0.84, pal.ink, 800, false)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(number)
		var content := _margin(box, 9, 5, 9, 5)
		content.custom_minimum_size.y = 67 if _layout == 2 else 76
		var normal := UiKit.box(pal.card, 14, bottom_color, 1)
		normal.border_width_bottom = 5
		var chosen := UiKit.box(pal.accent_soft, 14, bottom_color, 1)
		chosen.border_width_bottom = 5
		normal = UiKit.with_shadow(normal, pal.key_shadow, Vector2(0, 3))
		chosen = UiKit.with_shadow(chosen, pal.key_shadow, Vector2(0, 3))
		var hint := ", pouca dor" if level == 1 else (", muita dor" if level == 5 else "")
		var button := _rich_button(content, chosen if selected else normal, chosen if selected else normal, chosen, 14,
			func(): dispatch({"type": "SET_INTENSITY", "value": level}), "%d de 5%s" % [level, hint], true, selected, "pain-%d" % level)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Bordas laterais/superior na cor da linha (ou do destaque), como no CSS.
		var side_color: Color = pal.accent if selected else pal.line
		var side_width := 2.0 if selected else 1.0
		button.draw.connect(func():
			var outline := StyleBoxFlat.new()
			outline.draw_center = false
			outline.border_color = side_color
			outline.border_width_top = int(side_width)
			outline.border_width_left = int(side_width)
			outline.border_width_right = int(side_width)
			outline.set_corner_radius_all(14)
			outline.corner_detail = 10
			outline.anti_aliasing = true
			button.draw_style_box(outline, Rect2(Vector2.ZERO, button.size - Vector2(0, 4))))
		grid.add_child(button)

	var legend := _hbox(0)
	legend.add_child(_label("1 = pouca dor", 0.69 if _layout == 2 else 0.74, pal.muted, 400, false))
	legend.add_child(_spacer())
	legend.add_child(_label("5 = muita dor", 0.69 if _layout == 2 else 0.74, pal.muted, 400, false))
	return [
		_margin(grid, 0, _pad, 0, _pad),
		_margin(legend, 10 if _layout == 2 else 11, _pad, 22 if _layout == 2 else 28, _pad),
	]


static func _hsl(hue: float, saturation: float, lightness: float) -> Color:
	var c := (1.0 - absf(2.0 * lightness - 1.0)) * saturation
	var h := fposmod(hue, 360.0) / 60.0
	var x := c * (1.0 - absf(fmod(h, 2.0) - 1.0))
	var rgb := Vector3.ZERO
	if h < 1: rgb = Vector3(c, x, 0)
	elif h < 2: rgb = Vector3(x, c, 0)
	elif h < 3: rgb = Vector3(0, c, x)
	elif h < 4: rgb = Vector3(0, x, c)
	elif h < 5: rgb = Vector3(x, 0, c)
	else: rgb = Vector3(c, 0, x)
	var m := lightness - c / 2.0
	return Color(rgb.x + m, rgb.y + m, rgb.z + m)


# --- Resumo, nome e envio --------------------------------------------------

func _summary_card() -> Control:
	var answers: Dictionary = state.answers
	var has_alerts: bool = not answers.alertas.is_empty()
	var hc: bool = state.mode == "hc"
	var content := _vbox(0)

	if answers.bem == "Estou bem":
		var well := _hbox(14)
		well.add_child(_label_px("😊", 28, pal.ink, 400, false))
		var copy := _vbox(2)
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var text_color := Color.WHITE if hc else Color("215e3b")
		copy.add_child(_label("Que bom saber que você está bem.", 1.0, text_color, 800))
		copy.add_child(_label("Você informou: Estou bem", 0.84, text_color))
		well.add_child(copy)
		var style := UiKit.box(Color.BLACK if hc else Color("e6f6ea"), 18, Color("ffe600") if hc else Color.TRANSPARENT, 2 if hc else 0, Vector4(16, 16, 16, 16))
		var panel := _panel(style, well)
		panel.accessibility_live = AccessibilityServer.LIVE_POLITE
		content.add_child(panel)

	if has_alerts:
		var warning := _hbox(10)
		warning.add_child(_label_px("⚠️", fs(0.88), pal.alert, 400, false))
		warning.add_child(_label("Sinais de alerta selecionados. Mostre este resumo ao profissional de saúde.", 0.88, pal.alert, 750))
		var style := UiKit.box(UiKit.mix(pal.alert, 9, pal.card), 14, UiKit.mix(pal.alert, 60, pal.line), 1, Vector4(13, 15, 13, 15))
		var panel := _panel(style, warning)
		panel.accessibility_live = AccessibilityServer.LIVE_ASSERTIVE
		content.add_child(_margin(panel, 0, 0, 15, 0))

	var rows := Domain.summary_rows(answers)
	for index in rows.size():
		var row := _hbox(7 if _layout == 2 else 12)
		var term := _label(rows[index][0], 0.73 if _layout == 2 else 0.78, pal.muted)
		term.size_flags_stretch_ratio = 0.75 if _layout == 2 else 0.8
		term.custom_minimum_size.x = 105 if _layout == 2 else 130
		row.add_child(term)
		var is_alert_row: bool = has_alerts and index == rows.size() - 1
		var value := _label(rows[index][1], 0.83 if _layout == 2 else 0.9, pal.alert if is_alert_row else pal.ink, 790)
		value.size_flags_stretch_ratio = 1.3 if _layout == 2 else 1.4
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(value)
		var row_style := UiKit.box(Color.TRANSPARENT, 0, pal.line, 0, Vector4(10 if _layout == 2 else 12, 3, 10 if _layout == 2 else 12, 3))
		if index < rows.size() - 1:
			row_style.border_width_bottom = 1
			row_style.border_color = pal.line
		content.add_child(_panel(row_style, row))

	var card_style := UiKit.box(UiKit.mix(pal.page, 35, pal.card), 20, pal.alert if has_alerts else pal.line,
		2.0 if has_alerts else 1.5, Vector4(11, 12, 11, 12) if _layout == 2 else Vector4(15, 15, 15, 15))
	var card := _panel(card_style, content)
	card.accessibility_name = "Resumo das respostas"
	return _margin(card, 0, _pad, 17 if _layout == 2 else 20, _pad)


func _refresh_summary() -> void:
	var holder: Control = _refs.get("summary_holder")
	if not is_instance_valid(holder):
		return
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	holder.add_child(_summary_card())


func _name_input() -> Control:
	var box := _vbox(8)
	var title := _label("Seu nome (opcional)", 0.82, pal.accent_dark if not pal.dark else pal.accent, 750)
	box.add_child(title)
	var input := LineEdit.new()
	input.text = state.answers.nome
	input.placeholder_text = "Digite seu nome se quiser identificar"
	input.max_length = 50
	input.custom_minimum_size.y = 44 if _layout == 2 else 46
	input.add_theme_font_override("font", UiKit.font(700))
	input.add_theme_font_size_override("font_size", fs(0.95 if _layout == 2 else 1.0))
	input.add_theme_color_override("font_color", pal.ink)
	input.add_theme_color_override("font_placeholder_color", pal.muted)
	input.add_theme_color_override("caret_color", pal.ink)
	input.add_theme_color_override("selection_color", Color(pal.accent, 0.4))
	input.add_theme_stylebox_override("normal", UiKit.box(pal.card, 12, pal.line, 1.5, Vector4(10, 14, 10, 14)))
	var focus := UiKit.box(Color.TRANSPARENT, 12, pal.accent, 2, Vector4(10, 14, 10, 14))
	focus.draw_center = false
	focus.shadow_color = UiKit.mix(pal.accent, 25, Color(pal.accent, 0))
	focus.shadow_size = 3
	input.add_theme_stylebox_override("focus", focus)
	input.accessibility_name = "Seu nome (opcional)"
	input.text_changed.connect(func(text: String): dispatch({"type": "SET_NAME", "value": text}))
	_register_focus(input, "name")
	box.add_child(input)
	box.add_child(_margin(_label("O nome é opcional. Suas respostas já estão prontas sem ele.", 0.72, pal.muted), -4))
	var style := UiKit.box(pal.accent_soft, 16, UiKit.mix(pal.accent, 35, pal.line), 1,
		Vector4(13, 13, 13, 13) if _layout == 2 else Vector4(16, 16, 16, 16))
	return _margin(_panel(style, box), 0, _pad, 17 if _layout == 2 else 20, _pad)


func _send_options() -> Control:
	var box := _vbox(0)
	box.add_child(_margin(_label("Enviar resumo para a equipe de saúde", 0.88, pal.accent_dark if not pal.dark else pal.accent, 800), 0, 0, 6, 0))
	box.add_child(_margin(_label("Escolha como deseja compartilhar (opcional):", 0.78, pal.muted), 0, 0, 14, 0))
	var grid := GridContainer.new()
	var one_column := _layout == 2
	grid.columns = 1 if one_column else 3
	grid.add_theme_constant_override("h_separation", 11)
	grid.add_theme_constant_override("v_separation", 11)
	var buttons := [
		["📧", "Enviar por e-mail", "email", Color("2563eb")],
		["💬", "Enviar por SMS", "sms", Color("16a34a")],
		["📋", "Copiar texto", "copy", Color("7c3aed")],
	]
	for item in buttons:
		var method: String = item[2]
		var tint: Color = item[3]
		var inner: BoxContainer = _hbox(8) if one_column else _vbox(6)
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon := _label_px(item[0], fs(0.82 * (1.3 if one_column else 1.5)), pal.ink, 400, false)
		icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inner.add_child(icon)
		var text := _label(item[1], 0.82, pal.ink, 750, false)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inner.add_child(text)
		var content := _margin(inner, 12, 16, 12, 16)
		content.custom_minimum_size.y = 64 if one_column else 72
		var normal := UiKit.with_shadow(UiKit.box(pal.card, 15, UiKit.mix(tint, 50, pal.line), 1.5), pal.key_shadow, Vector2(0, 3))
		var hover := UiKit.with_shadow(UiKit.box(UiKit.mix(tint, 8, pal.card), 15, tint, 1.5), pal.key_shadow, Vector2(0, 5))
		var active := UiKit.with_shadow(UiKit.box(UiKit.mix(tint, 8, pal.card), 15, tint, 1.5), pal.key_shadow, Vector2(0, 1))
		var button := _rich_button(content, normal, hover, active, 15, func(): _send_results(method), item[1], false, false, "send-" + method)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(button)
	box.add_child(grid)
	var style := UiKit.box(pal.accent_soft, 18, UiKit.mix(pal.accent, 25, pal.line), 1,
		Vector4(14, 14, 14, 14) if one_column else Vector4(18, 18, 18, 18))
	var panel := _panel(style, box)
	panel.accessibility_name = "Enviar resumo para a equipe de saúde"
	return _margin(panel, 0, _pad, 17 if one_column else 20, _pad)


# --- Mapa do corpo (passo 3) -----------------------------------------------

func _build_body_step() -> Control:
	var step := _vbox(0)
	var view_toggle := _segmented([
		{"label": "Frente", "pressed": state.side == "front", "ref": "view_front", "key": "view-front",
			"on_click": func():
				dispatch({"type": "SET_SIDE", "side": "front"})
				_speak("Vendo a frente do corpo.")},
		{"label": "Costas", "pressed": state.side == "back", "ref": "view_back", "key": "view-back",
			"on_click": func():
				dispatch({"type": "SET_SIDE", "side": "back"})
				_speak("Vendo as costas.")},
	])
	view_toggle.accessibility_name = "Vista do corpo"
	step.add_child(_margin(view_toggle, 0, 0, 13, 0))
	step.add_child(_build_figure_card())

	var selected_style := UiKit.box(pal.accent_soft, 13, UiKit.mix(pal.accent, 42, pal.line), 1, Vector4(11, 14, 11, 14))
	var selected_label := _label("", 0.81, pal.accent_dark if not pal.dark else pal.accent, 730)
	selected_label.accessibility_live = AccessibilityServer.LIVE_POLITE
	_refs.selected_label = selected_label
	var selected_panel := _panel(selected_style, selected_label)
	selected_panel.custom_minimum_size.y = 44
	step.add_child(_margin(selected_panel, 13, 0, 13, 0))

	var list := _vbox(10 if _layout == 2 else 11)
	var continue_button := _primary("Continuar", func(): dispatch({"type": "CONTINUE_LOCAL"}), "local-continue", state.answers.local.is_empty())
	_refs.continue_button = continue_button
	list.add_child(continue_button)
	step.add_child(list)

	_refresh_body_step()
	return _margin(step, 0, _pad, 22 if _layout == 2 else 28, _pad)


func _build_figure_card() -> Control:
	var card := _vbox(0)

	var toolbar := _hbox(12)
	var gender := _segmented([
		{"label": "Feminino", "pressed": state.gender == "female", "ref": "gender_female", "key": "gender-female",
			"on_click": func(): dispatch({"type": "SET_GENDER", "gender": "female"})},
		{"label": "Masculino", "pressed": state.gender == "male", "ref": "gender_male", "key": "gender-male",
			"on_click": func(): dispatch({"type": "SET_GENDER", "gender": "male"})},
	], true)
	gender.accessibility_name = "Escolha a figura"
	toolbar.add_child(gender)
	toolbar.add_child(_spacer())
	var caption := _label("", 0.68 if _layout == 2 else 0.75, pal.muted, 720, false)
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_refs.caption = caption
	toolbar.add_child(caption)
	card.add_child(_margin(toolbar, 14, 10 if _layout == 2 else 16, 3, 10 if _layout == 2 else 16))

	var stage := _hbox(0)
	stage.alignment = BoxContainer.ALIGNMENT_CENTER
	var viewer_height := 400.0 if _layout == 2 else 470.0
	var available := _section_width() - 2 * _pad - 22
	_body_viewer.custom_minimum_size = Vector2(minf(560, available), viewer_height)
	_body_viewer.set_theme_colors(pal.card, pal.ink, pal.line, fs(0.78))
	stage.add_child(_body_viewer)
	card.add_child(_margin(stage, 8, 10, 0, 10))

	# Atalhos de vista: aproximam e inclinam a câmera para cada parte do corpo.
	var views := HFlowContainer.new()
	views.alignment = FlowContainer.ALIGNMENT_CENTER
	views.add_theme_constant_override("h_separation", 6)
	views.add_theme_constant_override("v_separation", 6)
	views.accessibility_name = "Ver parte do corpo"
	for view_id in BodyViewer.VIEWS:
		var view_name: String = BodyViewer.VIEWS[view_id].label
		var id: String = view_id
		var chip := _small_control(view_name, func():
			_body_viewer.show_view(id)
			_speak("Vendo: %s." % view_name), "view-" + id, "Ver %s" % view_name.to_lower())
		views.add_child(chip)
	card.add_child(_margin(views, 10, 12, 4, 12))

	# Lista acessível de regiões (equivale ao <details>).
	var picker := _vbox(0)
	var summary := _text_button("", fs(0.76), pal.ink, 750, UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(6, 0, 6, 0)),
		UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(6, 0, 6, 0)),
		UiKit.box(Color.TRANSPARENT, 6, Color.TRANSPARENT, 0, Vector4(6, 0, 6, 0)), 6, func():
			_region_picker_open = not _region_picker_open
			_refresh_body_step(), "region-picker")
	summary.add_theme_font_override("font", UiKit.symbol_font(700))
	summary.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	summary.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_refs.region_summary = summary
	picker.add_child(summary)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 7)
	flow.add_theme_constant_override("v_separation", 7)
	flow.accessibility_name = "Regiões do corpo"
	_refs.region_flow = flow
	picker.add_child(_margin(flow, 7, 0, 7, 0))
	card.add_child(_margin(picker, 0, 15, 12, 15))

	# Controles de rotação e zoom.
	var controls := _vbox(13)
	# "Corpo todo ou não sei" fica logo acima da barra de rotação.
	var whole := _choice("🧍", Domain.WHOLE_BODY, func():
		dispatch({"type": "SET_WHOLE_BODY"})
		_speak(Domain.WHOLE_BODY + "."), "whole-body", state.answers.local.has(Domain.WHOLE_BODY), true)
	_refs.whole_body = whole
	controls.add_child(whole)

	var range_box := _vbox(3)
	var range_head := _hbox(0)
	range_head.add_child(_label("Rotação", 0.75, pal.muted, 400, false))
	range_head.add_child(_spacer())
	var angle_label := _label("", 0.75, pal.accent, 800, false)
	_refs.angle_label = angle_label
	range_head.add_child(angle_label)
	range_box.add_child(range_head)
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 360
	slider.step = 5
	slider.value = state.angle
	slider.focus_mode = Control.FOCUS_ALL
	slider.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	slider.add_theme_stylebox_override("slider", UiKit.box(pal.line, 3, Color.TRANSPARENT, 0, Vector4(2.5, 0, 2.5, 0)))
	slider.add_theme_stylebox_override("grabber_area", UiKit.box(pal.accent, 3, Color.TRANSPARENT, 0, Vector4(2.5, 0, 2.5, 0)))
	slider.add_theme_stylebox_override("grabber_area_highlight", UiKit.box(pal.accent, 3, Color.TRANSPARENT, 0, Vector4(2.5, 0, 2.5, 0)))
	slider.add_theme_stylebox_override("focus", UiKit.focus_ring(pal.coral, 6, 2))
	slider.add_theme_icon_override("grabber", _slider_grabber(pal.accent, 18))
	slider.add_theme_icon_override("grabber_highlight", _slider_grabber(pal.accent, 20))
	slider.value_changed.connect(func(value: float): dispatch({"type": "SET_ANGLE", "angle": value}))
	_register_focus(slider, "rotation-slider")
	_refs.slider = slider
	range_box.add_child(slider)
	controls.add_child(range_box)

	var zoom_row := _hbox(7)
	zoom_row.accessibility_name = "Zoom da figura"
	var zoom_label := _label("Aproximar figura", 0.75, pal.muted, 400, false)
	zoom_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	zoom_row.add_child(zoom_label)
	var zoom_value := _label("", 0.75, pal.accent, 800, false)
	zoom_value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_refs.zoom_value = zoom_value
	zoom_row.add_child(zoom_value)
	zoom_row.add_child(_round_button("−", func(): dispatch({"type": "CHANGE_FIGURE_ZOOM", "amount": -0.5}), "zoom-out", "Afastar figura"))
	zoom_row.add_child(_round_button("+", func(): dispatch({"type": "CHANGE_FIGURE_ZOOM", "amount": 0.5}), "zoom-in", "Aproximar figura"))
	controls.add_child(zoom_row)

	var controls_style := UiKit.box(UiKit.mix(pal.page, 45, pal.card), 0, pal.line, 0,
		Vector4(10, 11, 13, 11) if _layout == 2 else Vector4(12, 16, 16, 16))
	controls_style.border_width_top = 1
	controls_style.border_color = pal.line
	card.add_child(_panel(controls_style, controls))

	var note := _label("Arraste para os lados para girar e para cima ou para baixo para inclinar. Use os atalhos de vista, a roda do mouse, dois dedos ou os botões + e − para aproximar; com o botão direito do mouse, arraste para mover. Passe o mouse para ver o nome da região. Modelo 3D interativo para indicar regiões. É uma referência visual e não substitui avaliação profissional.", 0.7, pal.muted)
	card.add_child(_margin(note, 10, 15, 12, 15))

	var card_style := UiKit.box(UiKit.mix(pal.page, 65, pal.card), 22, pal.line, 1, Vector4(1, 1, 1, 1))
	var panel := _panel(card_style, card)
	panel.clip_contents = true
	return panel


## Atualiza o passo 3 sem reconstruir a tela (para não interromper o arraste do controle de rotação).
func _refresh_body_step() -> void:
	if not _refs.has("slider"):
		return
	var front: bool = state.side == "front"
	_body_viewer.sync(state)
	for pair in [["gender_female", state.gender == "female"], ["gender_male", state.gender == "male"],
			["view_front", front], ["view_back", not front]]:
		var button: Button = _refs.get(pair[0])
		if is_instance_valid(button):
			button.set_pressed_no_signal(pair[1])
	(_refs.caption as Label).text = "Vista frontal" if front else "Vista posterior"
	(_refs.angle_label as Label).text = "%s°" % _fmt_num(state.angle)
	var slider: HSlider = _refs.slider
	slider.set_value_no_signal(state.angle)
	slider.accessibility_name = "Rotação do corpo: %s graus" % _fmt_num(state.angle)
	(_refs.zoom_value as Label).text = "%s×" % _fmt_num(snappedf(state.figure_zoom, 0.1)).replace(".", ",")

	var local: Array = state.answers.local
	(_refs.selected_label as Label).text = " · ".join(local) if not local.is_empty() else "Nada marcado ainda"
	_set_choice_selected(_refs.whole_body, local.has(Domain.WHOLE_BODY))
	_set_disabled(_refs.continue_button, local.is_empty())

	var summary: Button = _refs.region_summary
	summary.text = ("▾  " if _region_picker_open else "▸  ") + "Selecionar região pela lista"
	var flow: HFlowContainer = _refs.region_flow
	var focused := get_viewport().gui_get_focus_owner()
	var focus_key: String = focused.get_meta("fkey", "") if focused and flow.is_ancestor_of(focused) else ""
	for child in flow.get_children():
		flow.remove_child(child)
		child.queue_free()
	flow.get_parent().visible = _region_picker_open
	if _region_picker_open:
		var normal := UiKit.box(pal.card, 999, pal.line, 1, Vector4(6, 10, 6, 10))
		var chosen := UiKit.box(UiKit.mix(pal.alert, 14, pal.card), 999, pal.alert, 1, Vector4(6, 10, 6, 10))
		for label in BodyRegions.regions_for_side(state.side):
			var region: String = label
			var option := _text_button(region, fs(0.76), pal.ink, 400, normal, normal, chosen, 999,
				func(): _choose_region(region), "region-" + region, true, local.has(region), pal.alert)
			option.custom_minimum_size.y = 34
			flow.add_child(option)
			if focus_key == "region-" + region:
				option.grab_focus.call_deferred()


# --- Faixa de conforto e rodapé --------------------------------------------

func _build_comfort_strip() -> Control:
	var narrow := _layout == 2
	var row := _hbox(12 if narrow else 17)
	var icon := _tile("🫶", 39 if narrow else 46, pal.card, 15, pal.ink, 21 if narrow else 24)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var copy := _vbox(2)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(_label("Um apoio para a conversa.", 0.91, pal.accent_dark if not pal.dark else pal.accent, 800))
	copy.add_child(_label("Esta triagem ajuda a organizar o que você conta. Ela não faz diagnóstico nem substitui a avaliação de um profissional.",
		0.73 if narrow else 0.77, pal.muted))
	row.add_child(copy)
	var style := UiKit.box(UiKit.mix(pal.accent_soft, 64, pal.card), 19, UiKit.mix(pal.accent, 20, pal.line), 1,
		Vector4(15, 13, 15, 13) if narrow else Vector4(18, 21, 18, 21))
	var panel := _panel(style, row)
	panel.clip_contents = true
	panel.accessibility_name = "Informações importantes"
	var flower_color := UiKit.mix(pal.accent, 12, Color(pal.accent, 0))
	panel.draw.connect(func():
		var font := UiKit.symbol_font(700)
		var w := font.get_string_size("✳", HORIZONTAL_ALIGNMENT_LEFT, -1, 95).x
		panel.draw_string(font, Vector2(panel.size.x - 13 - w, panel.size.y + 27 - 8), "✳", HORIZONTAL_ALIGNMENT_LEFT, -1, 95, flower_color))
	return _margin(panel, 24)


func _build_footer() -> Control:
	var narrow := _layout == 2
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_font_override("normal_font", UiKit.font(400))
	text.add_theme_font_override("bold_font", UiKit.font(800))
	text.add_theme_font_size_override("normal_font_size", fs(0.68 if narrow else 0.72))
	text.add_theme_font_size_override("bold_font_size", fs(0.68 if narrow else 0.72))
	text.add_theme_color_override("default_color", pal.muted)
	text.text = "Triagem Acessível [b][color=#%s] · [/color][/b] feita para acolher diferentes formas de comunicação" % pal.coral.to_html(false)

	var link := LinkButton.new()
	link.text = "Ouvir a pergunta atual"
	link.underline = LinkButton.UNDERLINE_MODE_ALWAYS
	link.focus_mode = Control.FOCUS_ALL
	link.add_theme_font_override("font", UiKit.font(740))
	link.add_theme_font_size_override("font_size", fs(0.68 if narrow else 0.72))
	UiKit.font_colors(link, pal.accent)
	link.add_theme_stylebox_override("focus", _focus_ring(4))
	link.pressed.connect(_repeat_question)
	_register_focus(link, "footer-listen")
	link.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var footer: BoxContainer = _vbox(7) if narrow else _hbox(15)
	footer.add_child(text)
	footer.add_child(link)
	if narrow:
		link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return _margin(footer, 27)


# --- Botão de ajuda e tela de emergência -----------------------------------

func _build_urgent_bar() -> void:
	for child in _urgent_bar.get_children():
		_urgent_bar.remove_child(child)
		child.queue_free()
	var narrow := _layout == 2
	var bar_style := UiKit.box(Color(pal.page, 0.9), 0, Color(221 / 255.0, 231 / 255.0, 225 / 255.0, 0.84), 0,
		Vector4(12, 12 if narrow else 20, 12, 12 if narrow else 20))
	bar_style.border_width_top = 1
	_urgent_bar.add_theme_stylebox_override("panel", bar_style)

	var kid: bool = state.mode == "kid"
	var hc: bool = state.mode == "hc"
	var border_width := 3.0 if hc else (2.0 if kid else 0.0)
	var shadow := Color.WHITE if hc else Color("8e272d")
	var base := UiKit.box(Color("bb3d42"), 16, Color.WHITE, border_width)
	var normal := UiKit.with_shadow(base, shadow, Vector2(0, 5))
	var hover := UiKit.with_shadow(base, shadow, Vector2(0, 7))
	var active := UiKit.with_shadow(base, shadow, Vector2(0, 2))

	var row := _hbox(12)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(29, 29)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon_px := fs(1.0)
	icon.draw.connect(func():
		icon.draw_arc(Vector2(14.5, 14.5), 13.5, 0, TAU, 48, Color(1, 1, 1, 0.84), 2.0, true)
		var font := UiKit.font(900)
		var w := font.get_string_size("!", HORIZONTAL_ALIGNMENT_LEFT, -1, icon_px).x
		icon.draw_string(font, Vector2(14.5 - w / 2.0, 14.5 + font.get_ascent(icon_px) * 0.36), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, icon_px, Color.WHITE))
	row.add_child(icon)
	var text := _label("Preciso de ajuda agora", 1.0, Color.WHITE, 790)
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text)
	var arrow := _label("→", 1.3, Color.WHITE, 700, false)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	var content := _margin(row, 9, 17, 9, 17)
	content.custom_minimum_size.y = 51 if narrow else 55
	_urgent_button = _rich_button(content, normal, hover, active, 16, func(): dispatch({"type": "OPEN_HELP"}),
		"Preciso de ajuda agora", false, false, "urgent")
	var width := minf(650, _view_width - (24 if narrow else 40))
	_urgent_bar.add_child(_centered(_urgent_button, width))


func _build_overlay() -> void:
	for child in _overlay.get_children():
		_overlay.remove_child(child)
		child.queue_free()
	var background := ColorRect.new()
	background.color = Color("aa292e")
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var dialog := _vbox(0)
	dialog.alignment = BoxContainer.ALIGNMENT_CENTER
	dialog.custom_minimum_size.x = minf(560, _view_width - 48)
	dialog.accessibility_name = "PRECISO DE AJUDA"
	center.add_child(dialog)

	var symbol := Control.new()
	symbol.custom_minimum_size = Vector2(84, 84)
	symbol.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	symbol.draw.connect(func():
		symbol.draw_arc(Vector2(42, 42), 40.5, 0, TAU, 64, Color.WHITE, 3.0, true)
		var font := UiKit.font(900)
		var w := font.get_string_size("!", HORIZONTAL_ALIGNMENT_LEFT, -1, 53).x
		symbol.draw_string(font, Vector2(42 - w / 2.0, 42 + font.get_ascent(53) * 0.36), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 53, Color.WHITE))
	dialog.add_child(symbol)

	var kicker := _label("MOSTRE ESTA MENSAGEM", 0.68, Color("ffd9ca"), 850, true, 1)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialog.add_child(_margin(kicker, 28))
	var title_px := int(clampf(_view_width * 0.08, 36.8, 72))
	var title := _label_px("PRECISO DE AJUDA", title_px, Color.WHITE, 900, true, -int(title_px * 0.04))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.accessibility_live = AccessibilityServer.LIVE_ASSERTIVE
	dialog.add_child(_margin(title, 8, 0, 8, 0))
	var message := _label("Mostre esta tela a um profissional de saúde ou levante a mão.", 1.12, Color.WHITE)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.custom_minimum_size.x = minf(430, _view_width - 48)
	message.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dialog.add_child(_margin(message, 12, 0, 25, 0))

	var close_style := UiKit.box(Color.WHITE, 999, Color.TRANSPARENT, 0, Vector4(8, 24, 8, 24))
	_overlay_close = _text_button("Voltar", fs(1.0), Color("8f2026"), 820, close_style, close_style, close_style, 999,
		func(): dispatch({"type": "CLOSE_HELP"}))
	_overlay_close.add_theme_stylebox_override("focus", UiKit.focus_ring(Color.WHITE, 999))
	_overlay_close.custom_minimum_size = Vector2(190, 52)
	_overlay_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dialog.add_child(_overlay_close)


func _update_overlay() -> void:
	var open: bool = state.help_open
	if open and not _overlay.visible:
		_overlay.modulate.a = 0.0
		create_tween().tween_property(_overlay, "modulate:a", 1.0, 0.25).set_ease(Tween.EASE_OUT)
	_overlay.visible = open
	# Enquanto a tela de ajuda está aberta, o restante não recebe foco nem cliques (como aria-modal).
	var behavior := Control.FOCUS_BEHAVIOR_DISABLED if open else Control.FOCUS_BEHAVIOR_INHERITED
	_scroll.focus_behavior_recursive = behavior
	_urgent_bar.focus_behavior_recursive = behavior
