class_name Speech
extends Node
## Voz do app (pt-BR).
## - Toda fala espera DELAY segundos antes de começar (troca de passo, repetir, marcar região...).
##   Se outra fala chegar durante a espera, só a mais recente é dita.
## - Usa a voz neural Piper (pasta `tts/`, offline) quando disponível: um único processo fica aberto
##   e recebe as frases por pipe, então cada frase fica pronta em ~0,1–0,3 s (dentro da espera).
##   As falas geradas ficam em cache (`user://tts_cache`), então frases repetidas tocam na hora.
## - Sem o Piper, usa a síntese do sistema com a voz brasileira básica, mais devagar.

signal spoken(text: String)   # emitido quando uma fala realmente começa (usado nos testes)

const DELAY := 0.6
## Taxa da síntese do sistema (1.0 = normal). O eSpeak-NG é rápido por padrão.
const SYSTEM_RATE := 0.72
## Piper: duração dos fonemas (>1 = mais devagar) e pausa entre frases.
const PIPER_LENGTH_SCALE := 1.1
const PIPER_SENTENCE_SILENCE := 0.25
const PIPER_VOICE := "voices/pt_BR-faber-medium.onnx"
## Se a fala neural não ficar pronta neste tempo, usa a voz do sistema.
const PIPER_TIMEOUT := 3.0

var _voice := ""
var _timer: Timer
var _pending := ""

var _player: AudioStreamPlayer
var _piper_pid := -1
var _piper_stdio: FileAccess
var _piper_stderr: FileAccess
var _cache_dir := ""
var _requested := {}          # caminho do wav -> true
var _awaiting := ""           # wav esperando ficar pronto para tocar
var _awaiting_text := ""
var _awaiting_since := 0.0


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DELAY
	_timer.timeout.connect(_speak_pending)
	add_child(_timer)
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_voice = pick_voice(_available_voices())
	_start_piper()


func _exit_tree() -> void:
	stop()
	if _piper_pid > 0 and OS.is_process_running(_piper_pid):
		OS.kill(_piper_pid)
	_piper_pid = -1


func has_voice() -> bool:
	return uses_piper() or _voice != ""


func uses_piper() -> bool:
	return _piper_pid > 0 and OS.is_process_running(_piper_pid)


func voice_name() -> String:
	return "Piper pt_BR-faber-medium" if uses_piper() else _voice


## Agenda uma fala para daqui a DELAY segundos, interrompendo o que estiver sendo dito.
## Com o Piper, a geração começa já, para estar pronta quando a espera terminar.
func say(text: String) -> void:
	text = text.strip_edges()
	if text == "":
		return
	_stop_engines()
	_pending = text
	_timer.start(DELAY)
	if uses_piper():
		_request(text)


## Cancela a fala pendente e a que estiver em andamento.
func stop() -> void:
	_pending = ""
	if _timer:
		_timer.stop()
	_stop_engines()


func is_pending() -> bool:
	return (_pending != "" and _timer and not _timer.is_stopped()) or _awaiting != ""


func _speak_pending() -> void:
	var text := _pending
	_pending = ""
	if text == "":
		return
	if uses_piper():
		_awaiting = _path_for(text)
		_awaiting_text = text
		_awaiting_since = Time.get_ticks_msec() / 1000.0
		_request(text)
		_try_play_awaiting()
	else:
		_speak_system(text)


func _speak_system(text: String) -> void:
	spoken.emit(text)
	if _voice != "":
		DisplayServer.tts_speak(text, _voice, 100, 1.0, SYSTEM_RATE, 0, true)


func _stop_engines() -> void:
	_awaiting = ""
	if _player:
		_player.stop()
	if _voice != "":
		DisplayServer.tts_stop()


func _process(_delta: float) -> void:
	if _piper_pid <= 0:
		return
	_drain_pipes()
	if _awaiting != "":
		_try_play_awaiting()


