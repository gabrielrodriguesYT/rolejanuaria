extends Node3D
## O jogador a pé (desceu da moto; scripts/jogo.gd troca): anda pelas ruas e calçadas, briga no soco ou com a pistola
## (os 2 slots de arma em cima da tela) e vai na garupa da moto de outro jogador (multijogador).
## Controles: o joystick (ou as setas e o botão de andar) vira e anda; o joystick todo pra frente corre.
## Teclado: W/S andam (W corre), A/D viram, 1/2 trocam de arma, espaço ataca, G desce/sobe da moto, Shift corre,
## X pula, Ctrl agacha.

const Pessoa := preload("res://scripts/pessoa.gd")
const ANDAR := 1.5 # m/s
const CORRER := 4.6
const COM_ARMA := 2.2 # andando apontando a pistola
const ALCANCE_TIRO := 70.0
const ALCANCE_SOCO := 1.4
const ESPERA_TIRO := 0.3
const DISPARADA := 5.6 # segurando o botão de correr
const TECLAS := {descer_montar = [KEY_G], arma_1 = [KEY_1], arma_2 = [KEY_2], atacar = [KEY_SPACE],
	correr = [KEY_SHIFT], pular = [KEY_X], agachar = [KEY_CTRL], ligar_moto = [KEY_L]}
const PARTES_DA_CABECA := ["Head", "Hair", "Glasses", "Eye", "Teeth"] # somem na 1ª pessoa (a sombra fica)

var mapa: Node3D
var pedestres: Node # scripts/pedestres.gd
var policia: Node # scripts/policia.gd (vê o tiro; PMs também levam bala)
var transito: Node # scripts/transito.gd (quem pilota ou dirige também leva bala)
var ativo := false
var velocidade := 0.0 # m/s pra frente (scripts/transito.gd freia atrás de quem está na frente)
var arma := 0 # 0 soco, 1 pistola
signal pediu_pistola
var tem_pistola := func() -> bool: return true # scripts/jogo.gd troca: a pistola é comprada
var na_garupa: Node3D = null # moto de outro jogador em que vai sentado atrás
var primeira_pessoa := false # botão da câmera: na cabeça, vendo as mãos e a pistola
var camera: Camera3D
var corpo: Node3D
var _orbita := 0.0 # na garupa: câmera girada em volta (arrastando o dedo), como na moto
var _cam_yaw := 0.0 # a pé: rumo da câmera no mundo, solto do corpo (estilo GTA SA)
var _rumo := 0.0 # pra onde o passo vai (o corpo vira pra lá; com a pistola pode andar de lado e de ré)
var _tras := false # com a pistola andando de ré (animação ao contrário)
var _sem_arrasto := 0.0 # tempo desde o último arrasto: depois de um tempo a câmera volta pra trás do corpo
var _dedos := {} # toques que começaram na metade direita da tela: esses giram a câmera
var _mira := 0.0 # com a pistola: mira pra cima (+) e pra baixo (-)
var _golpe := 0.0 # quanto falta do soco
var _acertou := false
var _espera := 0.0
var _cabeca := -1 # osso da cabeça (câmera de 1ª pessoa)
var _clarao: OmniLight3D
var _som_tiro: AudioStreamPlayer3D
var _som_soco: AudioStreamPlayer3D
var agachado := false
var _pulo := 0.0 # quanto falta do pulo (a altura vem da própria animação do Mixamo)


## As ações novas (as da moto estão no project.godot).
static func registrar_teclas() -> void:
	for acao: String in TECLAS:
		if InputMap.has_action(acao):
			continue
		InputMap.add_action(acao)
		for k: Key in TECLAS[acao]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(acao, e)


