extends Node3D
## Trânsito: carros e motos andando pelas ruas em volta do jogador.
## - Rota: cada veículo planeja as próximas esquinas pelo grafo de vias (scripts/mapa.gd _grafo), respeitando a mão
##   única (tools/osm/mao_unica.py), na mão direita, fazendo a curva em arco (Bézier) em volta de cada esquina.
## - Velocidade: a da via; reduz antes de curva fechada (pela aceleração lateral), de quebra-molas, de via mais lenta,
##   de sinal vermelho (scripts/sinais.gd) e de cruzamento ocupado (passa um de cada vez); guarda distância de quem vai
##   na frente e freia pro jogador.
## - Aparecer e sumir: só nasce e só some onde o jogador não vê (fora da câmera, atrás de casa, ou longe a ponto de já
##   estar desbotando no fim do alcance de visão). Nada pisca na frente dele.
## - Africa Twin: rara, a mais rápida; arranca forte, ultrapassa pela contramão quando está livre e passa no canto do
##   quebra-molas sem frear (90 a 100 km/h no centro, até 230 km/h longe dele).
## - Som: ronco 3D só dos mais perto (poucos tocando de cada vez).
## - Polícia: uns poucos são viaturas (Police car do Sketchfab) e motos da PM (Twister 140, Africa Twin 187, S1000RR 250 km/h), vestidas
##   por scripts/policia.gd; as motos da PM passam pelo canto do quebra-molas sem frear. Quando a polícia vê o
##   jogador fazendo besteira, scripts/policia.gd tira a viatura daqui (pegar_policia) e ela entra na perseguição.
## Leve pro celular: sem física, um nó por veículo, sem sombra; cada veículo decide a velocidade a cada 3 quadros.

const Dinheiro := preload("res://scripts/dinheiro.gd")
const CARROS := ["uno", "gol", "strada", "celta", "kwid", "corolla", "bentley", "hilux", "m4"]
const MOTOS := ["cg160", "titan", "bros", "moto1", "moto2", "scooter", "gsx", "z900", "mt09", "xj6", "ducati",
	"s1000rr", "gs", "twister", "cbr1000", "h2r", "zx10r"]
const RAROS := {cg160 = 0.35, bentley = 0.12, gsx = 0.35, z900 = 0.35, mt09 = 0.3, xj6 = 0.35, ducati = 0.2, hilux = 0.8, m4 = 0.06,
	s1000rr = 0.2, gs = 0.3, twister = 0.8, cbr1000 = 0.15, h2r = 0.08, zx10r = 0.2} # chance relativa (os outros: 1)
const ESPORTIVAS := ["gsx", "z900", "mt09", "xj6", "ducati", "s1000rr", "cbr1000", "h2r", "zx10r"] # ronco de 4 cilindros no giro alto
const PASTA := "res://modelos/veiculos/"
const CHANCE_AFRICA := 0.03 # das motos que nascem (14 mil triângulos em 53 peças: pesa)
const CHANCE_M4 := 1.0e-5 # 1 em 100 mil carros
const PESADOS := ["bentley", "ducati", "z900"] # têm versão em veiculos/, mas pesam demais pro trânsito
const CENTROS := [Vector2(0, 100), Vector2(-725, -1075)] # praça da catedral e a rodoviária
# km/h por tipo de via (Via em scripts/mapa.gd: rodovia, avenida, rua, rua de terra, estrada de terra, autódromo,
# ponte, paralelepípedo); -1 = não entra
const VELOCIDADE := [80.0, 55.0, 42.0, 28.0, 35.0, -1.0, 50.0, 32.0]
const VELOCIDADE_MOTO := [110.0, 85.0, 75.0, 50.0, 60.0, -1.0, 80.0, 55.0] # moto anda bem mais (Bros: 60-70 na rua)
const VELOCIDADE_AFRICA := [230.0, 230.0, 150.0, 90.0, 110.0, -1.0, 180.0, 110.0]
const AFRICA_CENTRO := 150.0 # km/h nas retas perto do centro e da rodoviária
const RAIO_CENTRO := 1300.0
# por tipo de veículo: arrancada e freada (m/s²), aceleração lateral nas curvas, distância parado e tempo de
# distância pra quem vai na frente, velocidade de passar no quebra-molas (-1: passa pelo canto, sem frear)
const TIPOS := {
	carro = {acel = 2.7, freio = 4.0, lateral = 3.4, s0 = 2.5, tempo = 1.2, quebra = 3.5, marchas = [7.0, 12.0, 17.0, 23.0, 40.0]},
	moto = {acel = 5.2, freio = 6.0, lateral = 6.5, s0 = 1.6, tempo = 0.8, quebra = -1.0, marchas = [9.7, 15.3, 20.8, 26.4, 38.0]},
	africa = {acel = 9.5, freio = 9.0, lateral = 10.0, s0 = 1.5, tempo = 0.6, quebra = -1.0, marchas = [16.0, 25.0, 34.0, 44.0, 54.0, 66.0]},
}
const SOM := {carro = ["res://sons/carro.wav", 3000.0, 900.0, 5800.0], moto = ["res://sons/original.ogg", 9500.0, 1400.0, 9500.0],
	africa = ["res://sons/africa.wav", 6000.0, 1300.0, 9000.0], esportiva = ["res://sons/quatro.wav", 10000.0, 1300.0, 13000.0]} # arquivo, giro em que foi gravado, lenta, corte
const RAIO_CURVA := 7.0 # metros antes/depois da esquina em que o veículo já vai fazendo a curva
const RAIO_CRUZAMENTO := 9.0
const AVISTA := 14.0 # a quantos metros do cruzamento pede a vez
const ESPERA_MAX := 4.0 # esperando mais que isso (cruzamento travado), passa assim mesmo
const SINAL_PERTO := 24.0