func _try_play_awaiting() -> void:
	if _awaiting == "":
		return
	if _wav_complete(_awaiting):
		var stream := AudioStreamWAV.load_from_file(_awaiting)
		var text := _awaiting_text
		_awaiting = ""
		if stream:
			_player.stream = stream
			_player.play()
			spoken.emit(text)
		else:
			_speak_system(text)
	elif not uses_piper() or Time.get_ticks_msec() / 1000.0 - _awaiting_since > PIPER_TIMEOUT:
		var text := _awaiting_text
		_awaiting = ""
		push_warning("Voz neural indisponível; usando a voz do sistema.")
		_speak_system(text)


# --- Piper -----------------------------------------------------------------------

## Procura a pasta `tts/` no projeto (editor) ou ao lado do executável (jogo exportado).
static func find_tts_dir() -> String:
	var candidates: Array[String] = []
	if OS.has_feature("editor"):
		candidates.append(ProjectSettings.globalize_path("res://tts"))
	candidates.append(OS.get_executable_path().get_base_dir().path_join("tts"))
	for dir in candidates:
		if dir != "" and FileAccess.file_exists(dir.path_join(_piper_binary())) and FileAccess.file_exists(dir.path_join(PIPER_VOICE)):
			return dir
	return ""


static func _piper_binary() -> String:
	return "piper/piper.exe" if OS.get_name() == "Windows" else "piper/piper"


func _start_piper() -> void:
	if not OS.has_feature("pc"):
		return   # celulares e web: sem processos externos, usa a voz do sistema
	var dir := find_tts_dir()
	if dir == "":
		print_rich("[color=yellow]Voz neural (Piper) não instalada: usando a voz do sistema, que pode soar robótica. "
			+ "Para instalar, rode tools/baixar_voz.sh (Linux/macOS) ou tools\\baixar_voz.ps1 (Windows).[/color]")
		return
	_cache_dir = ProjectSettings.globalize_path("user://tts_cache")
	DirAccess.make_dir_recursive_absolute(_cache_dir)
	var result := OS.execute_with_pipe(dir.path_join(_piper_binary()), [
		"--model", dir.path_join(PIPER_VOICE),
		"--json-input", "--quiet",
		"--output_dir", _cache_dir,
		"--length_scale", str(PIPER_LENGTH_SCALE),
		"--sentence_silence", str(PIPER_SENTENCE_SILENCE),
	], false)
	if result.is_empty():
		push_warning("Não foi possível iniciar o Piper; usando a voz do sistema.")
		return
	_piper_pid = result.pid
	_piper_stdio = result.stdio
	_piper_stderr = result.stderr
	# Aquece o modelo (a primeira frase demora mais por carregar a voz).
	_request("Olá.")


## Nome do arquivo no cache: depende do texto e dos ajustes da voz.
func _path_for(text: String) -> String:
	var key := "%s|%s|%s|%s" % [text, PIPER_VOICE, PIPER_LENGTH_SCALE, PIPER_SENTENCE_SILENCE]
	return _cache_dir.path_join(key.md5_text() + ".wav")


func _request(text: String) -> void:
	var path := _path_for(text)
	if _requested.has(path) or _wav_complete(path):
		return
	_requested[path] = true
	var line := JSON.stringify({"text": text, "output_file": path}) + "\n"
	_piper_stdio.store_buffer(line.to_utf8_buffer())
	_piper_stdio.flush()


## Lê e descarta a saída do Piper para o pipe nunca encher e travar o processo.
func _drain_pipes() -> void:
	for pipe in [_piper_stdio, _piper_stderr]:
		if pipe:
			pipe.get_buffer(65536)


## Um WAV está pronto quando o tamanho do arquivo bate com o informado no cabeçalho.
static func _wav_complete(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 44:
		return false
	file.seek(4)
	var riff_size := file.get_32()
	return riff_size > 36 and file.get_length() >= riff_size + 8


# --- Voz do sistema --------------------------------------------------------------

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
		if lower.contains("online") or lower.contains("cloud") or lower.contains("network"):
			score -= 20   # vozes na nuvem: precisam de internet; o app deve funcionar offline
		elif lower.contains("natural") or lower.contains("neural") or lower.contains("premium") or lower.contains("enhanced"):
			score += 10   # vozes instaladas de melhor qualidade (Windows/macOS)
		if score > best_score:
			best_score = score
			best = id
	return best
