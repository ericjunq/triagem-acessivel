class_name Domain
extends RefCounted
## Estado e regras da triagem. Porta direta de `src/domain.ts`.
## O estado é um Dictionary imutável por convenção: `reduce()` sempre devolve uma cópia.

const WHOLE_BODY := "Corpo todo ou não sei"

const PAIN_FACES: Array[String] = ["🙂", "😐", "😕", "😣", "😭"]

const WARNING_SIGNS: Array[Dictionary] = [
	{"icon": "😮‍💨", "label": "Falta de ar"},
	{"icon": "🫀", "label": "Dor no peito"},
	{"icon": "😵", "label": "Desmaio"},
	{"icon": "🤕", "label": "Dor de cabeça"},
	{"icon": "🪨", "label": "Cólica renal"},
	{"icon": "🦷", "label": "Dor de dente"},
	{"icon": "🤒", "label": "Febre Alta"},
]

## Sinais mostrados quando a pessoa diz que NÃO sente dor: sem as opções de dor,
## com febre, alergia, dormência e tontura.
const NO_PAIN_SIGNS: Array[Dictionary] = [
	{"icon": "😮‍💨", "label": "Falta de ar"},
	{"icon": "😵", "label": "Desmaio"},
	{"icon": "🤒", "label": "Febre"},
	{"icon": "🤧", "label": "Alergia"},
	{"icon": "🖐️", "label": "Dormência"},
	{"icon": "😵‍💫", "label": "Tontura"},
]

const THEME_ORDER: Array[String] = ["auto", "light", "dark"]

const MIN_TEXT_ZOOM := 0.8
const MAX_TEXT_ZOOM := 1.6
const TEXT_ZOOM_STEP := 0.2
const MIN_FIGURE_ZOOM := 1.0
const MAX_FIGURE_ZOOM := 4.0


## Sinais de alerta do passo 6, conforme a resposta sobre dor.
static func warning_signs_for(answers: Dictionary) -> Array[Dictionary]:
	return NO_PAIN_SIGNS if answers.dor == "Não" else WARNING_SIGNS


static func _sign_labels(signs: Array[Dictionary]) -> Array:
	return signs.map(func(sign): return sign.label)


static func empty_answers() -> Dictionary:
	return {
		"bem": "",
		"dor": "",
		"local": [],
		"intensidade": null,
		"quando": "",
		"alertas": [],
		"nome": "",
	}


static func initial_state() -> Dictionary:
	return {
		"mode": "std",          # "std" | "kid" | "hc"
		"theme": "auto",        # "auto" | "light" | "dark"
		"voice_enabled": true,
		"zoom": 1.0,
		"step": 0,              # 0..8
		"history": [],
		"answers": empty_answers(),
		"announcement": "",
		"side": "front",        # "front" | "back"
		"gender": "female",     # "female" | "male"
		"angle": 0.0,
		"figure_zoom": 1.0,
		"help_open": false,
	}


static func _go_to(state: Dictionary, step: int, announcement: String) -> Dictionary:
	var history: Array = state.history.duplicate()
	history.append(state.step)
	state.history = history
	state.step = step
	state.announcement = announcement
	return state


static func _toggle_list(items: Array, label: String) -> Array:
	var result := items.duplicate()
	if result.has(label):
		result.erase(label)
	else:
		result.append(label)
	return result


static func _round_to(value: float, places: int) -> float:
	var factor := pow(10.0, places)
	return round(value * factor) / factor


