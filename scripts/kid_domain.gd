class_name KidDomain
extends RefCounted
## Estado e regras da triagem.
## O estado é um Dictionary imutável por convenção: `reduce()` sempre devolve uma cópia.
##
## A triagem é uma página única: as perguntas ficam uma embaixo da outra e a pessoa só
## rola a tela. Não há passos nem histórico; cada resposta pode ser trocada a qualquer momento.
## São no máximo 4 perguntas (2 quando não há dor):
##   dor → (onde dói → quanto dói) → sinais.

const WHOLE_BODY := "Corpo todo ou não sei"
## Opção exclusiva do quadro de sinais (como "Corpo todo" no mapa do corpo).
const NO_SIGNS := "Nada disso"

const PAIN_FACES: Array[String] = ["🙂", "😐", "😕", "😣", "😭"]
const PAIN_WORDS: Array[String] = ["Quase nada", "Um pouco", "Médio", "Bastante", "Muito"]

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

## Ordem das perguntas na página.
const SECTIONS: Array[String] = ["dor", "local", "intensidade", "alertas"]

const MODE_ORDER: Array[String] = ["kid", "std", "hc"]
const THEME_ORDER: Array[String] = ["auto", "light", "dark"]

const MIN_TEXT_ZOOM := 0.8
const MAX_TEXT_ZOOM := 1.6
const TEXT_ZOOM_STEP := 0.2
const MIN_FIGURE_ZOOM := 1.0
const MAX_FIGURE_ZOOM := 4.0


## Sinais de alerta conforme a resposta sobre dor.
static func warning_signs_for(answers: Dictionary) -> Array[Dictionary]:
	return NO_PAIN_SIGNS if answers.dor == "Não" else WARNING_SIGNS


static func _sign_labels(signs: Array[Dictionary]) -> Array:
	return signs.map(func(sign): return sign.label)


static func empty_answers() -> Dictionary:
	return {
		"dor": "",            # "" | "Sim" | "Não"
		"local": [],
		"intensidade": null,  # null | 1..5
		"alertas": [],        # rótulos marcados, ou [NO_SIGNS]
		"nome": "",
	}


static func initial_state() -> Dictionary:
	return {
		"mode": "kid",          # "kid" | "std" | "hc" — começa no visual infantil
		"theme": "auto",        # "auto" | "light" | "dark"
		"voice_enabled": true,
		"zoom": 1.0,
		"answers": empty_answers(),
		"side": "front",        # "front" | "back"
		"gender": "female",     # "female" | "male"
		"angle": 0.0,
		"figure_zoom": 1.0,
		"help_open": false,
	}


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
		"SET_MODE":
			state.mode = action.mode
			state.zoom = 1.2 if action.mode == "hc" else 1.0
			return state
		"CYCLE_MODE":
			var index := MODE_ORDER.find(state.mode)
			return reduce(previous, {"type": "SET_MODE", "mode": MODE_ORDER[(index + 1) % MODE_ORDER.size()]})
		"ANSWER_PAIN":
			answers.dor = action.value
			if action.value == "Não":
				answers.local = []
				answers.intensidade = null
			# Mantém só os sinais que existem na lista que será mostrada.
			var available := _sign_labels(warning_signs_for(answers))
			available.append(NO_SIGNS)
			answers.alertas = answers.alertas.filter(func(label): return available.has(label))
			return state
		"SET_INTENSITY":
			answers.intensidade = int(action.value)
			return state
		"TOGGLE_LOCAL":
			var without_whole: Array = answers.local.filter(func(item): return item != WHOLE_BODY)
			answers.local = _toggle_list(without_whole, action.label)
			return state
		"SET_WHOLE_BODY":
			answers.local = [WHOLE_BODY]
			return state
		"TOGGLE_ALERT":
			var without_none: Array = answers.alertas.filter(func(item): return item != NO_SIGNS)
			answers.alertas = _toggle_list(without_none, action.label)
			return state
		"SET_NO_ALERTS":
			answers.alertas = [] if answers.alertas == [NO_SIGNS] else [NO_SIGNS]
			return state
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
		"NEW_TRIAGE":
			state.answers = empty_answers()
			state.help_open = false
			state.side = "front"
			state.angle = 0.0
			state.figure_zoom = 1.0
			return state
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


# ---------------------------------------------------------------------------
# Perguntas da página
# ---------------------------------------------------------------------------

