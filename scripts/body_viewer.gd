class_name BodyViewer
extends SubViewportContainer
## Modelo humano 3D interativo. Equivalente a `src/ThreeBodyCanvas.tsx`, com melhorias:
## - arrastar na horizontal gira a figura; na vertical inclina a câmera (ver de cima/de baixo);
## - roda do mouse / pinça amplia em direção ao ponteiro; botão direito ou dois dedos deslocam;
## - atalhos de vista (corpo inteiro, cabeça, tronco, braços, pernas, pés);
## - passar o mouse realça a região e mostra o nome; tocar/clicar marca a região.
## As regiões são pintadas direto nos vértices da malha: a área destacada é exatamente a área clicável.

signal angle_committed(angle: float)
signal region_clicked(label: String)
signal zoom_changed(zoom: float)

const MODEL_PATH := "res://models/makehuman-body.obj"
const EYES_PATH := "res://models/makehuman-eyes.obj"
const SKIN_COLOR := Color("eaa98a")      # tom de "boneco": claro, quente e suave
const CONTRAST_SKIN := Color("8a8a8a")   # cinza: contrasta com o fundo preto e com as marcas amarelas
## Roupinha (camiseta, bermuda, tênis) e cabelo, na ordem de BodyRegions.Clothing a partir de SHIRT.
const CLOTHES := [Color("ffd25e"), Color("5b8def"), Color("f7f7fb"), Color("6b4429")]
const CONTRAST_CLOTHES := [Color("b0b0b0"), Color("666666"), Color("d6d6d6"), Color("5a5a5a")]
const BLUSH_COLOR := Color("f08a8a")
const BLUSH_CENTERS: Array[Vector2] = [Vector2(0.062, 3.125), Vector2(-0.062, 3.125)]
const BLUSH_RADIUS := 0.034
const OUTLINE_COLOR := Color("4a3a5c")   # contorno de desenho animado
const SMILE_COLOR := Color("9c3d50")
## Vermelho forte para as regiões marcadas (bem visível sobre qualquer tom de pele e iluminação).
const PAIN_COLOR := Color("d42a2a")
const MARK_GLOW := 0.36     # brilho próprio das regiões marcadas (não somem na sombra)
const SELECTED_WEIGHT := 1.0
const HOVER_WEIGHT := 0.35
const CONTRAST_COLOR := Color("ffe600")
const DRAG_THRESHOLD := 5.0
const DEGREES_PER_PIXEL := 0.75
const PITCH_PER_PIXEL := 0.3

const CAMERA_DISTANCE := 6.6
const BASE_FOV := 32.0
const BASE_FOCUS := Vector3(0, 1.72, -0.15)
const BASE_PITCH := 6.0
const MIN_PITCH := -15.0
const MAX_PITCH := 70.0
const MIN_ZOOM := 1.0
const MAX_ZOOM := 4.0
const WHEEL_STEP := 1.15

## Atalhos de vista: zoom, foco (x, y) e inclinação da câmera em graus.
const VIEWS := {
	"full": {"label": "Corpo inteiro", "zoom": 1.0, "focus": Vector2(0, 1.72), "pitch": 6.0},
	"head": {"label": "Cabeça", "zoom": 3.4, "focus": Vector2(0, 3.1), "pitch": 4.0},
	"torso": {"label": "Tronco", "zoom": 2.1, "focus": Vector2(0, 2.3), "pitch": 6.0},
	"arms": {"label": "Braços", "zoom": 1.55, "focus": Vector2(0, 2.4), "pitch": 6.0},
	"legs": {"label": "Pernas", "zoom": 1.8, "focus": Vector2(0, 0.95), "pitch": 14.0},
	"feet": {"label": "Pés", "zoom": 3.2, "focus": Vector2(0, 0.14), "pitch": 42.0},
}

var _viewport: SubViewport
var _camera: Camera3D
var _rotation_root: Node3D
var _body: Node3D
var _body_mesh_instance: MeshInstance3D
var _eyes_instance: MeshInstance3D
var _skin_material: ShaderMaterial
var _status_label: Label
var _hover_chip: PanelContainer
var _hover_label: Label

