extends RefCounted
## Quem dirige um veículo fora do trânsito: viatura, moto da PM, rival do racha. Segue um caminho (pontos no chão)
## olhando um pouco à frente, com física de veículo: não gira parado, o raio da curva cresce com a velocidade, freia
## antes da esquina, desvia de quem está na frente e, batendo em parede, árvore ou carro, para (a moto cai) e dá ré.
## Fica em transito.extras: o jogador bate nele como em qualquer veículo.

const FREIO := 9.0
const RAIO_MIN := 3.2 # menor raio de curva (m)
const DEITADA := 1.42

var no: Node3D
var mapa: Node3D
var transito: Node3D
var moto := false
var meia := Vector2(0.95, 2.4) # meia largura e meio comprimento
var p := Vector2.ZERO
var giro := 0.0
var vel := 0.0
var caminho := PackedVector2Array() # o primeiro ponto é de onde saiu
var lado := 0.0 # faixa: metros pra direita do caminho
var caido := 0.0 # moto no chão: s que faltam pra levantar
var tonto := 0.0 # bateu: s que faltam pra seguir (no fim dá ré)
var preso := 0.0 # s querendo andar sem sair do lugar
var lateral := 9.0 # m/s² que o pneu segura na curva (PM perseguindo: mais)
var fantasma := false # longe e fora da vista: passa pelo trânsito sem bater, pra não ficar pra trás
var bateu := false # bateu neste quadro
var _k := 0
var _inclina := 0.0
var _arfa := 0.0
var _y := 0.0
var _desvio := 0.0
var _desvio_alvo := 0.0
var _freio_frente := INF # velocidade de quem está na frente
var _olhar := 0.0
var _rumo_queda := 1.0


func _init(o_no: Node3D, m: Node3D, t: Node3D, eh_moto: bool, onde: Vector2, rumo: float, v := 0.0) -> void:
	no = o_no
	mapa = m
	transito = t
	moto = eh_moto
	meia = Vector2(0.4, 1.0) if moto else Vector2(0.95, 2.4)
	p = onde
	giro = rumo
	vel = v
	_y = mapa.altura(p.x, p.y)
	transito.extras.append(self)
	_por(0.0)


func sair() -> void:
	transito.extras.erase(self)


func frente() -> Vector2:
	return Vector2(-sin(giro), -cos(giro))


func dentro(x: float, z: float, folga := 0.0) -> bool:
	var rel := Vector2(x, z) - p
	var fr := frente()
	return absf(rel.dot(fr)) < meia.y + folga and absf(rel.cross(fr)) < meia.x + folga


func cair(de_onde: Vector3) -> void:
	if not moto or caido > 0.0:
		return
	caido = 5.0
	_rumo_queda = -1.0 if Vector2(cos(giro), -sin(giro)).dot(Vector2(de_onde.x, de_onde.z)) > 0.0 else 1.0


## Caminho novo. Pula os pontos que já ficaram pra trás (senão dava meia-volta a cada vez que a rota era refeita).
func seguir(pts: PackedVector2Array) -> void:
	var r := PackedVector2Array([p])
	var i := 0
	if pts.size() >= 2:
		var ab := pts[1] - pts[0]
		var t := (p - pts[0]).dot(ab) / maxf(ab.length_squared(), 0.01)
		if t > 0.0 and t < 1.0 and (pts[0] + ab * t).distance_to(p) < 15.0:
			i = 1
	while i < pts.size():
		if r[-1].distance_to(pts[i]) > 1.5:
			r.append(pts[i])
		i += 1
	caminho = r
	_k = 0


func no_fim() -> bool:
	return caminho.is_empty() or p.distance_to(caminho[-1]) < 10.0