## Perguntas que aparecem na página. "Onde" e "quanto" só aparecem depois de "Sim, dói".
static func visible_sections(answers: Dictionary) -> Array[String]:
	var result: Array[String] = ["dor"]
	if answers.dor == "Sim":
		result.append_array(["local", "intensidade"])
	result.append("alertas")
	return result


static func is_answered(answers: Dictionary, section: String) -> bool:
	match section:
		"dor": return answers.dor != ""
		"local": return not answers.local.is_empty()
		"intensidade": return answers.intensidade != null
		"alertas": return not answers.alertas.is_empty()
	return false


## [respondidas, total] entre as perguntas visíveis.
static func progress(answers: Dictionary) -> Array:
	var sections := visible_sections(answers)
	var done := sections.filter(func(section): return is_answered(answers, section)).size()
	return [done, sections.size()]


static func is_complete(answers: Dictionary) -> bool:
	var counts := progress(answers)
	return counts[0] == counts[1]


## Próxima pergunta visível e ainda sem resposta depois de `after` ("" = do começo);
## "resumo" quando não falta nenhuma.
static func next_section(answers: Dictionary, after := "") -> String:
	var sections := visible_sections(answers)
	var start := sections.find(after) + 1 if after != "" else 0
	for index in range(start, sections.size()):
		if not is_answered(answers, sections[index]):
			return sections[index]
	for section in sections:
		if not is_answered(answers, section):
			return section
	return "resumo"


static func question_for(section: String) -> String:
	match section:
		"dor": return "Está doendo alguma coisa?"
		"local": return "Onde dói? Toque no boneco."
		"intensidade": return "Quanto dói?"
		"alertas": return "Você sente alguma destas coisas?"
		"resumo": return "Pronto! Mostre o resumo ao profissional de saúde."
	return ""


## Texto falado depois de responder: confirmação e a próxima pergunta.
static func spoken_after(answers: Dictionary, section: String, confirmation: String) -> String:
	var next := next_section(answers, section)
	var text := confirmation.strip_edges()
	if next == "resumo":
		return (text + " " if text != "" else "") + question_for("resumo")
	return (text + " " if text != "" else "") + question_for(next)


static func pain_spoken(level: int) -> String:
	return "Dói %d de 5: %s." % [level, PAIN_WORDS[level - 1].to_lower()]


# ---------------------------------------------------------------------------
# Resumo
# ---------------------------------------------------------------------------

static func alerts_text(alerts: Array) -> String:
	if alerts == [NO_SIGNS]:
		return "Nenhum"
	if alerts.is_empty():
		return "Nenhum informado"
	return ", ".join(alerts)


static func has_alerts(answers: Dictionary) -> bool:
	return not answers.alertas.is_empty() and answers.alertas != [NO_SIGNS]


## Linhas do resumo como pares [rótulo, valor].
static func summary_rows(answers: Dictionary) -> Array:
	var rows: Array = [["Sente dor", answers.dor if answers.dor != "" else "—"]]
	if answers.dor == "Sim":
		var local_text := ", ".join(answers.local)
		var intensity: String = "—" if answers.intensidade == null else "%d de 5 (%s)" % [answers.intensidade, PAIN_WORDS[answers.intensidade - 1].to_lower()]
		rows.append(["Onde dói", local_text if local_text != "" else "—"])
		rows.append(["Quanto dói", intensity])
	rows.append(["Sinais de alerta", alerts_text(answers.alertas)])
	if answers.nome != "":
		rows.append(["Nome", answers.nome])
	return rows


static func summary_spoken_text(answers: Dictionary) -> String:
	var parts: PackedStringArray = []
	for row in summary_rows(answers):
		parts.append("%s: %s." % [row[0], row[1]])
	return " ".join(parts)


static func warning_spoken_text(alerts: Array) -> String:
	if alerts.is_empty() or alerts == [NO_SIGNS]:
		return "Nenhum sinal de alerta."
	return "Sinais marcados: %s." % ", ".join(alerts)


static func generate_results_text(answers: Dictionary) -> String:
	var lines: PackedStringArray = []
	for row in summary_rows(answers):
		lines.append("%s: %s" % [row[0], row[1]])
	return "=== TRIAGEM ACESSÍVEL ===\n%s\n==========================" % "\n".join(lines)