var _base_vertices: PackedVector3Array
var _base_normals: PackedVector3Array
var _base_arrays: Array
var _indices: PackedInt32Array
var _vertex_regions: PackedInt32Array      # índice em _region_names para cada vértice
var _vertex_clothing: PackedByteArray      # BodyRegions.Clothing de cada vértice
var _vertex_blush: PackedFloat32Array      # 0..1, bochechas rosadas
var _outline_material: ShaderMaterial
var _smile_instance: MeshInstance3D
var _smile_material: StandardMaterial3D
var _region_names: Array[String] = []
var _region_index := {}                    # nome -> índice
var _neighbor_offsets: PackedInt32Array    # vizinhos de cada vértice (formato CSR)
var _neighbors: PackedInt32Array
var _shaped_vertices := {}                 # gender -> PackedVector3Array
var _shaped_normals := {}                  # gender -> PackedVector3Array
var _triangle_meshes := {}                 # gender -> TriangleMesh
var _body_mesh: ArrayMesh
var _loading := true

var _angle := 0.0
var _zoom := 1.0
var _focus := BASE_FOCUS
var _pitch := BASE_PITCH
var _gender := "female"
var _mode := "std"
var _side := "front"
var _selected: Array = []
var _hovered := ""
var _view_tween: Tween

var _pointer_down := false
var _pointer_button := MOUSE_BUTTON_LEFT
var _pointer_start := Vector2.ZERO
var _pointer_last := Vector2.ZERO
var _pointer_start_angle := 0.0
var _pointer_moved := false


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(0, 470)
	_region_names = BodyRegions.all_regions()
	for i in _region_names.size():
		_region_index[_region_names[i]] = i
	_build_scene()
	resized.connect(_update_camera)
	mouse_exited.connect(func(): _set_hovered(""))


func _ready() -> void:
	ResourceLoader.load_threaded_request(MODEL_PATH, "Mesh")
	set_process(true)


func _process(_delta: float) -> void:
	if not _loading:
		set_process(false)
		return
	var status := ResourceLoader.load_threaded_get_status(MODEL_PATH)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_loading = false
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		_show_error("Não foi possível carregar o modelo 3D. Verifique os arquivos do app e tente novamente.")
		return
	var mesh := ResourceLoader.load_threaded_get(MODEL_PATH) as Mesh
	if mesh == null or mesh.get_surface_count() == 0:
		_show_error("O arquivo 3D não contém a malha do corpo esperada.")
		return
	_base_arrays = mesh.surface_get_arrays(0)
	_base_vertices = _base_arrays[Mesh.ARRAY_VERTEX]
	_base_normals = _base_arrays[Mesh.ARRAY_NORMAL]
	_indices = _base_arrays[Mesh.ARRAY_INDEX]
	_label_vertices()
	_build_adjacency()
	_status_label.visible = false
	_body_mesh_instance.visible = true
	_eyes_instance.visible = true
	_apply_shape()


# --- Cena ----------------------------------------------------------------------

