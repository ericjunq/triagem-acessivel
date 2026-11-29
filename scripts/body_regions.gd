class_name BodyRegions
extends RefCounted
## Mapeamento da superfície do modelo 3D para regiões do corpo.
## O modelo tem os pés em y = 0, altura BODY_HEIGHT e olha para +Z.
## O lado direito anatômico fica em x < 0.
##
## Cada vértice da malha recebe uma região uma única vez (`classify`). O clique usa o rótulo
## do triângulo tocado e o destaque pinta exatamente os mesmos vértices, então a área que
## acende é sempre a área que conta como clique.
##
## 1. O grupo (cabeça, pescoço, tronco, braço, perna) vem do osso mais próximo do esqueleto MakeHuman.
## 2. Dentro de braços e pernas, a parte (ombro, cotovelo, mão, joelho, pé...) vem da posição ao longo
##    do membro, com cortes nas articulações.
## 3. Frente/costas vem da direção da superfície (normal), não do ângulo de visão.

const BODY_HEIGHT := 3.45

## Regiões da frente, na ordem da lista acessível.
const FRONT_REGIONS: Array[String] = [
	"Cabeça", "Pescoço",
	"Ombro direito", "Ombro esquerdo",
	"Peito", "Barriga",
	"Braço direito", "Braço esquerdo",
	"Cotovelo direito", "Cotovelo esquerdo",
	"Antebraço direito", "Antebraço esquerdo",
	"Mão direita", "Mão esquerda",
	"Coxa direita", "Coxa esquerda",
	"Joelho direito", "Joelho esquerdo",
	"Perna direita", "Perna esquerda",
	"Pé direito", "Pé esquerdo",
]

## Nome da região correspondente nas costas. Regiões ausentes recebem " (atrás)".
const BACK_NAMES := {
	"Peito": "Costas (em cima)",
	"Barriga": "Costas (embaixo)",
}

## Articulações do lado esquerdo (x > 0), extraídas do esqueleto MakeHuman; o lado direito é espelhado.
const SHOULDER_IN := Vector3(0.16, 2.80, -0.16)
const SHOULDER := Vector3(0.36, 2.77, -0.19)
const ELBOW := Vector3(0.637, 2.431, -0.192)
const WRIST := Vector3(0.878, 2.219, 0.138)
const FINGER_TIP := Vector3(0.974, 1.985, 0.395)
const HIP := Vector3(0.225, 1.819, -0.194)
const KNEE := Vector3(0.322, 0.968, -0.154)
const ANKLE := Vector3(0.447, 0.204, -0.221)
const HEEL := Vector3(0.447, 0.10, -0.26)
const TOE := Vector3(0.47, 0.06, 0.25)

const TORSO_SPLIT_CHEST := 2.36   # acima: peito / costas (em cima)
const TORSO_SPLIT_BACK := 1.98    # abaixo (nas costas): bumbum
const SHOULDER_LENGTH := 0.07     # quanto do braço, a partir do ombro, ainda é "ombro"
const ELBOW_HALF := 0.09          # meia largura da faixa do cotovelo
const WRIST_MARGIN := 0.015       # a mão começa um pouco antes da articulação do punho
const KNEE_HALF := 0.11           # meia altura da faixa do joelho
const FOOT_TOP := 0.22            # abaixo disto, na perna, é pé
const INSTEP_TOP := 0.32          # peito do pé: mais alto na frente do tornozelo
const INSTEP_FORWARD := 0.09      # ...a partir desta distância à frente do tornozelo

## Ossos que decidem o grupo: [grupo, ponto A, ponto B, espessura].
static var _bones: Array = []


