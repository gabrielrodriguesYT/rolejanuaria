extends Node3D
## Piloto: o modelo com esqueleto de modelos/piloto/piloto.glb ("Casual Man -RIGGED-" de NABEEL619, Sketchfab, CC BY),
## posado por código. O quadril vai no banco e o tronco e a cabeça seguem a pose (normal → agachado com a velocidade →
## superman). Braços e pernas são resolvidos por IK de 2 ossos com as medidas do próprio modelo: a mão fechada fica com a
## manopla passando por dentro dela (alinhada ao guidão, que vira), e os pés vão nas pedaleiras
## (ou esticados pra trás, em cima da rabeta, no superman). Os nós Quadril/Tronco/Cabeca só carregam a câmera de 1ª pessoa.

# [quadril, inclinação do tronco, inclinação da cabeça, tornozelo (lado direito), rotação do pé]
const POSES := {
	normal = [Vector3(0, 0.86, 0.2), -0.3, 0.25, Vector3(0.15, 0.39, 0.1), 0.0],
	agachado = [Vector3(0, 0.86, 0.27), -0.85, 0.7, Vector3(0.15, 0.39, 0.12), 0.0],
	superman = [Vector3(0, 0.86, 0.55), -1.5, 1.25, Vector3(0.12, 0.86, 1.05), -2.6], # deitado de barriga no banco, reto da cabeça aos pés
}
const LADOS := ["Left", "Right"] # esquerda (x negativo na moto) e direita
const DEDOS := ["Index", "Middle", "Ring", "Pinky"]
const FECHAR := [1.1, 1.3, 0.9] # quanto cada falange dobra em volta da manopla (rad)
const DEITAR_MAX := 1.35 # o tronco deita no máximo ~77° a mais pra alcançar o guidão (esportiva: peito no tanque)...$
const FRENTE_MAX := 0.2 # ...e depois o piloto chega até 20 cm pra frente no banco (encostado no tanque)
const GIRO_BASE := -0.4 # rad (~-23°): repouso rotacionado ao contrário da aceleração (punho pra cima)
const GIRO_PUNHO := 0.4 # rad (~23°): ao acelerar gira de volta ao neutro; positivo = topo da mão vai pra trás
const PUNHO_CENTRO := 1.0 # 1 = centro da mão sempre preso na manopla (punho acompanha o giro)
const TORCAO_BRACO := 0.22 # rad (~13°): torção do antebraço direito junto, pra girada aparecer no braço e não só na mão

@onready var quadril: Node3D = $Quadril
@onready var tronco: Node3D = $Quadril/Tronco
@onready var cabeca: Node3D = $Quadril/Tronco/Cabeca
@onready var pulsos: Array[Node3D] = [get_node("../Direcao/MaoE/Pulso"), get_node("../Direcao/MaoD/Pulso")] # o pai (MaoE/D) é o meio da manopla
@onready var esqueleto: Skeleton3D = $Modelo.find_children("*", "Skeleton3D", true, false)[0]
var joelhos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO] # onde cada joelho está (faíscas quando raspa)
var _ajuste_quadril := Vector3.ZERO # outra moto: banco mais alto/mais pra trás que o da CG
var _pe := Vector3(0.15, 0.39, 0.1) # onde fica o tornozelo (pedaleira; lado direito)
var _curvar := 0.0 # esportiva: tronco mais deitado pra frente
var _osso := {} # nome -> índice no esqueleto
var _m := Transform3D() # do espaço do esqueleto pro do piloto (o modelo olha pra +Z; a moto anda pra -Z)
var _g := {} # índice -> pose global nova (espaço do piloto), montada do quadril pras pontas
var _junta := Vector3.ZERO
var _deitado := 0.0 # quanto está no superman (0 a 1): o quadril gira com o tronco
var _punho := [] # por lado, no espaço da mão: [indicador→mindinho, normal da palma, centro da mão fechada]