func _build_scene() -> void:
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.handle_input_locally = false
	_viewport.size = Vector2i(500, 470)
	add_child(_viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("d8cfe0")
	environment.ambient_light_energy = 0.4
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.0
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# Web e aparelhos antigos: a luz é calculada de outro jeito e "estoura" a pele.
		environment.tonemap_exposure = 0.78
		environment.ambient_light_energy = 0.3
	# Oclusão ambiente: dá volume a dobras (axilas, joelhos, dedos, rosto).
	# O renderizador Mobile (Android/iOS) não tem SSAO; evita o aviso.
	environment.ssao_enabled = RenderingServer.get_current_rendering_method() != "mobile"
	environment.ssao_radius = 0.35
	environment.ssao_intensity = 1.6
	environment.ssao_power = 1.4
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	_viewport.add_child(world_environment)

	_camera = Camera3D.new()
	_camera.fov = BASE_FOV
	_camera.near = 0.05
	_camera.far = 50.0
	_viewport.add_child(_camera)

	# Luz principal (com sombra suave), de preenchimento e de contorno.
	var key := _add_light(Color("fff0e4"), 1.35, Vector3(-4.2, 5.0, 3.6))
	key.shadow_enabled = true
	key.shadow_blur = 2.5
	key.shadow_opacity = 0.75
	key.directional_shadow_max_distance = 14.0
	_add_light(Color("d6e4f0"), 0.38, Vector3(4.5, 1.5, 3.0))
	_add_light(Color("ffffff"), 0.6, Vector3(1.5, 4, -4))

	# Chão: disco suave + "apanhador" de sombra (só a sombra dos pés aparece).
	var floor_disc := MeshInstance3D.new()
	floor_disc.mesh = _disc_mesh(1.1, 64)
	floor_disc.material_override = _unshaded_material(Color(Color("315e4e"), 0.12))
	floor_disc.rotation.x = -PI / 2.0
	floor_disc.position.y = -0.02
	_viewport.add_child(floor_disc)
	var shadow_catcher := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4, 4)
	shadow_catcher.mesh = plane
	var catcher_material := StandardMaterial3D.new()
	catcher_material.shadow_to_opacity = true
	catcher_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	catcher_material.albedo_color = Color(0.05, 0.12, 0.1, 1)
	shadow_catcher.material_override = catcher_material
	shadow_catcher.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow_catcher.position.y = -0.01
	_viewport.add_child(shadow_catcher)

	_rotation_root = Node3D.new()
	_viewport.add_child(_rotation_root)
	_body = Node3D.new()
	_rotation_root.add_child(_body)

	# Pele com sombreamento de desenho; a cor (roupa, bochechas e destaque) vem das cores dos vértices.
	_skin_material = _skin_shader_material()
	_outline_material = _outline_shader_material()
	_skin_material.next_pass = _outline_material

	_body_mesh_instance = MeshInstance3D.new()
	_body_mesh_instance.material_override = _skin_material
	_body_mesh_instance.visible = false
	_body.add_child(_body_mesh_instance)

	_eyes_instance = MeshInstance3D.new()
	_eyes_instance.mesh = load(EYES_PATH)
	# Os olhos realistas ficam da cor da pele (só "pálpebras"); quem aparece são os olhos de botão.
	var eyelids := StandardMaterial3D.new()
	eyelids.albedo_color = SKIN_COLOR.darkened(0.08)
	eyelids.roughness = 0.9
	_eyes_instance.material_override = eyelids
	_eyes_instance.visible = false
	_body.add_child(_eyes_instance)

	# Olhos de botão (pretos, com brilho) na frente dos olhos do modelo.
	_add_button_eyes()

	# Sorriso: um traço curvo sobre a boca, montado depois que a figura carrega.
	_smile_material = StandardMaterial3D.new()
	_smile_material.albedo_color = SMILE_COLOR
	_smile_material.roughness = 0.6
	_smile_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_smile_instance = MeshInstance3D.new()
	_smile_instance.material_override = _smile_material
	_smile_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smile_instance.visible = false
	_body.add_child(_smile_instance)

	_status_label = Label.new()
	_status_label.text = "Carregando modelo 3D..."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	_status_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_label.accessibility_live = AccessibilityServer.LIVE_POLITE
	add_child(_status_label)

	# Etiqueta com o nome da região sob o ponteiro.
	_hover_chip = PanelContainer.new()
	_hover_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_chip.position = Vector2(12, 12)
	_hover_chip.visible = false
	_hover_label = Label.new()
	_hover_chip.add_child(_hover_label)
	add_child(_hover_chip)
	set_theme_colors(Color.WHITE, Color("173c34"), Color("dce8e2"), 14)

	_update_camera()