static func _get_bones() -> Array:
	if not _bones.is_empty():
		return _bones
	_bones = [
		["Cabeça", Vector3(0, 3.05, -0.19), Vector3(0, 3.38, -0.20), 0.2],
		["Pescoço", Vector3(0, 2.74, -0.20), Vector3(0, 3.0, -0.20), 0.2],
		["Tronco", Vector3(0, 1.86, -0.19), Vector3(0, 2.62, -0.19), 0.30],
	]
	for side in [-1.0, 1.0]:
		var m := Vector3(side, 1, 1)
		_bones.append(["Braço", SHOULDER_IN * m, SHOULDER * m, 0.13])
		_bones.append(["Braço", SHOULDER * m, ELBOW * m, 0.09])
		_bones.append(["Braço", ELBOW * m, WRIST * m, 0.07])
		_bones.append(["Braço", WRIST * m, FINGER_TIP * m, 0.08])
		_bones.append(["Perna", HIP * m, KNEE * m, 0.19])
		_bones.append(["Perna", KNEE * m, ANKLE * m, 0.11])
		_bones.append(["Perna", HEEL * m, TOE * m, 0.09])
	return _bones


## Fator de largura aplicado ao modelo para a figura feminina/masculina (como `reshapeBody`).
static func width_factor(y: float, gender: String) -> float:
	var h := y / BODY_HEIGHT
	var shoulder := maxf(0.0, 1.0 - absf(h - 0.76) / 0.13)
	var waist := maxf(0.0, 1.0 - absf(h - 0.57) / 0.1)
	var hips := maxf(0.0, 1.0 - absf(h - 0.46) / 0.11)
	if gender == "male":
		return 1.0 + shoulder * 0.06 - waist * 0.025 - hips * 0.04
	return 1.0 - shoulder * 0.04 - waist * 0.035 + hips * 0.07


## Adiciona o lado ("direito"/"esquerdo") com a concordância de gênero correta.
static func _with_side(base: String, right: bool) -> String:
	var feminine := base in ["Mão", "Coxa", "Perna"]
	if right:
		return base + (" direita" if feminine else " direito")
	return base + (" esquerda" if feminine else " esquerdo")


static func back_label(front: String) -> String:
	if BACK_NAMES.has(front):
		return BACK_NAMES[front]
	return front + " (atrás)"


## Converte o nome das costas para o da frente ("" se não for uma região das costas).
static func front_label_for(label: String) -> String:
	for front in BACK_NAMES:
		if BACK_NAMES[front] == label:
			return front
	if label.ends_with(" (atrás)"):
		return label.trim_suffix(" (atrás)")
	return ""


static func is_back_label(label: String) -> bool:
	return label == "Bumbum" or front_label_for(label) != ""


## Lista de regiões exibida na lista acessível para cada vista.
static func regions_for_side(side: String) -> Array[String]:
	if side == "front":
		return FRONT_REGIONS.duplicate()
	var labels: Array[String] = []
	for region in FRONT_REGIONS:
		labels.append(back_label(region))
	labels.insert(labels.find("Costas (embaixo)") + 1, "Bumbum")
	return labels


## Todas as regiões possíveis (frente, costas e bumbum).
static func all_regions() -> Array[String]:
	var labels := regions_for_side("front")
	labels.append_array(regions_for_side("back"))
	return labels