func _ready() -> void:
	for i in esqueleto.get_bone_count():
		_osso[esqueleto.get_bone_name(i)] = i
	_m = global_transform.affine_inverse() * esqueleto.global_transform
	for lado: String in LADOS: # dedos fechados (de uma vez: a rotação é relativa à mão)
		for dedo: String in DEDOS:
			for k in 3:
				var b: int = _osso["%sHand%s%d" % [lado, dedo, k + 1]]
				esqueleto.set_bone_pose_rotation(b, esqueleto.get_bone_rest(b).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, FECHAR[k]))
		var dedao: int = _osso[lado + "HandThumb2"]
		esqueleto.set_bone_pose_rotation(dedao, esqueleto.get_bone_rest(dedao).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, 0.6))
		# a manopla passa pelo buraco da mão fechada: o meio das 4 juntas do dedo médio (elas dão a volta nela), alinhada
		# do indicador ao mindinho; a palma olha pro lado onde os dedos fecharam. Tudo medido no próprio modelo.
		var mao: int = _osso[lado + "Hand"]
		var na_mao := esqueleto.get_bone_global_pose(mao).affine_inverse()
		var juntas := []
		for j in range(1, 5):
			juntas.append(na_mao * esqueleto.get_bone_global_pose(_osso["%sHandMiddle%d" % [lado, j]]).origin)
		var buraco: Vector3 = (juntas[0] + juntas[1] + juntas[2] + juntas[3]) * 0.25
		var k := (esqueleto.get_bone_rest(_osso[lado + "HandPinky1"]).origin - esqueleto.get_bone_rest(_osso[lado + "HandIndex1"]).origin).normalized()
		var n: Vector3 = buraco - juntas[0] # do nó dos dedos pro buraco: pra onde a mão fecha
		n = (n - k * n.dot(k)).normalized()
		_punho.append([k, n, buraco])


## Posição do piloto em outra moto (scripts/moto.gd trocar_moto).
func ajustar(quadril_a_mais: Vector3, pe: Vector3, curvar: float) -> void:
	_ajuste_quadril = quadril_a_mais
	_pe = pe
	_curvar = curvar


## Malhas que em 1ª pessoa só fazem sombra (a câmera fica atrás da cabeça, na altura dos ombros).
func partes_fp() -> Array:
	return $Modelo.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool:
		return not String(m.name) in ["Wolf3D_Body", "Wolf3D_Outfit_Bottom", "Wolf3D_Outfit_Footwear"])


## `caido`: corpo esticado, braços e pernas soltos (a moto posiciona o piloto no chão).
## `joelho`: -1 a 1, quanto sai de lado na curva (sinal = lado de dentro); o joelho de dentro abre até o chão.
## `pe_chao`: 0 a 1, pés saindo das pedaleiras pro chão (parado ou de ré); `passo`: fase da passada empurrando de ré.
var empinado := 0.0 # grau da moto (rad): o piloto joga o corpo pra frente pra não ficar deitado de costas
var HANG_OFF := Vector3(0.1, 0.0, 0.35) # na curva: [quadril pro lado (m), quadril descendo (m), tronco deitando (rad)]
var levantar := 0.0 # metros: sai do banco (pulo do quebra-molas), em pé nas pedaleiras
var mexer := 0.0 # acelerador menos freio (suavizado): acelerando ele se encolhe, freando levanta o tronco
var punho := 0.0 # 0..1: acelerador aberto; gira a mão direita em volta da manopla (só motos; scripts/moto.gd)