## Cores e tamanho de letra da etiqueta de região (seguem o tema da página).
func set_theme_colors(card: Color, ink: Color, line: Color, font_size: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(card, 0.94)
	style.border_color = line
	style.set_border_width_all(1)
	style.set_corner_radius_all(999)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	_hover_chip.add_theme_stylebox_override("panel", style)
	_hover_label.add_theme_color_override("font_color", ink)
	_hover_label.add_theme_font_size_override("font_size", font_size)
	_hover_label.add_theme_font_override("font", UiKit.font(700))


func _add_light(color: Color, energy: float, from: Vector3) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.light_color = color
	light.light_energy = energy
	_viewport.add_child(light)
	light.look_at_from_position(from, Vector3.ZERO, Vector3.UP)
	return light


func _unshaded_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material


## Pele: cor (com as marcas) vem dos vértices em sRGB; o alfa do vértice é a intensidade da marca,
## que vira brilho próprio para o vermelho continuar forte mesmo nas partes em sombra.
func _skin_shader_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_back;
uniform vec3 mark_color : source_color = vec3(0.83, 0.16, 0.16);
uniform float mark_glow = 0.5;
uniform bool convert_srgb = true;
vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
void fragment() {
	float mark = COLOR.a;
	ALBEDO = convert_srgb ? srgb_to_linear(COLOR.rgb) : COLOR.rgb;
	ROUGHNESS = 0.9;
	EMISSION = mark_color * mark * mark_glow;
}
// Sombreamento de desenho animado: duas faixas suaves de luz e um brilho na borda,
// em vez da pele realista (aparência de boneco de massinha).
void light() {
	float ndl = dot(NORMAL, LIGHT);
	float bands = smoothstep(-0.1, 0.12, ndl) * 0.5 + smoothstep(0.42, 0.58, ndl) * 0.5;
	float shade = mix(0.55, 1.0, ATTENUATION);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * 0.3;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (bands * shade * 0.72 + rim * bands);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("mark_color", PAIN_COLOR)
	material.set_shader_parameter("mark_glow", MARK_GLOW)
	# No renderizador Compatibility (web/aparelhos antigos) a cor do vértice já chega convertida.
	material.set_shader_parameter("convert_srgb", RenderingServer.get_current_rendering_method() != "gl_compatibility")
	return material


## Contorno de desenho: a malha um pouco "inflada", vista por dentro, numa cor escura.
func _outline_shader_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled;
uniform vec3 outline_color : source_color = vec3(0.29, 0.23, 0.36);
uniform float width = 0.007;
void vertex() { VERTEX += NORMAL * width; }
void fragment() { ALBEDO = outline_color; }
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("outline_color", OUTLINE_COLOR)
	return material


## Disco de raio `radius` no plano XY voltado para +Z.
static func _disc_mesh(radius: float, segments: int) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.BACK)
	for i in segments:
		var a := TAU * i / segments
		var b := TAU * (i + 1) / segments
		surface.add_vertex(Vector3.ZERO)
		surface.add_vertex(Vector3(cos(b), sin(b), 0) * radius)
		surface.add_vertex(Vector3(cos(a), sin(a), 0) * radius)
	return surface.commit()


func _show_error(message: String) -> void:
	push_error(message)
	_status_label.text = message
	_status_label.visible = true
	_status_label.add_theme_color_override("font_color", Color("b6383c"))


# --- Estado ------------------------------------------------------------------

## Atualiza a figura a partir do estado da triagem.
func sync(state: Dictionary) -> void:
	var shape_changed: bool = state.gender != _gender
	var colors_changed: bool = state.answers.local != _selected or state.mode != _mode
	_angle = state.angle
	_gender = state.gender
	_side = state.side
	_mode = state.mode
	_selected = state.answers.local.duplicate()
	if not is_equal_approx(state.figure_zoom, _zoom):
		if size.x > 1 and size.y > 1:
			_zoom_at(size / 2.0, float(state.figure_zoom) / _zoom, false)
		else:
			_zoom = clampf(state.figure_zoom, MIN_ZOOM, MAX_ZOOM)
			_update_camera()

	_rotation_root.rotation.y = deg_to_rad(_angle)
	if shape_changed:
		_apply_shape()
	elif colors_changed:
		_refresh_colors()

	accessibility_name = "Modelo corporal 3D %s, vista %s. Arraste para os lados para girar e para cima ou para baixo para inclinar. Use a roda do mouse ou pinça para aproximar e toque em uma região para marcar a dor." % [
		"feminino" if _gender == "female" else "masculino",
		"frontal" if _side == "front" else "posterior",
	]


## Classifica cada vértice da malha base uma única vez.
func _label_vertices() -> void:
	_vertex_regions.resize(_base_vertices.size())
	_vertex_clothing.resize(_base_vertices.size())
	_vertex_blush.resize(_base_vertices.size())
	for i in _base_vertices.size():
		var p := _base_vertices[i]
		var label := BodyRegions.classify(p, _base_normals[i])
		_vertex_regions[i] = _region_index.get(label, -1)
		_vertex_clothing[i] = BodyRegions.clothing(p, label, _base_normals[i])
		# Bochechas rosadas: manchas suaves dos dois lados do nariz.
		var blush := 0.0
		if _base_normals[i].z > 0.2:
			for cheek in BLUSH_CENTERS:
				var d := Vector2(p.x - cheek.x, (p.y - cheek.y) * 1.3).length()
				blush = maxf(blush, 1.0 - smoothstep(0.012, BLUSH_RADIUS, d))
		_vertex_blush[i] = blush


## Lista de vizinhos de cada vértice (para suavizar as bordas do destaque).
func _build_adjacency() -> void:
	var count := _base_vertices.size()
	var sets: Array[Dictionary] = []
	sets.resize(count)
	for i in count:
		sets[i] = {}
	for f in range(0, _indices.size(), 3):
		var a := _indices[f]
		var b := _indices[f + 1]
		var c := _indices[f + 2]
		sets[a][b] = true; sets[a][c] = true
		sets[b][a] = true; sets[b][c] = true
		sets[c][a] = true; sets[c][b] = true
	_neighbor_offsets.resize(count + 1)
	var flat := PackedInt32Array()
	for i in count:
		_neighbor_offsets[i] = flat.size()
		for n in sets[i]:
			flat.append(n)
	_neighbor_offsets[count] = flat.size()
	_neighbors = flat


## Suaviza a intensidade do destaque perto das bordas (só nos vértices afetados).
func _smooth_weights(weights: PackedFloat32Array, iterations: int) -> PackedFloat32Array:
	if _neighbors.is_empty():
		return weights
	var active := {}
	for i in weights.size():
		if weights[i] > 0.0:
			active[i] = true
	for iteration in iterations:
		# Inclui a faixa de vizinhos ao redor das áreas destacadas.
		var band := active.duplicate()
		for i in active:
			for k in range(_neighbor_offsets[i], _neighbor_offsets[i + 1]):
				band[_neighbors[k]] = true
		var result := weights.duplicate()
		for i in band:
			var start := _neighbor_offsets[i]
			var end := _neighbor_offsets[i + 1]
			if end == start:
				continue
			var total := 0.0
			for k in range(start, end):
				total += weights[_neighbors[k]]
			result[i] = weights[i] * 0.5 + total / (end - start) * 0.5
		weights = result
		active = band
	return weights


## Quantidade de vértices por região (usado nos testes).
func region_vertex_counts() -> Dictionary:
	var counts := {}
	for index in _vertex_regions:
		if index >= 0:
			var name: String = _region_names[index]
			counts[name] = counts.get(name, 0) + 1
	return counts


## Ajusta ombros, cintura e quadris conforme a figura escolhida (como `reshapeBody`).
func _apply_shape() -> void:
	if _base_vertices.is_empty():
		return
	if not _shaped_vertices.has(_gender):
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		vertices.resize(_base_vertices.size())
		normals.resize(_base_vertices.size())
		for i in _base_vertices.size():
			var v := _base_vertices[i]
			var factor := BodyRegions.width_factor(v.y, _gender)
			vertices[i] = Vector3(v.x * factor, v.y, v.z)
			var n := _base_normals[i]
			normals[i] = Vector3(n.x / factor, n.y, n.z).normalized()
		_shaped_vertices[_gender] = vertices
		_shaped_normals[_gender] = normals
		var faces := PackedVector3Array()
		faces.resize(_indices.size())
		for i in _indices.size():
			faces[i] = vertices[_indices[i]]
		var triangle_mesh := TriangleMesh.new()
		triangle_mesh.create_from_faces(faces)
		_triangle_meshes[_gender] = triangle_mesh
	_build_smile()
	_refresh_colors()


## Olhos grandes e redondos de personagem; acompanham a largura da cabeça junto com os olhos do modelo.
func _add_button_eyes() -> void:
	var black := StandardMaterial3D.new()
	black.albedo_color = Color("1d1626")
	black.roughness = 0.25
	black.metallic_specular = 0.8
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color.WHITE
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 24
		sphere.rings = 12
		eye.mesh = sphere
		eye.material_override = black
		eye.scale = Vector3(0.021, 0.026, 0.012)
		eye.position = Vector3(0.046 * side, 3.204, 0.069)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_eyes_instance.add_child(eye)
		for spot in [[Vector3(-0.006, 0.009, 0.0095), 0.0055], [Vector3(0.006, -0.008, 0.0085), 0.0028]]:
			var shine := MeshInstance3D.new()
			var dot := SphereMesh.new()
			dot.radius = spot[1]
			dot.height = spot[1] * 2.0
			dot.radial_segments = 12
			dot.rings = 6
			shine.mesh = dot
			shine.material_override = white
			shine.position = eye.position + spot[0]
			shine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_eyes_instance.add_child(shine)


## Sorriso: tubo fino que acompanha a superfície da boca, com os cantos para cima.
func _build_smile() -> void:
	var triangles: TriangleMesh = _triangle_meshes.get(_gender)
	if triangles == null:
		return
	var path := PackedVector3Array()
	var segments := 16
	for k in segments + 1:
		var x := lerpf(-0.043, 0.043, float(k) / segments)
		var y := 3.066 + 17.0 * x * x
		var hit := triangles.intersect_ray(Vector3(x, y, 0.6), Vector3.FORWARD)
		if hit.is_empty():
			continue
		path.append(hit.position + Vector3(0, 0, 0.0025))
	if path.size() < 4:
		_smile_instance.visible = false
		return
	var radius := 0.0048
	var sides := 6
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array[PackedVector3Array] = []
	for k in path.size():
		var tangent := (path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]).normalized()
		var up := Vector3.BACK.cross(tangent).normalized()
		var side := tangent.cross(up).normalized()
		# Pontas mais finas, como um traço de caneta.
		var taper := 1.0 - pow(absf(float(k) / (path.size() - 1) * 2.0 - 1.0), 4.0) * 0.6
		var ring := PackedVector3Array()
		for s in sides:
			var a := TAU * s / sides
			ring.append(path[k] + (up * cos(a) + side * sin(a)) * radius * taper)
		rings.append(ring)
	for k in rings.size() - 1:
		for s in sides:
			var a := rings[k][s]
			var b := rings[k][(s + 1) % sides]
			var c := rings[k + 1][s]
			var d := rings[k + 1][(s + 1) % sides]
			for v in [a, c, b, b, c, d]:
				surface.add_vertex(v)
	surface.generate_normals()
	_smile_instance.mesh = surface.commit()
	_smile_instance.visible = not _loading