var mapa: Node3D
var moto: Node3D
var sinais: Node
var outros: Dictionary = {} # motos dos outros jogadores (scripts/jogo.gd)
var _cenas := {carro = [], moto = [], africa = []} # [PackedScene, meia largura e meio comprimento]
var _veiculos: Array[Dictionary] = []
var _na_aresta := {} # Vector2i(de, para) -> veículos nessa mão (pra achar quem vai na frente)
var _reserva := {} # nó do cruzamento -> [id de quem está passando, de que nó ele veio]
var _sinal_do_no := {} # nó do grafo -> índice do semáforo daquele cruzamento
var _grau := {} # nó -> quantas ruas saem dele
var _info := {} # Vector2i(de, para) -> dados do trecho naquele sentido
var _raio := 230.0 # nascem até essa distância
var _fim_visivel := 270.0 # onde terminam de desbotar (alcance de visão)
var _maximo := [28, 16, 7] # centro, bairro, longe
var _sons_max := 6
var _raio_sombra := 45.0
var _proximo_id := 0
var _quadro := 0
var _conferir := 0 # quem é conferido pra sumir neste quadro
var _tempo_som := 0.0
var _rng := RandomNumberGenerator.new()
var _m4: Array = []
var extras := [] # scripts/condutor.gd: viaturas na perseguição, blitz e rival do racha (também são obstáculo)
var policia: Node # scripts/policia.gd (pinta as viaturas e cuida da perseguição)
const CHANCE_POLICIA := 0.06
const MOTOS_PM := {twister = 160.0, africa = 210.0, s1000rr = 299.0} # final real (km/h) de cada moto da PM (Twister e S1000RR só aparecem como PM)
var _cenas_pm := {} # nome -> [PackedScene, meia, alto, nome]


func montar(m: Node3D, jogador: Node3D, os_sinais: Node, os_outros: Dictionary) -> void:
	mapa = m
	moto = jogador
	sinais = os_sinais
	outros = os_outros
	mapa.transito = self
	var quanto: String = preload("res://scripts/opcoes.gd").valor("transito")
	if quanto == "normal":
		_raio = 180.0
		_fim_visivel = 215.0
		_maximo = [18, 10, 5]
		_sons_max = 4
		_raio_sombra = 28.0
	elif quanto == "pouco":
		_raio = 140.0
		_fim_visivel = 170.0
		_maximo = [9, 6, 3]
		_sons_max = 3
		_raio_sombra = 20.0
	# No "pouco" (celular fraco) carrega só alguns modelos: menos textura na memória, abertura e recarregamentos mais rápidos.
	var leves: Array = CARROS + MOTOS + ["africa"]
	if quanto == "pouco":
		leves = ["uno", "gol", "strada", "kwid", "cg160", "titan", "bros", "scooter"]
	for nome: String in leves:
		var arquivo: String = PASTA + nome + ".glb"
		if not ResourceLoader.exists(arquivo) or nome in PESADOS:
			continue # só os modelos leves e simples: os da garagem (~60 mil triângulos e dezenas de texturas cada) travam o celular
		_cenas[_tipo_de(nome)].append(_carregar(arquivo, nome))
	var g: AStar2D = mapa._grafo
	for i in sinais._sinais.size():
		var c: Vector2 = sinais._sinais[i].centro
		for id in g.get_point_ids():
			if g.get_point_position(id).distance_to(c) < SINAL_PERTO:
				_sinal_do_no[id] = i
	var eu := Vector2(moto.position.x, moto.position.z)
	for i in _alvo(eu) * 3: # atrás da tela de carregamento: pode nascer em qualquer lugar
		if _veiculos.size() < _alvo(eu):
			_nascer(eu, null, true)


## Modelo de viatura ou moto da PM (Twister e S1000RR só como PM: viatura é pouca).
func _cena_pm(nome: String) -> Array:
	if not _cenas_pm.has(nome):
		_cenas_pm[nome] = _carregar(PASTA + nome + ".glb", nome)
	return _cenas_pm[nome]


## Moto da PM conforme as estrelas: 0 ou 1 Twister, 2 Twister ou Africa, 3 Africa, 4 Africa ou S1000RR, 5 S1000RR.
func _moto_pm() -> String:
	var n: int = maxi(policia.estrelas, 1)
	return MOTOS_PM.keys()[_rng.randi_range((n - 1) / 2, n / 2)]


## Viatura nova fora do trânsito (reforço da perseguição, blitz): [nó, km/h máxima].
func criar_policia(carro: bool) -> Array:
	var nome: String = "viatura" if carro else _moto_pm()
	var no := criar_moto(nome)
	policia.vestir(no, carro)
	return [no, MOTOS_PM.get(nome, 0.0)]


## Veículo de veiculos/ fora do trânsito (viatura, rival do racha), com piloto se for moto.
func criar_moto(nome: String) -> Node3D:
	var no: Node3D = _cena_pm(nome)[0].instantiate()
	add_child(no)
	for mi in no.find_children("*", "GeometryInstance3D", true, false):
		_preparar_malha(mi)
	if nome not in ["viatura"] + CARROS:
		_piloto(no, 0.12 if nome == "africa" else 0.0)
	return no


## As viaturas que estão rodando no trânsito.
func viaturas() -> Array[Dictionary]:
	var r: Array[Dictionary] = []
	for v in _veiculos:
		if v.policia:
			r.append(v)
	return r


## Tira a viatura do trânsito sem apagar (vai pra perseguição): [nó, km/h máxima da moto ou 0 se carro].
func pegar_policia(v: Dictionary) -> Array:
	var i := _veiculos.find(v)
	if i < 0:
		return []
	for n in v.reservas:
		if _reserva.get(n, [-1])[0] == v.id:
			_reserva.erase(n)
	if v.som != null:
		v.som.queue_free()
		v.som = null
	_veiculos.remove_at(i)
	if _conferir >= _veiculos.size():
		_conferir = 0
	return [v.no, MOTOS_PM.get(v.modelo, 0.0)]


func _tipo_de(nome: String) -> String:
	return "carro" if nome in CARROS else ("africa" if nome == "africa" else "moto")


func _carregar(arquivo: String, nome: String) -> Array:
	var cena: PackedScene = load(arquivo)
	var caixa := _medidas(cena)
	return [cena, Vector2(caixa.size.x, caixa.size.z) * 0.5, caixa.size.y, nome]


## Caixa do modelo (meia largura e meio comprimento pra distância e batida; altura pros ocupantes).
func _medidas(cena: PackedScene) -> AABB:
	var no: Node3D = cena.instantiate()
	var caixa := AABB()
	for mi in no.find_children("*", "MeshInstance3D", true, false):
		caixa = caixa.merge(mi.get_aabb()) if caixa.size != Vector3.ZERO else mi.get_aabb()
	no.free()
	return caixa