## Um quadro dirigindo: quer chegar em `quer` m/s (respeitando curvas e obstáculos).
func dirigir(dt: float, quer: float, acel: float) -> void:
	bateu = false
	if caido > 0.0:
		caido -= dt
		_mover(dt, move_toward(vel, 0.0, 7.0 * dt), 0.0)
		return
	if tonto > 0.0:
		tonto -= dt
		preso += dt
		_mover(dt, move_toward(vel, -3.0 if tonto < 1.2 else 0.0, 8.0 * dt), 0.0)
		return
	if caminho.size() < 2:
		_mover(dt, move_toward(vel, 0.0, FREIO * dt), 0.0)
		return
	# onde está no caminho (só anda pra frente)
	while _k < caminho.size() - 2 and _avanco(_k) >= 1.0:
		_k += 1
	var a := caminho[_k]
	var b := caminho[_k + 1]
	var comp := maxf(a.distance_to(b), 0.01)
	var feito := clampf(_avanco(_k), 0.0, 1.0) * comp
	# ponto que ele mira, mais longe quanto mais rápido
	var falta := clampf(absf(vel) * 0.6, 6.0, 26.0) + feito
	var mira := caminho[-1]
	for i in range(_k, caminho.size() - 1):
		var s := caminho[i].distance_to(caminho[i + 1])
		if falta <= s:
			mira = caminho[i].lerp(caminho[i + 1], falta / s)
			break
		falta -= s
	var dir := (b - a) / comp
	_desvio = move_toward(_desvio, _desvio_alvo, 3.0 * dt)
	if mira.distance_to(p) > 8.0:
		mira += Vector2(-dir.y, dir.x) * (lado + _desvio)
	var erro := wrapf(atan2(-(mira.x - p.x), -(mira.y - p.y)) - giro, -PI, PI) if mira.distance_to(p) > 0.5 else 0.0
	# velocidade: a pedida, a da próxima curva e a de quem está na frente
	var v := minf(quer, _freio_frente)
	var d := comp - feito
	var alcance := vel * vel / (2.0 * FREIO) + 25.0
	for i in range(_k + 1, caminho.size() - 1):
		if d > alcance:
			break
		var d1 := caminho[i] - caminho[i - 1]
		var d2 := caminho[i + 1] - caminho[i]
		var ang := absf(d1.angle_to(d2))
		if ang > 0.2: # menos que isso é só a rua entortando
			var raio := minf(minf(d1.length(), d2.length()), 26.0) * 0.5 / tan(minf(ang, 2.9) * 0.5)
			var vc := sqrt(lateral * maxf(raio, RAIO_MIN)) * 0.9
			v = minf(v, sqrt(vc * vc + 2.0 * FREIO * 0.75 * maxf(d - 5.0, 0.0)))
		d += d2.length()
	if absf(erro) > 0.5:
		v = minf(v, lerpf(16.0, 5.0, clampf((absf(erro) - 0.5) / 0.8, 0.0, 1.0)))
	_olhar -= dt
	if _olhar <= 0.0:
		_olhar = 0.15
		_ver_na_frente()
	var nova := move_toward(vel, v, (acel if v > vel else FREIO) * dt)
	var vira := minf(absf(nova) / RAIO_MIN, lateral / maxf(absf(nova), 1.0)) # rad/s
	_mover(dt, nova, clampf(erro * 3.0, -vira, vira))
	preso = preso + dt if quer > 3.0 and absf(vel) < 1.0 else maxf(preso - dt * 2.0, 0.0)


func _avanco(i: int) -> float:
	var ab := caminho[i + 1] - caminho[i]
	return (p - caminho[i]).dot(ab) / maxf(ab.length_squared(), 0.01)


## Carro, moto ou parede no caminho logo à frente: desvia pelo lado que está livre, ou freia.
func _ver_na_frente() -> void:
	_freio_frente = INF
	if fantasma:
		_desvio_alvo = 0.0
		return
	var fr := frente()
	var direita := Vector2(-fr.y, fr.x)
	var longe := clampf(absf(vel) * 1.1, 5.0, 32.0)
	var livres := {}
	for l: float in [0.0, 2.6, -2.6]:
		var ate := 0.0
		var quem := 0.0
		var s := meia.y + 1.0
		var achou := false
		while s < longe + meia.y:
			var q := p + fr * s + direita * l
			var o := _veiculo(q)
			if o[0] or (l != 0.0 and mapa.fixo(q.x, q.y)):
				achou = true
				quem = o[1]
				break
			s += 2.0
		ate = s - meia.y
		livres[l] = [achou, ate, quem]
		if l == 0.0 and not achou:
			break
	if not livres[0.0][0]:
		_desvio_alvo = move_toward(_desvio_alvo, 0.0, 0.4)
		return
	for l: float in [2.6, -2.6]:
		if not livres[l][0]:
			_desvio_alvo = l
			return
	_freio_frente = maxf(livres[0.0][2], 0.0) + maxf(livres[0.0][1] - 3.0, 0.0) * 0.8


