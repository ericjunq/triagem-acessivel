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
const SKIN_COLOR := Color("c98e72")
const CONTRAST_SKIN := Color("f2f2f2")
const PAIN_COLOR := Color("e2483f")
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
var _skin_material: StandardMaterial3D
var _status_label: Label
var _hover_chip: PanelContainer
var _hover_label: Label

var _base_vertices: PackedVector3Array
var _base_normals: PackedVector3Array
var _base_arrays: Array
var _indices: PackedInt32Array
var _vertex_regions: PackedInt32Array      # índice em _region_names para cada vértice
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
	environment.ambient_light_color = Color("b9b4ad")
	environment.ambient_light_energy = 0.42
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.0
	# Oclusão ambiente: dá volume a dobras (axilas, joelhos, dedos, rosto).
	environment.ssao_enabled = true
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

	# Pele fosca com espalhamento subsuperficial; a cor (e o destaque) vem das cores dos vértices.
	_skin_material = StandardMaterial3D.new()
	_skin_material.vertex_color_use_as_albedo = true
	_skin_material.vertex_color_is_srgb = true
	_skin_material.albedo_color = Color.WHITE
	_skin_material.roughness = 0.72
	_skin_material.metallic_specular = 0.32
	_skin_material.subsurf_scatter_enabled = true
	_skin_material.subsurf_scatter_strength = 0.16
	_skin_material.subsurf_scatter_skin_mode = true
	_skin_material.rim_enabled = true
	_skin_material.rim = 0.1
	_skin_material.rim_tint = 0.6

	_body_mesh_instance = MeshInstance3D.new()
	_body_mesh_instance.material_override = _skin_material
	_body_mesh_instance.visible = false
	_body.add_child(_body_mesh_instance)

	_eyes_instance = MeshInstance3D.new()
	_eyes_instance.mesh = load(EYES_PATH)
	_eyes_instance.material_override = _eye_material()
	_eyes_instance.visible = false
	_body.add_child(_eyes_instance)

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


## Olhos: esclera clara, íris castanha e pupila, desenhadas por shader a partir da direção do olhar.
func _eye_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_back;
uniform vec3 center_left = vec3(0.045, 3.203, 0.03);
uniform vec3 center_right = vec3(-0.045, 3.203, 0.03);
uniform vec3 iris_color : source_color = vec3(0.45, 0.30, 0.17);
varying vec3 local_pos;
void vertex() { local_pos = VERTEX; }
void fragment() {
	vec3 c = local_pos.x < 0.0 ? center_right : center_left;
	vec3 d = normalize(local_pos - c);
	float t = dot(d, normalize(vec3(0.0, 0.04, 1.0)));
	vec3 sclera = vec3(0.93, 0.91, 0.88);
	float iris = smoothstep(0.855, 0.875, t);
	float pupil = smoothstep(0.972, 0.978, t);
	vec3 col = mix(sclera, iris_color * (0.8 + (1.0 - t) * 2.5), iris);
	col = mix(col, vec3(0.03), pupil);
	ALBEDO = col;
	ROUGHNESS = 0.12;
	SPECULAR = 0.7;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	var eyes_mesh := _eyes_instance.mesh if _eyes_instance and _eyes_instance.mesh else load(EYES_PATH) as Mesh
	if eyes_mesh:
		var vertices: PackedVector3Array = eyes_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var left := Vector3.ZERO
		var right := Vector3.ZERO
		var left_count := 0
		var right_count := 0
		for v in vertices:
			if v.x < 0:
				right += v
				right_count += 1
			else:
				left += v
				left_count += 1
		if left_count > 0 and right_count > 0:
			material.set_shader_parameter("center_left", left / left_count)
			material.set_shader_parameter("center_right", right / right_count)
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
	for i in _base_vertices.size():
		var label := BodyRegions.classify(_base_vertices[i], _base_normals[i])
		_vertex_regions[i] = _region_index.get(label, -1)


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
	_refresh_colors()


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
			region_tint[_region_index[label]] = 0.72
	if _hovered != "" and _region_index.has(_hovered):
		var i: int = _region_index[_hovered]
		region_tint[i] = maxf(region_tint[i], 0.3) + (0.12 if region_tint[i] > 0 else 0.0)
	var base_skin := skin.lerp(mark, 0.4) if whole else skin
	var weights := PackedFloat32Array()
	weights.resize(_vertex_regions.size())
	for i in _vertex_regions.size():
		var r := _vertex_regions[i]
		if r >= 0:
			weights[i] = minf(region_tint[r], 0.85)
	weights = _smooth_weights(weights, 2)
	var colors := PackedColorArray()
	colors.resize(_vertex_regions.size())
	for i in _vertex_regions.size():
		colors[i] = base_skin.lerp(mark, weights[i])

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
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom_at(event.position, WHEEL_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / WHEEL_STEP)
				accept_event()
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					if _view_tween:
						_view_tween.kill()
					_pointer_down = true
					_pointer_button = event.button_index
					_pointer_moved = false
					_pointer_start = event.position
					_pointer_last = event.position
					_pointer_start_angle = _angle
				elif _pointer_down and event.button_index == _pointer_button:
					_pointer_down = false
					if _pointer_button == MOUSE_BUTTON_LEFT:
						if _pointer_moved:
							angle_committed.emit(_drag_angle(event.position))
						else:
							_pick(event.position)
				accept_event()
	elif event is InputEventMouseMotion:
		if _pointer_down:
			var delta: Vector2 = event.position - _pointer_start
			if absf(delta.x) + absf(delta.y) > DRAG_THRESHOLD:
				_pointer_moved = true
				_set_hovered("")
			if _pointer_moved:
				var step: Vector2 = event.position - _pointer_last
				if _pointer_button == MOUSE_BUTTON_LEFT:
					_rotation_root.rotation.y = deg_to_rad(_drag_angle(event.position))
					_pitch += step.y * PITCH_PER_PIXEL
					_update_camera()
				else:
					_pan(step)
			_pointer_last = event.position
		else:
			_set_hovered(_region_under(event.position))
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
		accept_event()
	elif event is InputEventPanGesture:
		_pan(-event.delta * 8.0)
		accept_event()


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


func _pick(screen_position: Vector2) -> void:
	var label := _region_under(screen_position)
	if label != "":
		region_clicked.emit(label)
		# Atualiza a etiqueta (marcada/desmarcada) depois que o estado mudar.
		_hovered = ""
		_set_hovered.call_deferred(label)