func _alvo(eu: Vector2) -> int:
	var d := minf(eu.distance_to(CENTROS[0]), eu.distance_to(CENTROS[1]))
	return _maximo[0] if d < 700.0 else (_maximo[1] if d < 2200.0 else _maximo[2])


func _process(delta: float) -> void:
	if mapa == null or _veiculos.is_empty() and _cenas.carro.is_empty() and _cenas.moto.is_empty():
		return
	delta = minf(delta, 0.1)
	_quadro += 1
	var cam := get_viewport().get_camera_3d()
	var eu := Vector2(moto.position.x, moto.position.z)
	var alvo := _alvo(eu)
	if _veiculos.size() < alvo:
		_nascer(eu, cam, false)
	# some: longe (já sumiu no fim do alcance de visão), ou sobrando/parado há muito tempo fora da vista
	var olho := Vector2(cam.global_position.x, cam.global_position.z) if cam else eu
	for i in range(_veiculos.size() - 1, -1, -1):
		var p: Vector3 = _veiculos[i].no.position
		if Vector2(p.x, p.z).distance_to(olho) > _fim_visivel + 15.0:
			_tirar(i)
	if not _veiculos.is_empty():
		_conferir = (_conferir + 1) % _veiculos.size()
		var v := _veiculos[_conferir]
		var p: Vector3 = v.no.position
		var sobra: bool = _veiculos.size() > alvo + 2 and Vector2(p.x, p.z).distance_to(olho) > 90.0
		if (sobra or v.parado > 40.0) and not _visivel_veiculo(v, cam):
			_tirar(_conferir)
	_na_aresta.clear()
	for v in _veiculos:
		_na_aresta.get_or_add(Vector2i(v.rota[0], v.rota[1]), []).append(v)
	for i in _veiculos.size():
		var v := _veiculos[i]
		if (i + _quadro) % 3 == 0:
			_pensar(v, delta * 3.0)
		_andar(v, delta)
	_tempo_som -= delta
	if _tempo_som <= 0.0:
		_tempo_som = 0.25
		_escolher_sons(olho)
	for v in _veiculos:
		if v.som != null:
			_roncar(v, delta)


# ---------- nascer e sumir ----------

func _nascer(eu: Vector2, cam: Camera3D, inicial: bool) -> void:
	var g: AStar2D = mapa._grafo
	var dist := _rng.randf_range(70.0, _raio) if inicial or _rng.randf() < 0.5 else _rng.randf_range(_raio * 0.6, _raio)
	var de := g.get_closest_point(eu + Vector2.from_angle(_rng.randf() * TAU) * dist)
	var pa := g.get_point_position(de)
	if pa.distance_to(eu) < 60.0:
		return
	var vizinhos := Array(g.get_point_connections(de)).filter(func(n: int) -> bool: return _aresta(de, n).ok)
	if vizinhos.is_empty():
		return
	var para: int = vizinhos[_rng.randi() % vizinhos.size()]
	for w in _veiculos: # em cima de outro, não
		if Vector2(w.no.position.x, w.no.position.z).distance_to(pa) < 14.0:
			return
	var p3 := Vector3(pa.x, mapa.altura(pa.x, pa.y), pa.y)
	var ao_longo := (g.get_point_position(para) - pa).normalized() * 3.0
	var lado := Vector3(-ao_longo.y, 0, ao_longo.x)
	if not inicial and _visivel([p3, p3 + Vector3(ao_longo.x, 0, ao_longo.y), p3 - Vector3(ao_longo.x, 0, ao_longo.y), p3 + lado], cam):
		return # o carro inteiro (frente, traseira e o lado da faixa) tem que estar fora da vista
	var tipo := "carro"
	if not _cenas.moto.is_empty() and (_cenas.carro.is_empty() or _rng.randf() < 0.45): # Januária: muita moto
		tipo = "africa" if not _cenas.africa.is_empty() and _rng.randf() < CHANCE_AFRICA else "moto"
	var lista: Array = _cenas[tipo]
	var soma := 0.0
	for c: Array in lista:
		soma += RAROS.get(c[3], 1.0)
	var sorteio := _rng.randf() * soma
	var escolha: Array = lista[0]
	for c: Array in lista:
		sorteio -= RAROS.get(c[3], 1.0)
		escolha = c
		if sorteio <= 0.0:
			break
	if tipo == "carro" and _rng.randf() < CHANCE_M4: # a M4 da garagem: carrega só quando sai, pra não pesar
		if _m4.is_empty():
			_m4 = _carregar("res://modelos/carros/m4.glb", "m4")
		escolha = _m4
	var pm := policia != null and _rng.randf() < CHANCE_POLICIA
	if pm:
		var nome_pm: String = "viatura" if tipo == "carro" else _moto_pm()
		escolha = _cena_pm(nome_pm)
		tipo = "carro" if nome_pm == "viatura" else "moto"
	var no: Node3D = escolha[0].instantiate()
	add_child(no)
	for mi in no.find_children("*", "GeometryInstance3D", true, false):
		_preparar_malha(mi)
	var gente: Array = _piloto(no, 0.12 if escolha[3] == "africa" else 0.0) if tipo != "carro" else _ocupantes(no, escolha[2], escolha[1])
	if pm:
		policia.vestir(no, tipo == "carro")
	var malhas := no.find_children("*", "GeometryInstance3D", true, false)
	_proximo_id += 1
	var v := {id = _proximo_id, no = no, tipo = tipo, t = TIPOS[tipo], meia = escolha[1], rota = [de], comps = [], lados = [],
		vmax = [], ant = -1, lado_ant = 0.0, s = 0.0, vel = 0.0, alvo = 0.0, fator = _rng.randf_range(0.9, 1.12),
		faixa = 1.0 if _rng.randf() < 0.5 else -1.0, desvio = 0.0, desvio_alvo = 0.0, ultrapassa = -1, giro = 0.0, y = 0.0,
		arfa = 0.0, inclina = 0.0, reservas = [], espera = 0.0, parado = 0.0, som = null, carga = 0.0, malhas = malhas,
		sombra = false, caido = 0.0, lado_queda = 1.0, modelo = escolha[3], policia = pm,
		gente = gente, corpos = [], baleado = false}
	_juntar(v, para)
	_planejar(v)
	v.vel = v.vmax[0] * 0.7
	v.alvo = v.vel
	v.lado_ant = v.lados[0]
	_veiculos.append(v)
	_posicionar(v, true, 0.0)