func posar(agachar: float, superman: float, caido := false, joelho := 0.0, pe_chao := 0.0, passo := 0.0) -> void:
	_deitado = 0.0 if caido else superman
	var pose := []
	for k in 5:
		pose.append(lerp(lerp(POSES.normal[k], POSES.agachado[k], agachar), POSES.superman[k], superman))
	pose[0] += _ajuste_quadril
	pose[1] -= _curvar * (1.0 - superman) + empinado * 0.55
	pose[2] += empinado * 0.45 # e a cabeça continua olhando a rua
	pose[1] -= mexer * 0.1 * (1.0 - superman)
	pose[3] += (_pe - POSES.normal[3]) * (1.0 - superman)
	pose[3].y += _ajuste_quadril.y * superman # deitado, os pés vão na rabeta desta moto (mesma altura do banco)
	if caido:
		pose = [POSES.normal[0], 0.0, 0.0, Vector3.ZERO, 0.0]
	var lado_curva := signf(joelho)
	var sair := absf(joelho) * (1.0 - superman)
	# hang-off: o quadril escorrega pra dentro da curva e o tronco deita pro mesmo lado (mais que a moto)
	quadril.position = pose[0] + Vector3(HANG_OFF.x * lado_curva * sair, HANG_OFF.y * sair + (0.0 if caido else levantar), 0)
	tronco.rotation.z = -HANG_OFF.z * lado_curva * sair
	var maos := [] if caido else [_na_manopla(0), _na_manopla(1)]
	if not caido: # deita o tronco o quanto precisar pra mão alcançar a manopla (esportiva: guidão baixo e longe);
		var mais := _deitar_pra_alcancar(pose[1], maos) # a cabeça levanta o mesmo tanto (olha a rua)
		pose[1] -= mais.x
		pose[2] += mais.x
		quadril.position.z -= mais.y
	tronco.rotation.x = pose[1]
	cabeca.rotation.x = pose[2]

	_coluna()
	var lateral := tronco.basis * Vector3.RIGHT # eixo de lado do piloto (o do osso aponta pro outro lado: modelo virado)
	for nome in ["Neck", "Head"]: # a cabeça levanta pra olhar a rua
		var t := _filho(_osso[nome])
		_por(_osso[nome], Transform3D(Basis(lateral, pose[2] * 0.5) * t.basis, t.origin))

	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var lado: String = LADOS[i]
		var ombro := _filho(_osso[lado + "Arm"]).origin
		var cotovelo_para := Vector3(0.6 * s, -0.6, 0.5).lerp(Vector3(s, 0.1, 0.2), superman) # cotovelos pra fora e pra baixo
		if caido:
			_membro(lado + "Arm", lado + "ForeArm", lado + "Hand", ombro + Vector3(0.3 * s, -0.45, -0.1), cotovelo_para)
		else:
			_membro(lado + "Arm", lado + "ForeArm", lado + "Hand", maos[i][1], cotovelo_para)
			if i == 1 and punho > 0.0: # o antebraço acompanha o giro do punho (torção no próprio eixo)
				_torcer(_osso[lado + "ForeArm"], _filho(_osso[lado + "Hand"]).origin, TORCAO_BRACO * punho)
			_por(_osso[lado + "Hand"], Transform3D(maos[i][0], _filho(_osso[lado + "Hand"]).origin))

		var anca := _filho(_osso[lado + "UpLeg"]).origin
		var joelho_para := Vector3(0.25 * s, 0.8, -0.6).lerp(Vector3(0, -1, 0), superman) # joelhos no tanque (pra baixo, deitado)
		if s == lado_curva:
			joelho_para = joelho_para.lerp(Vector3(s, -0.35, -0.3), sair) # joelho de dentro aberto, buscando o chão
		var tornozelo: Vector3 = anca + Vector3(0.05 * s, -0.82, 0.05) if caido else pose[3] * Vector3(s, 1, 1)
		if superman > 0.0 and not caido: # pernas esticadas pra trás, na linha do corpo
			var perna := esqueleto.get_bone_rest(_osso[lado + "Leg"]).origin.length() + esqueleto.get_bone_rest(_osso[lado + "Foot"]).origin.length()
			tornozelo = tornozelo.lerp(anca + Vector3(0.06 * s, 0.0, 1.0).normalized() * perna * 0.99, superman)
		if pe_chao > 0.0 and not caido: # pé no chão, do lado da moto (ré: um de cada vez vai e volta)
			var no_chao := Vector3(0.33 * s, 0.08, -0.1 + sin(passo + i * PI) * 0.14)
			tornozelo = tornozelo.lerp(no_chao, pe_chao * (1.0 - superman))
		_membro(lado + "UpLeg", lado + "Leg", lado + "Foot", tornozelo, joelho_para)
		joelhos[i] = _junta
		var pe: int = _osso[lado + "Foot"] # pé reto (como em pé), girado pra trás no superman
		var t := _filho(pe)
		_por(pe, Transform3D(Basis(Vector3.RIGHT, pose[4]) * (_m * esqueleto.get_bone_global_rest(pe)).basis, t.origin))


## Mão fechada na manopla: [rotação da mão, onde o punho tem que ficar] pra que o meio da mão fechada fique no meio da
## manopla, do indicador ao mindinho ao longo do guidão e a palma empurrando pra frente e pra baixo.
func _na_manopla(i: int) -> Array:
	var manopla: Node3D = pulsos[i].get_parent()
	var eixo := (global_basis.inverse() * manopla.global_basis * Vector3(-1.0 if i == 0 else 1.0, 0, 0)).normalized()
	var palma := Vector3(0, -0.45, -1.0)
	palma = (palma - eixo * palma.dot(eixo)).normalized()
	var p: Array = _punho[i]
	var mao := Basis(eixo, palma, eixo.cross(palma)) * Basis(p[0], p[1], (p[0] as Vector3).cross(p[1])).transposed()
	var centro := to_local(manopla.global_position)
	var alvo: Vector3 = centro - mao * p[2]
	if i == 1: # acelerador: a mão direita já sai um pouco levantada e gira o resto em volta da manopla
		var base := Basis(eixo, GIRO_BASE) * mao
		var girada := Basis(eixo, GIRO_BASE + GIRO_PUNHO * punho) * mao
		mao = girada
		alvo = (centro - base * p[2]).lerp(centro - girada * p[2], PUNHO_CENTRO)
	return [mao, alvo]


