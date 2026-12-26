extends Node3D
## Uma pessoa do Mixamo (modelos/pessoas/*.glb, feitos por tools/pessoas.py com as animações dentro): o jogador a pé
## (scripts/a_pe.gd), os pedestres (scripts/pedestres.gd), os outros jogadores a pé e quem vai na garupa.
## A frente é o -Z do nó, como a moto.

const MODELOS := ["remy", "megan", "kate"]
const EM_LOOP := ["andar", "correr", "parado", "arma_parado", "arma_andar", "sentado", "guarda", "pistola_parado", "pistola_andar",
	"pistola_correr", "agachado", "agachado_andar"]
const POS_NA_MAO := Vector3(0.0, 0.075, 0.0) # metros, no espaço do osso da mão: o cabo no meio da palma
const ARMA_NA_PALMA := Vector3(-0.07, -0.02, 0.02) # metros, no espaço da pistola: o cabo no meio da mão (acertado no jogo)
const PILOTO_ATRAS := Vector3(0.065, 0.0, 0.005) # no piloto (o jogador): acertado no jogo pelo editor (23/12)
const QUADRIL_SENTADO := 0.59 # na animação "sentado", do chão do nó até a junta do quadril (medido)

static var _cenas := {}
static var _pistola: PackedScene

var anim: AnimationPlayer
var esqueleto: Skeleton3D
var atual := ""
var _arma: Node3D
var _modelo := ""



func montar(modelo: String) -> void:
	_modelo = modelo
	if not _cenas.has(modelo):
		_cenas[modelo] = load("res://modelos/pessoas/%s.glb" % modelo)
	var m: Node3D = _cenas[modelo].instantiate()
	m.rotation.y = PI # o Mixamo olha pro +Z
	add_child(m)
	anim = m.find_children("*", "AnimationPlayer", true, false)[0]
	esqueleto = m.find_children("*", "Skeleton3D", true, false)[0]
	for nome in EM_LOOP:
		if anim.has_animation(nome):
			anim.get_animation(nome).loop_mode = Animation.LOOP_LINEAR # o recurso é o mesmo pra todos: tanto faz repetir
	for mi: GeometryInstance3D in m.find_children("*", "GeometryInstance3D", true, false):
		mi.visibility_range_end = 110.0 # longe, ninguém vê gente de 1,8 m
	tocar("parado")


## Troca de animação misturando com a anterior; `vel` negativa anda pra trás.
func tocar(nome: String, mistura := 0.2, vel := 1.0) -> void:
	if nome != atual:
		anim.play(nome, mistura)
		atual = nome
	anim.speed_scale = vel


## Pistola na mão direita (ou tira, com false).
func segurar(com_arma: bool) -> void:
	if _arma:
		_arma.get_parent().queue_free()
		_arma = null
	if not com_arma:
		return
	if _pistola == null:
		_pistola = load("res://modelos/armas/pistola.glb")
	var osso := BoneAttachment3D.new()
	for i in esqueleto.get_bone_count():
		if esqueleto.get_bone_name(i).ends_with("RightHand"):
			osso.bone_idx = i
	esqueleto.add_child(osso)
	_arma = _pistola.instantiate()
	osso.add_child(_arma)
	# giro medido na pose "arma_parado" (cano pra frente do corpo, em pé); o osso tem Y pro lado dos dedos
	var giro := Basis(Vector3(0.008, 0.216, -0.976), Vector3(0.999, 0.033, 0.016), Vector3(0.035, -0.976, -0.216)) \
		* Basis(Vector3.UP, -PI / 2) # o pistola.glb saiu com o cano no -X (não no -Z): gira pra frente
	var escala := Vector3.ONE # o esqueleto do Mixamo vem em centímetros (sem depender de já estar na cena)
	var n: Node = esqueleto
	while n != self:
		escala *= (n as Node3D).scale
		n = n.get_parent()
	_arma.transform = Transform3D(giro.scaled(Vector3.ONE / escala), POS_NA_MAO / escala) * Transform3D(Basis(), ARMA_NA_PALMA + (PILOTO_ATRAS if _modelo == "piloto" else Vector3.ZERO))


## Tiro: o cano sobe e a pistola recua um pouco, e volta (no espaço da pistola o cano é o -X).
func coice() -> void:
	if _arma == null:
		return
	var base := _arma.transform
	var t := create_tween()
	t.tween_property(_arma, "transform", base * Transform3D(Basis(Vector3.BACK, -0.4), Vector3(0.035, 0, 0)), 0.04)
	t.tween_property(_arma, "transform", base, 0.12)


## Ponta do cano (pro clarão do tiro), ou a mão.
func boca_da_arma() -> Vector3:
	if _arma:
		return _arma.global_transform * Vector3(0, 0.05, -0.16)
	return global_position + Vector3.UP * 1.4