## Pinta pele, regiões marcadas e a região sob o ponteiro nas cores dos vértices.
func _refresh_colors() -> void:
	if not _shaped_vertices.has(_gender):
		return
	var hc := _mode == "hc"
	var skin := CONTRAST_SKIN if hc else SKIN_COLOR
	var mark := CONTRAST_COLOR if hc else PAIN_COLOR
	var whole := _selected.has(Domain.WHOLE_BODY)
	var region_tint := PackedFloat32Array()
	region_tint.resize(_region_names.size())
	for label in _selected:
		if _region_index.has(label):
			region_tint[_region_index[label]] = SELECTED_WEIGHT
	if _hovered != "" and _region_index.has(_hovered):
		var i: int = _region_index[_hovered]
		region_tint[i] = maxf(region_tint[i], HOVER_WEIGHT)
	_skin_material.set_shader_parameter("mark_color", mark)
	_skin_material.set_shader_parameter("mark_glow", 0.25 if hc else MARK_GLOW)
	_outline_material.set_shader_parameter("outline_color", Color.WHITE if hc else OUTLINE_COLOR)
	var clothes: Array = CONTRAST_CLOTHES if hc else CLOTHES
	var palette: Array[Color] = [skin, clothes[0], clothes[1], clothes[2], clothes[3]]
	if whole:
		for k in palette.size():
			palette[k] = palette[k].lerp(mark, 0.45)
	var blush_color := skin if hc else BLUSH_COLOR
	var base_glow := 0.3 if whole else 0.0
	var weights := PackedFloat32Array()
	weights.resize(_vertex_regions.size())
	for i in _vertex_regions.size():
		var r := _vertex_regions[i]
		if r >= 0:
			weights[i] = region_tint[r]
	weights = _smooth_weights(weights, 2)
	var colors := PackedColorArray()
	colors.resize(_vertex_regions.size())
	for i in _vertex_regions.size():
		var w := weights[i]
		var base: Color = palette[_vertex_clothing[i]]
		if _vertex_blush[i] > 0.0:
			base = base.lerp(blush_color, _vertex_blush[i] * 0.55)
		var color := base.lerp(mark, w)
		color.a = maxf(w, base_glow)
		colors[i] = color

	var arrays := _base_arrays.duplicate()
	arrays[Mesh.ARRAY_VERTEX] = _shaped_vertices[_gender]
	arrays[Mesh.ARRAY_NORMAL] = _shaped_normals[_gender]
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TANGENT] = null
	if _body_mesh == null:
		_body_mesh = ArrayMesh.new()
	_body_mesh.clear_surfaces()
	_body_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_body_mesh_instance.mesh = _body_mesh
	# Os olhos acompanham a largura da cabeça da figura.
	_eyes_instance.scale = Vector3(BodyRegions.width_factor(3.2, _gender), 1, 1)