static func _closest_on_segment(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return a + ab * t


## Distância percorrida ao longo de uma cadeia de articulações até o ponto mais próximo de `p`.
static func _arc_length(p: Vector3, chain: Array[Vector3]) -> float:
	var best := INF
	var best_length := 0.0
	var walked := 0.0
	for i in chain.size() - 1:
		var a := chain[i]
		var b := chain[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best:
			best = d
			best_length = walked + ab.length() * t
		walked += ab.length()
	return best_length


static func _arm_part(p: Vector3, m: Vector3) -> String:
	var chain: Array[Vector3] = [SHOULDER_IN * m, SHOULDER * m, ELBOW * m, WRIST * m, FINGER_TIP * m]
	var s := _arc_length(p, chain)
	var s_shoulder := SHOULDER_IN.distance_to(SHOULDER)
	var s_elbow := s_shoulder + SHOULDER.distance_to(ELBOW)
	var s_wrist := s_elbow + ELBOW.distance_to(WRIST)
	if s < s_shoulder + SHOULDER_LENGTH:
		return "Ombro"
	if absf(s - s_elbow) < ELBOW_HALF:
		return "Cotovelo"
	if s < s_elbow:
		return "Braço"
	if s < s_wrist - WRIST_MARGIN:
		return "Antebraço"
	return "Mão"


static func _leg_part(p: Vector3, m: Vector3) -> String:
	var ankle := ANKLE * m
	var instep: bool = p.y < INSTEP_TOP and p.z > ankle.z + INSTEP_FORWARD
	if p.y < FOOT_TOP or instep:
		return "Pé"
	if absf(p.y - KNEE.y) < KNEE_HALF:
		return "Joelho"
	return "Coxa" if p.y > KNEE.y else "Perna"


## Região de um ponto da superfície (coordenadas da malha base) com a normal da superfície.
static func classify(p: Vector3, normal: Vector3) -> String:
	var group := ""
	var best_score := INF
	for bone in _get_bones():
		var score := p.distance_to(_closest_on_segment(p, bone[1], bone[2])) / float(bone[3])
		if score < best_score:
			best_score = score
			group = bone[0]
	var right := p.x < 0.0
	var m := Vector3(-1.0 if right else 1.0, 1, 1)
	var back := normal.z < 0.0

	match group:
		"Cabeça", "Pescoço":
			return back_label(group) if back else group
		"Tronco":
			if back:
				if p.y >= TORSO_SPLIT_CHEST:
					return "Costas (em cima)"
				return "Costas (embaixo)" if p.y >= TORSO_SPLIT_BACK else "Bumbum"
			return "Peito" if p.y >= TORSO_SPLIT_CHEST else "Barriga"
		"Braço":
			var part := _arm_part(p, m)
			if part == "Mão":
				# Nas mãos (palma virada para o corpo): costas da mão = lado de fora.
				back = normal.x * m.x > 0.35 or (normal.z < -0.5)
			var label := _with_side(part, right)
			return back_label(label) if back else label
		_:
			var part := _leg_part(p, m)
			if part == "Pé":
				# O pé é horizontal: "atrás" é só o calcanhar.
				back = p.z < ANKLE.z - 0.02 and normal.z < 0.3
			var label := _with_side(part, right)
			return back_label(label) if back else label


## Roupinha pintada no boneco (deixa a figura mais amigável e sem aparência de corpo nu).
enum Clothing { SKIN, SHIRT, SHORTS, SHOES, HAIR }

const SHIRT_BOTTOM := 1.95    # barra da camiseta
const SLEEVE_END := 2.60      # fim da manga curta
const SHORTS_END := 1.36      # barra da bermuda (acima do joelho)


## Peça de roupa de um vértice da malha base, a partir da sua região.
static func clothing(p: Vector3, label: String, normal := Vector3.ZERO) -> Clothing:
	if label.begins_with("Cabeça") and _is_hair(p, normal):
		return Clothing.HAIR
	var base := front_label_for(label)
	if base == "":
		base = label
	if base == "Bumbum":
		return Clothing.SHORTS
	if base in ["Peito", "Barriga", "Costas (em cima)", "Costas (embaixo)"]:
		return Clothing.SHIRT if p.y >= SHIRT_BOTTOM else Clothing.SHORTS
	if base.begins_with("Ombro"):
		return Clothing.SHIRT
	if base.begins_with("Braço"):
		return Clothing.SHIRT if p.y >= SLEEVE_END else Clothing.SKIN
	if base.begins_with("Coxa"):
		return Clothing.SHORTS if p.y >= SHORTS_END else Clothing.SKIN
	if base.begins_with("Pé"):
		return Clothing.SHOES
	return Clothing.SKIN


## Cabelo pintado: topo e parte de trás da cabeça, deixando rosto e orelhas à mostra.
static func _is_hair(p: Vector3, normal: Vector3) -> bool:
	if p.y >= 3.285 - 0.5 * p.x * p.x:
		return true
	if normal.z < -0.05 and p.y > 3.08:
		return true
	return absf(p.x) > 0.075 and p.y > 3.215 and normal.z < 0.45


## Mesmo que `classify`, para um ponto do modelo já ajustado à figura feminina/masculina.
static func region_at(point: Vector3, normal: Vector3, gender: String = "female") -> String:
	var factor := width_factor(point.y, gender)
	var p := Vector3(point.x / factor, point.y, point.z)
	var n := Vector3(normal.x * factor, normal.y, normal.z).normalized()
	return classify(p, n)
