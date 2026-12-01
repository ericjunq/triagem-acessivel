extends SceneTree
## Testes do domínio e do mapa corporal (porta de domain.test.ts e bodyRegions.test.ts).
## Rodar: godot --headless --path . -s res://tests/run_tests.gd

var _failures := 0
var _count := 0


func _init() -> void:
	_test_domain()
	_test_kid_domain()
	_test_body_regions()
	_test_speech()
	print("%d verificações, %d falhas" % [_count, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	_count += 1
	if not condition:
		_failures += 1
		printerr("FALHOU: ", message)


func eq(actual, expected, message: String) -> void:
	check(actual == expected, "%s (esperado %s, obtido %s)" % [message, expected, actual])


func _answer(state: Dictionary, key: String, value: String, next_step: int, spoken: String) -> Dictionary:
	return Domain.reduce(state, {"type": "ANSWER", "key": key, "value": value, "next_step": next_step, "spoken_label": spoken})


func _test_domain() -> void:
	eq(Domain.PAIN_FACES.size(), 5, "escala de dor com 5 níveis")
	eq(Domain.WARNING_SIGNS.map(func(s): return s.label),
		["Falta de ar", "Vômito", "Desmaio", "Tontura", "Febre Alta"], "sinais de alerta")

	var initial := Domain.initial_state()
	var selected := Domain.reduce(initial, {"type": "SELECT_MODE", "mode": "kid"})
	eq(initial.step, 0, "começa no passo 0")
	eq(selected.step, 1, "modo abre passo 1")
	eq(selected.mode, "kid", "modo criança")
	eq(selected.announcement, "Vamos começar.", "anúncio inicial")
	eq(selected.history, [0], "histórico após modo")

	var state := Domain.reduce(Domain.initial_state(), {"type": "SELECT_MODE", "mode": "std"})
	var next := _answer(state, "bem", "Estou bem", 2, "Sim, estou bem")
	eq(next.step, 2, "vai para dor")
	eq(next.answers.bem, "Estou bem", "guarda bem-estar")
	eq(next.announcement, "Você respondeu: Sim, estou bem.", "anúncio da resposta")

	state = Domain.initial_state()
	state.step = 2
	state.answers.local = ["Cabeça"]
	next = _answer(state, "dor", "Não", 6, "Não")
	eq(next.step, 6, "sem dor pula para alertas")
	eq(next.answers.dor, "Não", "guarda sem dor")
	eq(next.answers.local, [], "limpa regiões")

	state = Domain.reduce(Domain.initial_state(), {"type": "SET_WHOLE_BODY"})
	eq(state.answers.local, [Domain.WHOLE_BODY], "corpo todo")
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Peito"})
	eq(state.answers.local, ["Peito"], "região substitui corpo todo")
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Peito"})
	eq(state.answers.local, [], "desmarca região")

	state = Domain.initial_state()
	state.step = 3
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Cabeça"})
	state = Domain.reduce(state, {"type": "CONTINUE_LOCAL"})
	state = Domain.reduce(state, {"type": "SET_INTENSITY", "value": 5})
	state = _answer(state, "quando", "Há alguns dias", 6, "Há alguns dias")
	state = Domain.reduce(state, {"type": "TOGGLE_ALERT", "label": "Falta de ar"})
	state = Domain.reduce(state, {"type": "CONTINUE_ALERTS"})
	eq(state.step, 7, "chega ao resumo")
	eq(state.announcement, "Sinais marcados: Falta de ar.", "anúncio de sinais")
	var answers: Dictionary = state.answers.duplicate(true)
	answers.bem = "Não estou bem"
	answers.dor = "Sim"
	eq(Domain.summary_rows(answers), [
		["Como está", "Não estou bem"], ["Sente dor", "Sim"], ["Onde dói", "Cabeça"],
		["Intensidade", "5 de 5"], ["Quando começou", "Há alguns dias"], ["Sinais de alerta", "Falta de ar"],
	], "linhas do resumo")

	eq(Domain.warning_spoken_text([]), "Nenhum sinal de alerta.", "sem alertas falado")
	answers = Domain.empty_answers()
	answers.bem = "Estou bem"
	answers.dor = "Não"
	eq(Domain.summary_rows(answers), [["Como está", "Estou bem"], ["Sente dor", "Não"], ["Sinais de alerta", "Nenhum informado"]], "resumo sem dor")

	state = Domain.reduce(Domain.initial_state(), {"type": "SET_SIDE", "side": "back"})
	eq(state.angle, 180.0, "costas = 180°")
	state = Domain.reduce(state, {"type": "SET_ANGLE", "angle": 360})
	eq(state.side, "front", "360° volta à frente")
	eq(state.angle, 360.0, "ângulo 360")
	state = Domain.reduce(state, {"type": "CHANGE_FIGURE_ZOOM", "amount": 10})
	eq(state.figure_zoom, Domain.MAX_FIGURE_ZOOM, "zoom limitado")
	state = Domain.reduce(state, {"type": "CHANGE_FIGURE_ZOOM", "amount": -10})
	eq(state.figure_zoom, Domain.MIN_FIGURE_ZOOM, "zoom mínimo")

	state = Domain.reduce(Domain.initial_state(), {"type": "SELECT_MODE", "mode": "hc"})
	state = _answer(state, "bem", "Estou bem", 2, "Sim, estou bem")
	state = Domain.reduce(state, {"type": "CORRECT"})
	eq(state.step, 1, "corrigir volta ao passo 1")
	eq(state.mode, "hc", "corrigir mantém modo")
	eq(state.answers.bem, "", "corrigir limpa respostas")
	eq(state.history, [0], "corrigir histórico")
	state = Domain.reduce(state, {"type": "NEW_TRIAGE"})
	eq(state.step, 0, "nova triagem")
	eq(state.mode, "hc", "nova triagem mantém modo")
	eq(state.answers.alertas, [], "nova triagem limpa alertas")

	# A+ e A− param nos limites em vez de voltar ao começo.
	state = Domain.initial_state()
	for i in 6:
		state = Domain.reduce(state, {"type": "INCREASE_TEXT"})
	eq(state.zoom, Domain.MAX_TEXT_ZOOM, "A+ para no máximo")
	for i in 10:
		state = Domain.reduce(state, {"type": "DECREASE_TEXT"})
	eq(state.zoom, Domain.MIN_TEXT_ZOOM, "A− para no mínimo")
	state = Domain.reduce(state, {"type": "INCREASE_TEXT"})
	eq(state.zoom, 1.0, "A+ depois do mínimo")

	# Sem dor: passo 6 sem opções de dor e com febre, alergia, dormência e tontura.
	state = Domain.reduce(Domain.initial_state(), {"type": "SELECT_MODE", "mode": "std"})
	state = _answer(state, "bem", "Não estou bem", 2, "Não estou bem")
	state = _answer(state, "dor", "Não", 6, "Não")
	eq(state.step, 6, "sem dor vai direto ao passo 6")
	var labels: Array = Domain.warning_signs_for(state.answers).map(func(s): return s.label)
	eq(labels, ["Falta de ar", "Vômito", "Desmaio", "Febre", "Alergia", "Dormência", "Tontura"], "sinais sem dor")
	for label in labels:
		check(not label.begins_with("Dor ") and label != "Cólica renal", "sem opção de dor: " + label)
	# Ao mudar a resposta, remove seleções que não existem mais na lista de sinais.
	state = Domain.initial_state()
	state.answers.dor = "Sim"
	state.answers.alertas = ["Febre Alta", "Falta de ar"]
	state.step = 2
	state = _answer(state, "dor", "Não", 6, "Não")
	eq(state.answers.alertas, ["Falta de ar"], "remove sinais indisponíveis ao responder que não dói")
	state = Domain.reduce(state, {"type": "TOGGLE_THEME"})
	eq(state.theme, "light", "tema auto → claro")


func _test_kid_domain() -> void:
	var state := KidDomain.initial_state()
	eq(state.mode, "kid", "experiência infantil inicia no modo criança")
	eq(KidDomain.visible_sections(state.answers), ["dor", "alertas"], "perguntas iniciais da criança")

	state.answers.local = ["Cabeça"]
	state.answers.intensidade = 3
	state = KidDomain.reduce(state, {"type": "ANSWER_PAIN", "value": "Não"})
	eq(state.answers.local, [], "sem dor limpa regiões na experiência infantil")
	eq(state.answers.intensidade, null, "sem dor limpa intensidade na experiência infantil")
	eq(KidDomain.visible_sections(state.answers), ["dor", "alertas"], "sem dor oculta perguntas de localização")

	state = KidDomain.reduce(state, {"type": "SET_NO_ALERTS"})
	eq(state.answers.alertas, [KidDomain.NO_SIGNS], "nenhum sinal na experiência infantil")


var _mesh_vertices: PackedVector3Array
var _mesh_normals: PackedVector3Array
var _mesh_indices: PackedInt32Array
var _mesh_triangles: TriangleMesh


## Simula um toque: raio vindo de `direction` até `target`; devolve a região do vértice tocado.
func _tap(target: Vector3, direction: Vector3) -> String:
	var dir := direction.normalized()
	var hit := _mesh_triangles.intersect_ray(target + dir * 3.0, -dir)
	if hit.is_empty():
		return "(nada)"
	var face: int = hit.face_index
	var best := -1
	var best_d := INF
	for k in 3:
		var v := _mesh_indices[face * 3 + k]
		var d := _mesh_vertices[v].distance_squared_to(hit.position)
		if d < best_d:
			best_d = d
			best = v
	return BodyRegions.classify(_mesh_vertices[best], _mesh_normals[best])


## Vértice da mão direita (perto do centro da palma) cuja normal aponta mais para `direction_x`.
func _hand_vertex(direction_x: float) -> int:
	var best := -1
	var best_score := -INF
	for i in _mesh_vertices.size():
		var p := _mesh_vertices[i]
		if p.distance_to(Vector3(-0.95, 2.1, 0.25)) < 0.08:
			var score := _mesh_normals[i].x * direction_x
			if score > best_score:
				best_score = score
				best = i
	return best


func _test_body_regions() -> void:
	var mesh: Mesh = load("res://models/makehuman-body.obj")
	var arrays := mesh.surface_get_arrays(0)
	_mesh_vertices = arrays[Mesh.ARRAY_VERTEX]
	_mesh_normals = arrays[Mesh.ARRAY_NORMAL]
	_mesh_indices = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	for i in _mesh_indices:
		faces.append(_mesh_vertices[i])
	_mesh_triangles = TriangleMesh.new()
	_mesh_triangles.create_from_faces(faces)

	# Toda região da lista acessível existe na malha (dá para clicar e destacar).
	var counts := {}
	for i in _mesh_vertices.size():
		var label := BodyRegions.classify(_mesh_vertices[i], _mesh_normals[i])
		counts[label] = counts.get(label, 0) + 1
	for label in BodyRegions.all_regions():
		check(counts.get(label, 0) >= 15, "região com área clicável: %s (%d vértices)" % [label, counts.get(label, 0)])
	for label in counts:
		check(BodyRegions.all_regions().has(label), "rótulo conhecido: " + label)

	var front := Vector3.BACK
	var back := Vector3.FORWARD
	var above := Vector3(0, 1, 0.35)
	# Toques de frente.
	eq(_tap(Vector3(0, 3.2, -0.19), front), "Cabeça", "toque na cabeça")
	eq(_tap(Vector3(0, 2.85, -0.2), front), "Pescoço", "toque no pescoço")
	eq(_tap(Vector3(0, 2.5, -0.19), front), "Peito", "toque no peito")
	eq(_tap(Vector3(0, 2.1, -0.19), front), "Barriga", "toque na barriga")
	eq(_tap(Vector3(-0.36, 2.78, -0.19), front), "Ombro direito", "toque no ombro direito")
	eq(_tap(Vector3(0.5, 2.6, -0.19), front), "Braço esquerdo", "toque no braço")
	eq(_tap(Vector3(-0.637, 2.431, -0.19), front), "Cotovelo direito", "toque no cotovelo")
	eq(_tap(Vector3(0.76, 2.33, -0.03), front), "Antebraço esquerdo", "toque no antebraço")
	eq(_tap(Vector3(-0.27, 1.4, -0.19), front), "Coxa direita", "toque na coxa")
	eq(_tap(Vector3(0.322, 0.968, -0.15), front), "Joelho esquerdo", "toque no joelho")
	eq(_tap(Vector3(-0.39, 0.55, -0.19), front), "Perna direita", "toque na canela")
	# Pé: peito do pé (visto de cima e de frente) e dedos.
	eq(_tap(Vector3(0.45, 0.15, 0.0), above), "Pé esquerdo", "toque no peito do pé (de cima)")
	eq(_tap(Vector3(-0.45, 0.2, -0.08), front), "Pé direito", "toque no peito do pé perto do tornozelo")
	eq(_tap(Vector3(0.44, 0.09, 0.12), front), "Pé esquerdo", "toque nos dedos do pé")
	# Mão (palma virada para o corpo; costas da mão para fora): toca vértices reais da mão
	# na direção da própria normal.
	var outer := _hand_vertex(-1.0)
	var inner := _hand_vertex(1.0)
	eq(_tap(_mesh_vertices[outer], _mesh_normals[outer]), "Mão direita (atrás)", "toque nas costas da mão")
	eq(_tap(_mesh_vertices[inner], _mesh_normals[inner]), "Mão direita", "toque na palma")
	eq(_tap(Vector3(-0.96, 2.1, 0.31), Vector3.UP), "Mão direita (atrás)", "toque no dorso da mão visto de cima")
	# Toques de costas.
	eq(_tap(Vector3(0, 3.2, -0.19), back), "Cabeça (atrás)", "nuca/cabeça atrás")
	eq(_tap(Vector3(0, 2.5, -0.19), back), "Costas (em cima)", "costas em cima")
	eq(_tap(Vector3(0, 2.1, -0.19), back), "Costas (embaixo)", "costas embaixo")
	eq(_tap(Vector3(0.12, 1.8, -0.19), back), "Bumbum", "bumbum")
	eq(_tap(Vector3(-0.39, 0.55, -0.19), back), "Perna direita (atrás)", "panturrilha")
	eq(_tap(Vector3(0.45, 0.1, -0.25), back), "Pé esquerdo (atrás)", "calcanhar")

	# Lista acessível: todas as regiões das costas existem e o bumbum vem depois das costas.
	var back_list := BodyRegions.regions_for_side("back")
	eq(back_list.size(), BodyRegions.FRONT_REGIONS.size() + 1, "lista das costas")
	eq(back_list[back_list.find("Costas (embaixo)") + 1], "Bumbum", "bumbum depois das costas")
	check(BodyRegions.is_back_label("Ombro direito (atrás)") and not BodyRegions.is_back_label("Peito"), "rótulos de costas")


func _test_speech() -> void:
	# Formato real do speech-dispatcher no Linux: centenas de variantes e idioma sem região.
	var linux := [
		{"name": "Portuguese (Portugal)", "id": "Portuguese (Portugal)", "language": "pt_none"},
		{"name": "Portuguese (Portugal)+Demonic", "id": "Portuguese (Portugal)+Demonic", "language": "pt_Demonic"},
		{"name": "Portuguese (Brazil)+Adam", "id": "Portuguese (Brazil)+Adam", "language": "pt-BR_Adam"},
		{"name": "Portuguese (Brazil)", "id": "Portuguese (Brazil)", "language": "pt-BR_none"},
		{"name": "English (America)", "id": "English (America)", "language": "en-US_none"},
	]
	eq(Speech.pick_voice(linux), "Portuguese (Brazil)", "voz brasileira sem variante")
	eq(Speech.pick_voice(linux.slice(0, 2)), "Portuguese (Portugal)", "sem pt-BR usa português sem variante")
	eq(Speech.pick_voice([{"name": "English", "id": "en", "language": "en-US"}]), "", "sem português não fala com sotaque errado")
	var windows := [
		{"name": "Microsoft Maria - Portuguese (Brazil)", "id": "maria", "language": "pt-BR"},
		{"name": "Microsoft Francisca Online (Natural) - Portuguese (Brazil)", "id": "francisca", "language": "pt-BR"},
	]
	eq(Speech.pick_voice(windows), "maria", "evita voz na nuvem (precisa de internet)")
	windows.append({"name": "Microsoft Thalita (Natural) - Portuguese (Brazil)", "id": "thalita", "language": "pt-BR"})
	eq(Speech.pick_voice(windows), "thalita", "prefere voz natural instalada")
	eq(Speech.pick_voice([{"name": "Luciana (Enhanced)", "id": "luciana", "language": "pt-BR"}, {"name": "Luciana", "id": "l2", "language": "pt-BR"}]), "luciana", "macOS: voz aprimorada")