func _set_hovered(label: String) -> void:
	if label == _hovered:
		return
	_hovered = label
	if label == "":
		_hover_chip.visible = false
	else:
		var marked := _selected.has(label)
		_hover_label.text = label + ("  ✓ marcada" if marked else "")
		_hover_chip.visible = true
		_hover_chip.reset_size()
	_refresh_colors()


# --- Câmera --------------------------------------------------------------------

func _half_height(zoom: float) -> float:
	return CAMERA_DISTANCE * tan(deg_to_rad(BASE_FOV / 2.0)) / zoom


func _update_camera() -> void:
	if _camera == null:
		return
	_focus.x = clampf(_focus.x, -1.1, 1.1)
	_focus.y = clampf(_focus.y, 0.0, 3.5)
	_pitch = clampf(_pitch, MIN_PITCH, MAX_PITCH)
	_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(BASE_FOV / 2.0)) / _zoom))
	var p := deg_to_rad(_pitch)
	var offset := Vector3(0, sin(p), cos(p)) * CAMERA_DISTANCE
	_camera.look_at_from_position(_focus + offset, _focus, Vector3.UP)


## Ponto (no plano de foco) sob uma posição da tela.
func _point_under(screen_position: Vector2) -> Vector3:
	var viewport_position := screen_position * Vector2(_viewport.size) / size
	return _camera.project_position(viewport_position, CAMERA_DISTANCE)


