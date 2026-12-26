extends Node3D
## Pedestres: gente do Mixamo (scripts/pessoa.gd) andando nas calçadas das ruas da cidade (vias com calçada de
## scripts/mapa.gd), virando nas esquinas pelo grafo das ruas e atravessando na faixa dos cruzamentos com semáforo
## (scripts/sinais.gd) quando os carros daquela rua estão no vermelho. São atropelados pela moto do jogador, pelas dos
## outros jogadores e pelo trânsito, e caem no soco ou no tiro (scripts/a_pe.gd). Cada aparelho tem os seus (não vão
## pela rede).

const Dinheiro := preload("res://scripts/dinheiro.gd")
const Pessoa := preload("res://scripts/pessoa.gd")
const VIAS_A_PE := [1, 2, 7] # mapa.Via: AVENIDA, RUA, RUA_PEDRA (as que têm calçada)
const MARGEM := 6.0 # a calçada acaba antes do meio do cruzamento
const ATROPELA := 1.6 # m/s: abaixo disso, a moto só encosta
const NASCE := Vector2(30.0, 95.0) # distância do jogador em que nascem
const SOME := 140.0
const QUANTOS := {pouco = 3, normal = 6, muito = 10} # Opções > Trânsito

enum {ANDANDO, ESPERANDO, CAIDO}

var mapa: Node3D
var sinais: Node
var transito: Node
var jogador: Node3D # em volta de quem nascem: a moto, ou o jogador a pé (scripts/jogo.gd troca)
var motos: Array = [] # as que atropelam além das dos outros jogadores: a do jogador
var outros: Dictionary = {} # motos dos outros jogadores (scripts/jogo.gd)
var lista: Array[Dictionary] = []
var _max := 12
var _de_trecho := {} # trecho de via -> Vector2i(ponto do grafo, ponto do grafo)
var _rng := RandomNumberGenerator.new()


func montar(m: Node3D, os_sinais: Node, o_transito: Node, em_volta_de: Node3D) -> void:
	mapa = m
	sinais = os_sinais
	transito = o_transito
	jogador = em_volta_de
	_max = QUANTOS[preload("res://scripts/opcoes.gd").valor("transito")]
	for chave: Vector2i in mapa.arestas:
		_de_trecho[mapa.arestas[chave]] = chave
	_rng.randomize()


func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	if lista.size() < _max:
		_nascer()
	var eu := Vector2(jogador.global_position.x, jogador.global_position.z)
	for i in range(lista.size() - 1, -1, -1):
		var p := lista[i]
		if p.pos.distance_to(eu) > SOME or (p.estado == CAIDO and p.tempo > 14.0):
			p.no.queue_free()
			lista.remove_at(i)
			continue
		if p.estado == CAIDO:
			_no_chao(p, delta)
		else:
			_atropelado(p)
			if p.estado != CAIDO:
				_andar(p, delta)
		p.no.position = Vector3(p.pos.x, mapa.altura(p.pos.x, p.pos.y), p.pos.y)
		p.no.rotation.y = p.giro


# ---------- nascer ----------

## Num trecho de rua com calçada perto do jogador (fora da vista, pra não aparecer do nada).
func _nascer() -> void:
	var cam := get_viewport().get_camera_3d()
	var c := Vector2(jogador.global_position.x, jogador.global_position.z)
	for tentativa in 6:
		var q := c + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(NASCE.x, NASCE.y)
		var trechos: Array = mapa._grade_vias.get(mapa._celula(q.x, q.y), [])
		if trechos.is_empty():
			continue
		var k: int = trechos[_rng.randi() % trechos.size()]
		if not _a_pe(k) or not _de_trecho.has(k):
			continue
		var e: Vector2i = _de_trecho[k]
		var u := e.x
		var w := e.y
		if _rng.randf() < 0.5:
			u = e.y
			w = e.x
		var comp := _comp(u, w)
		if comp < MARGEM * 2.0 + 1.0:
			continue
		var lado := 1.0 if _rng.randf() < 0.5 else -1.0
		var pos := _ponto(u, w, _rng.randf_range(MARGEM, comp - MARGEM), lado)
		var p3 := Vector3(pos.x, mapa.altura(pos.x, pos.y) + 1.0, pos.y)
		if mapa.bateu(pos.x, pos.y) or (cam and cam.is_position_in_frustum(p3) and pos.distance_to(c) < 70.0):
			continue
		var no := Pessoa.new()
		add_child(no)
		no.montar(Pessoa.MODELOS[_rng.randi() % Pessoa.MODELOS.size()])
		no.anim.seek(_rng.randf() * 1.0, true) # não andar todo mundo no mesmo passo
		var p := {no = no, pos = pos, giro = 0.0, u = u, w = w, lado = lado, vel = _rng.randf_range(1.15, 1.55),
			alvos = [{p = _ponto(u, w, comp - MARGEM, lado)}], estado = ANDANDO, tempo = 0.0, medo = 0.0, empurrao = Vector2.ZERO}
		lista.append(p)
		return


