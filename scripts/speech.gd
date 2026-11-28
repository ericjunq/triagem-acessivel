class_name Speech
extends Node
## Voz do app (pt-BR).
## - Toda fala espera DELAY segundos antes de começar (troca de passo, repetir, marcar região...).
##   Se outra fala chegar durante a espera, só a mais recente é dita.
## - Usa a síntese de fala do sistema escolhendo a voz brasileira básica (sem variantes) e mais devagar.

signal spoken(text: String)   # emitido quando uma fala realmente começa (usado nos testes)

const DELAY := 0.6
## Taxa da síntese do sistema (1.0 = normal). O eSpeak-NG é rápido por padrão.
const SYSTEM_RATE := 0.72

var _voice := ""
var _timer: Timer
var _pending := ""


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DELAY
	_timer.timeout.connect(_speak_pending)
	add_child(_timer)
	_voice = pick_voice(_available_voices())


func _exit_tree() -> void:
	stop()


func has_voice() -> bool:
	return _voice != ""


func voice_name() -> String:
	return _voice


## Agenda uma fala para daqui a DELAY segundos, interrompendo o que estiver sendo dito.
func say(text: String) -> void:
	if text.strip_edges() == "":
		return
	_stop_engine()
	_pending = text
	_timer.start(DELAY)


## Cancela a fala pendente e a que estiver em andamento.
func stop() -> void:
	_pending = ""
	if _timer:
		_timer.stop()
	_stop_engine()


func is_pending() -> bool:
	return _pending != "" and _timer and not _timer.is_stopped()


func _speak_pending() -> void:
	var text := _pending
	_pending = ""
	if text == "":
		return
	spoken.emit(text)
	if _voice != "":
		DisplayServer.tts_speak(text, _voice, 100, 1.0, SYSTEM_RATE, 0, true)


func _stop_engine() -> void:
	if _voice != "":
		DisplayServer.tts_stop()


static func _available_voices() -> Array:
	if not ProjectSettings.get_setting("audio/general/text_to_speech", false):
		return []
	return DisplayServer.tts_get_voices()


## Escolhe a voz brasileira "pura". No Linux o speech-dispatcher lista centenas de variantes do eSpeak
## ("Portuguese (Brazil)+Demonic"...) e o campo de idioma vem sem região, então o nome é o critério principal.
static func pick_voice(voices: Array) -> String:
	var best := ""
	var best_score := -1
	for voice in voices:
		var name := String(voice.get("name", ""))
		var id := String(voice.get("id", name))
		var language := String(voice.get("language", "")).to_lower().replace("_", "-")
		var lower := name.to_lower()
		var score := -1
		var is_variant := name.contains("+")
		if language.begins_with("pt-br") or lower.contains("brazil") or lower.contains("brasil"):
			score = 100
		elif language.begins_with("pt") or lower.contains("portug"):
			score = 40
		if score < 0:
			continue
		if is_variant:
			score -= 30
		if lower.contains("natural") or lower.contains("neural") or lower.contains("online"):
			score += 10   # vozes de melhor qualidade em outros sistemas (Windows/macOS)
		if score > best_score:
			best_score = score
			best = id
	return best