## Amplia mantendo fixo o ponto sob `screen_position`.
func _zoom_at(screen_position: Vector2, factor: float, emit := true) -> void:
	var new_zoom := clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(new_zoom, _zoom):
		return
	var before := _point_under(screen_position)
	_zoom = new_zoom
	_update_camera()
	var after := _point_under(screen_position)
	_focus += before - after
	if is_equal_approx(_zoom, MIN_ZOOM):
		_focus = Vector3(BASE_FOCUS.x, BASE_FOCUS.y, BASE_FOCUS.z)
	_update_camera()
	if emit:
		zoom_changed.emit(_zoom)


func _pan(delta_pixels: Vector2) -> void:
	var units_per_pixel := 2.0 * _half_height(_zoom) / maxf(size.y, 1.0)
	var basis := _camera.global_transform.basis
	_focus += (-basis.x * delta_pixels.x + basis.y * delta_pixels.y) * units_per_pixel
	_update_camera()


## Anima a câmera até um dos atalhos de `VIEWS`.
func show_view(view_id: String) -> void:
	if not VIEWS.has(view_id):
		return
	var view: Dictionary = VIEWS[view_id]
	var target_focus := Vector3(view.focus.x, view.focus.y, BASE_FOCUS.z)
	if _view_tween:
		_view_tween.kill()
	_view_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_view_tween.tween_method(func(v: float): _zoom = v; _update_camera(), _zoom, float(view.zoom), 0.4)
	_view_tween.tween_method(func(v: Vector3): _focus = v; _update_camera(), _focus, target_focus, 0.4)
	_view_tween.tween_method(func(v: float): _pitch = v; _update_camera(), _pitch, float(view.pitch), 0.4)
	_view_tween.chain().tween_callback(func(): zoom_changed.emit(_zoom))


## Define a vista diretamente (sem animação).
func _set_view(focus: Vector2, pitch := BASE_PITCH) -> void:
	_focus = Vector3(focus.x, focus.y, BASE_FOCUS.z)
	_pitch = pitch
	_update_camera()


# --- Entrada -----------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	# Em telas de toque o Godot também gera um "mouse" emulado; aqui o toque é tratado direto.
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and event.device == InputEvent.DEVICE_ID_EMULATION:
		accept_event()
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
		accept_event()
	elif event is InputEventScreenDrag:
		_on_touch_drag(event)
		accept_event()
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom_at(event.position, WHEEL_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / WHEEL_STEP)
				accept_event()
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					_begin_drag(event.position, event.button_index)
				elif _pointer_down and event.button_index == _pointer_button:
					_end_drag(event.position, false)
				accept_event()
	elif event is InputEventMouseMotion:
		if _pointer_down:
			_continue_drag(event.position)
		else:
			_set_hovered(_region_under(event.position))
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
		accept_event()
	elif event is InputEventPanGesture:
		_pan(-event.delta * 8.0)
		accept_event()


# Gestos compartilhados por mouse e toque: arrastar com o botão esquerdo / um dedo gira e inclina;
# com o botão direito ou do meio desloca; sem arrastar, é um toque que marca a região.
func _begin_drag(position: Vector2, button: int) -> void:
	if _view_tween:
		_view_tween.kill()
	_pointer_down = true
	_pointer_button = button
	_pointer_moved = false
	_pointer_start = position
	_pointer_last = position
	_pointer_start_angle = _angle


func _continue_drag(position: Vector2) -> void:
	var delta: Vector2 = position - _pointer_start
	if absf(delta.x) + absf(delta.y) > DRAG_THRESHOLD:
		_pointer_moved = true
		_set_hovered("")
	if _pointer_moved:
		var step: Vector2 = position - _pointer_last
		if _pointer_button == MOUSE_BUTTON_LEFT:
			_rotation_root.rotation.y = deg_to_rad(_drag_angle(position))
			_pitch += step.y * PITCH_PER_PIXEL
			_update_camera()
		else:
			_pan(step)
	_pointer_last = position