## Quadril no banco e o tronco dobrando aos poucos nas 3 vértebras (como `tronco` manda), até as clavículas.
func _coluna() -> void:
	_g.clear()
	var hips: int = _osso.Hips
	# deitado (superman), o quadril gira junto com o tronco: o corpo fica reto, sem dobrar na barriga
	var q := tronco.basis.get_rotation_quaternion()
	_por(hips, Transform3D(Basis(Quaternion.IDENTITY.slerp(q, _deitado)) * (_m * esqueleto.get_bone_global_rest(hips)).basis, quadril.position))
	var passo_coluna := Quaternion.IDENTITY.slerp(q, (1.0 - _deitado) / 3.0)
	for nome in ["Spine", "Spine1", "Spine2"]:
		var t := _filho(_osso[nome])
		_por(_osso[nome], Transform3D(Basis(passo_coluna) * t.basis, t.origin))
	for lado: String in LADOS:
		_por(_osso[lado + "Shoulder"], _filho(_osso[lado + "Shoulder"]))


## Quanto a mais o tronco deita (x, rad) e o quadril escorrega pra frente no banco (y, m) pra que os dois punhos
## alcancem as manoplas com o braço quase esticado: primeiro deita (até DEITAR_MAX), depois chega pra perto do tanque.
## Dobra a coluna de verdade a cada tentativa (busca binária) e mede do ombro até o punho.
func _deitar_pra_alcancar(inclinacao: float, maos: Array) -> Vector2:
	var alcance := 0.97 * (esqueleto.get_bone_rest(_osso.LeftForeArm).origin.length() + esqueleto.get_bone_rest(_osso.LeftHand).origin.length())
	var z0 := quadril.position.z
	var longe := func(mais: Vector2) -> float:
		tronco.rotation.x = inclinacao - mais.x
		quadril.position.z = z0 - mais.y
		_coluna()
		var pior := -1.0
		for i in 2:
			pior = maxf(pior, _filho(_osso[LADOS[i] + "Arm"]).origin.distance_to(maos[i][1]) - alcance)
		return pior
	var achar := func(de: Vector2, ate: Vector2) -> Vector2: # o primeiro ponto do caminho de `de` até `ate` que alcança
		var a := 0.0
		var b := 1.0
		for k in 10:
			var meio := (a + b) * 0.5
			if longe.call(de.lerp(ate, meio)) > 0.0:
				a = meio
			else:
				b = meio
		return de.lerp(ate, b)
	var resultado := Vector2.ZERO
	if longe.call(Vector2.ZERO) > 0.0:
		resultado = achar.call(Vector2.ZERO, Vector2(DEITAR_MAX, 0.0))
		if longe.call(resultado) > 0.0:
			resultado = achar.call(Vector2(DEITAR_MAX, 0.0), Vector2(DEITAR_MAX, FRENTE_MAX))
	quadril.position.z = z0
	return resultado


## Onde o osso fica se não girar em relação ao pai (pose nova do pai × pose de descanso do osso).
func _filho(b: int) -> Transform3D:
	var pai := esqueleto.get_bone_parent(b)
	return (_g[pai] if _g.has(pai) else _m * esqueleto.get_bone_global_pose(pai)) * esqueleto.get_bone_rest(b)


func _por(b: int, t: Transform3D) -> void:
	_g[b] = t
	esqueleto.set_bone_global_pose(b, _m.affine_inverse() * t)


## Gira o osso (no lugar) pra que a direção até `filho` aponte pra `alvo`.
func _apontar(b: int, filho: int, alvo: Vector3) -> void:
	var t := _filho(b)
	var antes := (t.basis * esqueleto.get_bone_rest(filho).origin).normalized()
	_por(b, Transform3D(Basis(Quaternion(antes, (alvo - t.origin).normalized())) * t.basis, t.origin))


## Gira o osso no próprio eixo (na direção do filho), sem tirar o filho do lugar.
func _torcer(b: int, filho: Vector3, ang: float) -> void:
	var t: Transform3D = _g[b]
	_por(b, Transform3D(Basis((filho - t.origin).normalized(), ang) * t.basis, t.origin))


## IK de 2 ossos com as medidas do modelo: dobra a junta pro lado de `polo` e leva a ponta (punho/tornozelo) até `alvo`.
func _membro(raiz: String, meio: String, ponta: String, alvo: Vector3, polo: Vector3) -> void:
	var a: int = _osso[raiz]
	var b: int = _osso[meio]
	var c: int = _osso[ponta]
	var l1 := esqueleto.get_bone_rest(b).origin.length()
	var l2 := esqueleto.get_bone_rest(c).origin.length()
	var de := _filho(a).origin
	var d := clampf(de.distance_to(alvo), absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
	var u := (alvo - de).normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var lado := (polo - u * polo.dot(u)).normalized()
	_junta = de + u * x + lado * sqrt(maxf(l1 * l1 - x * x, 0.0))
	_apontar(a, b, _junta)
	_apontar(b, c, de + u * d)
	_por(c, _filho(c))