## Sem sombra e desbotando no fim do alcance de visão (em vez de sumir de repente).
func _preparar_malha(mi: GeometryInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = _fim_visivel
	mi.visibility_range_end_margin = 45.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _tirar(i: int) -> void:
	var v := _veiculos[i]
	for n in v.reservas:
		if _reserva.get(n, [-1])[0] == v.id:
			_reserva.erase(n)
	v.no.queue_free()
	for c: Node3D in v.corpos:
		c.queue_free()
	_veiculos.remove_at(i)
	if _conferir >= _veiculos.size():
		_conferir = 0


## O jogador está vendo algum desses pontos? (dentro da câmera, perto o bastante e sem casa no meio)
func _visivel(pontos: Array, cam: Camera3D) -> bool:
	if cam == null:
		return false
	var olho := cam.global_position
	for p: Vector3 in pontos:
		var alto := p + Vector3.UP * 1.0
		if olho.distance_to(alto) > _fim_visivel - 25.0: # lá longe já está desbotado
			continue
		if not cam.is_position_in_frustum(alto):
			continue
		if not _casa_no_meio(Vector2(olho.x, olho.z), Vector2(p.x, p.z)):
			return true
	return false


func _visivel_veiculo(v: Dictionary, cam: Camera3D) -> bool:
	var p: Vector3 = v.no.position
	var fr: Vector3 = -v.no.global_basis.z * v.meia.y
	var lado: Vector3 = v.no.global_basis.x * v.meia.x
	return _visivel([p, p + fr, p - fr, p + fr + lado, p - fr - lado], cam)


## Tem parede de casa entre os dois pontos? (passos de 2 m: casa tem pelo menos uns 4 m de fundo)
func _casa_no_meio(a: Vector2, b: Vector2) -> bool:
	var d := a.distance_to(b)
	var n := int(d / 2.0)
	for k in range(1, n):
		var q := a.lerp(b, float(k) / n)
		if q.distance_to(b) < 2.5:
			break
		if mapa.parede_em(q.x, q.y):
			return true
	return false


# ---------- rota ----------

## Dados do trecho de `u` pra `w`: trecho de via, tipo, meia largura, se pode ir nesse sentido.
func _aresta(u: int, w: int) -> Dictionary:
	var chave := Vector2i(u, w)
	if _info.has(chave):
		return _info[chave]
	var reverso := false
	var k: int = mapa.arestas.get(chave, -1)
	if k < 0:
		k = mapa.arestas.get(Vector2i(w, u), -1)
		reverso = true
	var info := {ok = false, k = k, reverso = reverso, tipo = 2, meia = 3.5, unica = false}
	if k >= 0:
		var o: int = k * mapa.CV
		info.tipo = int(mapa.vias[o + 7])
		info.meia = mapa.vias[o + 6]
		var m: int = mapa.mao[k]
		m = m - 256 if m > 127 else m # byte com sinal
		info.unica = m != 0
		info.ok = VELOCIDADE[info.tipo] > 0.0 and (m == 0 or m == (-1 if reverso else 1))
	_info[chave] = info
	return info


## Põe mais uma esquina no fim da rota.
func _juntar(v: Dictionary, n: int) -> void:
	var g: AStar2D = mapa._grafo
	var u: int = v.rota[-1]
	var info := _aresta(u, n)
	v.rota.append(n)
	v.comps.append(maxf(g.get_point_position(u).distance_to(g.get_point_position(n)), 0.01))
	if info.unica: # mão única: no meio; se for larga (duas faixas), cada um numa
		v.lados.append(0.0 if info.meia < 4.0 else v.faixa * info.meia * 0.42)
	else:
		v.lados.append(info.meia * (0.55 if v.tipo != "carro" else 0.45))
	var kmh: float = (VELOCIDADE_MOTO if v.tipo == "moto" else VELOCIDADE)[info.tipo] * v.fator
	if v.tipo == "africa":
		var meio := (g.get_point_position(u) + g.get_point_position(n)) * 0.5
		kmh = VELOCIDADE_AFRICA[info.tipo]
		if minf(meio.distance_to(CENTROS[0]), meio.distance_to(CENTROS[1])) < RAIO_CENTRO:
			kmh = minf(kmh, AFRICA_CENTRO * clampf(v.fator, 0.9, 1.0))
	v.vmax.append(kmh / 3.6)


## Planeja as próximas esquinas até cobrir a distância de frear com folga. Prefere seguir reto e as vias maiores;
## rua sem saída (ou só contramão): faz o retorno.
func _planejar(v: Dictionary) -> void:
	var g: AStar2D = mapa._grafo
	var falta: float = -v.s
	for c: float in v.comps:
		falta += c
	var precisa: float = 60.0 + v.vel * v.vel / (2.0 * v.t.freio) + v.vel * 2.0
	while (falta < precisa or v.rota.size() < 3) and v.rota.size() < 18:
		var ultimo: int = v.rota[-1]
		var antes: int = v.rota[-2] if v.rota.size() > 1 else v.ant
		var d0 := Vector2.ZERO
		if antes >= 0:
			d0 = (g.get_point_position(ultimo) - g.get_point_position(antes)).normalized()
		var opcoes := []
		var pesos := []
		var soma := 0.0
		for n in g.get_point_connections(ultimo):
			if n == antes or not _aresta(ultimo, n).ok:
				continue
			var reto := d0.dot((g.get_point_position(n) - g.get_point_position(ultimo)).normalized())
			var peso := 0.3 + maxf(reto, 0.0) * (2.5 if v.tipo == "carro" else 5.0) + (0.6 if _aresta(ultimo, n).tipo <= 1 else 0.0) # moto prefere seguir reto
			opcoes.append(n)
			pesos.append(peso)
			soma += peso
		var prox: int = antes
		if not opcoes.is_empty():
			var sorteio := _rng.randf() * soma
			for i in opcoes.size():
				sorteio -= pesos[i]
				prox = opcoes[i]
				if sorteio <= 0.0:
					break
		if prox < 0:
			prox = g.get_point_connections(ultimo)[0]
		_juntar(v, prox)
		falta += v.comps[-1]


# ---------- decidir a velocidade ----------

## Velocidade máxima agora pra chegar a `dist` metros na velocidade `vel_la` freando com `freio`.
func _chegar(vel_la: float, dist: float, freio: float) -> float:
	return sqrt(vel_la * vel_la + 2.0 * freio * maxf(dist, 0.0))


## Velocidade pra seguir quem vai na frente a `u` m/s, com `gap` metros livres: distância segura = s0 + tempo * u.
func _seguir(v: Dictionary, u: float, gap: float) -> float:
	u = maxf(u, 0.0)
	var livre: float = gap - v.t.s0 - v.t.tempo * u
	if livre >= 0.0:
		return _chegar(u, livre, v.t.freio)
	return u * clampf((gap - v.t.s0) / maxf(v.t.tempo * u, 0.1), 0.0, 1.0)


func _pensar(v: Dictionary, dt: float) -> void:
	_planejar(v)
	if v.caido > 0.0:
		v.alvo = 0.0
		return
	var g: AStar2D = mapa._grafo
	var t: Dictionary = v.t
	var freio: float = t.freio
	var alvo: float = v.vmax[0]
	var alcance: float = 30.0 + v.vel * v.vel / (2.0 * freio) + v.vel * 1.5
	var p := Vector2(v.no.position.x, v.no.position.z)
	var fr: Vector2 = Vector2(-sin(v.giro), -cos(v.giro))
	var lat: float = v.lados[0] + v.desvio
	var base: float = -v.s
	var lider := {}
	var gap_lider := INF
	var quebra := INF
	var cruzamento := -1
	var cruz_de := -1
	var dist_cruzamento := 0.0
	var sinal := -1
	for i in v.rota.size() - 1:
		if base > alcance:
			break
		var u: int = v.rota[i]
		var w: int = v.rota[i + 1]
		var comp: float = v.comps[i]
		if i > 0: # entrando numa via mais lenta
			alvo = minf(alvo, _chegar(v.vmax[i], base, freio))
		if i + 2 < v.rota.size(): # curva na esquina w: raio do arco e aceleração lateral
			var pa := g.get_point_position(u)
			var pb := g.get_point_position(w)
			var d1 := (pb - pa).normalized()
			var d2 := (g.get_point_position(v.rota[i + 2]) - pb).normalized()
			var ang := acos(clampf(d1.dot(d2), -1.0, 1.0))
			if ang > 0.1:
				var r := minf(RAIO_CURVA, minf(comp, v.comps[i + 1]) * 0.5)
				var vc := sqrt(t.lateral * r / maxf(tan(ang * 0.5), 0.05))
				alvo = minf(alvo, _chegar(vc, base + comp - r, freio))
		var info := _aresta(u, w)
		for tq: float in mapa._quebras.get(info.k, []):
			var dq: float = base + (1.0 - tq if info.reverso else tq) * comp
			if dq > -2.5:
				quebra = minf(quebra, dq)
				if t.quebra > 0.0:
					alvo = minf(alvo, _chegar(t.quebra, dq - v.meia.y, freio))
		for o in _na_aresta.get(Vector2i(u, w), []): # quem vai na frente na mesma mão
			if o.id == v.id or (i == 0 and o.s <= v.s):
				continue
			if absf(o.lados[0] + o.desvio - lat) > v.meia.x + o.meia.x + 0.3:
				continue # outra faixa (ou ultrapassando)
			var gap: float = base + o.s - v.meia.y - o.meia.y
			if gap < gap_lider:
				gap_lider = gap
				lider = o
		if cruzamento < 0 and sinal < 0:
			var fim: float = base + comp
			if _sinal_do_no.has(w) and fim < 60.0:
				sinal = _sinal_do_no[w]
			elif _grau_de(w) >= 3 and fim < AVISTA + v.vel * v.vel / (2.0 * freio):
				cruzamento = w
				cruz_de = u
				dist_cruzamento = fim
		base += comp

	# moto: passa pelo corredor (ou pela contramão livre, a Africa Twin) e pelo canto do quebra-molas
	if v.tipo != "carro":
		_ultrapassagem(v, lider, gap_lider, alvo)
		if v.ultrapassa < 0:
			var info0 := _aresta(v.rota[0], v.rota[1])
			var canto: float = info0.meia - 0.32 - v.lados[0]
			v.desvio_alvo = canto if quebra < 40.0 else 0.0
			if quebra < 25.0 and absf(v.desvio - canto) > 0.25 and not v.policia: # ainda não chegou no canto: não passa por cima rápido (a PM passa)
				alvo = minf(alvo, _chegar(25.0 / 3.6, quebra - v.meia.y, freio))
	if not lider.is_empty() and lider.id != v.ultrapassa:
		alvo = minf(alvo, _seguir(v, lider.vel, gap_lider))

	# o jogador e os outros jogadores na frente
	for j: Node3D in [moto] + outros.values():
		var rel := Vector2(j.position.x, j.position.z) - p
		var adiante := rel.dot(fr)
		if adiante > 0.0 and adiante < alcance and absf(rel.cross(fr)) < v.meia.x + 1.0:
			var dir_j := Vector2(-sin(j.rotation.y), -cos(j.rotation.y))
			alvo = minf(alvo, _seguir(v, j.velocidade * dir_j.dot(fr), adiante - v.meia.y - 1.2))

	# semáforo: para antes da faixa no vermelho (e no amarelo, se ainda dá pra parar)
	if sinal >= 0:
		var s: Dictionary = sinais._sinais[sinal]
		var rel: Vector2 = p - s.centro
		var braco := {}
		var melhor := -INF
		for b in s.bracos:
			var alinhado: float = rel.normalized().dot(b.dir)
			if alinhado > melhor:
				melhor = alinhado
				braco = b
		var ao_longo: float = rel.dot(braco.dir)
		if fr.dot(braco.dir) < -0.4 and ao_longo > braco.parada - 0.5:
			var dist: float = ao_longo - braco.parada - v.meia.y
			var cor: int = sinais.cor(s, braco.grupo)
			var da_pra_parar: bool = dist > v.vel * v.vel / 12.0 + 1.0 # no amarelo, se já não dá pra parar, segue
			if (cor == sinais.Cor.VERMELHO and dist > -1.0) or (cor == sinais.Cor.AMARELO and da_pra_parar): # vermelho: ninguém avança (quem já passou a faixa termina de cruzar)
				alvo = minf(alvo, _chegar(0.0, dist - 0.3, freio))

	# cruzamento sem sinal: um de cada vez (quem chegou primeiro passa; travado demais, passa assim mesmo)
	for n in v.reservas.duplicate(): # solta os que já passou
		var ainda: bool = v.rota.find(n, 1) >= 1 or (v.rota[0] == n and v.s < RAIO_CRUZAMENTO)
		if not ainda:
			if _reserva.get(n, [-1])[0] == v.id:
				_reserva.erase(n)
			v.reservas.erase(n)
	if cruzamento >= 0:
		var dono: Array = _reserva.get(cruzamento, [-1, -1])
		if dono[0] < 0 or dono[0] == v.id or dono[1] == cruz_de: # livre, meu, ou de quem vai na minha frente na mesma mão
			_reserva[cruzamento] = [v.id, cruz_de]
			if not cruzamento in v.reservas:
				v.reservas.append(cruzamento)
			v.espera = 0.0
		else:
			v.espera += dt
			if v.espera < ESPERA_MAX:
				alvo = minf(alvo, _chegar(0.0, dist_cruzamento - RAIO_CRUZAMENTO * 0.6 - v.meia.y, freio))
	v.alvo = alvo
	v.parado = v.parado + dt if v.vel < 0.3 else 0.0


func _grau_de(n: int) -> int:
	if not _grau.has(n):
		_grau[n] = mapa._grafo.get_point_connections(n).size()
	return _grau[n]


## Moto atrás de veículo mais lento: passa pelo corredor, do lado esquerdo dele (a Africa Twin vai pra contramão, se
## estiver livre); volta pra faixa quando ele já ficou pra trás.
func _ultrapassagem(v: Dictionary, lider: Dictionary, gap: float, alvo: float) -> void:
	if v.ultrapassa >= 0:
		var volta := true
		for o in _na_aresta.get(Vector2i(v.rota[0], v.rota[1]), []):
			if o.id != v.id and absf(o.lados[0] + o.desvio - v.lados[0]) < 1.2 and o.s - v.s > -8.0 and o.s - v.s < 6.0:
				volta = false # ainda do lado de quem está passando
		if volta or _contramao_ocupada(v, 45.0):
			v.ultrapassa = -1
			v.desvio_alvo = 0.0
		return
	if lider.is_empty() or lider.tipo == "africa" or gap > 30.0 or lider.vel > alvo * 0.8:
		return
	var info := _aresta(v.rota[0], v.rota[1])
	if info.meia < 3.0:
		return
	var corredor: float = lider.lados[0] + lider.desvio - lider.meia.x - v.meia.x - 0.45 - v.lados[0]
	if v.tipo == "africa" and not info.unica and not _contramao_ocupada(v, 160.0):
		v.desvio_alvo = minf(-2.0 * v.lados[0], corredor)
	elif corredor + v.lados[0] > -info.meia + v.meia.x: # cabe entre o carro e a beirada (ou a outra mão)
		v.desvio_alvo = corredor
	else:
		return
	v.ultrapassa = lider.id


## Vem alguém na contramão nos próximos `dist` metros?
func _contramao_ocupada(v: Dictionary, dist: float) -> bool:
	var base: float = -v.s
	for i in v.rota.size() - 1:
		if base > dist:
			break
		for o in _na_aresta.get(Vector2i(v.rota[i + 1], v.rota[i]), []):
			if base + v.comps[i] - o.s < dist:
				return true
		base += v.comps[i]
	var rel := Vector2(moto.position.x, moto.position.z) - Vector2(v.no.position.x, v.no.position.z)
	return rel.length() < dist and rel.normalized().dot(Vector2(-sin(v.giro), -cos(v.giro))) > 0.7 # o jogador lá na frente


# ---------- andar ----------

func _andar(v: Dictionary, delta: float) -> void:
	if v.caido > 0.0:
		_no_chao(v, delta)
	var t: Dictionary = v.t
	var dif: float = v.alvo - v.vel
	var taxa: float
	if dif > 0.0:
		var topo: float = t.marchas[-1] * 1.05
		taxa = t.acel * clampf(1.0 - pow(v.vel / topo, 2.0), 0.15, 1.0) # perde força chegando na final
	else:
		taxa = clampf(-dif * 2.0, t.freio, 8.0)
	v.vel = move_toward(v.vel, v.alvo, taxa * delta)
	v.carga = lerpf(v.carga, 1.0 if dif > 0.5 else 0.25, 1.0 - exp(-4.0 * delta))
	v.s += v.vel * delta
	while v.s >= v.comps[0]:
		v.s -= v.comps[0]
		v.ant = v.rota[0]
		v.lado_ant = v.lados[0]
		v.rota.pop_front()
		v.comps.pop_front()
		v.lados.pop_front()
		v.vmax.pop_front()
		if v.rota.size() < 3:
			_planejar(v)
	v.desvio = move_toward(v.desvio, v.desvio_alvo, (2.5 if v.tipo == "africa" else 1.0) * delta)
	_posicionar(v, false, delta)


## Ponto na faixa do trecho a->b, a `m` metros de a, afastado `lado` metros pra direita.
func _faixa(a: Vector2, b: Vector2, m: float, lado: float) -> Vector2:
	var d := (b - a).normalized()
	return a + d * m + Vector2(-d.y, d.x) * lado


## Curva suave (Bézier) de a->b pra b->c em volta da esquina b: t de 0 (r metros antes) a 1 (r metros depois).
## Devolve [posição, direção].
func _curva(a: Vector2, b: Vector2, c: Vector2, l1: float, l2: float, r: float, t: float) -> Array:
	var d1 := (b - a).normalized()
	var d2 := (c - b).normalized()
	var n1 := Vector2(-d1.y, d1.x)
	var n2 := Vector2(-d2.y, d2.x)
	var p0 := _faixa(a, b, a.distance_to(b) - r, l1)
	var p2 := _faixa(b, c, r, l2)
	var p1 := b + (n1 + n2) * (l1 + l2) * 0.5 / maxf(1.0 + n1.dot(n2), 0.3) # onde as duas faixas se cruzam
	var u := 1.0 - t
	return [p0 * u * u + p1 * 2.0 * u * t + p2 * t * t, (p1 - p0) * u + (p2 - p1) * t]


func _posicionar(v: Dictionary, logo: bool, delta: float) -> void:
	var g: AStar2D = mapa._grafo
	var a := g.get_point_position(v.rota[0])
	var b := g.get_point_position(v.rota[1])
	var c := g.get_point_position(v.rota[2])
	var comp: float = v.comps[0]
	var lado: float = v.lados[0] + v.desvio
	var r_saida := minf(RAIO_CURVA, minf(comp, v.comps[1]) * 0.5)
	var q: Vector2
	var dir: Vector2
	if v.s > comp - r_saida: # chegando na esquina
		var k := _curva(a, b, c, lado, v.lados[1] + v.desvio, r_saida, 0.5 * (v.s - comp + r_saida) / r_saida)
		q = k[0]
		dir = k[1]
	else:
		var r_entrada := 0.0
		var z := Vector2.ZERO
		if v.ant >= 0:
			z = g.get_point_position(v.ant)
			r_entrada = minf(RAIO_CURVA, minf(comp, z.distance_to(a)) * 0.5)
		if v.s < r_entrada: # saindo da esquina (a mesma curva, segunda metade)
			var k := _curva(z, a, b, v.lado_ant + v.desvio, lado, r_entrada, 0.5 + 0.5 * v.s / r_entrada)
			q = k[0]
			dir = k[1]
		else:
			q = _faixa(a, b, v.s, lado)
			dir = b - a
	var giro := atan2(-dir.x, -dir.y)
	# altura embaixo das rodas da frente e de trás: assenta no chão, inclinado na ladeira e no quebra-molas
	var fr: Vector2 = Vector2(-sin(giro), -cos(giro)) * v.meia.y * 0.7
	var hf: float = mapa.altura(q.x + fr.x, q.y + fr.y)
	var ht: float = mapa.altura(q.x - fr.x, q.y - fr.y)
	var y := (hf + ht) * 0.5
	var arfa: float = atan2(hf - ht, v.meia.y * 1.4)
	if logo:
		v.giro = giro
		v.y = y
		v.arfa = arfa
	else:
		var novo := rotate_toward(v.giro, giro, 3.5 * delta) # cotovelo fechado do mapa: no máximo ~200°/s
		var virada := wrapf(novo - v.giro, -PI, PI) / maxf(delta, 0.001)
		v.giro = novo
		var k := 1.0 - exp(-14.0 * delta)
		v.y = lerpf(v.y, y, k)
		v.arfa = lerpf(v.arfa, arfa, k)
		if v.caido > 0.0:
			var deitada: bool = v.caido < 4.0 or v.baleado
			v.inclina = move_toward(v.inclina, v.lado_queda * (1.42 if deitada else 0.0), (6.0 if deitada else 1.6) * delta)
		elif v.tipo != "carro": # moto deita na curva
			v.inclina = lerpf(v.inclina, clampf(virada * v.vel * 0.07, -0.6, 0.6), 1.0 - exp(-5.0 * delta))
	v.no.position = Vector3(q.x, v.y, q.y)
	v.no.rotation = Vector3(v.arfa, v.giro, v.inclina)


# ---------- som ----------

## Só os mais perto roncam (poucos tocando ao mesmo tempo) e fazem sombra (sem ela, parecem flutuar no asfalto).
func _escolher_sons(olho: Vector2) -> void:
	var perto := []
	for v in _veiculos:
		var d := Vector2(v.no.position.x, v.no.position.z).distance_to(olho)
		if d < 75.0:
			perto.append([d, v])
		var sombra := d < _raio_sombra
		if sombra != v.sombra:
			v.sombra = sombra
			for mi: GeometryInstance3D in v.malhas:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if sombra else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	perto.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var ouvir := {}
	for i in mini(perto.size(), _sons_max):
		ouvir[perto[i][1].id] = true
	for v in _veiculos:
		if ouvir.has(v.id) and v.som == null:
			var som := AudioStreamPlayer3D.new()
			var dados: Array = _som_de(v)
			som.stream = load(dados[0])
			som.unit_size = 5.0 if v.tipo == "africa" else 3.5
			som.max_distance = 80.0
			som.volume_db = -60.0 # entra devagar em _roncar
			v.no.add_child(som)
			som.play(_rng.randf() * 1.5)
			v.som = som
		elif not ouvir.has(v.id) and v.som != null:
			v.som.queue_free()
			v.som = null


## Tom pelo giro do motor (velocidade na marcha certa) e volume pela aceleração.
func _som_de(v: Dictionary) -> Array:
	return SOM.esportiva if v.modelo in ESPORTIVAS else SOM[v.tipo]


func _roncar(v: Dictionary, delta: float) -> void:
	var dados: Array = _som_de(v)
	var marchas: Array = v.t.marchas
	var topo: float = marchas[-1]
	for m: float in marchas:
		if v.vel < m:
			topo = m
			break
	var giro := clampf(dados[3] * v.vel / topo, dados[2], dados[3])
	v.som.pitch_scale = giro / dados[1]
	var alvo_db := linear_to_db(0.35 + 0.65 * v.carga) - (3.0 if v.tipo == "carro" else 0.0)
	v.som.volume_db = move_toward(v.som.volume_db, alvo_db, 60.0 * delta)


# ---------- piloto, ocupantes e batida ----------

const Pessoa := preload("res://scripts/pessoa.gd")


## Uma pessoa do Mixamo sentada no veículo, com o quadril em `quadril` (espaço do veículo). A pose é aplicada uma vez
## e a animação para (dezenas no trânsito: não gasta processamento com elas).
func _sentar(no: Node3D, quadril: Vector3) -> Node3D:
	var p := Pessoa.new()
	no.add_child(p)
	p.montar(Pessoa.MODELOS[_rng.randi() % Pessoa.MODELOS.size()])
	p.position = quadril - Vector3(0, Pessoa.QUADRIL_SENTADO, 0)
	p.tocar("sentado", 0.0)
	p.anim.advance(0.0)
	p.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for mi in p.find_children("*", "GeometryInstance3D", true, false):
		_preparar_malha(mi)
	p.set_meta("piloto", true) # a PM a pé: some de cima da moto (scripts/policia.gd)
	return p


## Motorista (e às vezes um passageiro) sentados no carro, aparecendo pelos vidros.
func _ocupantes(no: Node3D, alto: float, meia: Vector2) -> Array:
	var lugares := [-1.0] if _rng.randf() < 0.55 else [-1.0, 1.0] # o motorista vai na esquerda (-x)
	var cabeca_y := minf(alto, 1.95) * 0.78 # na picape (Hilux) a cabeça vai lá no alto
	return lugares.map(func(s: float) -> Node3D: return _sentar(no, Vector3(s * meia.x * 0.4, cabeca_y - 0.82, meia.y * 0.06 + 0.1)))


## Piloto na moto do trânsito.
func _piloto(no: Node3D, mais_alto: float) -> Array:
	return [_sentar(no, Vector3(0, 0.88 + mais_alto, 0.2))]


## Quem está dirigindo/pilotando na linha do tiro (como scripts/pedestres.gd alvo_do_tiro): [veículo, pessoa] ou [].
func alvo_do_tiro(o: Vector3, d: Vector3, alcance: float) -> Array:
	var melhor := []
	var t_melhor := alcance
	for v in _veiculos:
		for p: Node3D in v.gente:
			for parte: Vector2 in [Vector2(Pessoa.QUADRIL_SENTADO + 0.3, 0.3), Vector2(Pessoa.QUADRIL_SENTADO + 0.75, 0.17)]:
				var c: Vector3 = p.global_position + p.global_basis.y * parte.x
				var t := (c - o).dot(d)
				if t > 0.0 and t < t_melhor and (o + d * t).distance_to(c) < parte.y:
					melhor = [v, p]
					t_melhor = t
	var t := 1.0
	while not melhor.is_empty() and t < t_melhor:
		var q := o + d * t
		if mapa.parede_em(q.x, q.z):
			return []
		t += 0.7
	return melhor


## Levou o tiro: cai do veículo pro chão (do carro, sai pela porta do lado dele) e o veículo para de vez.
func balear(v: Dictionary, p: Node3D) -> void:
	v.gente.erase(p)
	var lado: float = 0.0 if v.tipo != "carro" else signf(p.position.x) * (v.meia.x + 0.4) - p.position.x
	var giro: float = p.global_rotation.y
	var onde: Vector3 = p.global_position + Vector3(v.no.global_basis.x) * lado
	p.reparent(self)
	p.global_position = Vector3(onde.x, v.y, onde.z)
	p.global_rotation = Vector3(0, giro, 0)
	p.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	p.atual = ""
	p.tocar("cair", 0.05, 1.0)
	v.corpos.append(p)
	Dinheiro.soltar(self, p.global_position)
	v.baleado = true
	if v.caido <= 0.0:
		v.caido = 0.001
		v.lado_queda = 0.0 if v.tipo == "carro" else (1.0 if _rng.randf() < 0.5 else -1.0)
		v.ultrapassa = -1
		v.desvio_alvo = v.desvio


## Veículo largado (piloto baleado) perto de p que existe na garagem: com tirar, sai do trânsito pro jogador pegar (test drive).
func largado(p: Vector3, garagem: Dictionary, tirar: bool) -> Dictionary:
	for i in _veiculos.size():
		var v := _veiculos[i]
		if v.baleado and garagem.has(v.modelo) and v.no.global_position.distance_to(p) < 3.0:
			var lugar := Transform3D(Basis(Vector3.UP, v.no.global_rotation.y), v.no.global_position)
			if tirar:
				v.corpos.clear() # shortcut: os corpos ficam no trânsito até trocar de cidade; ok, são poucos
				_tirar(i)
			return {modelo = v.modelo, lugar = lugar}
	return {}


## A moto do jogador bateu em algum veículo do trânsito nesse ponto?
func bateu(x: float, z: float) -> bool:
	if not _veiculo_em(x, z).is_empty():
		return true
	return extras.any(func(e) -> bool: return e.dentro(x, z))


func _veiculo_em(x: float, z: float) -> Dictionary:
	for v in _veiculos:
		var rel: Vector2 = Vector2(x - v.no.position.x, z - v.no.position.z)
		var fr: Vector2 = Vector2(-sin(v.giro), -cos(v.giro))
		var meia: Vector2 = v.meia
		if absf(rel.dot(fr)) < meia.y and absf(rel.cross(fr)) < meia.x:
			return v
	return {}


## Tem parede ou outro veículo aqui, sem contar o próprio `menos`?
func bateu_sem(x: float, z: float, menos: RefCounted) -> bool:
	return mapa.fixo(x, z) or not _veiculo_em(x, z).is_empty() \
		or extras.any(func(e) -> bool: return e != menos and e.dentro(x, z, 0.5))


## O jogador bateu forte nesse ponto: se foi numa moto, ela cai também (tomba pro lado de fora da batida e escorrega).
func derrubar_em(x: float, z: float, de_onde: Vector3) -> void:
	for e in extras:
		if e.dentro(x, z, 0.3):
			e.cair(de_onde)
	var v := _veiculo_em(x, z)
	if v.is_empty() or v.tipo == "carro" or v.caido > 0.0:
		return
	v.caido = 0.001
	var direita := Vector2(cos(v.giro), -sin(v.giro))
	v.lado_queda = -1.0 if direita.dot(Vector2(de_onde.x, de_onde.z)) > 0.0 else 1.0 # tomba pro lado que foi empurrada
	v.ultrapassa = -1
	v.desvio_alvo = v.desvio


## Moto do trânsito derrubada: escorrega freando no chão, fica um tempo deitada e depois levanta e segue.
func _no_chao(v: Dictionary, delta: float) -> void:
	v.caido += delta
	v.alvo = 0.0
	v.vel = move_toward(v.vel, 0.0, 7.0 * delta)
	if v.caido > 5.0 and not v.baleado:
		v.caido = 0.0
		v.inclina = 0.0