func _a_pe(k: int) -> bool:
	var o: int = k * mapa.CV
	return int(mapa.vias[o + 7]) in VIAS_A_PE and mapa._flag(mapa.vias[o], mapa.vias[o + 1]) & mapa.FLAG_URBANO != 0


func _trecho(u: int, w: int) -> int:
	return mapa.arestas.get(Vector2i(u, w), mapa.arestas.get(Vector2i(w, u), -1))


func _comp(u: int, w: int) -> float:
	return mapa._grafo.get_point_position(u).distance_to(mapa._grafo.get_point_position(w))


## Na calçada do trecho u -> w, `t` metros depois de u; lado 1 à esquerda de quem vai de u pra w, -1 à direita.
func _ponto(u: int, w: int, t: float, lado: float) -> Vector2:
	var a: Vector2 = mapa._grafo.get_point_position(u)
	var d: Vector2 = (mapa._grafo.get_point_position(w) - a).normalized()
	var meia: float = mapa.vias[_trecho(u, w) * mapa.CV + 6]
	return a + d * t + Vector2(-d.y, d.x) * lado * (meia + mapa.CALCADA * 0.5)


# ---------- andar ----------

func _andar(p: Dictionary, delta: float) -> void:
	p.medo = maxf(p.medo - delta, 0.0)
	if p.alvos.is_empty():
		_proxima(p)
	var alvo: Dictionary = p.alvos[0]
	var falta: Vector2 = alvo.p - p.pos
	if falta.length() < 0.25:
		if alvo.has("espera") and not _pode_atravessar(alvo.espera):
			p.estado = ESPERANDO
			p.no.tocar("parado")
			return
		p.estado = ANDANDO
		p.alvos.pop_front()
		return
	var vel: float = p.vel * (2.6 if p.medo > 0.0 else (1.3 if alvo.get("atravessando", false) else 1.0))
	var dir := falta.normalized()
	p.pos += dir * minf(falta.length(), vel * delta)
	p.giro = lerp_angle(p.giro, atan2(-dir.x, -dir.y), 1.0 - exp(-8.0 * delta))
	if vel > 2.5:
		p.no.tocar("correr", 0.2, vel / 4.4)
	else:
		p.no.tocar("andar", 0.2, vel / 1.4)


## Chegou no fim da calçada: escolhe a próxima rua (com calçada) e, num cruzamento com semáforo, às vezes atravessa
## na faixa esperando o vermelho dos carros daquela rua.
func _proxima(p: Dictionary) -> void:
	var g: AStar2D = mapa._grafo
	var w: int = p.w
	var opcoes := []
	for n in g.get_point_connections(w):
		var k := _trecho(w, n)
		if n != p.u and k >= 0 and _a_pe(k) and _comp(w, n) > MARGEM * 2.0:
			opcoes.append(n)
	var n: int = p.u
	if opcoes.is_empty():
		p.lado = -p.lado # volta pela mesma calçada (o lado inverte com o sentido)
	else:
		n = opcoes[_rng.randi() % opcoes.size()]
	var comp := _comp(w, n)
	var sinal: int = transito._sinal_do_no.get(w, -1) if transito else -1
	if sinal >= 0 and _rng.randf() < 0.5:
		var s: Dictionary = sinais._sinais[sinal]
		var dir: Vector2 = (g.get_point_position(n) - g.get_point_position(w)).normalized()
		var braco: Dictionary = s.bracos[0]
		for b in s.bracos:
			if b.dir.dot(dir) > braco.dir.dot(dir):
				braco = b
		var faixa := clampf(braco.parada - 1.5, 2.0, comp - 1.0) # a faixa de pedestre logo antes da parada dos carros
		p.alvos.append({p = _ponto(w, n, faixa, p.lado), espera = [sinal, braco.grupo]})
		p.lado = -p.lado
		p.alvos.append({p = _ponto(w, n, faixa, p.lado), atravessando = true})
	else:
		p.alvos.append({p = _ponto(w, n, MARGEM, p.lado)})
	p.alvos.append({p = _ponto(w, n, comp - MARGEM, p.lado)})
	p.u = w
	p.w = n