func _end_drag(position: Vector2, from_touch: bool) -> void:
	_pointer_down = false
	if _pointer_button != MOUSE_BUTTON_LEFT:
		return
	if _pointer_moved:
		angle_committed.emit(_drag_angle(position))
	else:
		_pick(position, from_touch)


# --- Toque (vários dedos) ----------------------------------------------------------

var _touches := {}             # índice do dedo -> posição
var _pinch_distance := 0.0
var _pinch_center := Vector2.ZERO
var _multi_touch := false      # houve dois dedos neste gesto (então não é um toque simples)


func _on_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		_touches[event.index] = event.position
	else:
		_touches.erase(event.index)
	match _touches.size():
		1:
			var position: Vector2 = _touches.values()[0]
			if event.pressed and not _multi_touch:
				_begin_drag(position, MOUSE_BUTTON_LEFT)
			elif not event.pressed:
				# Saiu um dos dois dedos: continua só deslocando a partir do dedo restante, sem marcar nada.
				_begin_drag(position, MOUSE_BUTTON_RIGHT)
				_pointer_moved = true
		2:
			_multi_touch = true
			if _pointer_down and _pointer_button == MOUSE_BUTTON_LEFT and _pointer_moved:
				angle_committed.emit(_drag_angle(_pointer_last))
			_pointer_down = false
			_set_hovered("")
			_start_pinch()
		0:
			if _pointer_down:
				if _multi_touch:
					_pointer_down = false
				else:
					_end_drag(event.position, true)
			if _multi_touch:
				zoom_changed.emit(_zoom)
			_multi_touch = false


func _on_touch_drag(event: InputEventScreenDrag) -> void:
	if not _touches.has(event.index):
		return
	_touches[event.index] = event.position
	if _touches.size() >= 2:
		var points: Array = _touches.values()
		var distance: float = (points[0] as Vector2).distance_to(points[1])
		var center: Vector2 = ((points[0] as Vector2) + (points[1] as Vector2)) / 2.0
		if _pinch_distance > 1.0 and distance > 1.0:
			_zoom_at(center, distance / _pinch_distance, false)
		_pan(center - _pinch_center)
		_pinch_distance = distance
		_pinch_center = center
	elif _pointer_down:
		_continue_drag(event.position)


func _start_pinch() -> void:
	var points: Array = _touches.values()
	_pinch_distance = (points[0] as Vector2).distance_to(points[1])
	_pinch_center = ((points[0] as Vector2) + (points[1] as Vector2)) / 2.0


func _drag_angle(position: Vector2) -> float:
	return clampf(_pointer_start_angle + (position.x - _pointer_start.x) * DEGREES_PER_PIXEL, 0.0, 360.0)


## Região sob uma posição da tela: rótulo do vértice do triângulo tocado mais próximo do ponto.
func _region_under(screen_position: Vector2) -> String:
	var triangle_mesh: TriangleMesh = _triangle_meshes.get(_gender)
	if triangle_mesh == null or _indices.is_empty():
		return ""
	var viewport_position := screen_position * Vector2(_viewport.size) / size
	var origin := _camera.project_ray_origin(viewport_position)
	var direction := _camera.project_ray_normal(viewport_position)
	var to_local := _body.global_transform.affine_inverse()
	var hit := triangle_mesh.intersect_ray(to_local * origin, (to_local.basis * direction).normalized())
	if hit.is_empty():
		return ""
	var face: int = hit.get("face_index", -1)
	if face < 0 or face * 3 + 2 >= _indices.size():
		return ""
	var vertices: PackedVector3Array = _shaped_vertices[_gender]
	var best := -1
	var best_distance := INF
	for k in 3:
		var vertex := _indices[face * 3 + k]
		var d := vertices[vertex].distance_squared_to(hit.position)
		if d < best_distance:
			best_distance = d
			best = vertex
	var region := _vertex_regions[best]
	return _region_names[region] if region >= 0 else ""


var _chip_timer: SceneTreeTimer


func _pick(screen_position: Vector2, from_touch := false) -> void:
	var label := _region_under(screen_position)
	if label != "":
		region_clicked.emit(label)
		# Atualiza a etiqueta (marcada/desmarcada) depois que o estado mudar.
		_hovered = ""
		_set_hovered.call_deferred(label)
		if from_touch:
			# Sem "passar o mouse" no toque: a etiqueta e o realce somem sozinhos depois de 2 s.
			var timer := get_tree().create_timer(2.0)
			_chip_timer = timer
			timer.timeout.connect(func():
				if _chip_timer == timer and _hovered == label:
					_set_hovered(""))
