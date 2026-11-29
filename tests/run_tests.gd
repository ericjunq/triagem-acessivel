extends SceneTree
## Testes do domínio e do mapa corporal (porta de domain.test.ts e bodyRegions.test.ts).
## Rodar: godot --headless --path . -s res://tests/run_tests.gd

var _failures := 0
var _count := 0


func _init() -> void:
	_test_domain()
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


func _test_domain() -> void:
	eq(Domain.PAIN_FACES.size(), 5, "escala de dor com 5 níveis")
	eq(Domain.PAIN_WORDS.size(), 5, "uma palavra por nível de dor")
	eq(Domain.WARNING_SIGNS.map(func(s): return s.label),
		["Falta de ar", "Dor no peito", "Desmaio", "Dor de cabeça", "Cólica renal", "Dor de dente", "Febre Alta"], "sinais de alerta")

	# Começa no visual infantil, numa página só, com 2 perguntas visíveis (dor e sinais).
	var initial := Domain.initial_state()
	eq(initial.mode, "kid", "começa no modo Criança")
	check(not initial.has("step") and not initial.has("history"), "sem passos nem histórico")
	eq(Domain.visible_sections(initial.answers), ["dor", "alertas"], "perguntas visíveis no início")
	eq(Domain.progress(initial.answers), [0, 2], "progresso inicial")
	eq(Domain.next_section(initial.answers), "dor", "primeira pergunta")

	# Visual: Criança → Normal → Alto contraste → Criança.
	var state := Domain.reduce(initial, {"type": "CYCLE_MODE"})
	eq(state.mode, "std", "troca para Normal")
	state = Domain.reduce(state, {"type": "CYCLE_MODE"})
	eq(state.mode, "hc", "troca para Alto contraste")
	eq(state.zoom, 1.2, "alto contraste aumenta a letra")
	state = Domain.reduce(state, {"type": "CYCLE_MODE"})
	eq(state.mode, "kid", "volta para Criança")
	eq(state.zoom, 1.0, "letra normal fora do alto contraste")

	# Com dor: aparecem "onde" e "quanto" (no máximo 4 perguntas).
	state = Domain.reduce(Domain.initial_state(), {"type": "ANSWER_PAIN", "value": "Sim"})
	eq(state.answers.dor, "Sim", "guarda dor")
	eq(Domain.visible_sections(state.answers), ["dor", "local", "intensidade", "alertas"], "4 perguntas com dor")
	eq(Domain.next_section(state.answers, "dor"), "local", "depois da dor vem onde dói")
	eq(Domain.spoken_after(state.answers, "dor", "Você respondeu: sim."), "Você respondeu: sim. Onde dói? Toque no boneco.", "fala a próxima pergunta")
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Cabeça"})
	state = Domain.reduce(state, {"type": "SET_INTENSITY", "value": 5})
	eq(Domain.progress(state.answers), [3, 4], "3 de 4 respondidas")
	eq(Domain.next_section(state.answers, "intensidade"), "alertas", "depois de quanto dói vem sinais")
	eq(Domain.pain_spoken(5), "Dói 5 de 5: muito.", "dor falada")
	state = Domain.reduce(state, {"type": "TOGGLE_ALERT", "label": "Falta de ar"})
	check(Domain.is_complete(state.answers), "todas respondidas")
	eq(Domain.next_section(state.answers, "alertas"), "resumo", "acabou: resumo")
	eq(Domain.summary_rows(state.answers), [
		["Sente dor", "Sim"], ["Onde dói", "Cabeça"], ["Quanto dói", "5 de 5 (muito)"], ["Sinais de alerta", "Falta de ar"],
	], "linhas do resumo")
	eq(Domain.warning_spoken_text(state.answers.alertas), "Sinais marcados: Falta de ar.", "sinais falados")

	# Pular uma pergunta: a próxima sem resposta volta ao começo da lista.
	var skipped := Domain.reduce(Domain.initial_state(), {"type": "ANSWER_PAIN", "value": "Sim"})
	skipped = Domain.reduce(skipped, {"type": "SET_INTENSITY", "value": 2})
	eq(Domain.next_section(skipped.answers, "intensidade"), "alertas", "segue para baixo")
	skipped = Domain.reduce(skipped, {"type": "SET_NO_ALERTS"})
	eq(Domain.next_section(skipped.answers, "alertas"), "local", "lembra a pergunta pulada")

	# "Nada disso" é exclusivo, como "Corpo todo".
	state = Domain.reduce(Domain.initial_state(), {"type": "TOGGLE_ALERT", "label": "Desmaio"})
	state = Domain.reduce(state, {"type": "SET_NO_ALERTS"})
	eq(state.answers.alertas, [Domain.NO_SIGNS], "nada disso substitui sinais")
	check(not Domain.has_alerts(state.answers), "nada disso não é alerta")
	eq(Domain.alerts_text(state.answers.alertas), "Nenhum", "resumo: nenhum")
	eq(Domain.warning_spoken_text(state.answers.alertas), "Nenhum sinal de alerta.", "nada disso falado")
	state = Domain.reduce(state, {"type": "TOGGLE_ALERT", "label": "Febre Alta"})
	eq(state.answers.alertas, ["Febre Alta"], "sinal substitui nada disso")
	state = Domain.reduce(state, {"type": "SET_NO_ALERTS"})
	state = Domain.reduce(state, {"type": "SET_NO_ALERTS"})
	eq(state.answers.alertas, [], "nada disso desmarca")
	eq(Domain.alerts_text([]), "Nenhum informado", "sem resposta")

	# Sem dor: some "onde" e "quanto", limpa as respostas e troca a lista de sinais.
	state = Domain.reduce(Domain.initial_state(), {"type": "ANSWER_PAIN", "value": "Sim"})
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Peito"})
	state = Domain.reduce(state, {"type": "SET_INTENSITY", "value": 3})
	state = Domain.reduce(state, {"type": "TOGGLE_ALERT", "label": "Dor no peito"})
	state = Domain.reduce(state, {"type": "TOGGLE_ALERT", "label": "Falta de ar"})
	state = Domain.reduce(state, {"type": "ANSWER_PAIN", "value": "Não"})
	eq(state.answers.local, [], "limpa regiões")
	eq(state.answers.intensidade, null, "limpa intensidade")
	eq(state.answers.alertas, ["Falta de ar"], "remove sinais de dor ao responder que não dói")
	eq(Domain.visible_sections(state.answers), ["dor", "alertas"], "sem dor: 2 perguntas")
	var labels: Array = Domain.warning_signs_for(state.answers).map(func(s): return s.label)
	eq(labels, ["Falta de ar", "Desmaio", "Febre", "Alergia", "Dormência", "Tontura"], "sinais sem dor")
	for label in labels:
		check(not label.begins_with("Dor ") and label != "Cólica renal", "sem opção de dor: " + label)
	eq(Domain.summary_rows(state.answers), [["Sente dor", "Não"], ["Sinais de alerta", "Falta de ar"]], "resumo sem dor")
	state = Domain.reduce(state, {"type": "SET_NO_ALERTS"})
	state = Domain.reduce(state, {"type": "ANSWER_PAIN", "value": "Sim"})
	eq(state.answers.alertas, [Domain.NO_SIGNS], "nada disso continua valendo")

	state = Domain.reduce(Domain.initial_state(), {"type": "SET_WHOLE_BODY"})
	eq(state.answers.local, [Domain.WHOLE_BODY], "corpo todo")
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Peito"})
	eq(state.answers.local, ["Peito"], "região substitui corpo todo")
	state = Domain.reduce(state, {"type": "TOGGLE_LOCAL", "label": "Peito"})
	eq(state.answers.local, [], "desmarca região")

	state = Domain.reduce(Domain.initial_state(), {"type": "SET_NAME", "value": "Ana"})
	eq(Domain.summary_rows(state.answers).back(), ["Nome", "Ana"], "nome no resumo")
	check(Domain.generate_results_text(state.answers).contains("Nome: Ana"), "nome no texto enviado")

	state = Domain.reduce(Domain.initial_state(), {"type": "SET_SIDE", "side": "back"})
	eq(state.angle, 180.0, "costas = 180°")
	state = Domain.reduce(state, {"type": "SET_ANGLE", "angle": 360})
	eq(state.side, "front", "360° volta à frente")
	eq(state.angle, 360.0, "ângulo 360")
	state = Domain.reduce(state, {"type": "CHANGE_FIGURE_ZOOM", "amount": 10})
	eq(state.figure_zoom, Domain.MAX_FIGURE_ZOOM, "zoom limitado")
	state = Domain.reduce(state, {"type": "CHANGE_FIGURE_ZOOM", "amount": -10})
	eq(state.figure_zoom, Domain.MIN_FIGURE_ZOOM, "zoom mínimo")

	# Começar de novo mantém visual e preferências.
	state = Domain.reduce(Domain.initial_state(), {"type": "SET_MODE", "mode": "hc"})
	state = Domain.reduce(state, {"type": "TOGGLE_VOICE"})
	state = Domain.reduce(state, {"type": "ANSWER_PAIN", "value": "Sim"})
	state = Domain.reduce(state, {"type": "SET_ANGLE", "angle": 200})
	state = Domain.reduce(state, {"type": "NEW_TRIAGE"})
	eq(state.mode, "hc", "nova triagem mantém modo")
	eq(state.voice_enabled, false, "nova triagem mantém voz")
	eq(state.answers, Domain.empty_answers(), "nova triagem limpa respostas")
	eq(state.angle, 0.0, "nova triagem volta o boneco de frente")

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
	state = Domain.reduce(state, {"type": "TOGGLE_THEME"})
	eq(state.theme, "light", "tema auto → claro")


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

	# Roupinha do boneco: camiseta no peito, bermuda no bumbum e nas coxas, tênis nos pés, rosto à mostra.
	var C := BodyRegions.Clothing
	eq(BodyRegions.clothing(Vector3(0, 2.5, 0), "Peito"), C.SHIRT, "camiseta no peito")
	eq(BodyRegions.clothing(Vector3(0, 2.5, 0), "Costas (em cima)"), C.SHIRT, "camiseta nas costas")
	eq(BodyRegions.clothing(Vector3(0, 1.9, 0), "Barriga"), C.SHORTS, "bermuda abaixo da barra da camiseta")
	eq(BodyRegions.clothing(Vector3(0.1, 1.85, 0), "Bumbum"), C.SHORTS, "bermuda no bumbum")
	eq(BodyRegions.clothing(Vector3(0.3, 1.5, 0), "Coxa esquerda (atrás)"), C.SHORTS, "bermuda na coxa")
	eq(BodyRegions.clothing(Vector3(0.3, 1.2, 0), "Coxa esquerda"), C.SKIN, "pele acima do joelho")
	eq(BodyRegions.clothing(Vector3(0.45, 0.1, 0), "Pé esquerdo"), C.SHOES, "tênis")
	eq(BodyRegions.clothing(Vector3(0, 3.13, 0.1), "Cabeça", Vector3(0, 0, 1)), C.SKIN, "rosto à mostra")
	eq(BodyRegions.clothing(Vector3(0, 3.36, 0), "Cabeça", Vector3(0, 1, 0)), C.HAIR, "cabelo no topo")
	eq(BodyRegions.clothing(Vector3(0, 3.15, -0.25), "Cabeça (atrás)", Vector3(0, 0, -1)), C.HAIR, "cabelo atrás")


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