## Só atravessa com os carros daquela rua parados no vermelho e a outra rua começando o verde (dá tempo).
func _pode_atravessar(espera: Array) -> bool:
	var s: Dictionary = sinais._sinais[espera[0]]
	if s.fase < 0:
		return false
	return sinais.cor(s, espera[1]) == sinais.Cor.VERMELHO and sinais.cor(s, 1 - espera[1]) == sinais.Cor.VERDE


# ---------- atropelado, soco e tiro ----------

func _atropelado(p: Dictionary) -> void:
	for m: Node3D in motos + outros.values():
		if not is_instance_valid(m) or absf(m.velocidade) < ATROPELA:
			continue
		if Vector2(m.global_position.x - p.pos.x, m.global_position.z - p.pos.y).length() < 1.0:
			var frente := -m.global_basis.z * signf(m.velocidade)
			derrubar(p, frente, absf(m.velocidade))
			if m in motos:
				m.velocidade *= 0.8 # o tranco
			return
	if transito:
		var v: Dictionary = transito._veiculo_em(p.pos.x, p.pos.y)
		if not v.is_empty() and absf(v.vel) > 1.0:
			derrubar(p, Vector3(-sin(v.giro), 0, -cos(v.giro)), absf(v.vel))


## Cai de costas pra longe de quem bateu (a animação "cair" voa pra trás).
func derrubar(p: Dictionary, de_onde: Vector3, forca: float) -> void:
	if p.estado == CAIDO:
		return
	p.estado = CAIDO
	p.tempo = 0.0
	p.empurrao = Vector2(de_onde.x, de_onde.z).normalized() * minf(forca * 0.5, 8.0)
	p.giro = atan2(de_onde.x, de_onde.z) # de frente pra quem bateu
	p.no.atual = ""
	p.no.tocar("cair", 0.05, 1.0)
	Dinheiro.soltar(self, p.no.global_position)
	assustar(p.no.global_position)


func _no_chao(p: Dictionary, delta: float) -> void:
	p.tempo += delta
	var q: Vector2 = p.pos + p.empurrao * delta
	if not mapa.bateu(q.x, q.y):
		p.pos = q
	p.empurrao *= exp(-3.0 * delta)


## Tiro ou atropelamento perto: quem está em volta sai correndo por um tempo.
func assustar(onde: Vector3) -> void:
	for p in lista:
		if p.estado != CAIDO and p.no.global_position.distance_to(onde) < 30.0:
			p.medo = 8.0
			if p.estado == ESPERANDO:
				p.estado = ANDANDO
				p.alvos.pop_front() # atravessa correndo


## Quem leva o soco: o mais perto na frente, até `alcance` metros.
func no_soco(pos: Vector3, frente: Vector3, alcance: float) -> Dictionary:
	var melhor := {}
	var d_melhor := alcance
	for p in lista:
		if p.estado == CAIDO:
			continue
		var rel: Vector3 = p.no.global_position - pos
		rel.y = 0.0
		if rel.length() < d_melhor and rel.normalized().dot(frente) > 0.4:
			melhor = p
			d_melhor = rel.length()
	return melhor


## Quem o tiro acerta (corpo ou cabeça na linha da mira), se não tiver parede no meio.
func alvo_do_tiro(o: Vector3, d: Vector3, alcance: float) -> Dictionary:
	var melhor := {}
	var t_melhor := alcance
	for p in lista:
		if p.estado == CAIDO:
			continue
		for parte: Vector2 in [Vector2(1.05, 0.33), Vector2(1.58, 0.17)]: # altura, raio
			var c: Vector3 = p.no.global_position + Vector3.UP * parte.x
			var t := (c - o).dot(d)
			if t > 0.0 and t < t_melhor and (o + d * t).distance_to(c) < parte.y:
				melhor = p
				t_melhor = t
	var t := 1.0
	while not melhor.is_empty() and t < t_melhor:
		var q := o + d * t
		if mapa.parede_em(q.x, q.z):
			return {}
		t += 0.7
	return melhor