## [tem veículo nesse ponto, a velocidade dele no meu sentido]
func _veiculo(q: Vector2) -> Array:
	for e in transito.extras:
		if e != self and e.dentro(q.x, q.y, 0.2):
			return [true, e.vel * e.frente().dot(frente())]
	var v: Dictionary = transito._veiculo_em(q.x, q.y)
	if not v.is_empty():
		return [true, v.vel * Vector2(-sin(v.giro), -cos(v.giro)).dot(frente())]
	return [false, 0.0]


func _tapado(q: Vector2) -> int: # 0 livre, 1 parede, árvore ou rio, 2 veículo
	if mapa.fixo(q.x, q.y):
		return 1
	return 2 if _veiculo(q)[0] else 0


func _ponta(em: Vector2, rumo: float, sinal: float) -> int:
	var fr := Vector2(-sin(rumo), -cos(rumo))
	for l: float in [0.0, 0.8, -0.8]:
		var t := _tapado(em + fr * meia.y * sinal + Vector2(-fr.y, fr.x) * meia.x * l)
		if t > 0:
			return t
	return 0


func _mover(dt: float, nova: float, vira: float) -> void:
	vel = nova
	var rumo := giro + vira * dt
	var q := p + Vector2(-sin(rumo), -cos(rumo)) * vel * dt
	if absf(vel) > 0.01 and not fantasma:
		var sinal := signf(vel)
		var t := _ponta(q, rumo, sinal)
		if t > 0 and _ponta(p, giro, sinal) > 0 and tonto <= 0.0 and sinal > 0.0 and preso > 4.0:
			t = 0 # encravado (nasceu dentro de algo): deixa sair
		if t > 0:
			var forte := absf(vel)
			if sinal > 0.0 and forte > 5.0:
				bateu = true
				var nariz := p + frente() * (meia.y + 0.5)
				if t == 2:
					transito.derrubar_em(nariz.x, nariz.y, Vector3(frente().x, 0, frente().y))
				if moto and forte > 8.0:
					cair(Vector3(_rumo_queda, 0, 0))
				vel = -forte * 0.12
				tonto = 2.4
			else:
				vel = 0.0
				if sinal > 0.0 and tonto <= 0.0 and caido <= 0.0:
					tonto = 1.6
			q = p
			rumo = giro
	var virada := wrapf(rumo - giro, -PI, PI) / maxf(dt, 0.001)
	p = q
	giro = wrapf(rumo, -PI, PI)
	if caido > 0.0:
		_inclina = move_toward(_inclina, _rumo_queda * (DEITADA if caido > 1.0 else 0.0), (6.0 if caido > 1.0 else 1.6) * dt)
	else:
		_inclina = lerpf(_inclina, clampf(atan(vel * virada / 9.8), -0.75, 0.75) * (1.0 if moto else -0.05), 1.0 - exp(-6.0 * dt))
	_por(dt)


func _por(dt: float) -> void:
	var fr := frente() * meia.y * 0.7
	var hf: float = mapa.altura(p.x + fr.x, p.y + fr.y)
	var ht: float = mapa.altura(p.x - fr.x, p.y - fr.y)
	var k := 1.0 - exp(-14.0 * dt) if dt > 0.0 else 1.0
	_y = lerpf(_y, (hf + ht) * 0.5, k)
	_arfa = lerpf(_arfa, atan2(hf - ht, meia.y * 1.4), k)
	no.position = Vector3(p.x, _y, p.y)
	no.rotation = Vector3(_arfa, giro, _inclina)