func _ready() -> void:
	corpo = Pessoa.new()
	add_child(corpo)
	corpo.montar("piloto") # o mesmo da moto (tools/piloto_a_pe.py)
	for i in corpo.esqueleto.get_bone_count():
		if corpo.esqueleto.get_bone_name(i).ends_with("Head"):
			_cabeca = i
	camera = Camera3D.new()
	camera.top_level = true # segue com atraso, sem tremer junto com o corpo
	camera.far = 1200.0
	camera.near = 0.03
	add_child(camera)
	_clarao = OmniLight3D.new()
	_clarao.light_color = Color(1.0, 0.8, 0.45)
	_clarao.omni_range = 6.0
	_clarao.light_energy = 0.0
	_clarao.top_level = true
	add_child(_clarao)
	_som_tiro = _som(_estalo(0.35, 18.0, 0.15), 4.0)
	_som_soco = _som(_estalo(0.09, 60.0, 0.85), -2.0)
	ativar(false)


func _som(onda: AudioStreamWAV, db: float) -> AudioStreamPlayer3D:
	var s := AudioStreamPlayer3D.new()
	s.stream = onda
	s.volume_db = db
	s.position = Vector3.UP * 1.4
	add_child(s)
	return s


## Estalo sintetizado: ruído que some rápido (`some`: quanto maior, mais curto); `grave` 0..1 abafa (soco).
func _estalo(duracao: float, some: float, grave: float) -> AudioStreamWAV:
	var taxa := 22050
	var n := int(duracao * taxa)
	var dados := PackedByteArray()
	dados.resize(n * 2)
	var f := 0.0
	var rng := RandomNumberGenerator.new()
	for i in n:
		var t := float(i) / taxa
		f = lerpf(rng.randf_range(-1.0, 1.0), f, grave) # passa-baixa
		var v := f * exp(-some * t) * (1.0 + 2.0 * exp(-300.0 * t)) # o estampido no começo
		dados.encode_s16(i * 2, int(clampf(v * 0.6, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = taxa
	w.data = dados
	return w


## Liga (desceu da moto, `lugar` em pé do lado dela) ou desliga (subiu de novo).
func ativar(sim: bool, lugar := Transform3D()) -> void:
	ativo = sim
	visible = sim
	set_process(sim)
	set_process_unhandled_input(sim)
	velocidade = 0.0
	na_garupa = null
	if sim:
		global_transform = lugar
		_orbita = 0.0
		_cam_yaw = rotation.y
		_rumo = rotation.y
		_mira = 0.0
		agachado = false
		_mostrar_cabeca() # pode já chegar em 1ª pessoa (a mesma vista da moto)
		_posicionar_camera(1.0)
		camera.make_current()


func trocar_arma(qual: int) -> void:
	arma = qual
	corpo.segurar(arma == 1)
	_golpe = 0.0


## Pra rede (scripts/jogo.gd manda junto com o estado da moto, parada).
func estado() -> Array:
	return [global_position, rotation.y, corpo.atual, arma, corpo.anim.speed_scale]


func _process(delta: float) -> void:
	_espera -= delta
	_clarao.light_energy = move_toward(_clarao.light_energy, 0.0, 120.0 * delta)
	if na_garupa != null:
		global_transform = na_garupa.banco_garupa()
		velocidade = 0.0
		corpo.tocar("sentado")
		_posicionar_camera(1.0 - exp(-10.0 * delta))
		return
	if Input.is_action_just_pressed("camera"):
		primeira_pessoa = not primeira_pessoa
		_mira = 0.0
		_mostrar_cabeca()
		_posicionar_camera(1.0)
	_pulo -= delta
	if Input.is_action_just_pressed("agachar") and _pulo <= 0.0:
		agachado = not agachado
	if Input.is_action_just_pressed("pular") and _pulo <= 0.0 and _golpe <= 0.0:
		agachado = false
		_pulo = corpo.anim.get_animation("pular").length / 1.2
		corpo.atual = ""
		corpo.tocar("pular", 0.1, 1.2)
	if Input.is_action_just_pressed("arma_1"):
		trocar_arma(0)
	if Input.is_action_just_pressed("arma_2"):
		if tem_pistola.call():
			trocar_arma(1)
		else:
			pediu_pistola.emit() # scripts/jogo.gd oferece a compra
	var entrada := Vector2(Input.get_axis("esquerda", "direita"),
		maxf(Input.get_action_strength("acelerar"), Input.get_action_strength("grau_frente"))
		- maxf(Input.get_action_strength("frear"), Input.get_action_strength("grau_tras")))
	var forca := minf(entrada.length(), 1.0)
	var mirando := arma == 1 or primeira_pessoa
	_sem_arrasto += delta
	var alvo := 0.0
	_tras = false
	if forca > 0.1:
		if mirando: # o corpo segue a mira (arrastar o dedo); o analógico anda pros lados e de ré
			_rumo = rotation.y + atan2(-entrada.x, entrada.y)
			_tras = entrada.y < -0.3
			alvo = (COM_ARMA if arma == 1 else ANDAR) * forca
			if arma != 1 and not _tras: # 1ª pessoa sem pistola: anda e corre como na 3ª
				alvo = lerpf(ANDAR, CORRER, smoothstep(0.6, 0.95, forca)) * minf(forca * 2.0, 1.0)
				if Input.is_action_pressed("correr"):
					alvo = DISPARADA
		else: # estilo GTA SA: o analógico aponta pra onde ir em relação à câmera, e o corpo vira pra lá
			_rumo = _cam_yaw + atan2(-entrada.x, entrada.y)
			rotation.y = lerp_angle(rotation.y, _rumo, 1.0 - exp(-12.0 * delta))
			alvo = lerpf(ANDAR, CORRER, smoothstep(0.6, 0.95, forca)) * minf(forca * 2.0, 1.0)
			if Input.is_action_pressed("correr"):
				alvo = DISPARADA
			if entrada.y > 0.5 and _sem_arrasto > 1.5: # correndo pra frente: a câmera volta devagar pra trás dele
				_cam_yaw = lerp_angle(_cam_yaw, rotation.y, 1.0 - exp(-1.2 * delta))
	if mirando:
		_cam_yaw = rotation.y # ao guardar a pistola, a câmera continua olhando pra onde mirava
	if agachado:
		alvo = minf(alvo, ANDAR * 0.7)
	if _golpe > 0.0:
		alvo = 0.0
	velocidade = move_toward(velocidade, alvo, 9.0 * delta)
	_andar(delta)
	if Input.is_action_just_pressed("atacar") and _pulo <= 0.0:
		atacar()
	_golpe -= delta
	if _golpe > 0.0 and not _acertou and _golpe < 0.45: # o braço chegou lá
		_acertou = true
		var p: Dictionary = pedestres.no_soco(global_position, -global_basis.z, ALCANCE_SOCO)
		if not p.is_empty():
			_som_soco.play()
			pedestres.derrubar(p, -global_basis.z, 3.0)
	_animar()
	_posicionar_camera(1.0 - exp(-12.0 * delta))


## Anda pra frente; parede, árvore, carro ou rio na frente: escorrega pelo lado que dá, ou para.
func _andar(delta: float) -> void:
	var passo := Vector3.FORWARD.rotated(Vector3.UP, _rumo) * velocidade * delta
	var p := global_position
	var casa: Node3D = mapa.casa
	for tentativa: Vector3 in [passo, Vector3(passo.x, 0, 0), Vector3(0, 0, passo.z)]:
		var q := p + tentativa
		var bate: bool = casa.bateu(q.x, q.z, p.y) and not casa.bateu(p.x, p.z, p.y) if casa and casa.dentro(q.x, q.z) else mapa.bateu(q.x, q.z)
		if casa and casa.dentro(q.x, q.z) and not bate:
			bate = _corpo_bate(casa, p, q)
		if not bate:
			p = q
			break
	if p == global_position:
		velocidade = 0.0
	var chao: float = casa.altura(p.x, p.z, p.y) if casa and casa.dentro(p.x, p.z) else mapa.altura(p.x, p.z) # na casa: o andar em que está
	p.y = lerpf(global_position.y, chao, 0.5) if absf(velocidade) > 0.0 else chao
	global_position = p


func _animar() -> void:
	if _golpe > 0.0 or _pulo > 0.0:
		return
	var v := absf(velocidade)
	var sinal := -1.0 if _tras else 1.0
	if agachado:
		corpo.tocar("agachado_andar" if v > 0.15 else "agachado", 0.3, sinal * v / 0.9 if v > 0.15 else 1.0)
	elif primeira_pessoa and arma == 1: # braços esticados com a pistola na altura dos olhos (parado: balança devagar)
		corpo.tocar("pistola_andar", 0.25, sinal * maxf(v / 1.3, 1.0) if v > 0.15 else 0.25) # 0 travaria a mistura
	elif primeira_pessoa and v <= 2.6: # guarda: os punhos aparecem na frente da câmera
		corpo.tocar("guarda", 0.25)
	elif arma == 1:
		corpo.tocar("arma_andar" if v > 0.15 else "arma_parado", 0.2, sinal * maxf(v / 1.3, 1.0) if v > 0.15 else 1.0)
	elif v > 2.6:
		corpo.tocar("correr", 0.2, v / 4.4)
	elif v > 0.15:
		corpo.tocar("andar", 0.2, sinal * v / 1.4)
	else:
		corpo.tocar("parado")


func atacar() -> void:
	if arma == 0:
		if _golpe > 0.0:
			return
		corpo.atual = "" # recomeça mesmo se o último também foi soco
		corpo.tocar("soco", 0.1, 1.5)
		_golpe = corpo.anim.get_animation("soco").length / 1.5 * 0.75
		_acertou = false
		return
	if _espera > 0.0:
		return
	_espera = ESPERA_TIRO
	_som_tiro.play()
	_clarao.global_position = corpo.boca_da_arma()
	_clarao.light_energy = 6.0
	corpo.coice()
	if primeira_pessoa:
		_mira = minf(_mira + 0.02, 0.6) # coice: a pistola sobe um pouco
	var o := camera.global_position
	var d := -camera.global_basis.z
	var p: Dictionary = pedestres.alvo_do_tiro(o, d, ALCANCE_TIRO)
	if not p.is_empty():
		pedestres.derrubar(p, d, 4.0)
	if transito:
		var alvo: Array = transito.alvo_do_tiro(o, d, ALCANCE_TIRO)
		if not alvo.is_empty():
			transito.balear(alvo[0], alvo[1])
	pedestres.assustar(global_position)
	if policia:
		var pm: Dictionary = policia.alvo_do_tiro(o, d, ALCANCE_TIRO)
		if not pm.is_empty():
			policia.acertar_policial(pm)
		policia.tiro(global_position)


## Na 1ª pessoa a cabeça some (senão a câmera fica dentro dela), mas continua fazendo sombra.
func _mostrar_cabeca() -> void:
	for mi: GeometryInstance3D in corpo.find_children("*", "GeometryInstance3D", true, false):
		if PARTES_DA_CABECA.any(func(n: String) -> bool: return n in mi.name):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if primeira_pessoa \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## 3ª pessoa atrás; com a pistola, por cima do ombro direito olhando pra onde o corpo aponta (a mira no meio da tela).
func _posicionar_camera(k: float) -> void:
	camera.fov = 82.0 if primeira_pessoa and na_garupa == null else 75.0 # mais aberta na 1ª pessoa: os braços cabem
	var alvo: Transform3D
	if na_garupa != null:
		var b := Basis(Vector3.UP, na_garupa.global_rotation.y + _orbita)
		var olho := na_garupa.global_position + Vector3.UP * 2.3 + b.z * 4.6
		alvo = Transform3D(Basis.looking_at(na_garupa.global_position + Vector3.UP * 1.1 - olho), olho)
	elif primeira_pessoa: # nos olhos (um pouco na frente do rosto): as mãos e a pistola aparecem embaixo
		var b := Basis(Vector3.UP, rotation.y)
		var olho := global_position + Vector3.UP * 1.62
		if _cabeca >= 0:
			olho = (corpo.esqueleto.global_transform * corpo.esqueleto.get_bone_global_pose(_cabeca)).origin + Vector3.UP * 0.07
		alvo = Transform3D(b * Basis(Vector3.RIGHT, _mira - 0.12), olho + b.z * (-0.15 if agachado else 0.04) + Vector3.UP * 0.05) # um pouco atrás do rosto (escondido): os braços na frente; agachado, na frente (senão vê as costas)
		k = 1.0
	elif arma == 1: # por cima do ombro direito, perto: o braço e a pistola na tela
		var b := Basis(Vector3.UP, rotation.y)
		var olho := global_position + Vector3.UP * 1.62 + b.x * 0.55 + b.z * 1.25
		alvo = Transform3D(b * Basis(Vector3.RIGHT, _mira), olho)
	else:
		var b := Basis(Vector3.UP, _cam_yaw)
		var olho := _antes_da_parede(global_position + Vector3.UP * 1.6, global_position + Vector3.UP * 2.0 + b.z * 3.4)
		alvo = Transform3D(Basis.looking_at(global_position + Vector3.UP * 1.3 - olho), olho)
	camera.global_transform = camera.global_transform.interpolate_with(alvo, k) if k < 1.0 else alvo


## O corpo tem uns 30 cm de raio: sem isso chegava a 5 cm da parede (e a câmera da cabeça via o outro lado). Só
## conta o lado pra onde está indo; quem já está enfiado numa parede ou móvel (desceu da moto ali) anda livre até sair.
func _corpo_bate(casa: Node3D, p: Vector3, q: Vector3) -> bool:
	if casa.bateu(p.x, p.z, p.y):
		return false
	var ida := Vector2(q.x - p.x, q.z - p.z)
	for i in 8:
		var d := Vector2.from_angle(i * PI / 4)
		if d.dot(ida) > 0.0 and casa.bateu(q.x + d.x * 0.3, q.z + d.y * 0.3, p.y):
			return true
	return false


## Dentro da casa, a câmera de trás não passa pra fora da parede: chega perto do boneco.
func _antes_da_parede(de: Vector3, para: Vector3) -> Vector3:
	var casa: Node3D = mapa.casa
	if casa == null or not casa.dentro(de.x, de.z):
		return para
	var d := para - de
	var n := ceili(d.length() / 0.2)
	for i in range(1, n + 1):
		var q := de + d * (float(i) / n)
		if casa.dentro(q.x, q.z) and casa.bateu(q.x, q.z, global_position.y):
			return de + d * maxf(float(i) / n - 0.3 / d.length(), 0.0)
	return para


## Arrastar o dedo na metade direita da tela (o analógico fica na esquerda) gira a câmera; no PC o mouse preso gira
## a câmera (com o cursor solto, o botão direito arrastando). Com a pistola, vira o corpo e mira pra cima/baixo.
func _unhandled_input(evento: InputEvent) -> void:
	var arrasto := Vector2.ZERO
	var tela := get_viewport().get_visible_rect().size
	var mouse_preso := not OS.has_feature("mobile") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if evento is InputEventScreenTouch:
		if evento.pressed and evento.position.x > tela.x * 0.4:
			_dedos[evento.index] = true
		elif not evento.pressed:
			_dedos.erase(evento.index)
	if evento is InputEventScreenDrag and _dedos.has(evento.index):
		arrasto = evento.relative
	elif evento is InputEventMouseMotion and (mouse_preso or evento.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		arrasto = evento.relative
	if arrasto == Vector2.ZERO:
		return
	_sem_arrasto = 0.0
	if na_garupa != null:
		_orbita = wrapf(_orbita - arrasto.x * 0.01, -PI, PI)
	elif arma == 1 or primeira_pessoa:
		rotation.y -= arrasto.x * 0.006
		_mira = clampf(_mira - arrasto.y * 0.004, -0.6, 0.6)
	else:
		_cam_yaw = wrapf(_cam_yaw - arrasto.x * 0.008, -PI, PI)

