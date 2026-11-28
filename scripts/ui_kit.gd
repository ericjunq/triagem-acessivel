class_name UiKit
extends RefCounted
## Paletas, fontes e estilos. Equivale às variáveis e classes de `src/index.css`.

const LIGHT := {
	"page": Color("f5f8f6"), "ink": Color("173c34"), "muted": Color("58736b"), "card": Color("ffffff"),
	"line": Color("dce8e2"), "accent": Color("187b62"), "accent_dark": Color("125c4c"),
	"accent_soft": Color("e7f4ed"), "coral": Color("e46b58"), "sun": Color("f6bd68"),
	"key_shadow": Color("d9e7df"), "alert": Color("b6383c"), "radius": 26, "dark": false,
}
const DARK := {
	"page": Color("10251f"), "ink": Color("e9f4ed"), "muted": Color("b2c7ba"), "card": Color("19332b"),
	"line": Color("3a5549"), "accent": Color("89d1b4"), "accent_dark": Color("12392e"),
	"accent_soft": Color("25473a"), "coral": Color("ff9a85"), "sun": Color("ffd68f"),
	"key_shadow": Color("0c1a16"), "alert": Color("ff7b78"), "radius": 26, "dark": true,
}
const KID := {
	"page": Color("fff5d8"), "ink": Color("332957"), "muted": Color("5e557c"), "card": Color("ffffff"),
	"line": Color("ded5fa"), "accent": Color("734bd1"), "accent_dark": Color("5431a7"),
	"accent_soft": Color("efe9ff"), "coral": Color("e36193"), "sun": Color("ffd56b"),
	"key_shadow": Color("e3d8fa"), "alert": Color("b6383c"), "radius": 32, "dark": false,
}
const HIGH_CONTRAST := {
	"page": Color("000000"), "ink": Color("ffffff"), "muted": Color("ffffff"), "card": Color("000000"),
	"line": Color("ffffff"), "accent": Color("ffe600"), "accent_dark": Color("000000"),
	"accent_soft": Color("191900"), "coral": Color("ffe600"), "sun": Color("ffe600"),
	"key_shadow": Color("ffffff"), "alert": Color("ffe600"), "radius": 10, "dark": true,
}

static var _fonts := {}
static var _base_fonts := {}


## Resolve a paleta como a cascata do CSS: modo Criança/Alto contraste vencem o tema.
static func palette_for(mode: String, theme: String) -> Dictionary:
	var dark := theme == "dark" or (theme == "auto" and DisplayServer.is_dark_mode())
	if mode == "hc":
		return HIGH_CONTRAST
	if mode == "kid":
		var kid := KID.duplicate()
		if theme == "dark":
			kid.alert = DARK.alert
		return kid
	return DARK if dark else LIGHT


## Equivale a `color-mix(in srgb, a pct%, b)`.
static func mix(a: Color, pct: float, b: Color) -> Color:
	return b.lerp(a, pct / 100.0)


static func _load_base(path: String) -> FontFile:
	if not _base_fonts.has(path):
		_base_fonts[path] = load(path)
	return _base_fonts[path]


## Fonte do texto: Noto Sans com emoji colorido e símbolos como alternativas.
## weight: 400 normal, 700 negrito, 800+ extra negrito.
static func font(weight: int = 400, spacing := 0) -> Font:
	var key := "%d:%d" % [weight, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var emoji := _load_base("res://fonts/NotoColorEmoji.ttf")
	var symbols := _load_base("res://fonts/DejaVuSans.ttf")
	var base := _load_base("res://fonts/NotoSans-Bold.ttf" if weight >= 700 else "res://fonts/NotoSans-Regular.ttf")
	if base.fallbacks.is_empty():
		base.fallbacks = [emoji, symbols]
	var variation := FontVariation.new()
	variation.base_font = base
	variation.fallbacks = [emoji, symbols]
	if weight >= 800:
		variation.variation_embolden = 0.45 if weight >= 850 else 0.3
	variation.spacing_glyph = spacing
	_fonts[key] = variation
	return variation


## Fonte para os símbolos decorativos (✳ ✦ ♡ ◖) em vez de emoji colorido.
static func symbol_font(weight: int = 700) -> Font:
	var key := "symbol:%d" % weight
	if _fonts.has(key):
		return _fonts[key]
	var variation := FontVariation.new()
	variation.base_font = _load_base("res://fonts/DejaVuSans.ttf")
	variation.fallbacks = [_load_base("res://fonts/NotoSans-Regular.ttf"), _load_base("res://fonts/NotoColorEmoji.ttf")]
	if weight >= 700:
		variation.variation_embolden = 0.6
	_fonts[key] = variation
	return variation


static func box(bg: Color, radius: float = 0, border: Color = Color.TRANSPARENT, border_width: float = 0,
		padding := Vector4(-1, -1, -1, -1)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(int(radius))
	style.corner_detail = 10
	style.anti_aliasing = true
	if border_width > 0:
		style.border_color = border
		style.set_border_width_all(int(ceil(border_width)))
	if padding.x >= 0:
		# Vector4(top, right, bottom, left), como no CSS.
		style.content_margin_top = padding.x
		style.content_margin_right = padding.y
		style.content_margin_bottom = padding.z
		style.content_margin_left = padding.w
	return style


## Sombra "de tecla" (0 Npx 0 cor) ou difusa.
static func with_shadow(style: StyleBoxFlat, color: Color, offset: Vector2, blur := 1) -> StyleBoxFlat:
	var copy := style.duplicate() as StyleBoxFlat
	copy.shadow_color = color
	copy.shadow_offset = offset
	copy.shadow_size = blur
	return copy


## Contorno de foco (outline 3px coral, offset 4px).
static func focus_ring(color: Color, radius: float, offset := 4.0, width := 3.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = color
	style.set_border_width_all(int(width))
	style.set_corner_radius_all(int(radius + offset + width))
	style.set_expand_margin_all(offset + width)
	style.corner_detail = 10
	style.anti_aliasing = true
	return style


static func empty_box() -> StyleBoxEmpty:
	return StyleBoxEmpty.new()


## Aplica o mesmo conjunto de estilos a todos os estados de um botão.
static func button_styles(button: Button, normal: StyleBox, hover: StyleBox = null, pressed: StyleBox = null,
		disabled: StyleBox = null, focus: StyleBox = null) -> void:
	var hover_box := hover if hover else normal
	var pressed_box := pressed if pressed else normal
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover_box)
	button.add_theme_stylebox_override("pressed", pressed_box)
	button.add_theme_stylebox_override("hover_pressed", pressed_box)
	button.add_theme_stylebox_override("disabled", disabled if disabled else normal)
	button.add_theme_stylebox_override("focus", focus if focus else empty_box())


static func font_colors(control: Control, color: Color, pressed: Color = Color(0, 0, 0, 0), disabled: Color = Color(0, 0, 0, 0)) -> void:
	var pressed_color := pressed if pressed.a > 0 else color
	control.add_theme_color_override("font_color", color)
	control.add_theme_color_override("font_hover_color", color)
	control.add_theme_color_override("font_focus_color", color)
	control.add_theme_color_override("font_pressed_color", pressed_color)
	control.add_theme_color_override("font_hover_pressed_color", pressed_color)
	control.add_theme_color_override("font_disabled_color", disabled if disabled.a > 0 else color)