## Recebe uma ação `{ "type": "...", ... }` e devolve um novo estado.
static func reduce(previous: Dictionary, action: Dictionary) -> Dictionary:
	var state: Dictionary = previous.duplicate(true)
	var answers: Dictionary = state.answers
	match action.type:
		"SELECT_MODE":
			state.mode = action.mode
			state.zoom = 1.2 if action.mode == "hc" else 1.0
			return _go_to(state, 1, "Vamos começar.")
		"ANSWER":
			answers[action.key] = action.value
			if action.key == "dor":
				if action.value == "Não":
					answers.local = []
				# Mantém só os sinais que existem na lista que será mostrada.
				var available := _sign_labels(warning_signs_for(answers))
				answers.alertas = answers.alertas.filter(func(label): return available.has(label))
			return _go_to(state, action.next_step, "Você respondeu: %s." % action.spoken_label)
		"SET_INTENSITY":
			answers.intensidade = action.value
			return _go_to(state, 5, "Dor número %d de 5." % action.value)
		"TOGGLE_LOCAL":
			var without_whole: Array = answers.local.filter(func(item): return item != WHOLE_BODY)
			answers.local = _toggle_list(without_whole, action.label)
			return state
		"SET_WHOLE_BODY":
			answers.local = [WHOLE_BODY]
			return state
		"CONTINUE_LOCAL":
			return _go_to(state, 4, "Local marcado: %s." % ", ".join(answers.local))
		"TOGGLE_ALERT":
			answers.alertas = _toggle_list(answers.alertas, action.label)
			return state
		"CONTINUE_ALERTS":
			return _go_to(state, 7, warning_spoken_text(answers.alertas))
		"SET_SIDE":
			state.side = action.side
			state.angle = 0.0 if action.side == "front" else 180.0
			return state
		"SET_GENDER":
			state.gender = action.gender
			return state
		"SET_ANGLE":
			var angle: float = clampf(float(action.angle), 0.0, 360.0)
			state.angle = angle
			state.side = "back" if angle >= 90.0 and angle <= 270.0 else "front"
			return state
		"CHANGE_FIGURE_ZOOM":
			state.figure_zoom = clampf(_round_to(state.figure_zoom + float(action.amount), 2), MIN_FIGURE_ZOOM, MAX_FIGURE_ZOOM)
			return state
		"SET_FIGURE_ZOOM":
			state.figure_zoom = clampf(float(action.value), MIN_FIGURE_ZOOM, MAX_FIGURE_ZOOM)
			return state
		"TOGGLE_THEME":
			var index := THEME_ORDER.find(state.theme)
			state.theme = THEME_ORDER[(index + 1) % THEME_ORDER.size()]
			return state
		"INCREASE_TEXT":
			state.zoom = minf(MAX_TEXT_ZOOM, _round_to(state.zoom + TEXT_ZOOM_STEP, 1))
			return state
		"DECREASE_TEXT":
			state.zoom = maxf(MIN_TEXT_ZOOM, _round_to(state.zoom - TEXT_ZOOM_STEP, 1))
			return state
		"TOGGLE_VOICE":
			state.voice_enabled = not state.voice_enabled
			return state
		"BACK":
			if state.history.is_empty():
				return previous
			var history: Array = state.history.duplicate()
			state.step = history.pop_back()
			state.history = history
			state.announcement = ""
			return state
		"NEW_TRIAGE":
			state.step = 0
			state.history = []
			state.answers = empty_answers()
			state.announcement = ""
			state.help_open = false
			return state
		"CORRECT":
			state.step = 1
			state.history = [0]
			state.answers = empty_answers()
			state.announcement = "Vamos corrigir."
			return state
		"SHOW_FINAL":
			return _go_to(state, 8, "Enviado.")
		"SET_NAME":
			answers.nome = action.value
			return state
		"SEND_RESULTS":
			return previous
		"OPEN_HELP":
			state.help_open = true
			return state
		"CLOSE_HELP":
			state.help_open = false
			return state
	push_warning("Ação desconhecida: %s" % action.type)
	return previous


## Linhas do resumo como pares [rótulo, valor].
static func summary_rows(answers: Dictionary) -> Array:
	var rows: Array = [
		["Como está", answers.bem if answers.bem != "" else "—"],
		["Sente dor", answers.dor if answers.dor != "" else "—"],
	]
	if answers.dor == "Sim":
		var local_text := ", ".join(answers.local)
		var intensity: String = "—" if answers.intensidade == null else str(answers.intensidade)
		rows.append(["Onde dói", local_text if local_text != "" else "—"])
		rows.append(["Intensidade", "%s de 5" % intensity])
		rows.append(["Quando começou", answers.quando if answers.quando != "" else "—"])
	rows.append([
		"Sinais de alerta",
		", ".join(answers.alertas) if not answers.alertas.is_empty() else "Nenhum informado",
	])
	if answers.nome != "":
		rows.append(["Nome", answers.nome])
	return rows


static func summary_spoken_text(answers: Dictionary) -> String:
	var parts: PackedStringArray = []
	for row in summary_rows(answers):
		parts.append("%s: %s." % [row[0], row[1]])
	return " ".join(parts)


static func warning_spoken_text(alerts: Array) -> String:
	if alerts.is_empty():
		return "Nenhum sinal de alerta."
	return "Sinais marcados: %s." % ", ".join(alerts)


static func generate_results_text(answers: Dictionary) -> String:
	var lines: PackedStringArray = []
	for row in summary_rows(answers):
		lines.append("%s: %s" % [row[0], row[1]])
	return "=== TRIAGEM ACESSÍVEL ===\n%s\n==========================" % "\n".join(lines)


static func question_for_step(step: int) -> String:
	match step:
		0: return "Olá! Escolha como quer usar."
		1: return "Você está se sentindo bem?"
		2: return "Você está sentindo dor?"
		3: return "Onde está doendo? Toque no corpo."
		4: return "Qual a força da dor? 1 é pouca dor. 5 é muita dor."
		5: return "Quando a dor começou?"
		6: return "Você sente algum destes sinais?"
		7: return "Confira suas respostas."
		8: return "Pronto! Mostre esta tela ao profissional de saúde."
	return ""


static func completed_answer(state: Dictionary, step: int) -> String:
	var answers: Dictionary = state.answers
	match step:
		0:
			match state.mode:
				"kid": return "Criança"
				"hc": return "Letra grande e alto contraste"
				_: return "Normal"
		1: return answers.bem if answers.bem != "" else "—"
		2: return answers.dor if answers.dor != "" else "—"
		3:
			var text := ", ".join(answers.local)
			return text if text != "" else "—"
		4: return "—" if answers.intensidade == null else "%d de 5" % answers.intensidade
		5: return answers.quando if answers.quando != "" else "—"
		6: return ", ".join(answers.alertas) if not answers.alertas.is_empty() else "Nenhum informado"
		7: return "Respostas conferidas"
		8: return "Resumo pronto"
	return ""
