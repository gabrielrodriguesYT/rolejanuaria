extends Node3D
## Januária em escala real (dados de tools/osm/preparar.py, © colaboradores do OpenStreetMap, ODbL).
## Monta em volta da moto blocos de 320 m (terreno, vias, casas, mato, água) em segundo plano e desmonta os longe.
## Também responde pra moto (scripts/moto.gd): altura do chão, se é asfalto, se bateu, onde voltar depois de cair.

const Malha := preload("res://scripts/malha.gd")
const Marcos := preload("res://scripts/marcos.gd")
const Logos := preload("res://scripts/logos.gd")
static var regiao := "" # "januaria", "bonito" ou "maria" (Pedras de Maria da Cruz) (dados/<região>/); vazio: a última em que o jogador estava
static var trabalho_levado := {} # trabalho do celular que vai junto pra outra cidade (scripts/trabalhos.gd levar)
static var veio_de := "" # trocou de cidade pelo portal (scripts/portal.gd): de qual cidade (começa no portal dela)
var PASTA := "res://dados/januaria/"
const T := 64 # células por lado dos pedaços da grade do anexo da estrada (tools/osm/preparar_regiao.py)
const BLOCO := 320.0
const RAIO := 950.0 # blocos montados até essa distância; a neblina esconde o resto
const CELULA := 32.0 # grade de busca de vias e paredes
const CV := 18 # números por trecho de via em vias.bin
const CC := 8 # números por casa em casas.bin
const CM := 7 # números por muro em muros.bin
const CN := 10 # números por pedaço de canteiro central em canteiros.bin
enum Via {RODOVIA, AVENIDA, RUA, RUA_TERRA, ESTRADA_TERRA, AUTODROMO, PONTE, RUA_PEDRA}
const PRIORIDADE := [4, 3, 2, 1, 0, 5, 6, 2] # onde vias se cruzam, vale a de maior prioridade
const CALCADA := 2.2 # largura da calçada urbana
const MEIO_FIO := 0.15
const ACIMA := [0.1, 0.09, 0.08, 0.05, 0.04, 0.1, 0.0, 0.08] # quanto o piso da via fica acima do terreno
# tom multiplicado na textura de foto de cada via (asfalto, terra ou paralelepípedo)
const COR_VIA := [Color(0.45, 0.45, 0.47), Color(0.48, 0.48, 0.5), Color(0.51, 0.51, 0.53), Color(0.95, 0.88, 0.82),
	Color(0.95, 0.9, 0.84), Color(0.5, 0.5, 0.52), Color(0.5, 0.5, 0.52), Color(1.0, 1.0, 1.0)] # asfalto em cinza médio-escuro
const FLAG_VIA := 1
const FLAG_URBANO := 2
const FLAG_AGUA := 4
const FLAG_PARQUE := 8
const FLAG_CONSTRUIDO := 16
const FLAG_AREIA := 32
const FLAG_AUTODROMO := 64
const FLAG_FORA := 128 # fora da área de jogo: parede invisível
# cores de parede das ruas de Januária, com mais variedade e saturação (estilo low-poly/Projeto Grau 2):
# branco, creme, bege, terracota, salmão, verde-água, azul-claro, lilás, rosa e amarelo-ocre
const CORES_CASA := [Color(0.95, 0.93, 0.88), Color(0.93, 0.82, 0.62), Color(0.84, 0.68, 0.5), Color(0.95, 0.72, 0.42),
	Color(0.9, 0.52, 0.4), Color(0.5, 0.72, 0.57), Color(0.48, 0.68, 0.84), Color(0.68, 0.6, 0.8), Color(0.9, 0.55, 0.63),
	Color(0.86, 0.58, 0.3), Color(0.6, 0.44, 0.35), Color(0.96, 0.94, 0.9), Color(0.3, 0.62, 0.64), Color(0.93, 0.78, 0.26),
	Color(0.74, 0.38, 0.33)]
const CORES_IF := [Color(0.89, 0.63, 0.51), Color(0.86, 0.6, 0.5), Color(0.9, 0.68, 0.55), Color(0.94, 0.92, 0.86)] # salmão (fotos do campus), creme
const CORES_TELHA := [Color(1.0, 1.0, 1.0), Color(0.92, 0.88, 0.85), Color(0.8, 0.76, 0.74), Color(0.7, 0.68, 0.66)] # tom em cima da telha de foto (nova e encardida)
const CORES_TOLDO := [Color(0.88, 0.14, 0.11), Color(0.08, 0.34, 0.8), Color(0.98, 0.77, 0.08), Color(0.08, 0.58, 0.3), Color(0.94, 0.45, 0.08),
	Color(0.46, 0.2, 0.72), Color(0.04, 0.62, 0.64), Color(0.9, 0.28, 0.5)]
# plantas: [malhas (variações), malhas de longe, por km² onde a chance é 1, chance na cidade (quintais), em praça/gramado,
#   alcance, troca de LOD, sombra, raio do tronco, sub-bloco, chance por classe do ESA WorldCover (vegetacao.bin),
#   e (opcional) escala
# Fora da cidade a classe do satélite manda: mata fechada onde ele vê árvore, moita no arbustivo, capim no campo.
const PLANTAS := [
	[["arvore0", "arvore1", "arvore2"], ["arvore0_longe", "arvore1_longe", "arvore2_longe"], 1100.0, 0.03, 0.3, 650.0, 180.0, true, 0.3, 0.0,
		{10: 1.0, 20: 0.15, 30: 0.03, 40: 0.02, 90: 0.5}],
	[["moita"], [], 1500.0, 0.05, 0.3, 350.0, 0.0, false, 0.0, 0.0, {10: 0.45, 20: 1.0, 30: 0.2, 40: 0.08, 90: 0.6}],
	[["sisal"], [], 500.0, 0.02, 0.1, 350.0, 0.0, false, 0.0, 0.0, {20: 1.0, 30: 0.4, 60: 0.6}],
	[["folhagem"], [], 900.0, 0.1, 0.4, 350.0, 0.0, false, 0.0, 0.0, {10: 1.0, 20: 0.6, 30: 0.15, 90: 1.0}],
	[["capim"], [], 14000.0, 0.12, 0.6, 90.0, 0.0, false, 0.0, 80.0, {10: 0.3, 20: 0.6, 30: 1.0, 40: 0.7, 60: 0.15, 90: 1.0}],
	[["flor"], [], 1200.0, 0.05, 0.6, 70.0, 0.0, false, 0.0, 80.0, {20: 0.4, 30: 1.0, 40: 0.3}],
	[["pedra"], [], 250.0, 0.0, 0.1, 500.0, 0.0, false, 0.0, 0.0, {20: 0.6, 30: 0.4, 60: 1.0}],
	[["cupinzeiro"], [], 60.0, 0.0, 0.0, 700.0, 0.0, true, 0.55, 0.0, {20: 1.0, 30: 1.0}],
	[["mandacaru"], [], 50.0, 0.0, 0.05, 700.0, 0.0, true, 0.25, 0.0, {20: 1.0, 30: 0.3, 60: 1.0}],
]

@export var plantas: Dictionary # nome -> Mesh (feitas por tools/mundo.gd no gerador de cenas)

var origem := Vector2.ZERO
var passo := 10.0
var nx := 0
var nz := 0
var nivel_agua := 0.0
var marcos := {}
var relevo: PackedFloat32Array
var flags: PackedByteArray
var vegetacao: PackedByteArray # classe do ESA WorldCover por célula (tools/osm/preparar.py)
var vias: PackedFloat32Array
var casas: PackedFloat32Array
var muros: PackedFloat32Array
var canteiros: PackedFloat32Array
var _estabelecimentos := {} # casa -> [[nome, ramo, casa, posição]] (estabelecimentos.json)
var lojas: Array = [] # [posição x/z, nome, ramo] de cada estabelecimento (minimapa e mapa grande)
var _quebras := {} # trecho de via -> [posição (0 a 1) de cada quebra-molas]
var predios := [] # [contorno PackedVector2Array, altura, igreja]
var alvo: Node3D # a moto: os blocos são montados em volta dela
# GPS: rota pelas vias até um destino (scripts/mapa_tela.gd escolhe; scripts/minimapa.gd desenha)
var destino := Vector2.INF
var nome_destino := ""
var caminho := PackedVector2Array()
var _grafo := AStar2D.new()
var arestas := {} # Vector2i(ponto do começo, ponto do fim) do grafo -> trecho de via (scripts/transito.gd)
var mao := PackedByteArray() # por trecho: 1 só de a pra b, -1 só de b pra a, 0 mão dupla (tools/osm/mao_unica.py)

var _grade_vias := {} # célula -> [índices de trechos]
var _paredes := PackedFloat32Array() # caixas de colisão: x, z, giro, meia largura, meio fundo
var _grade_paredes := {}
var _bloco_vias := {}
var _bloco_casas := {}
var _bloco_predios := {}
var predios_tijolo := {} # índice em predios -> true: pavilhão de tijolo aparente (prédio do EAD do IF)
var predios_especiais := {} # índice em predios -> true: prédios modelados à mão (scripts/campus_if.gd, scripts/edificios.gd)
var muros_especiais := {} # índice em muros -> true: muro trocado por um feito à mão (scripts/edificios_bonito.gd)
var casas_especiais := {} # índice em casas -> prédio modelado à mão em scripts/edificios.gd (valor: se as placas de loja continuam)
var transito: Node # scripts/transito.gd: os veículos também são obstáculo em bateu()
var _sem_plantas: Array = [] # [centro, giro, meia largura, meio fundo]: áreas cobertas sem mato nascendo dentro (ginásio)
var _plantas_extras := {} # bloco -> [[nome da planta, Transform3D]]: árvores e palmeiras postas à mão (scripts/campus_if.gd)
var _bloco_muros := {}
var _bloco_canteiros := {}
var _troncos := {} # célula -> [Vector3(x, z, raio)] das árvores dos blocos montados
var _montados := {} # bloco -> Node3D
var _tarefas := {} # bloco -> id no WorkerThreadPool
var _prontos := [] # [bloco, Node3D] montados nas threads, esperando entrar na cena
var _trava := Mutex.new()
var _espera := 0.0
var _ruido := FastNoiseLite.new()
var _raio := RAIO
var _raio_casas := 750.0
var _mato := 1.0 # Opções > Árvores e mato
var _alcance_vias := 900.0 # alcance das malhas de vias (menor no preset baixo)
var _alcance_rua_props := 430.0 # alcance do mobiliário urbano (postes, fios, faixas)
var _alcance_letreiros := 105.0 # alcance dos nomes das lojas (Label3D)
var _if_poly := PackedVector2Array() # contorno do campus do IF
var anexo := {} # a estrada: pasta, origem e metros por pixel das imagens dela (minimapa, mapa grande)
var _pedacos := {} # Vector2i(pedaço) -> [relevo, flags, vegetação] de T x T células fora da grade principal (a estrada)

var mat_terreno: ShaderMaterial
var mat_asfalto: StandardMaterial3D
var mat_terra: StandardMaterial3D
var mat_pedra: StandardMaterial3D
var mat_concreto: StandardMaterial3D
var mat_tinta: StandardMaterial3D # faixas, zebras, toldos, placas (só cor)
var mat_parede: ShaderMaterial
var mat_telha: StandardMaterial3D
var mat_fibro: StandardMaterial3D # telha de fibrocimento
var mat_zinco: StandardMaterial3D # galpões e ginásio
var mat_calcada: StandardMaterial3D
var mat_telhado: StandardMaterial3D # peças só de cor (lajes, toldos, placas, estruturas dos lugares modelados)
var mat_agua: ShaderMaterial


func _ready() -> void:
	var opcoes := preload("res://scripts/opcoes.gd")
	var distancia := opcoes.valor("distancia") # perto/média: monta menos em volta (a neblina fecha antes em scripts/jogo.gd)
	_raio = {perto = 300.0, media = 650.0, longe = RAIO}[distancia]
	_raio_casas = {perto = 250.0, media = 480.0, longe = 750.0}[distancia]
	var _graf := opcoes.graficos()
	_mato = 0.2 if _graf < 1 else (0.4 if opcoes.valor("vegetacao") == "pouca" else 1.0)
	_alcance_vias = 600.0 if _graf < 1 else 900.0
	_alcance_rua_props = 300.0 if _graf < 1 else 430.0
	_alcance_letreiros = 80.0 if _graf < 1 else 105.0
	_ruido.frequency = 0.04
	if regiao == "" or get_node("/root/Rede").ativo: # multijogador: todo mundo na cidade da sala
		regiao = get_node("/root/Rede").cidade if get_node("/root/Rede").ativo else regiao_salva()
	PASTA = "res://dados/%s/" % regiao
	_materiais()
	_carregar()
	if regiao == "januaria":
		add_child(Marcos.montar(self))
	else:
		add_child(Lugares.montar(self))
		if regiao == "bonito":
			add_child(preload("res://scripts/edificios_bonito.gd").montar(self))
	if Casa.tem(regiao): # a casa do jogador nessa cidade (ele nasce nela)
		casa = Casa.new()
		add_child(casa)
		casa.montar(self)


static var POSICAO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor · scripts/jogo.gd grava lá onde o jogador parou (e em qual cidade)
	get: return preload("res://scripts/perfil.gd").pasta + "posicao.cfg"
const Lugares := preload("res://scripts/lugares.gd")
const Casa := preload("res://scripts/casa.gd")
var casa: Node3D # scripts/casa.gd (o térreo dela vale pra moto: altura e fixo)


static func regiao_salva() -> String:
	var cfg := ConfigFile.new()
	cfg.load(POSICAO)
	var r: String = cfg.get_value("moto", "regiao", "januaria")
	return r if DirAccess.dir_exists_absolute("res://dados/" + r) else "januaria"


# ---------- dados ----------

func _carregar() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PASTA + "meta.json"))
	origem = Vector2(meta.origem[0], meta.origem[1])
	passo = meta.passo
	nx = int(meta.nx)
	nz = int(meta.nz)
	nivel_agua = meta.nivel_agua
	marcos = meta.marcos
	for q in marcos.get("if_contorno", []):
		_if_poly.append(Vector2(q[0], q[1]))
	relevo = FileAccess.get_file_as_bytes(PASTA + "relevo.bin").to_float32_array()
	flags = FileAccess.get_file_as_bytes(PASTA + "flags.bin")
	vegetacao = FileAccess.get_file_as_bytes(PASTA + "vegetacao.bin")
	vias = FileAccess.get_file_as_bytes(PASTA + "vias.bin").to_float32_array()
	casas = FileAccess.get_file_as_bytes(PASTA + "casas.bin").to_float32_array()
	Casa.preparar(self) # o lote da casa do jogador fica plano
	muros = FileAccess.get_file_as_bytes(PASTA + "muros.bin").to_float32_array()
	canteiros = FileAccess.get_file_as_bytes(PASTA + "canteiros.bin").to_float32_array()
	mao = FileAccess.get_file_as_bytes(PASTA + "mao.bin")
	if mao.size() != vias.size() / CV:
		mao.resize(vias.size() / CV) # sem o arquivo: tudo mão dupla
		mao.fill(0)
	for e in JSON.parse_string(FileAccess.get_file_as_string(PASTA + "estabelecimentos.json")):
		_estabelecimentos.get_or_add(int(e[2]), []).append(e)
		lojas.append([Vector2(casas[int(e[2]) * CC], casas[int(e[2]) * CC + 1]), e[0], e[1]])
	var q := FileAccess.get_file_as_bytes(PASTA + "quebra_molas.bin").to_float32_array()
	for k in q.size() / 2:
		_quebras.get_or_add(int(q[k * 2]), []).append(q[k * 2 + 1])
	var p := FileAccess.get_file_as_bytes(PASTA + "predios.bin").to_float32_array()
	var i := 0
	while i < p.size():
		var quantos := int(p[i])
		var contorno := PackedVector2Array()
		for k in quantos:
			contorno.append(Vector2(p[i + 3 + k * 2], p[i + 4 + k * 2]))
		predios.append([contorno, p[i + 1], p[i + 2]])
		i += 3 + quantos * 2
	assert(relevo.size() == nx * nz and flags.size() == nx * nz, "dados do mapa incompletos")
	if FileAccess.file_exists(PASTA + "estrada/tiles.bin"):
		_carregar_anexo(PASTA + "estrada/")

	for k in vias.size() / CV:
		var o := k * CV
		var m := vias[o + 6] + CALCADA + 0.3 # a calçada também é procurada por aqui
		var a := _celula(minf(vias[o], vias[o + 3]) - m, minf(vias[o + 1], vias[o + 4]) - m)
		var b := _celula(maxf(vias[o], vias[o + 3]) + m, maxf(vias[o + 1], vias[o + 4]) + m)
		for cz in range(a.y, b.y + 1):
			for cx in range(a.x, b.x + 1):
				_grade_vias.get_or_add(Vector2i(cx, cz), []).append(k)
		_bloco_vias.get_or_add(bloco_de((vias[o] + vias[o + 3]) * 0.5, (vias[o + 1] + vias[o + 4]) * 0.5), []).append(k)
	_montar_grafo()
	for k in casas.size() / CC:
		var o := k * CC
		_bloco_casas.get_or_add(bloco_de(casas[o], casas[o + 1]), []).append(k)
		if int(casas[o + 7]) == 6: # posto: dá pra passar por baixo; bate só nos pilares e bombas
			for pilar: Vector2 in _pilares_posto(k):
				parede(pilar.x, pilar.y, casas[o + 2], 1.6, 0.6)
		else:
			parede(casas[o], casas[o + 1], casas[o + 2], casas[o + 3] * 0.5, casas[o + 4] * 0.5)
	for k in muros.size() / CM:
		var o := k * CM
		var dir := Vector2(muros[o + 2] - muros[o], muros[o + 3] - muros[o + 1])
		_bloco_muros.get_or_add(bloco_de((muros[o] + muros[o + 2]) * 0.5, (muros[o + 1] + muros[o + 3]) * 0.5), []).append(k)
		parede((muros[o] + muros[o + 2]) * 0.5, (muros[o + 1] + muros[o + 3]) * 0.5, atan2(-dir.y, dir.x), dir.length() * 0.5, 0.15)
	for k in canteiros.size() / CN:
		_bloco_canteiros.get_or_add(bloco_de(canteiros[k * CN], canteiros[k * CN + 1]), []).append(k)
	for k in predios.size():
		var c := _centro(predios[k][0])
		_bloco_predios.get_or_add(bloco_de(c.x, c.y), []).append(k)
		var caixa := _caixa_minima(predios[k][0])
		parede(caixa[0].x, caixa[0].y, caixa[1], caixa[2].x, caixa[2].y)


## A estrada pro Bonito (dados/januaria/estrada): pedaços de grade e listas emendadas no fim das de Januária.
func _carregar_anexo(pasta: String) -> void:
	var t := FileAccess.get_file_as_bytes(pasta + "tiles.bin")
	var n := t.decode_s32(4)
	var tam := T * T
	var o := 8
	for k in n:
		var chave := Vector2i(t.decode_s32(o), t.decode_s32(o + 4))
		o += 8
		_pedacos[chave] = [t.slice(o, o + tam * 4).to_float32_array(), t.slice(o + tam * 4, o + tam * 5), t.slice(o + tam * 5, o + tam * 6)]
		o += tam * 6
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pasta + "meta.json"))
	marcos.merge(meta.marcos)
	anexo = {pasta = pasta, origem = Vector2(meta.origem_imagem[0], meta.origem_imagem[1]), mpx = meta.mpx, ruas = meta.ruas}
	var vias0 := vias.size() / CV
	var casas0 := casas.size() / CC
	vias.append_array(FileAccess.get_file_as_bytes(pasta + "vias.bin").to_float32_array())
	mao.append_array(FileAccess.get_file_as_bytes(pasta + "mao.bin"))
	casas.append_array(FileAccess.get_file_as_bytes(pasta + "casas.bin").to_float32_array())
	muros.append_array(FileAccess.get_file_as_bytes(pasta + "muros.bin").to_float32_array())
	canteiros.append_array(FileAccess.get_file_as_bytes(pasta + "canteiros.bin").to_float32_array())
	var q := FileAccess.get_file_as_bytes(pasta + "quebra_molas.bin").to_float32_array()
	for k in q.size() / 2:
		_quebras.get_or_add(vias0 + int(q[k * 2]), []).append(q[k * 2 + 1])
	for e in JSON.parse_string(FileAccess.get_file_as_string(pasta + "estabelecimentos.json")):
		e[2] = casas0 + int(e[2])
		_estabelecimentos.get_or_add(int(e[2]), []).append(e)
		lojas.append([Vector2(casas[int(e[2]) * CC], casas[int(e[2]) * CC + 1]), e[0], e[1]])
	var p := FileAccess.get_file_as_bytes(pasta + "predios.bin").to_float32_array()
	var i := 0
	while i < p.size():
		var contorno := PackedVector2Array()
		for k in int(p[i]):
			contorno.append(Vector2(p[i + 3 + k * 2], p[i + 4 + k * 2]))
		predios.append([contorno, p[i + 1], p[i + 2]])
		i += 3 + int(p[i]) * 2


## Grade (relevo, flags, vegetação) por célula: a principal, senão o pedaço do anexo; sem pedaço, o vizinho (a
## última fileira de vértices de um bloco cai no pedaço do lado, que pode não existir).
func _ped(i: int, j: int) -> Array:
	for d: Vector2i in [Vector2i.ZERO, Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		var p: Array = _pedacos.get(Vector2i((i + d.x) >> 6, (j + d.y) >> 6), [])
		if not p.is_empty():
			return [p, ((j + d.y) & 63) * T + ((i + d.x) & 63)]
	return []


func _dentro(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i < nx and j < nz


func _h(i: int, j: int) -> float:
	if _dentro(i, j):
		return relevo[j * nx + i]
	var p := _ped(i, j)
	if p.is_empty():
		return relevo[clampi(j, 0, nz - 1) * nx + clampi(i, 0, nx - 1)]
	return p[0][0][p[1]]


func _fl(i: int, j: int) -> int:
	if _dentro(i, j):
		return flags[j * nx + i]
	var p: Array = _pedacos.get(Vector2i(i >> 6, j >> 6), []) # sem pedaço: fora (nada de vizinho aqui)
	return FLAG_FORA if p.is_empty() else p[1][(j & 63) * T + (i & 63)]


func _vg(i: int, j: int) -> int:
	if _dentro(i, j):
		return vegetacao[j * nx + i]
	var p := _ped(i, j)
	return 30 if p.is_empty() else p[0][2][p[1]]


## Grafo das vias pro GPS: as pontas dos trechos que coincidem (mesmo nó do OSM) viram o mesmo ponto.
## Estrada de terra custa mais: a rota prefere asfalto.
func _montar_grafo() -> void:
	var ids := {}
	for k in vias.size() / CV:
		var o := k * CV
		var tipo := int(vias[o + 7])
		var custo := 1.6 if tipo in [Via.RUA_TERRA, Via.ESTRADA_TERRA] else 1.0
		var pontas := []
		for p in [Vector2(vias[o], vias[o + 1]), Vector2(vias[o + 3], vias[o + 4])]:
			var chave := Vector2i(roundi(p.x * 2.0), roundi(p.y * 2.0))
			if not ids.has(chave):
				ids[chave] = ids.size()
				_grafo.add_point(ids[chave], p, custo)
			pontas.append(ids[chave])
		if pontas[0] != pontas[1]:
			_grafo.connect_points(pontas[0], pontas[1])
			arestas[Vector2i(pontas[0], pontas[1])] = k
	_ligar_ilhas()


## Bairros que no OSM não encostam no resto (falta um pedaço de rua, ~55 m no leste de Januária) ficavam sem rota:
## o GPS marcava o destino e não desenhava nada. Liga cada ilha ao grafo principal pelo par de pontos mais perto,
## até 150 m (sem entrar em arestas: o trânsito não usa a ligação; do outro lado do rio continua sem rota).
func _ligar_ilhas() -> void:
	var comp := {}
	var grupos: Array = []
	for id in _grafo.get_point_ids():
		if comp.has(id):
			continue
		var grupo := [id]
		comp[id] = grupos.size()
		var i := 0
		while i < grupo.size():
			for n in _grafo.get_point_connections(grupo[i]):
				if not comp.has(n):
					comp[n] = grupos.size()
					grupo.append(n)
			i += 1
		grupos.append(grupo)
	if grupos.size() < 2:
		return
	var principal: Array = grupos.reduce(func(a: Array, b: Array) -> Array: return a if a.size() >= b.size() else b)
	var grade := {} # células de 50 m -> pontos do grafo principal
	for id in principal:
		var q := _grafo.get_point_position(id)
		grade.get_or_add(Vector2i(floori(q.x / 50.0), floori(q.y / 50.0)), []).append(id)
	for grupo: Array in grupos:
		if grupo == principal:
			continue
		var melhor := [150.0 * 150.0, -1, -1]
		for id in grupo:
			var q := _grafo.get_point_position(id)
			var c := Vector2i(floori(q.x / 50.0), floori(q.y / 50.0))
			for dz in range(-3, 4):
				for dx in range(-3, 4):
					for n in grade.get(c + Vector2i(dx, dz), []):
						var d := q.distance_squared_to(_grafo.get_point_position(n))
						if d < melhor[0]:
							melhor = [d, id, n]
		if melhor[1] >= 0:
			_grafo.connect_points(melhor[1], melhor[2])


## Traça a rota da moto até `para` (x, z do mundo) pelas vias. Devolve false se não achou.
func tracar_rota(de: Vector3, para: Vector2, nome := "") -> bool:
	var a := _grafo.get_closest_point(Vector2(de.x, de.z))
	var b := _grafo.get_closest_point(para)
	var pts := _grafo.get_point_path(a, b)
	if pts.is_empty():
		return false
	destino = para
	nome_destino = nome
	caminho = pts
	return true


func limpar_rota() -> void:
	destino = Vector2.INF
	nome_destino = ""
	caminho = PackedVector2Array()


## Distância (m) da moto até o destino seguindo a rota; e refaz a rota se a moto saiu dela.
func gps(pos: Vector3) -> float:
	if destino == Vector2.INF or caminho.size() < 2:
		return -1.0
	var p := Vector2(pos.x, pos.z)
	var perto := 0
	var melhor := INF
	for i in caminho.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, caminho[i], caminho[i + 1])
		var d := q.distance_squared_to(p)
		if d < melhor:
			melhor = d
			perto = i
	if melhor > 40.0 * 40.0: # saiu da rota (ou está no mato): recalcula a partir da via mais perto
		tracar_rota(pos, destino, nome_destino)
		var total := p.distance_to(caminho[0]) if not caminho.is_empty() else 0.0
		for i in caminho.size() - 1:
			total += caminho[i].distance_to(caminho[i + 1])
		return total
	var resto := p.distance_to(caminho[perto + 1])
	for i in range(perto + 1, caminho.size() - 1):
		resto += caminho[i].distance_to(caminho[i + 1])
	if caminho.size() - perto > 2:
		caminho = caminho.slice(perto) # o que já passou some da linha
	return resto


## Registra uma caixa onde a moto bate (casas, prédios e os lugares de scripts/marcos.gd).
func parede(x: float, z: float, giro: float, meia_x: float, meia_z: float) -> void:
	var k := _paredes.size() / 5
	_paredes.append_array([x, z, giro, meia_x, meia_z])
	var r := Vector2(meia_x, meia_z).length()
	var a := _celula(x - r, z - r)
	var b := _celula(x + r, z + r)
	for cz in range(a.y, b.y + 1):
		for cx in range(a.x, b.x + 1):
			_grade_paredes.get_or_add(Vector2i(cx, cz), []).append(k)


## Tira as caixas de batida com o centro dentro do retângulo (centro, giro, meias medidas): onde um lugar feito à mão
## (scripts/campus_if.gd) substitui o contorno do satélite, como o ginásio, que tem portão pra entrar.
func liberar(x: float, z: float, giro: float, meia_x: float, meia_z: float) -> void:
	var r := Vector2(meia_x, meia_z).length()
	var a := _celula(x - r, z - r)
	var b := _celula(x + r, z + r)
	for cz in range(a.y, b.y + 1):
		for cx in range(a.x, b.x + 1):
			for k in _grade_paredes.get(Vector2i(cx, cz), []):
				var o: int = k * 5
				var local := Vector2(_paredes[o] - x, _paredes[o + 1] - z).rotated(giro)
				if absf(local.x) < meia_x and absf(local.y) < meia_z:
					_paredes[o + 3] = 0.0
					_paredes[o + 4] = 0.0


func _celula(x: float, z: float) -> Vector2i:
	return Vector2i(floori((x - origem.x) / CELULA), floori((z - origem.y) / CELULA))


func bloco_de(x: float, z: float) -> Vector2i:
	return Vector2i(floori((x - origem.x) / BLOCO), floori((z - origem.y) / BLOCO))


func _centro(pts: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / pts.size()


## Retângulo de menor área em volta do contorno: [centro, giro, meias medidas].
func _caixa_minima(pts: PackedVector2Array) -> Array:
	var melhor := []
	var area := INF
	for i in pts.size():
		var d := (pts[(i + 1) % pts.size()] - pts[i]).normalized()
		if d == Vector2.ZERO:
			continue
		var e := Vector2(-d.y, d.x)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in pts:
			var q := Vector2(p.dot(d), p.dot(e))
			lo = lo.min(q)
			hi = hi.max(q)
		var s := hi - lo
		if s.x * s.y < area:
			area = s.x * s.y
			var meio := (lo + hi) * 0.5
			# giro em y que leva o x local pra direção d (x leste, z sul)
			melhor = [d * meio.x + e * meio.y, atan2(-d.y, d.x), s * 0.5, area]
	return melhor


# ---------- perguntas da moto ----------

## Altura do terreno (sem as vias): o mesmo plano do triângulo desenhado em _terreno (cada quadrado de 10 m é
## cortado na diagonal (i,j)-(i+1,j+1)). Interpolar bilinear dava até ~1 m de diferença em ladeira torta (como a
## descida da rodoviária): o chão aparecia por cima das coisas ou elas flutuavam.
func chao(x: float, z: float) -> float:
	var gx := (x - origem.x) / passo
	var gz := (z - origem.y) / passo
	if _pedacos.is_empty() or (gx >= 0.0 and gz >= 0.0 and gx < nx - 1.001 and gz < nz - 1.001):
		gx = clampf(gx, 0.0, nx - 1.001)
		gz = clampf(gz, 0.0, nz - 1.001)
	else:
		var a := floori(gx)
		var c := floori(gz)
		var du := gx - a
		var dw := gz - c
		if du >= dw:
			return _h(a, c) + du * (_h(a + 1, c) - _h(a, c)) + dw * (_h(a + 1, c + 1) - _h(a + 1, c))
		return _h(a, c) + dw * (_h(a, c + 1) - _h(a, c)) + du * (_h(a + 1, c + 1) - _h(a, c + 1))
	var i := int(gx)
	var j := int(gz)
	var u := gx - i
	var w := gz - j
	var o := j * nx + i
	if u >= w:
		return relevo[o] + u * (relevo[o + 1] - relevo[o]) + w * (relevo[o + nx + 1] - relevo[o + 1])
	return relevo[o] + w * (relevo[o + nx] - relevo[o]) + u * (relevo[o + nx + 1] - relevo[o + nx])


## Trecho de via debaixo do ponto, ou -1 (também chamado pelas threads dos blocos: não guarda nada).
## Tem que dar o mesmo chão que aparece na tela:
## - trechos seguidos da mesma rua (numa curva as "cápsulas" dos dois se sobrepõem, mas o desenho emenda pela
##   diagonal): vale o trecho em cuja faixa o ponto está, e entre dois, o de eixo mais perto. Na ladeira, escolher
##   o outro dava até ~80 cm de diferença: a moto tremia pulando de um pro outro e entrava no chão;
## - vias diferentes que se sobrepõem (cruzamento, pista colada noutra): vale a de cima, que é a que se vê.
func via_em(x: float, z: float) -> int:
	var melhor := -1
	var h_melhor := -INF
	var d_melhor := INF
	var dentro_melhor := false
	var p := Vector2(x, z)
	for k in _grade_vias.get(_celula(x, z), []):
		var o: int = k * CV
		var a := Vector2(vias[o], vias[o + 1])
		var b := Vector2(vias[o + 3], vias[o + 4])
		var ab := b - a
		var t_reto := (p - a).dot(ab) / maxf(ab.length_squared(), 0.0001)
		var t := clampf(t_reto, 0.0, 1.0)
		var m := vias[o + 6]
		var d := (a + ab * t).distance_squared_to(p)
		if d > m * m:
			continue
		var dentro := t_reto >= 0.0 and t_reto <= 1.0
		var h: float = lerpf(vias[o + 2], vias[o + 5], t) + ACIMA[int(vias[o + 7])]
		var trocar := melhor < 0
		if not trocar:
			var q := melhor * CV
			var seguidos := a.is_equal_approx(Vector2(vias[q + 3], vias[q + 4])) or b.is_equal_approx(Vector2(vias[q], vias[q + 1])) \
					or a.is_equal_approx(Vector2(vias[q], vias[q + 1])) or b.is_equal_approx(Vector2(vias[q + 3], vias[q + 4]))
			if seguidos:
				trocar = (dentro and not dentro_melhor) or (dentro == dentro_melhor and d < d_melhor)
			else:
				trocar = h > h_melhor + 0.02 or (absf(h - h_melhor) <= 0.02 and PRIORIDADE[int(vias[o + 7])] > PRIORIDADE[int(vias[q + 7])])
		if trocar:
			melhor = k
			h_melhor = h
			d_melhor = d
			dentro_melhor = dentro
	return melhor


## Altura do chão onde a moto está: em cima da via (inclusive a ponte), da calçada, ou do terreno.
func altura(x: float, z: float) -> float:
	if casa and casa.dentro(x, z):
		return casa.piso
	var k := via_em(x, z)
	if k < 0:
		return maxf(chao(x, z), calcada_em(x, z))
	var o := k * CV
	var a := Vector2(vias[o], vias[o + 1])
	var ab := Vector2(vias[o + 3], vias[o + 4]) - a
	var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return lerpf(vias[o + 2], vias[o + 5], t) + ACIMA[int(vias[o + 7])] + _lombada(k, t, ab.length(), (a + ab * t).distance_to(Vector2(x, z)))


## Topo da calçada desenhada em _vias nesse ponto (fora da rua), ou -INF. Antes ela era só desenho: a moto
## afundava nela ou andava no ar onde o terreno desce do lado da rua.
func calcada_em(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var topo := -INF
	for k in _grade_vias.get(_celula(x, z), []):
		var o: int = k * CV
		if not int(vias[o + 7]) in [Via.AVENIDA, Via.RUA, Via.RUA_PEDRA]:
			continue
		var a := Vector2(vias[o], vias[o + 1])
		var ab := Vector2(vias[o + 3], vias[o + 4]) - a
		var t := (p - a).dot(ab) / maxf(ab.length_squared(), 0.0001)
		if t < 0.0 or t > 1.0:
			continue
		var lado := (p - a - ab * t)
		var d := lado.length() - vias[o + 6]
		if d < 0.0 or d > CALCADA or not _flag(a.x, a.y) & FLAG_URBANO:
			continue
		var fora := a + ab * t + lado.normalized() * (vias[o + 6] + CALCADA - 0.1)
		if via_em(fora.x, fora.y) >= 0:
			continue # ali o desenho corta a calçada (rua chegando do lado)
		topo = maxf(topo, lerpf(vias[o + 2], vias[o + 5], t) + ACIMA[int(vias[o + 7])] + MEIO_FIO)
	return topo


const QUEBRA_ALTO := 0.17 # quebra-molas: 17 cm de altura e 3,4 m de comprido (lombada alta de rua)
const QUEBRA_MEIO := 1.7
const QUEBRA_FOLGA := 0.55 # vão entre o quebra-molas e o meio-fio, dos dois lados (dá pra moto passar pelo canto)


func _lombada(k: int, t: float, comp: float, lateral: float) -> float:
	if lateral > vias[k * CV + 6] - QUEBRA_FOLGA:
		return 0.0
	for tq: float in _quebras.get(k, []):
		var d := absf(t - tq) * comp
		if d < QUEBRA_MEIO:
			return QUEBRA_ALTO * pow(cos(d / QUEBRA_MEIO * PI * 0.5), 2.0)
	return 0.0


## Altura do quebra-molas nesse ponto (0 fora de um): scripts/moto.gd usa pra saber quando passou por cima.
func lombada_em(x: float, z: float) -> float:
	var k := via_em(x, z)
	if k < 0 or not _quebras.has(k):
		return 0.0
	var o := k * CV
	var a := Vector2(vias[o], vias[o + 1])
	var ab := Vector2(vias[o + 3], vias[o + 4]) - a
	var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return _lombada(k, t, ab.length(), (a + ab * t).distance_to(Vector2(x, z)))


## Fora do asfalto (terra, mato ou rua de chão) a moto anda menos.
func na_terra(x: float, z: float) -> bool:
	var k := via_em(x, z)
	return k < 0 or int(vias[k * CV + 7]) in [Via.RUA_TERRA, Via.ESTRADA_TERRA]


func _classe(x: float, z: float) -> int:
	return _vg(roundi((x - origem.x) / passo), roundi((z - origem.y) / passo))


func _flag(x: float, z: float) -> int:
	return _fl(roundi((x - origem.x) / passo), roundi((z - origem.y) / passo))


## Tem parede de casa, prédio ou muro nesse ponto? (o trânsito usa pra saber se uma casa tapa a vista)
func parede_em(x: float, z: float) -> bool:
	for k in _grade_paredes.get(_celula(x, z), []):
		var o: int = k * 5
		var local := Vector2(x - _paredes[o], z - _paredes[o + 1]).rotated(_paredes[o + 2])
		if absf(local.x) < _paredes[o + 3] and absf(local.y) < _paredes[o + 4]:
			return true
	return false


## Bateu em parede, tronco, ou caiu no rio?
func bateu(x: float, z: float) -> bool:
	return fixo(x, z) or (transito != null and transito.bateu(x, z))


## O mesmo sem contar os veículos (só o que não sai do lugar).
func fixo(x: float, z: float) -> bool:
	if casa and casa.dentro(x, z):
		return casa.bateu(x, z, casa.piso)
	var c := _celula(x, z)
	if parede_em(x, z):
		return true
	for t in _troncos.get(c, []):
		if Vector2(x - t.x, z - t.y).length() < t.z + 0.4:
			return true
	var f := _flag(x, z)
	return f & FLAG_FORA != 0 or f & FLAG_AGUA != 0 and chao(x, z) < nivel_agua - 0.8 and via_em(x, z) < 0


## Onde a moto recomeça depois de cair: na via asfaltada mais perto, no sentido em que ia.
func voltar_pra_pista(pos: Vector3, frente: Vector3) -> Transform3D:
	var c := _celula(pos.x, pos.z)
	var melhor := -1
	var dist := INF
	for raio in [2, 6, 14, 40]:
		for dz in range(-raio, raio + 1):
			for dx in range(-raio, raio + 1):
				for k in _grade_vias.get(c + Vector2i(dx, dz), []):
					var o: int = k * CV
					if int(vias[o + 7]) in [Via.RUA_TERRA, Via.ESTRADA_TERRA]:
						continue
					var d := Vector2(pos.x, pos.z).distance_squared_to(Vector2(vias[o], vias[o + 1]))
					if d < dist:
						dist = d
						melhor = k
		if melhor >= 0:
			break
	if melhor < 0:
		return inicio()
	var o := melhor * CV
	var a := Vector3(vias[o], vias[o + 2], vias[o + 1])
	var b := Vector3(vias[o + 3], vias[o + 5], vias[o + 4])
	var dir := (b - a).normalized()
	if dir.dot(frente) < 0.0:
		dir = -dir
	var rumo := atan2(-dir.x, -dir.z)
	var lado := Vector3(-dir.z, 0, dir.x) * vias[o + 6] * 0.4 # mão direita
	var p := (a + b) * 0.5 + lado
	return Transform3D(Basis(Vector3.UP, rumo), Vector3(p.x, altura(p.x, p.z), p.z))


## Onde a partida começa: chegando em Januária, saindo da rotatória do trevo da rodovia pra avenida que desce até a
## rodoviária, virado pra ela.
const TREVO := Vector2(-1702.0, -2193.0) # meio da rotatória
const SAIDA_TREVO := Vector2(-1694.0, -2158.0) # na pista da avenida, logo depois da rotatória


func inicio() -> Transform3D:
	var i: Array = marcos.inicio
	if regiao != "januaria": # Bonito e Maria da Cruz: na estrada, logo depois do portal, indo pra cidade
		veio_de = ""
		return Transform3D(Basis(Vector3.UP, i[3]), Vector3(i[0], altura(i[0], i[1]), i[1]))
	if marcos.has("portal_" + veio_de): # voltando de outra cidade: antes do portal dela, virado pra Januária
		var p: Array = marcos["portal_" + veio_de]
		veio_de = ""
		var r: float = p[3] + PI
		var q := Vector2(p[0], p[1]) + Vector2(-sin(r), -cos(r)) * 30.0
		return voltar_pra_pista(Vector3(q.x, 0.0, q.y), Vector3(-sin(r), 0.0, -cos(r)))
	var melhor := INF
	for k in _grade_vias.get(_celula(SAIDA_TREVO.x, SAIDA_TREVO.y), []):
		var o: int = k * CV
		if int(vias[o + 7]) != Via.AVENIDA:
			continue
		var a := Vector2(vias[o], vias[o + 1])
		var b := Vector2(vias[o + 3], vias[o + 4])
		var q := Geometry2D.get_closest_point_to_segment(SAIDA_TREVO, a, b)
		if q.distance_squared_to(SAIDA_TREVO) < melhor:
			melhor = q.distance_squared_to(SAIDA_TREVO)
			var d := (b - a).normalized()
			if d.dot(q - TREVO) < 0.0:
				d = -d # pra fora da rotatória
			i = [q.x, q.y, 0.0, atan2(-d.x, -d.y)]
	return Transform3D(Basis(Vector3.UP, i[3]), Vector3(i[0], altura(i[0], i[1]), i[1]))


func limitar(p: Vector3) -> Vector3:
	if not _ped(roundi((p.x - origem.x) / passo), roundi((p.z - origem.y) / passo)).is_empty():
		return p # na estrada do anexo (a parede invisível de lá é FLAG_FORA)
	p.x = clampf(p.x, origem.x + 60.0, origem.x + (nx - 1) * passo - 60.0)
	p.z = clampf(p.z, origem.y + 60.0, origem.y + (nz - 1) * passo - 60.0)
	return p


# ---------- blocos em volta da moto ----------

## Monta já (sem thread) os blocos perto de `pos`: usado ao abrir o jogo, atrás da tela de carregamento.
func montar_em_volta(pos: Vector3, raio := 500.0) -> void:
	for b in _blocos_perto(pos, raio):
		_instalar(b, _montar_bloco(b))


func _blocos_perto(pos: Vector3, raio: float) -> Array:
	var centro := bloco_de(pos.x, pos.z)
	var r := ceili(raio / BLOCO) + 1
	var lista := []
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var b := centro + Vector2i(dx, dz)
			if (b.x < 0 or b.y < 0 or b.x * BLOCO > (nx - 1) * passo or b.y * BLOCO > (nz - 1) * passo) \
					and not _pedacos.has(Vector2i(b.x >> 1, b.y >> 1)): # bloco = meio pedaço do anexo
				continue
			var d := _dist_bloco(b, pos)
			if d < raio:
				lista.append([d, b])
	lista.sort()
	return lista.map(func(item): return item[1])


func _dist_bloco(b: Vector2i, pos: Vector3) -> float:
	var x0 := origem.x + b.x * BLOCO
	var z0 := origem.y + b.y * BLOCO
	var dx := maxf(maxf(x0 - pos.x, pos.x - x0 - BLOCO), 0.0)
	var dz := maxf(maxf(z0 - pos.z, pos.z - z0 - BLOCO), 0.0)
	return Vector2(dx, dz).length()


func _process(delta: float) -> void:
	_trava.lock()
	var prontos := _prontos.duplicate()
	_prontos.clear()
	_trava.unlock()
	for par in prontos:
		WorkerThreadPool.wait_for_task_completion(_tarefas[par[0]])
		_tarefas.erase(par[0])
		_instalar(par[0], par[1])
	_espera -= delta
	if alvo == null or _espera > 0.0:
		return
	_espera = 0.25
	var pos := alvo.global_position
	for b in _blocos_perto(pos, _raio):
		if _tarefas.size() >= 2:
			break
		if not _montados.has(b) and not _tarefas.has(b):
			_tarefas[b] = WorkerThreadPool.add_task(_montar_em_thread.bind(b), false, "bloco do mapa")
	for b in _montados.keys():
		if _dist_bloco(b, pos) > _raio + 250.0:
			_desmontar(b)


func _montar_em_thread(b: Vector2i) -> void:
	var no := _montar_bloco(b)
	_trava.lock()
	_prontos.append([b, no])
	_trava.unlock()


func _instalar(b: Vector2i, no: Node3D) -> void:
	if _montados.has(b):
		no.free()
		return
	_letreiros(no) # texto das placas: Label3D só na thread principal
	add_child(no)
	_montados[b] = no
	for t in no.get_meta("troncos", []):
		_troncos.get_or_add(_celula(t.x, t.y), []).append(t)


func _desmontar(b: Vector2i) -> void:
	var no: Node3D = _montados[b]
	_montados.erase(b)
	for t in no.get_meta("troncos", []):
		var lista: Array = _troncos.get(_celula(t.x, t.y), [])
		lista.erase(t)
	no.queue_free()


func _exit_tree() -> void:
	for id in _tarefas.values():
		WorkerThreadPool.wait_for_task_completion(id)
	for par in _prontos:
		par[1].free()
	_prontos.clear()


## Monta um bloco inteiro (roda em thread: não mexe na cena, só cria nós soltos).
func _montar_bloco(b: Vector2i) -> Node3D:
	var no := Node3D.new()
	no.name = "Bloco_%d_%d" % [b.x, b.y]
	_terreno(b, no)
	_vias(b, no)
	_casas(b, no)
	no.set_meta("troncos", _plantas(b, no) + _canteiros(b, no))
	return no


func _malha(no: Node3D, nome: String, mesh: ArrayMesh, alcance: float, sombra := true) -> void:
	if mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = nome
	mi.mesh = mesh
	mi.visibility_range_end = alcance
	if not sombra:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	no.add_child(mi)


# ---------- terreno e água ----------

func _terreno(b: Vector2i, no: Node3D) -> void:
	var q := int(BLOCO / passo)
	var n := q + 1
	var i0 := b.x * q
	var j0 := b.y * q
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var cor := PackedColorArray()
	var uv := PackedVector2Array()
	var tg := PackedFloat32Array()
	var tem_agua := false
	for j in n:
		for i in n:
			var gi := i0 + i
			var gj := j0 + j
			if _pedacos.is_empty() or _dentro(gi, gj): # dentro da grade principal, a borda repete a última fileira
				gi = mini(gi, nx - 1)
				gj = mini(gj, nz - 1)
			var x := origem.x + gi * passo
			var z := origem.y + gj * passo
			var f := _fl(gi, gj)
			v.append(Vector3(x, _h(gi, gj), z))
			var hx := _h(gi + 1, gj) - _h(gi - 1, gj)
			var hz := _h(gi, gj + 1) - _h(gi, gj - 1)
			nrm.append(Vector3(-hx, 2.0 * passo, -hz).normalized())
			cor.append(_cor_chao(gi, gj, f))
			uv.append(Vector2(x, z) * 0.25)
			tg.append_array([1.0, 0.0, 0.0, -1.0])
			tem_agua = tem_agua or f & FLAG_AGUA != 0
	var idx := PackedInt32Array()
	for j in q:
		for i in q:
			var a := j * n + i
			idx.append_array([a, a + 1, a + n + 1, a, a + n + 1, a + n])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TANGENT] = tg
	arr[Mesh.ARRAY_COLOR] = cor
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, mat_terreno)
	_malha(no, "Terreno", mesh, 0.0, false) # o chão só recebe sombra
	if tem_agua:
		var agua := MeshInstance3D.new()
		agua.name = "Agua"
		var plano := PlaneMesh.new()
		plano.size = Vector2(BLOCO, BLOCO)
		agua.mesh = plano
		agua.material_override = mat_agua
		agua.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		agua.position = Vector3(origem.x + (b.x + 0.5) * BLOCO, nivel_agua - 0.3, origem.y + (b.y + 0.5) * BLOCO)
		no.add_child(agua)


## Tom da terra (rgb, multiplicado na textura de foto) e quanto de capim (alfa) em cada ponto da grade,
## pela classe do WorldCover: campo é capim seco, mata tem chão de folha mais escuro, chão nu é areia.
func _cor_chao(gi: int, gj: int, f: int) -> Color:
	var r := _ruido.get_noise_2d(gi, gj) * 0.5 + 0.5
	var s := float((gi * 73856093 ^ gj * 19349663) & 1023) / 1023.0 # variação de célula pra célula
	var classe: int = _vg(gi, gj)
	var c: Color
	var mato := 0.0
	if f & FLAG_AGUA:
		c = Color(0.42, 0.38, 0.3)
	elif f & FLAG_AREIA:
		c = Color(0.62, 0.6, 0.56).lerp(Color(0.58, 0.55, 0.5), s) # areia clara da beira do rio
	elif f & FLAG_AUTODROMO:
		c = Color(0.52, 0.48, 0.42)
		mato = 0.95
	elif f & FLAG_PARQUE:
		c = Color(0.5, 0.45, 0.38)
		mato = 0.85
	elif f & FLAG_URBANO: # quintais e terrenos: terra batida com um pouco de mato
		c = Color(0.56, 0.52, 0.47).lerp(Color(0.53, 0.49, 0.44), s)
		mato = 0.3 + 0.45 * r + (0.25 if classe in [10, 30] else 0.0) # manchas de grama e de terra
	else:
		match classe:
			10: # mata: chão de folha seca, escuro, com pouco capim
				c = Color(0.46, 0.4, 0.34)
				mato = 0.35 + 0.2 * r
			20: # arbustivo: terra com capim em manchas
				c = Color(0.56, 0.5, 0.42)
				mato = 0.5 + smoothstep(0.3, 0.7, r) * 0.4
			30, 40, 90: # campo, pasto, plantação, brejo
				c = Color(0.55, 0.5, 0.42)
				mato = 0.7 + 0.3 * r
			_: # chão nu
				c = Color(0.6, 0.55, 0.48)
				mato = 0.3 + 0.4 * r
	c = c.srgb_to_linear()
	c.a = mato
	return c


# ---------- vias, calçadas, faixas, zebras e ponte ----------

# Mobiliário urbano leve, tudo em duas malhas por bloco: postes de luz com faixas coloridas nas avenidas e
# postes de energia com fios. Dá densidade de rua sem modelo pesado nem luz dinâmica (só geografia e cor).
func _poste_luz(m: Malha, base: Vector3, para_rua: Vector3, dir: Vector3, tipo: int, semente: int) -> void:
	var aco := Color(0.33, 0.36, 0.39).srgb_to_linear()
	var escuro := Color(0.14, 0.15, 0.17).srgb_to_linear()
	var quente := Color(1.0, 0.9, 0.68).srgb_to_linear()
	var h := 6.2
	m.caixa(base + Vector3.UP * (0.15 + h * 0.5), Vector3(0.065, h * 0.5, 0.065), 0.0, aco)
	m.caixa(base + Vector3.UP * 0.3, Vector3(0.14, 0.3, 0.14), 0.0, escuro)
	var braco := atan2(para_rua.x, para_rua.z)
	m.caixa(base + Vector3.UP * (h + 0.02) + para_rua * 0.7, Vector3(0.04, 0.045, 0.73), braco, aco)
	var ponta := base + Vector3.UP * (h - 0.08) + para_rua * 1.36
	m.caixa(ponta + Vector3.UP * 0.1, Vector3(0.16, 0.06, 0.22), braco, escuro)
	m.caixa(ponta - Vector3.UP * 0.02, Vector3(0.12, 0.04, 0.17), braco, quente)
	if tipo == Via.AVENIDA or absi(semente * 7) % 3 == 0: # faixa de rua pendurada no poste
		var lateral := Vector3(dir.z, 0, -dir.x)
		var c := base + Vector3.UP * 4.0 + lateral * 0.4
		var cor: Color = CORES_TOLDO[absi(semente) % CORES_TOLDO.size()].srgb_to_linear()
		m.quad(c - lateral * 0.32 - Vector3.UP * 0.8, c + lateral * 0.32 - Vector3.UP * 0.8,
			c + lateral * 0.32 + Vector3.UP * 0.8, c - lateral * 0.32 + Vector3.UP * 0.8, dir, cor)
		m.caixa(c + Vector3.UP * 0.84, Vector3(0.35, 0.03, 0.03), atan2(lateral.x, lateral.z), escuro)
		m.caixa(c - Vector3.UP * 0.84, Vector3(0.35, 0.03, 0.03), atan2(lateral.x, lateral.z), escuro)


func _poste_energia(m: Malha, base: Vector3, lado: Vector3, semente: int) -> void:
	var madeira := Color(0.36, 0.29, 0.22).srgb_to_linear()
	var escuro := Color(0.19, 0.17, 0.16).srgb_to_linear()
	var h := 7.4
	m.caixa(base + Vector3.UP * (h * 0.5), Vector3(0.1, h * 0.5, 0.1), 0.0, madeira)
	var giro := atan2(lado.x, lado.z)
	m.caixa(base + Vector3.UP * (h - 0.75), Vector3(0.065, 0.065, 0.95), giro, escuro)
	for off: float in [-0.8, 0.0, 0.8]:
		m.caixa(base + Vector3.UP * (h - 0.56) + lado * off, Vector3(0.045, 0.1, 0.045), 0.0, Color(0.78, 0.8, 0.76).srgb_to_linear())
	if semente % 4 == 0: # transformador em alguns postes
		m.caixa(base + Vector3.UP * (h - 2.3) + lado * 0.24, Vector3(0.25, 0.36, 0.22), giro, Color(0.46, 0.5, 0.5).srgb_to_linear())


func _fio(m: Malha, a: Vector3, c: Vector3, queda: float, cor: Color) -> void:
	var antes := a
	for i in range(1, 6):
		var t := float(i) / 5.0
		var p := a.lerp(c, t) - Vector3.UP * (queda * 4.0 * t * (1.0 - t))
		var d := p - antes
		if d.length_squared() > 0.00001:
			var dn := d.normalized()
			var h := Vector3(dn.z, 0.0, -dn.x).normalized() * 0.022
			var v := dn.cross(h).normalized() * 0.022
			if v.y < 0.0:
				v = -v
			m.quad(antes - h, p - h, p + h, antes + h, v, cor)
			m.quad(antes - v, p - v, p + v, antes + v, h, cor)
		antes = p


func _mobiliario(m: Malha, k: int, a: Vector3, c: Vector3, ha: float, hb: float, lado: Vector3, meia: float, tipo: int) -> void:
	var comp := Vector2(c.x - a.x, c.z - a.z).length()
	if comp < 2.0:
		return
	var dir := Vector3(c.x - a.x, 0.0, c.z - a.z).normalized()
	# direção canônica: o mesmo sentido nos dois sentidos da via e em cada trecho, pra espaçar os postes sem emenda
	var canon := dir if (dir.x > 0.001 or (absf(dir.x) <= 0.001 and dir.z >= 0.0)) else -dir
	var perp := Vector3(canon.z, 0.0, -canon.x)
	var flat := Vector3(a.x, 0.0, a.z)
	var u0 := canon.dot(flat)
	var chave := absi(int(round(perp.dot(flat) * 2.0))) # identifica a rua (mesma linha nos dois lados)
	var base := func(u: float, s: float, off: float) -> Vector3:
		var p := flat + canon * (u - u0)
		var t := clampf((p - flat).dot(dir) / comp, 0.0, 1.0)
		return Vector3(p.x, lerpf(ha, hb, t) + 0.15, p.z) + perp * s * (meia + off)
	var livre := func(p: Vector3, s: float) -> bool: # a calçada existe inteira nesse ponto (fora de cruzamento)
		var beira := p + perp * s * (CALCADA - 0.65)
		return via_em(beira.x, beira.z) < 0
	var no_asfalto := func(p: Vector3, s: float) -> bool:
		var q := p - perp * s * (meia - 0.5)
		return via_em(q.x, q.z) >= 0
	# postes de luz: a cada ~34 m, alternando os lados; a fase vem da rua, então continua no trecho seguinte
	var passo := 34.0
	var fase := float((chave * 17 + 5) % int(passo))
	for i in range(ceili((u0 + 5.0 - fase) / passo), floori((u0 + comp - 5.0 - fase) / passo) + 1):
		var u := fase + i * passo
		var s := 1.0 if posmod(i, 2) == 0 else -1.0
		var b: Vector3 = base.call(u, s, 0.55)
		if livre.call(b, s):
			_poste_luz(m, b, -perp * s, canon, tipo, i + k)
	# postes de energia: a cada ~31 m, sempre no mesmo lado da rua, com três fios até o poste anterior
	var s_fixo := 1.0 if (chave * 7 + 3) % 2 == 0 else -1.0
	var passo_p := 31.0
	var fase_p := float((chave * 29 + 11) % int(passo_p))
	var cor_fio := Color(0.13, 0.14, 0.15).srgb_to_linear()
	for i in range(ceili((u0 + 4.0 - fase_p) / passo_p), floori((u0 + comp - 4.0 - fase_p) / passo_p) + 1):
		var u := fase_p + i * passo_p
		var b: Vector3 = base.call(u, s_fixo, 0.42)
		if not livre.call(b, s_fixo):
			continue
		_poste_energia(m, b, perp * s_fixo, i + k)
		var up := u - passo_p
		var pflat := flat + canon * (up - u0)
		var t := clampf((pflat - flat).dot(dir) / comp, 0.0, 1.0)
		var antes := Vector3(pflat.x, lerpf(ha, hb, t) + 0.15, pflat.z) + perp * s_fixo * (meia + 0.42)
		if livre.call(antes, s_fixo) and no_asfalto.call(antes, s_fixo):
			for off_f: float in [-0.8, 0.0, 0.8]:
				_fio(m, antes + Vector3.UP * 6.9 + perp * s_fixo * off_f,
					b + Vector3.UP * 6.9 + perp * s_fixo * off_f, 0.85 + 0.12 * absf(off_f), cor_fio)


func _vias(b: Vector2i, no: Node3D) -> void:
	var asfalto := Malha.new()
	var terra := Malha.new()
	var pedra := Malha.new()
	var concreto := Malha.new() # meio-fio e ponte
	var calcadas := Malha.new()
	var m := Malha.new() # tinta: faixas e zebras
	var rua := Malha.new() # postes de luz, placas de rua penduradas e postes de energia
	for k in _bloco_vias.get(b, []):
		var o: int = k * CV
		var tipo := int(vias[o + 7])
		var dy: float = ACIMA[tipo]
		var ha := vias[o + 2] + dy
		var hb := vias[o + 5] + dy
		var meia := vias[o + 6]
		var p0 := Vector3(vias[o + 8], ha, vias[o + 9])
		var q0 := Vector3(vias[o + 10], ha, vias[o + 11])
		var p1 := Vector3(vias[o + 12], hb, vias[o + 13])
		var q1 := Vector3(vias[o + 14], hb, vias[o + 15])
		var cor: Color = COR_VIA[tipo]
		cor = cor.lerp(cor * 0.85, float((int(vias[o]) * 7 + int(vias[o + 1]) * 13) % 5) / 5.0) # remendos de tom
		var piso: Malha = asfalto
		if tipo in [Via.RUA_TERRA, Via.ESTRADA_TERRA]:
			piso = terra
		elif tipo == Via.RUA_PEDRA:
			piso = pedra
		piso.quad(p0, q0, q1, p1, Vector3.UP, cor.srgb_to_linear())
		for tq: float in _quebras.get(k, []):
			_quebra_molas(piso, m, k, tq, cor.srgb_to_linear())
		var a := Vector3(vias[o], ha, vias[o + 1])
		var c := Vector3(vias[o + 3], hb, vias[o + 4])
		var d0 := vias[o + 16]
		var d1 := vias[o + 17]
		var lado := Vector3(c.z - a.z, 0, a.x - c.x).normalized() # perpendicular à via
		var amarelo := Color(0.95, 0.72, 0.1).srgb_to_linear()
		var branco := Color(0.92, 0.92, 0.9).srgb_to_linear()
		match tipo:
			Via.RODOVIA:
				_tracejado(m, a, c, lado, 0.0, 0.14, d0, d1, 12.0, 4.0, amarelo)
				_faixa(m, a, c, lado, meia - 0.4, 0.14, 0.0, 1.0, branco)
				_faixa(m, a, c, lado, -(meia - 0.4), 0.14, 0.0, 1.0, branco)
			Via.AVENIDA:
				_faixa(m, a, c, lado, 0.12, 0.1, 0.0, 1.0, amarelo)
				_faixa(m, a, c, lado, -0.12, 0.1, 0.0, 1.0, amarelo)
			Via.PONTE:
				_faixa(m, a, c, lado, 0.12, 0.1, 0.0, 1.0, amarelo)
				_faixa(m, a, c, lado, -0.12, 0.1, 0.0, 1.0, amarelo)
				_faixa(m, a, c, lado, meia - 0.4, 0.14, 0.0, 1.0, branco)
				_faixa(m, a, c, lado, -(meia - 0.4), 0.14, 0.0, 1.0, branco)
				_ponte(concreto, a, c, lado, meia, d0, d1)
			Via.AUTODROMO:
				_faixa(m, a, c, lado, meia - 0.5, 0.25, 0.0, 1.0, branco)
				_faixa(m, a, c, lado, -(meia - 0.5), 0.25, 0.0, 1.0, branco)
				var vermelho := Color(0.85, 0.08, 0.06).srgb_to_linear()
				for s: float in [1.0, -1.0]: # zebras: vermelho e branco a cada 2 m, pra fora da pista
					var k0 := floori(d0 / 2.0)
					for z in range(k0, floori(d1 / 2.0) + 1):
						var t0 := clampf((z * 2.0 - d0) / maxf(d1 - d0, 0.01), 0.0, 1.0)
						var t1 := clampf(((z + 1) * 2.0 - d0) / maxf(d1 - d0, 0.01), 0.0, 1.0)
						if t1 > t0:
							_faixa(m, a, c, lado, s * (meia + 0.6), 1.2, t0, t1, vermelho if z % 2 == 0 else branco, 0.03)
				# a largada (quadriculado e pórtico) fica na frente da arquibancada: scripts/marcos.gd
		if tipo in [Via.AVENIDA, Via.RUA, Via.RUA_PEDRA] and _flag(a.x, a.z) & FLAG_URBANO: # calçada com meio-fio
			_mobiliario(rua, k, a, c, ha, hb, lado, meia, tipo)
			# em pedaços de até 2 m: o pedaço que cai em cima de outra rua (cruzamento, rua que chega do lado) não sai
			# cada frente de lote (~8 m) com o piso do dono: concreto cinza, cimento bege, cerâmica vermelha ou cimento escuro
			var tons := [Color(0.72, 0.74, 0.78), Color(0.72, 0.74, 0.78), Color(0.66, 0.67, 0.7), Color(0.86, 0.81, 0.72), Color(0.74, 0.56, 0.5), Color(0.58, 0.58, 0.6)]
			var guia := Color(0.75, 0.74, 0.72).srgb_to_linear()
			var comp := Vector2(c.x - a.x, c.z - a.z).length()
			var pedacos := maxi(1, ceili(comp / 2.0))
			var sobe := Vector3.UP * 0.15
			for s: float in [1.0, -1.0]:
				var inicio := -1 # pedaços livres seguidos viram um quad só (até 8 m: cada frente de lote tem o seu piso)
				for kp in pedacos + 1:
					var livre := false
					if kp < pedacos:
						var t := (kp + 0.5) / pedacos
						var meio := a.lerp(c, t) + lado * s * (meia + 1.1)
						var fora := a.lerp(c, t) + lado * s * (meia + 2.1)
						livre = via_em(meio.x, meio.z) < 0 and via_em(fora.x, fora.z) < 0
					if inicio >= 0 and (not livre or kp - inicio >= 4):
						var e0 := a.lerp(c, float(inicio) / pedacos) + lado * s * meia
						var e1 := a.lerp(c, float(kp) / pedacos) + lado * s * meia
						var f0 := e0 + lado * s * CALCADA
						var f1 := e1 + lado * s * CALCADA
						var calcada: Color = tons[((roundi(e0.x) * 73856093 ^ roundi(e0.z) * 19349663) & 0xffff) % tons.size()]
						calcadas.quad(e0 + sobe, f0 + sobe, f1 + sobe, e1 + sobe, Vector3.UP, calcada.srgb_to_linear())
						concreto.quad(e0, e1, e1 + sobe, e0 + sobe, -lado * s, guia)
						# lado de fora: desce até o terreno (onde ele cai do lado da rua, a calçada não fica no ar)
						var b0 := Vector3(f0.x, minf(chao(f0.x, f0.z), f0.y) - 0.3, f0.z)
						var b1 := Vector3(f1.x, minf(chao(f1.x, f1.z), f1.y) - 0.3, f1.z)
						concreto.quad(f1 + sobe, f0 + sobe, b0, b1, lado * s, guia)
						inicio = -1
					if livre and inicio < 0:
						inicio = kp
		elif tipo == Via.RUA and Geometry2D.is_point_in_polygon(Vector2(a.x, a.z), _if_poly): # IF: só o meio-fio pintado de branco
			var caiado := Color(0.95, 0.95, 0.93).srgb_to_linear()
			var comp := Vector2(c.x - a.x, c.z - a.z).length()
			var pedacos := maxi(1, ceili(comp / 2.0))
			var sobe := Vector3.UP * 0.15
			for s: float in [1.0, -1.0]:
				var inicio := -1
				for kp in pedacos + 1:
					var livre := false
					if kp < pedacos:
						var fora := a.lerp(c, (kp + 0.5) / pedacos) + lado * s * (meia + 0.6)
						livre = via_em(fora.x, fora.z) < 0
					if livre and inicio < 0:
						inicio = kp
					elif not livre and inicio >= 0:
						var e0 := a.lerp(c, float(inicio) / pedacos) + lado * s * meia
						var e1 := a.lerp(c, float(kp) / pedacos) + lado * s * meia
						var f0 := e0 + lado * s * 0.15
						var f1 := e1 + lado * s * 0.15
						m.quad(e0, e1, e1 + sobe, e0 + sobe, -lado * s, caiado)
						m.quad(e0 + sobe, e1 + sobe, f1 + sobe, f0 + sobe, Vector3.UP, caiado)
						inicio = -1
	var mesh := ArrayMesh.new()
	asfalto.gravar(mesh, mat_asfalto)
	terra.gravar(mesh, mat_terra)
	pedra.gravar(mesh, mat_pedra)
	concreto.gravar(mesh, mat_concreto)
	calcadas.gravar(mesh, mat_calcada)
	m.gravar(mesh, mat_tinta)
	_malha(no, "Vias", mesh, _alcance_vias, false)
	var malha_rua := ArrayMesh.new()
	rua.gravar(malha_rua, mat_telhado)
	_malha(no, "RuaProps", malha_rua, _alcance_rua_props, true)


## Quebra-molas: lombada de asfalto no perfil de _lombada() com faixas amarelas pintadas em cima.
func _quebra_molas(piso: Malha, tinta: Malha, k: int, tq: float, cor: Color) -> void:
	var o := k * CV
	var a := Vector3(vias[o], 0, vias[o + 1])
	var c := Vector3(vias[o + 3], 0, vias[o + 4])
	var comp := a.distance_to(c)
	var dir := (c - a) / comp
	var lado := Vector3(-dir.z, 0, dir.x) * (vias[o + 6] - QUEBRA_FOLGA)
	var meio := a.lerp(c, tq)
	var y0: float = lerpf(vias[o + 2], vias[o + 5], tq) + ACIMA[int(vias[o + 7])]
	var amarelo := Color(0.95, 0.75, 0.05).srgb_to_linear()
	var n := 8
	for i in n:
		var d0 := -QUEBRA_MEIO + 2.0 * QUEBRA_MEIO * i / n
		var d1 := -QUEBRA_MEIO + 2.0 * QUEBRA_MEIO * (i + 1) / n
		var h0 := QUEBRA_ALTO * pow(cos(d0 / QUEBRA_MEIO * PI * 0.5), 2.0) + 0.006
		var h1 := QUEBRA_ALTO * pow(cos(d1 / QUEBRA_MEIO * PI * 0.5), 2.0) + 0.006
		var p0: Vector3 = meio + dir * d0 + Vector3.UP * (y0 + h0)
		var p1: Vector3 = meio + dir * d1 + Vector3.UP * (y0 + h1)
		var normal := Vector3.UP.lerp(-dir * signf(d0 + d1), absf(h1 - h0) / (d1 - d0)).normalized()
		piso.quad(p0 - lado, p0 + lado, p1 + lado, p1 - lado, normal, cor)
		if i in [2, 5]: # faixas amarelas
			var cima := Vector3.UP * 0.006
			tinta.quad(p0 - lado * 0.95 + cima, p0 + lado * 0.95 + cima, p1 + lado * 0.95 + cima, p1 - lado * 0.95 + cima, normal, amarelo)


## Faixa pintada ao longo do trecho a-c, deslocada `desloc` do centro, de t0 a t1.
func _faixa(m: Malha, a: Vector3, c: Vector3, lado: Vector3, desloc: float, larg: float, t0: float, t1: float, cor: Color, acima := 0.012) -> void:
	var s := a.lerp(c, t0) + lado * desloc + Vector3.UP * acima
	var e := a.lerp(c, t1) + lado * desloc + Vector3.UP * acima
	var w := lado * larg * 0.5
	m.quad(s - w, s + w, e + w, e - w, Vector3.UP, cor)


func _tracejado(m: Malha, a: Vector3, c: Vector3, lado: Vector3, desloc: float, larg: float, d0: float, d1: float, ciclo: float, traco: float, cor: Color) -> void:
	for k in range(floori(d0 / ciclo), floori(d1 / ciclo) + 1):
		var s0 := maxf(d0, k * ciclo)
		var s1 := minf(d1, k * ciclo + traco)
		if s1 > s0:
			_faixa(m, a, c, lado, desloc, larg, (s0 - d0) / maxf(d1 - d0, 0.01), (s1 - d0) / maxf(d1 - d0, 0.01), cor)


## Canteiro central das avenidas de pista dupla: meio-fio, piso de concreto e uma árvore a cada ~14 m no meio.
## Devolve os troncos (a moto bate).
func _canteiros(b: Vector2i, no: Node3D) -> Array:
	var g := Malha.new()
	var guia := Malha.new()
	var troncos := []
	var arvores := []
	var piso := Color(0.7, 0.71, 0.72).srgb_to_linear()
	for k in _bloco_canteiros.get(b, []):
		var o: int = k * CN
		var y := canteiros[o + 8] + ACIMA[Via.AVENIDA]
		var p := []
		var topo := y + 0.18
		for i in 4: # o terreno entre as pistas pode estar mais alto que a rua: o canteiro fica por cima dele
			topo = maxf(topo, chao(canteiros[o + i * 2], canteiros[o + i * 2 + 1]) + 0.05)
		for i in 4:
			p.append(Vector3(canteiros[o + i * 2], y, canteiros[o + i * 2 + 1]))
		var cima := Vector3.UP * (topo - y)
		g.quad(p[0] + cima, p[1] + cima, p[2] + cima, p[3] + cima, Vector3.UP, piso)
		var dentro: Vector3 = (p[3] - p[0]).normalized()
		guia.quad(p[0], p[1], p[1] + cima, p[0] + cima, -dentro, Color(0.75, 0.74, 0.72).srgb_to_linear())
		var comp: float = p[0].distance_to(p[1])
		if canteiros[o + 9] > 2.2: # cabe árvore: estreito, uma fileira no meio; largo (calçadão), uma em cada metade
			var semente := int(p[0].x * 7.0 + p[0].z * 13.0)
			var largo := canteiros[o + 9] > 7.0
			var a0: Vector3 = (p[0] + p[3]) * 0.5 if largo else p[3]
			var a1: Vector3 = (p[1] + p[2]) * 0.5 if largo else p[2]
			for t in range(1, int(comp / 10.0) + 1):
				var q: Vector3 = a0.lerp(a1, (t * 10.0 - 5.0 + (semente % 3)) / maxf(comp, 0.1))
				if q.distance_to(a0) < comp and (largo or abs(semente + t) % 2 == 0):
					arvores.append(Transform3D(Basis(Vector3.UP, float(semente + t)).scaled(Vector3.ONE * 0.9), Vector3(q.x, topo, q.z)))
					troncos.append(Vector3(q.x, q.z, 0.3))
	var mesh := ArrayMesh.new()
	g.gravar(mesh, mat_calcada)
	guia.gravar(mesh, mat_concreto)
	_malha(no, "Canteiros", mesh, 700.0, false)
	if not arvores.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = plantas["arvore1"]
		mm.instance_count = arvores.size()
		for i in arvores.size():
			mm.set_instance_transform(i, arvores[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.visibility_range_end = 700.0
		no.add_child(mmi)
	return troncos


## Ponte de concreto: guarda-corpo dos dois lados e pilares até o fundo do rio.
func _ponte(m: Malha, a: Vector3, c: Vector3, lado: Vector3, meia: float, d0: float, d1: float) -> void:
	var concreto := Color(0.62, 0.62, 0.6).srgb_to_linear()
	var dir := (c - a).normalized()
	var giro := atan2(dir.x, dir.z)
	for s: float in [1.0, -1.0]:
		var e0 := a + lado * s * (meia + 0.15)
		var e1 := c + lado * s * (meia + 0.15)
		var cima := Vector3.UP * 0.9
		m.quad(e0, e1, e1 + cima, e0 + cima, -lado * s, concreto)
		m.quad(e0 + cima, e1 + cima, e1 + cima + lado * s * 0.3, e0 + cima + lado * s * 0.3, Vector3.UP, concreto)
		m.quad(e0 + lado * s * 0.3, e1 + lado * s * 0.3, e1 + cima + lado * s * 0.3, e0 + cima + lado * s * 0.3, lado * s, concreto)
		var baixo := Vector3.DOWN * 1.4 # lateral do tabuleiro
		m.quad(e0 + lado * s * 0.3, e1 + lado * s * 0.3, e1 + baixo + lado * s * 0.3, e0 + baixo + lado * s * 0.3, lado * s, concreto.darkened(0.1))
	m.quad(a + lado * meia + Vector3.DOWN * 1.4, c + lado * meia + Vector3.DOWN * 1.4, c - lado * meia + Vector3.DOWN * 1.4, a - lado * meia + Vector3.DOWN * 1.4, Vector3.DOWN, concreto.darkened(0.3))
	for k in range(ceili(d0 / 72.0), floori(d1 / 72.0) + 1): # pilar a cada 72 m
		var pilar := a.lerp(c, (k * 72.0 - d0) / maxf(d1 - d0, 0.01))
		var fundo := chao(pilar.x, pilar.z)
		if fundo < pilar.y - 3.0:
			m.caixa(Vector3(pilar.x, (fundo + pilar.y - 1.4) * 0.5, pilar.z), Vector3(meia * 0.6, (pilar.y - 1.4 - fundo) * 0.5, 0.7), giro, concreto.darkened(0.15))


# ---------- casas, prédios e muros ----------

func _casas(b: Vector2i, no: Node3D) -> void:
	var g := {paredes = Malha.new(), telhas = Malha.new(), fibro = Malha.new(), zinco = Malha.new(), laje = Malha.new(), resto = Malha.new(),
		oclusor = PackedVector3Array(), faces = PackedInt32Array()}
	var letreiros := []
	for k in _bloco_casas.get(b, []):
		var o: int = k * CC
		if casas_especiais.has(k):
			pass
		elif int(casas[o + 7]) == 6:
			_posto(g, k)
		else:
			_casa(g, casas[o], casas[o + 1], casas[o + 2], casas[o + 3], casas[o + 4], casas[o + 5], int(casas[o + 6]), int(casas[o + 7]), k)
			if casas[o + 5] >= 2.5:
				_oclusor(g, Vector2(casas[o], casas[o + 1]), casas[o + 2], Vector2(casas[o + 3], casas[o + 4]) * 0.5, casas[o + 5])
		if casas_especiais.get(k, true): # prédio público feito à mão: sem as placas das lojas que o mapa grudou nele
			_placas(g, k, letreiros)
	no.set_meta("letreiros", letreiros)
	for k in _bloco_predios.get(b, []):
		if not predios_especiais.has(k):
			_predio(g, predios[k], k)
			var caixa := _caixa_minima(predios[k][0])
			if caixa[3] < _area(predios[k][0]) * 1.15: # só prédio retangular: a caixa de um L tamparia o vão do L
				_oclusor(g, caixa[0], caixa[1], caixa[2], predios[k][1])
	for k in _bloco_muros.get(b, []):
		if not muros_especiais.has(k):
			_muro(g, k)
	var mesh := ArrayMesh.new()
	g.paredes.gravar(mesh, mat_parede, true)
	g.telhas.gravar(mesh, mat_telha)
	g.fibro.gravar(mesh, mat_fibro)
	g.zinco.gravar(mesh, mat_zinco)
	g.laje.gravar(mesh, mat_concreto)
	g.resto.gravar(mesh, mat_telhado)
	_malha(no, "Casas", mesh, _raio_casas)
	if not g.oclusor.is_empty(): # o que fica atrás das casas (do ponto de vista da câmera) nem vai pra GPU
		var forma := ArrayOccluder3D.new()
		forma.set_arrays(g.oclusor, g.faces)
		var oclusor := OccluderInstance3D.new()
		oclusor.name = "Oclusor"
		oclusor.occluder = forma
		no.add_child(oclusor)


## Caixa que tapa a vista (oclusão) no lugar das paredes de uma casa ou prédio: um pouco menor que ela, pra nunca
## esconder o que aparece pela beirada.
func _oclusor(g: Dictionary, c: Vector2, giro: float, meia: Vector2, alto: float) -> void:
	var y := chao(c.x, c.y)
	var bs := Basis(Vector3.UP, giro)
	var ex := bs.x * maxf(meia.x - 0.4, 0.2)
	var ez := bs.z * maxf(meia.y - 0.4, 0.2)
	var meio := Vector3(c.x, y + alto * 0.45, c.y)
	var ey := Vector3.UP * alto * 0.4
	var base: int = g.oclusor.size()
	for sy: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for sx: float in [-1.0, 1.0]:
				g.oclusor.append(meio + ex * sx + ey * sy + ez * sz)
	# vértice i = x + 2z + 4y (bit 0 = +x, bit 1 = +z, bit 2 = +y)
	for f in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		g.faces.append_array([base + f[0], base + f[1], base + f[2], base + f[0], base + f[2], base + f[3]])


## Acabamento da parede (vai no alfa da cor pro shaders/parede.gdshader): 1 pintada, 0.5 chapisco cru, 0 tijolo aparente.
## Na periferia tem mais casa sem reboco, como na cidade de verdade.
func _acabamento(semente: int, x: float, z: float) -> float:
	var r := float(hash(semente * 31 + 7) % 1000) / 1000.0
	var longe := Vector2(x, z).length() > 1500.0
	if r < (0.2 if longe else 0.06):
		return 0.0
	if r < (0.3 if longe else 0.11):
		return 0.5
	return 1.0


func _cor_parede(cor_i: int, semente: int, x: float, z: float) -> Color:
	var cor: Color = CORES_CASA[cor_i % CORES_CASA.size()].srgb_to_linear()
	cor.a = _acabamento(semente, x, z)
	return cor


func _casa(g: Dictionary, x: float, z: float, giro: float, w: float, d: float, h: float, cor_i: int, tipo: int, semente: int) -> void:
	var bs := Basis(Vector3.UP, giro)
	var ex := bs.x
	var ez := bs.z # -ez olha pra rua
	var centro := Vector3(x, 0, z)
	var cantos := [centro + (-ex * w - ez * d) * 0.5, centro + (ex * w - ez * d) * 0.5, centro + (ex * w + ez * d) * 0.5, centro + (-ex * w + ez * d) * 0.5]
	var piso := INF
	var alto := -INF
	for p in cantos:
		var y := chao(p.x, p.z)
		piso = minf(piso, y)
		alto = maxf(alto, y)
	var frente := chao(x - ez.x * d * 0.5, z - ez.z * d * 0.5)
	var base := piso - 0.4
	var topo := alto + h
	var cor := _cor_parede(cor_i, semente, x, z)
	var estilo_frente := float(tipo)
	match tipo:
		2: # apartamentos: claros, sempre rebocados
			cor = [Color(0.94, 0.93, 0.9), Color(0.9, 0.88, 0.8), Color(0.85, 0.85, 0.85)][cor_i % 3].srgb_to_linear()
		3: # galpão
			cor = [Color(0.9, 0.9, 0.88), Color(0.8, 0.8, 0.78), Color(0.88, 0.84, 0.74)][cor_i % 3].srgb_to_linear()
			estilo_frente = 6.0
		4: # IF: salmão, creme ou branco
			cor = CORES_IF[semente % CORES_IF.size()].srgb_to_linear()
		5: # caixote de laje: porta e janela de casa
			estilo_frente = 0.0
	var sem_telhado := tipo in [1, 2, 5] or tipo == 4 and h > 6.0
	var platibanda := 0.7 if sem_telhado else 0.0
	for f in 4:
		var a: Vector3 = cantos[f]
		var c: Vector3 = cantos[(f + 1) % 4]
		var largura := a.distance_to(c)
		var normal := Vector3.UP.cross(c - a).normalized()
		var estilo := Vector2(estilo_frente if f == 0 or tipo in [3, 4] else 3.0, float(semente % 97))
		var y1 := topo + platibanda
		var uvs := [Vector2(0, base - frente), Vector2(largura, base - frente), Vector2(largura, y1 - frente), Vector2(0, y1 - frente)]
		g.paredes.quad(Vector3(a.x, base, a.z), Vector3(c.x, base, c.z), Vector3(c.x, y1, c.z), Vector3(a.x, y1, a.z), normal, cor, uvs, estilo)
	var p := func(sx: float, sz: float, sy: float) -> Vector3: return centro + ex * sx + ez * sz + Vector3.UP * (topo + sy)
	if sem_telhado: # laje com platibanda (e caixa d'água em cima)
		var laje := Color(0.62, 0.6, 0.57).srgb_to_linear()
		g.laje.quad(cantos[0] + Vector3.UP * topo, cantos[1] + Vector3.UP * topo, cantos[2] + Vector3.UP * topo, cantos[3] + Vector3.UP * topo, Vector3.UP, laje)
		if tipo == 2 or semente % 5 == 0:
			var caixa := Color(0.2, 0.32, 0.55).srgb_to_linear() if semente % 2 == 0 else Color(0.72, 0.72, 0.7).srgb_to_linear()
			var r := minf(1.0, minf(w, d) * 0.2)
			g.resto.caixa(centro + ez * d * 0.2 + Vector3.UP * (topo + r * 0.6), Vector3(r, r * 0.6, r), giro, caixa)
	elif tipo == 3 or (semente % 10 < (5 if Vector2(x, z).length() > 1500.0 else 2) and tipo == 0):
		# duas águas baixas: galpão de zinco, casa simples de fibrocimento
		var malha: Malha = g.zinco if tipo == 3 else g.fibro
		var beiral := 0.35
		var longo_x := w >= d
		var a1 := (w * 0.5 + beiral) if longo_x else (d * 0.5 + beiral)
		var a2 := (d * 0.5 + beiral) if longo_x else (w * 0.5 + beiral)
		var sobe := a2 * (0.12 if tipo == 3 else 0.2)
		var px := func(s1: float, s2: float, sy: float) -> Vector3: return p.call(s1, s2, sy) if longo_x else p.call(s2, s1, sy)
		var eixo := ez if longo_x else ex
		malha.quad(px.call(-a1, -a2, 0.0), px.call(a1, -a2, 0.0), px.call(a1, 0.0, sobe), px.call(-a1, 0.0, sobe), (-eixo * 0.2 + Vector3.UP).normalized(), Color.WHITE)
		malha.quad(px.call(-a1, a2, 0.0), px.call(a1, a2, 0.0), px.call(a1, 0.0, sobe), px.call(-a1, 0.0, sobe), (eixo * 0.2 + Vector3.UP).normalized(), Color(0.92, 0.92, 0.92))
		for s: float in [-1.0, 1.0]: # oitões
			var b0: Vector3 = px.call(s * (a1 - beiral), -(a2 - beiral), 0.0)
			var b1: Vector3 = px.call(s * (a1 - beiral), a2 - beiral, 0.0)
			g.paredes.tri(b0, b1, px.call(s * (a1 - beiral), 0.0, sobe * 0.97), (ex if longo_x else ez) * s, cor, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2(3.0, 0.0))
	else: # quatro águas de telha cerâmica
		var telha: Color = CORES_TELHA[semente % CORES_TELHA.size()].srgb_to_linear()
		var beiral := 0.5
		var w2 := w * 0.5 + beiral
		var d2 := d * 0.5 + beiral
		var subida := 0.3 * minf(w, d) + 0.3
		if w >= d:
			var r0: Vector3 = p.call(-(w2 - d2), 0.0, subida)
			var r1: Vector3 = p.call(w2 - d2, 0.0, subida)
			g.telhas.quad(p.call(-w2, -d2, 0.0), p.call(w2, -d2, 0.0), r1, r0, (-ez + Vector3.UP).normalized(), telha)
			g.telhas.quad(p.call(-w2, d2, 0.0), p.call(w2, d2, 0.0), r1, r0, (ez + Vector3.UP).normalized(), telha.darkened(0.08))
			g.telhas.tri(p.call(-w2, -d2, 0.0), p.call(-w2, d2, 0.0), r0, (-ex + Vector3.UP).normalized(), telha.darkened(0.04))
			g.telhas.tri(p.call(w2, -d2, 0.0), p.call(w2, d2, 0.0), r1, (ex + Vector3.UP).normalized(), telha.darkened(0.04))
		else:
			var r0: Vector3 = p.call(0.0, -(d2 - w2), subida)
			var r1: Vector3 = p.call(0.0, d2 - w2, subida)
			g.telhas.quad(p.call(-w2, -d2, 0.0), p.call(-w2, d2, 0.0), r1, r0, (-ex + Vector3.UP).normalized(), telha)
			g.telhas.quad(p.call(w2, -d2, 0.0), p.call(w2, d2, 0.0), r1, r0, (ex + Vector3.UP).normalized(), telha.darkened(0.08))
			g.telhas.tri(p.call(-w2, -d2, 0.0), p.call(w2, -d2, 0.0), r0, (-ez + Vector3.UP).normalized(), telha.darkened(0.04))
			g.telhas.tri(p.call(-w2, d2, 0.0), p.call(w2, d2, 0.0), r1, (ez + Vector3.UP).normalized(), telha.darkened(0.04))
	if tipo == 1 and h < 5.0: # comércio térreo: toldo e placa na frente
		var toldo: Color = CORES_TOLDO[semente % CORES_TOLDO.size()].srgb_to_linear()
		var f0: Vector3 = cantos[0] + ex * 0.2
		var f1: Vector3 = cantos[1] - ex * 0.2
		var y0 := frente + 2.9
		if semente % 3 != 0:
			g.resto.quad(f0 + Vector3.UP * y0, f1 + Vector3.UP * y0, f1 - ez * 1.4 + Vector3.UP * (y0 - 0.45), f0 - ez * 1.4 + Vector3.UP * (y0 - 0.45), (-ez + Vector3.UP * 2.0).normalized(), toldo)
		var placa: Color = CORES_TOLDO[(semente + 2) % CORES_TOLDO.size()].lightened(0.3).srgb_to_linear()
		g.resto.quad(f0 - ez * 0.06 + Vector3.UP * (y0 + 0.2), f1 - ez * 0.06 + Vector3.UP * (y0 + 0.2), f1 - ez * 0.06 + Vector3.UP * (y0 + 1.0), f0 - ez * 0.06 + Vector3.UP * (y0 + 1.0), -ez, placa)


func _predio(g: Dictionary, predio: Array, semente: int) -> void:
	var pts: PackedVector2Array = predio[0]
	var h: float = predio[1]
	var tipo := int(predio[2])
	var piso := INF
	var alto := -INF
	for p in pts:
		var y := chao(p.x, p.y)
		piso = minf(piso, y)
		alto = maxf(alto, y)
	var base := piso - 0.4
	var topo := alto + h
	var meio := _centro(pts)
	var cor := _cor_parede(semente % CORES_CASA.size(), semente, meio.x, meio.y)
	var estilo_p := 1.0 if meio.length() < 1100.0 else 0.0
	var area := _area(pts)
	var caixa := _caixa_minima(pts)
	var retangulo: bool = caixa[3] < area * 1.2
	var metal := tipo == 2 and area > 1100.0 # os pavilhões grandes do IF têm telhado de zinco
	match tipo:
		1:
			cor = Color(0.95, 0.94, 0.9).srgb_to_linear()
			estilo_p = 3.0
		2:
			cor = CORES_IF[semente % CORES_IF.size()].srgb_to_linear()
			if predios_tijolo.has(semente):
				cor = Color(1, 1, 1, 0.0) # alfa 0: tijolo aparente no shaders/parede.gdshader
			estilo_p = 4.0
			if metal:
				topo = alto + 6.0
		3:
			cor = Color(0.88, 0.88, 0.86).srgb_to_linear()
			estilo_p = 6.0
	var platibanda := 0.7 if not (retangulo and tipo == 2) else 0.0
	for i in pts.size():
		var a := pts[i]
		var c := pts[(i + 1) % pts.size()]
		var largura := a.distance_to(c)
		if largura < 0.1:
			continue
		var normal := Vector3(c.y - a.y, 0, a.x - c.x).normalized()
		if _area_assinada(pts) < 0.0:
			normal = -normal
		var y1 := topo + platibanda
		var uvs := [Vector2(0, base - piso), Vector2(largura, base - piso), Vector2(largura, y1 - piso), Vector2(0, y1 - piso)]
		g.paredes.quad(Vector3(a.x, base, a.y), Vector3(c.x, base, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y), normal, cor, uvs, Vector2(estilo_p, float(semente % 97)))
	if retangulo and tipo == 2: # blocos do IF: duas águas no sentido comprido (ginásio de zinco)
		var centro := Vector3(caixa[0].x, topo, caixa[0].y)
		var bs := Basis(Vector3.UP, caixa[1])
		var meia: Vector2 = caixa[2] + Vector2(0.5, 0.5)
		var ex := bs.x
		var ez := bs.z
		if meia.x < meia.y:
			var t := ex
			ex = ez
			ez = t
			meia = Vector2(meia.y, meia.x)
		var malha: Malha = g.zinco if metal else g.telhas
		var telha := Color.WHITE if metal else (CORES_TELHA[semente % 3] as Color).srgb_to_linear()
		var sobe := Vector3.UP * meia.y * (0.25 if metal else 0.45)
		var r0 := centro - ex * meia.x + sobe
		var r1 := centro + ex * meia.x + sobe
		malha.quad(centro - ex * meia.x - ez * meia.y, centro + ex * meia.x - ez * meia.y, r1, r0, (-ez + Vector3.UP).normalized(), telha)
		malha.quad(centro - ex * meia.x + ez * meia.y, centro + ex * meia.x + ez * meia.y, r1, r0, (ez + Vector3.UP).normalized(), telha.darkened(0.08))
		for s: float in [-1.0, 1.0]: # oitões
			g.paredes.tri(centro + ex * s * (meia.x - 0.5) - ez * (meia.y - 0.5), centro + ex * s * (meia.x - 0.5) + ez * (meia.y - 0.5), centro + ex * s * (meia.x - 0.5) + sobe * 0.95,
				ex * s, cor, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2(3.0, 0.0))
		if not metal and meia.x > 7.0: # varanda num lado comprido: telha sobre pilares vermelho-tijolo (como nas fotos)
			var lado := ez if semente % 2 == 0 else -ez
			var vermelho := Color(0.62, 0.3, 0.24).srgb_to_linear()
			var beira := centro + lado * (meia.y + 2.6) - Vector3.UP * 0.75
			var parede := centro + lado * (meia.y - 0.5)
			g.telhas.quad(parede - ex * meia.x, parede + ex * meia.x, beira + ex * meia.x, beira - ex * meia.x, (lado * 0.3 + Vector3.UP).normalized(), telha.darkened(0.04))
			var n_pilares := int(meia.x * 2.0 / 3.4)
			for i in n_pilares + 1:
				var pp := beira - ex * meia.x + ex * (meia.x * 2.0 * i / n_pilares) - lado * 0.15
				var chao_p := chao(pp.x, pp.z)
				var alto_p := pp.y - 0.05 - chao_p
				g.resto.caixa(Vector3(pp.x, chao_p + alto_p * 0.5, pp.z), Vector3(0.14, alto_p * 0.5, 0.14), caixa[1], vermelho)
	else:
		var laje := Color(0.62, 0.6, 0.57).srgb_to_linear()
		for i in range(1, pts.size() - 1):
			g.laje.tri(Vector3(pts[0].x, topo, pts[0].y), Vector3(pts[i].x, topo, pts[i].y), Vector3(pts[i + 1].x, topo, pts[i + 1].y), Vector3.UP, laje)
		if tipo == 1: # torre na frente
			var c := _centro(pts)
			g.resto.caixa(Vector3(c.x, topo + 4.0, c.y), Vector3(1.6, 4.0, 1.6), caixa[1], cor)
			g.resto.caixa(Vector3(c.x, topo + 9.0, c.y), Vector3(0.12, 1.0, 0.12), 0.0, cor)


# ---------- estabelecimentos: placas na fachada e postos ----------

# cores (fundo, letra) das marcas conhecidas pelo nome; o resto vai pela cor do ramo. Sem logotipo: só nome e cores.
const MARCAS := [
	[["supermercados bh", "bh atacado", "posto bh"], Color(0.0, 0.32, 0.65), Color(1.0, 0.85, 0.1)],
	[["bom preço"], Color(0.8, 0.08, 0.08), Color(1.0, 0.9, 0.2)],
	[["petrobras", "vibra", "br mania"], Color(0.0, 0.5, 0.25), Color(1.0, 0.85, 0.0)],
	[["shell"], Color(1.0, 0.82, 0.0), Color(0.85, 0.1, 0.08)],
	[["ipiranga"], Color(0.05, 0.25, 0.6), Color(1.0, 0.8, 0.0)],
	[["caixa", "loter"], Color(0.0, 0.36, 0.67), Color(1.0, 0.55, 0.0)],
	[["banco do brasil"], Color(1.0, 0.85, 0.0), Color(0.0, 0.2, 0.55)],
	[["bradesco"], Color(0.8, 0.05, 0.15), Color.WHITE],
	[["itaú", "itau"], Color(0.93, 0.45, 0.0), Color(0.0, 0.15, 0.45)],
	[["sicoob"], Color(0.0, 0.45, 0.45), Color(0.75, 0.85, 0.2)],
	[["pague menos"], Color(0.85, 0.1, 0.1), Color.WHITE],
	[["ultra popular", "rede popular"], Color(0.05, 0.3, 0.7), Color(1.0, 0.85, 0.1)],
	[["zema"], Color(0.0, 0.3, 0.6), Color.WHITE],
	[["amora"], Color(0.4, 0.1, 0.45), Color.WHITE],
	[["elite"], Color(0.05, 0.05, 0.05), Color(1.0, 0.8, 0.1)],
	[["barra"], Color(0.08, 0.08, 0.1), Color(0.95, 0.2, 0.15)],
]
const RAMOS := {
	mercado = [Color(0.85, 0.15, 0.1), Color.WHITE], farmacia = [Color(0.05, 0.55, 0.3), Color.WHITE],
	comida = [Color(0.9, 0.45, 0.05), Color.WHITE], academia = [Color(0.06, 0.06, 0.07), Color(1.0, 0.8, 0.1)],
	posto = [Color(0.9, 0.9, 0.9), Color(0.8, 0.1, 0.1)], banco = [Color(0.1, 0.25, 0.5), Color.WHITE],
	loterica = [Color(0.0, 0.36, 0.67), Color(1.0, 0.55, 0.0)], motos = [Color(0.75, 0.05, 0.05), Color.WHITE],
	beleza = [Color(0.85, 0.35, 0.55), Color.WHITE], escola = [Color(0.95, 0.95, 0.93), Color(0.05, 0.25, 0.6)],
	igreja = [Color(0.92, 0.9, 0.85), Color(0.35, 0.2, 0.1)], saude = [Color(0.95, 0.95, 0.95), Color(0.1, 0.35, 0.7)],
	hotel = [Color(0.1, 0.15, 0.3), Color(0.95, 0.8, 0.4)], loja = [Color(0.2, 0.2, 0.22), Color.WHITE],
}
const CORES_LOJA := [Color(0.15, 0.3, 0.6), Color(0.6, 0.1, 0.3), Color(0.1, 0.45, 0.4), Color(0.85, 0.5, 0.0), Color(0.3, 0.3, 0.32)]


func _cores_placa(nome: String, ramo: String) -> Array:
	var n := nome.to_lower()
	for m in MARCAS:
		for chave: String in m[0]:
			if n.contains(chave):
				return [m[1], m[2]]
	if ramo == "comida" or ramo == "loja":
		var base: Color = (RAMOS.comida[0] if ramo == "comida" else CORES_LOJA[absi(n.hash()) % CORES_LOJA.size()])
		return [base.lerp(Color(0.6, 0.1, 0.1), float(absi(n.hash()) % 5) / 8.0), Color.WHITE]
	return RAMOS.get(ramo, RAMOS.loja)


## Nome curto pra caber na placa (corta na palavra).
static func _encurtar(nome: String) -> String:
	var t := nome.strip_edges().to_upper()
	if t.length() <= 26:
		return t
	var corte := t.substr(0, 26).rfind(" ")
	return t.substr(0, corte if corte > 8 else 26)


## Placa de cada estabelecimento da casa k: caixa colorida em cima da porta (na malha do bloco) e o nome
## (Label3D criado na hora de instalar o bloco, na thread principal).
func _placas(g: Dictionary, k: int, letreiros: Array) -> void:
	var lista: Array = []
	var marcas := {}
	for e in _estabelecimentos.get(k, []): # duas agências da mesma marca no mesmo prédio: uma placa só
		var logo := Logos.achar(e[0])
		if logo.is_empty() or not marcas.has(logo[0]):
			lista.append(e)
		if not logo.is_empty():
			marcas[logo[0]] = true
	if lista.is_empty():
		return
	var o := k * CC
	var giro := casas[o + 2]
	var w := casas[o + 3]
	var d := casas[o + 4]
	var h := casas[o + 5]
	var tipo := int(casas[o + 7])
	var bs := Basis(Vector3.UP, giro)
	var frente := Vector3(casas[o], 0, casas[o + 1]) - bs.z * (d * 0.5 + 0.08)
	var chao_frente := chao(frente.x, frente.z)
	for e in lista:
		var cores := _cores_placa(e[0], e[1])
		var logo := Logos.achar(e[0])
		if not logo.is_empty():
			cores = [logo[1], cores[1]]
		var largura := minf(w * (0.85 if lista.size() == 1 else 0.44), 14.0 if e[1] == "mercado" and w > 20.0 else 9.0)
		var lado := 0.0 if lista.size() == 1 else (-0.25 if int(e[3]) == 0 else 0.25) * w
		var y := chao_frente + (minf(h - 0.6, 3.4) if tipo != 6 else h + 0.05)
		var centro := frente + bs.x * lado + Vector3.UP * y
		if tipo == 6: # posto: o nome vai na testeira da cobertura
			centro = Vector3(casas[o], 0, casas[o + 1]) - bs.z * (d * 0.5 + 0.02) + Vector3.UP * (chao_frente + h + 0.3)
			largura = w * 0.6
		var alto := 0.45 if logo.is_empty() else clampf(largura * 0.16, 0.45, 1.2) # placa com logo: mais alta
		g.resto.caixa(centro, Vector3(largura * 0.5, alto, 0.05), giro, (cores[0] as Color).srgb_to_linear(), false)
		if not logo.is_empty():
			letreiros.append([centro - bs.z * 0.06, giro + PI, logo[0], largura * 0.94, alto * 1.8])
			continue
		var texto := _encurtar(e[0])
		var tamanho := clampi(int(largura * 100.0 / maxf(texto.length() * 0.62, 1.0)), 18, 64)
		letreiros.append([centro - bs.z * 0.06, giro + PI, texto, tamanho, cores[1]])


func _letreiros(no: Node3D) -> void:
	for l in no.get_meta("letreiros", []):
		if l[3] is float: # logo: [posição, giro, arquivo, largura, altura]
			no.add_child(Logos.sprite(l[2], l[0], l[1], l[3], l[4]))
			continue
		var r := Label3D.new()
		r.text = l[2]
		r.font_size = l[3]
		r.pixel_size = 0.01
		r.modulate = l[4]
		r.outline_size = 4 # contorno escuro: nome da loja legível contra fachada clara e céu
		r.outline_modulate = Color(0.05, 0.05, 0.06, 0.7)
		r.double_sided = false
		r.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		r.position = l[0]
		r.rotation.y = l[1]
		r.visibility_range_end = _alcance_letreiros
		no.add_child(r)


## Posto de gasolina: cobertura sobre pilares com a testeira na cor da bandeira, ilhas de bombas e piso de concreto.
func _posto(g: Dictionary, k: int) -> void:
	var o := k * CC
	var giro := casas[o + 2]
	var w := casas[o + 3]
	var d := casas[o + 4]
	var h := casas[o + 5]
	var bs := Basis(Vector3.UP, giro)
	var c := Vector3(casas[o], 0, casas[o + 1])
	var y := chao(c.x, c.z)
	var lista: Array = _estabelecimentos.get(k, [])
	var cores := _cores_placa(lista[0][0] if not lista.is_empty() else "", "posto")
	var logo := Logos.achar(lista[0][0] if not lista.is_empty() else "")
	if not logo.is_empty():
		cores = [logo[1] if logo[1] != Color.WHITE else cores[0], cores[1]]
	var faixa: Color = (cores[0] as Color).srgb_to_linear()
	g.resto.caixa(c + Vector3.UP * (y + h + 0.3), Vector3(w * 0.5, 0.3, d * 0.5), giro, faixa, false)
	g.resto.caixa(c + Vector3.UP * (y + h - 0.02), Vector3(w * 0.5 - 0.05, 0.02, d * 0.5 - 0.05), giro, Color(0.9, 0.9, 0.9).srgb_to_linear(), false)
	var cinza := Color(0.8, 0.8, 0.78).srgb_to_linear()
	for p in _pilares_posto(k):
		g.resto.caixa(Vector3(p.x, y + h * 0.5, p.y), Vector3(0.25, h * 0.5, 0.25), giro, cinza)
		g.resto.caixa(Vector3(p.x, y + 0.15, p.y), Vector3(1.6, 0.15, 0.6), giro, cinza) # ilha
		for s: float in [-0.8, 0.8]: # bombas
			var q := Vector3(p.x, 0, p.y) + bs.x * s
			g.resto.caixa(q + Vector3.UP * (y + 1.0), Vector3(0.35, 0.75, 0.25), giro, Color(0.92, 0.92, 0.9).srgb_to_linear())
			g.resto.caixa(q + Vector3.UP * (y + 1.45) - bs.z * 0.26, Vector3(0.3, 0.12, 0.01), giro, faixa)
	var cantos := []
	for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var q: Vector3 = c + bs.x * s.x * (w * 0.5 + 3.0) + bs.z * s.y * (d * 0.5 + 3.0)
		cantos.append(Vector3(q.x, chao(q.x, q.z) + 0.04, q.z))
	g.laje.quad(cantos[0], cantos[1], cantos[2], cantos[3], Vector3.UP, Color(0.72, 0.71, 0.69).srgb_to_linear())


## Onde ficam os pilares (e as bombas) do posto k: dois no meio da cobertura, um de cada lado.
func _pilares_posto(k: int) -> Array:
	var o := k * CC
	var bs := Basis(Vector3.UP, casas[o + 2])
	var c := Vector2(casas[o], casas[o + 1])
	var meio := casas[o + 3] * 0.25
	return [c + Vector2(bs.x.x, bs.x.z) * meio, c - Vector2(bs.x.x, bs.x.z) * meio]


## Muro da frente do lote: reboco pintado ou chapisco, com capa por cima e portão de ferro.
func _muro(g: Dictionary, k: int) -> void:
	var o := k * CM
	var a := Vector2(muros[o], muros[o + 1])
	var b := Vector2(muros[o + 2], muros[o + 3])
	var h := muros[o + 4]
	var comp := a.distance_to(b)
	if comp < 0.1:
		return
	var dir := (b - a) / comp
	var lado := Vector3(-dir.y, 0, dir.x) * 0.08
	var cor := _cor_parede(int(muros[o + 5]), k, a.x, a.y)
	var estilo := Vector2(5.0, muros[o + 6])
	var capa := Color(0.62, 0.61, 0.59).srgb_to_linear() # só o tampo: de baixo e dos lados quase não se vê
	# em pedaços de até 2 m acompanhando o chão (inteiro, na ladeira ficava torto, alto numa ponta e enterrado na outra)
	var n := ceili(comp / 2.0)
	var antes := Vector3(a.x, chao(a.x, a.y), a.y)
	for i in n:
		var t := float(i + 1) / n
		var q := a.lerp(b, t)
		var agora := Vector3(q.x, chao(q.x, q.y), q.y)
		var u0 := comp * float(i) / n
		var u1 := comp * t
		var uvs := [Vector2(u0, -0.3), Vector2(u1, -0.3), Vector2(u1, h), Vector2(u0, h)]
		for s: float in [1.0, -1.0]:
			var e := lado * s
			g.paredes.quad(antes + e + Vector3.DOWN * 0.3, agora + e + Vector3.DOWN * 0.3, agora + e + Vector3.UP * h, antes + e + Vector3.UP * h, e.normalized(), cor, uvs, estilo)
		var largo := lado * 1.6
		g.resto.quad(antes + largo + Vector3.UP * h, agora + largo + Vector3.UP * h, agora - largo + Vector3.UP * h, antes - largo + Vector3.UP * h, Vector3.UP, capa)
		antes = agora
	# pontas: fecham a espessura (o muro solto não fica uma folha fina vista de lado)
	for p: Vector3 in [Vector3(a.x, chao(a.x, a.y), a.y), Vector3(b.x, chao(b.x, b.y), b.y)]:
		var fora := Vector3(dir.x, 0, dir.y) * (-1.0 if p.x == a.x and p.z == a.y else 1.0)
		g.paredes.quad(p - lado + Vector3.DOWN * 0.3, p + lado + Vector3.DOWN * 0.3, p + lado + Vector3.UP * h, p - lado + Vector3.UP * h, fora, cor, [Vector2(0, -0.3), Vector2(0.16, -0.3), Vector2(0.16, h), Vector2(0, h)], Vector2(5.0, -1.0))


func _area_assinada(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


func _area(pts: PackedVector2Array) -> float:
	return absf(_area_assinada(pts))


# ---------- mato, árvores e pedras ----------

## Espalha as plantas do bloco (sempre igual pro mesmo bloco) e devolve os troncos onde a moto bate.
func _plantas(b: Vector2i, no: Node3D) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(b)
	var x0 := origem.x + b.x * BLOCO
	var z0 := origem.y + b.y * BLOCO
	var km2 := BLOCO * BLOCO / 1.0e6
	var troncos := []
	for tipo in PLANTAS:
		var nomes: Array = tipo[0]
		var longe: Array = tipo[1]
		var grupos := {} # [variação, sub-bloco] -> [Transform3D]
		var quantos := int(tipo[2] * km2 * _mato)
		for i in quantos:
			var x := x0 + rng.randf() * BLOCO
			var z := z0 + rng.randf() * BLOCO
			var f := _flag(x, z)
			if f & (FLAG_VIA | FLAG_AGUA | FLAG_CONSTRUIDO | FLAG_AUTODROMO):
				continue
			if _coberto(x, z):
				continue
			var folga: float = 3.5 if tipo[8] > 0.0 or f & FLAG_URBANO else 1.0 # copa e tronco precisam de mais espaço
			if via_em(x, z) >= 0 or via_em(x + folga, z) >= 0 or via_em(x - folga, z) >= 0 or via_em(x, z + folga) >= 0 or via_em(x, z - folga) >= 0:
				continue # a grade de flags é de 10 m: rua estreita escapa, então confere na via mesmo (com a calçada)
			var classe := _classe(x, z)
			var chance: float = tipo[10].get(classe, 0.0)
			if f & FLAG_PARQUE:
				chance = tipo[4]
			elif f & FLAG_URBANO: # quintal; onde o satélite vê copa de árvore na cidade, tem árvore
				chance = maxf(tipo[3], chance * 0.5 if classe == 10 else 0.0)
			elif f & FLAG_AREIA:
				chance *= 0.3
			if rng.randf() > chance:
				continue
			var s: float = rng.randf_range(0.75, 1.4) * (tipo[11] if tipo.size() > 11 else 1.0)
			var base := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.15), s))
			var var_i := rng.randi() % nomes.size()
			var sub := Vector2i.ZERO
			if tipo[9] > 0.0:
				sub = Vector2i(floori((x - x0) / tipo[9]), floori((z - z0) / tipo[9]))
			grupos.get_or_add([var_i, sub], []).append(Transform3D(base, Vector3(x, chao(x, z) - 0.05, z)))
			if tipo[8] > 0.0:
				troncos.append(Vector3(x, z, tipo[8] * s))
		for chave in grupos:
			var lista: Array = grupos[chave]
			var niveis := [[nomes[chave[0]], 0.0, tipo[6] if not longe.is_empty() else tipo[5], tipo[7]]]
			if not longe.is_empty():
				niveis.append([longe[chave[0]], tipo[6], tipo[5], false])
			for nivel in niveis:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = plantas[nivel[0]]
				mm.instance_count = lista.size()
				var buf := PackedFloat32Array()
				buf.resize(lista.size() * 12)
				for i in lista.size():
					var t: Transform3D = lista[i]
					var o := i * 12
					buf[o] = t.basis.x.x; buf[o + 1] = t.basis.y.x; buf[o + 2] = t.basis.z.x; buf[o + 3] = t.origin.x
					buf[o + 4] = t.basis.x.y; buf[o + 5] = t.basis.y.y; buf[o + 6] = t.basis.z.y; buf[o + 7] = t.origin.y
					buf[o + 8] = t.basis.x.z; buf[o + 9] = t.basis.y.z; buf[o + 10] = t.basis.z.z; buf[o + 11] = t.origin.z
				mm.buffer = buf
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.visibility_range_begin = nivel[1]
				mmi.visibility_range_end = nivel[2]
				if not nivel[3]:
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				no.add_child(mmi)
	var extras := {} # nome -> [Transform3D]
	for e: Array in _plantas_extras.get(b, []):
		extras.get_or_add(e[0], []).append(e[1])
	for nome: String in extras:
		var perto := MultiMesh.new()
		perto.transform_format = MultiMesh.TRANSFORM_3D
		perto.mesh = plantas[nome]
		perto.instance_count = extras[nome].size()
		var longe := MultiMesh.new() # novo, não duplicate(): o buffer do perto tem outro mesh/tamanho e o Godot recusava
		longe.transform_format = MultiMesh.TRANSFORM_3D
		longe.mesh = plantas.get(nome + "_longe", plantas[nome])
		longe.instance_count = extras[nome].size()
		for i in extras[nome].size():
			perto.set_instance_transform(i, extras[nome][i])
			longe.set_instance_transform(i, extras[nome][i])
		for par in [[perto, 0.0, 180.0, true], [longe, 180.0, 650.0, false]]:
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = par[0]
			mmi.visibility_range_begin = par[1]
			mmi.visibility_range_end = par[2]
			if not par[3]:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			no.add_child(mmi)
	return troncos


func _coberto(x: float, z: float) -> bool:
	for a: Array in _sem_plantas:
		var l: Vector2 = (Vector2(x, z) - a[0]).rotated(a[1])
		if absf(l.x) < a[2] and absf(l.y) < a[3]:
			return true
	return false


## Planta uma árvore ou palmeira num lugar certo (o tronco também bate na moto). Chamar antes de montar os blocos.
func plantar(nome: String, x: float, z: float, escala := 1.0, giro := 0.0) -> void:
	for d: Vector2 in [Vector2.ZERO, Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
		if via_em(x + d.x, z + d.y) >= 0:
			return
	var t := Transform3D(Basis(Vector3.UP, giro).scaled(Vector3.ONE * escala), Vector3(x, chao(x, z) - 0.05, z))
	_plantas_extras.get_or_add(bloco_de(x, z), []).append([nome, t])
	_troncos.get_or_add(_celula(x, z), []).append(Vector3(x, z, 0.3 * escala))


# ---------- materiais ----------

func _materiais() -> void:
	mat_terreno = ShaderMaterial.new()
	mat_terreno.shader = load("res://shaders/terreno.gdshader")
	mat_terreno.set_shader_parameter("terra_cor", load("res://texturas/terra/cor.jpg"))
	mat_terreno.set_shader_parameter("terra_normal", load("res://texturas/terra/normal.jpg"))
	mat_terreno.set_shader_parameter("mato_cor", load("res://texturas/mato/cor.jpg"))
	mat_terreno.set_shader_parameter("mato_normal", load("res://texturas/mato/normal.jpg"))
	mat_terreno.set_shader_parameter("grama_cor", load("res://texturas/grama/cor.jpg"))
	# vias: o UV vem em x/z do mundo, 1 repetição a cada 4 m (scripts/malha.gd); uv1_scale ajusta cada textura
	mat_asfalto = _foto("asfalto", 1.6) # sem mapa de rugosidade: asfalto seco é fosco (com ele brilhava como molhado)
	mat_terra = _foto("terra_estrada", 1.0)
	mat_pedra = _foto("paralelepipedo", 2.0)
	mat_concreto = _foto("concreto", 1.5)
	mat_tinta = StandardMaterial3D.new()
	mat_tinta.vertex_color_use_as_albedo = true
	mat_tinta.roughness = 0.6

	mat_parede = ShaderMaterial.new()
	mat_parede.shader = load("res://shaders/parede.gdshader")
	mat_parede.set_shader_parameter("reboco_cor", load("res://texturas/reboco/cor.jpg"))
	mat_parede.set_shader_parameter("reboco_normal", load("res://texturas/reboco/normal.jpg"))
	mat_parede.set_shader_parameter("madeira_cor", load("res://texturas/madeira/cor.jpg"))
	mat_parede.set_shader_parameter("aco_cor", load("res://texturas/aco/cor.jpg"))
	mat_parede.set_shader_parameter("aco_normal", load("res://texturas/aco/normal.jpg"))
	mat_parede.set_shader_parameter("tijolo_cor", load("res://texturas/tijolo/cor.jpg"))
	mat_parede.set_shader_parameter("tijolo_normal", load("res://texturas/tijolo/normal.jpg"))
	mat_parede.set_shader_parameter("chapisco_cor", load("res://texturas/chapisco/cor.jpg"))
	mat_parede.set_shader_parameter("chapisco_normal", load("res://texturas/chapisco/normal.jpg"))
	mat_telha = _foto("telha_colonial", 1.4, true)
	mat_fibro = _foto("fibrocimento", 1.6, true)
	mat_fibro.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_zinco = _foto("zinco", 1.6, true)
	mat_zinco.metallic = 0.6
	mat_zinco.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_calcada = _foto("calcada", 1.0, true)
	mat_telha.cull_mode = BaseMaterial3D.CULL_DISABLED # beiral visto de baixo
	mat_telhado = StandardMaterial3D.new()
	mat_telhado.vertex_color_use_as_albedo = true
	mat_telhado.roughness = 0.8
	mat_telhado.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ondas := NoiseTexture2D.new()
	ondas.width = 256
	ondas.height = 256
	ondas.seamless = true
	ondas.as_normal_map = true
	ondas.bump_strength = 3.0
	ondas.noise = FastNoiseLite.new()
	mat_agua = ShaderMaterial.new()
	mat_agua.shader = load("res://shaders/agua.gdshader")
	mat_agua.set_shader_parameter("ondas", ondas)


## Material de textura de foto (texturas/<nome>/: cor, normal e às vezes rugosidade) tingido pela cor do vértice.
func _foto(nome: String, escala: float, com_rugosidade := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = load("res://texturas/%s/cor.jpg" % nome)
	m.normal_enabled = true
	m.normal_texture = load("res://texturas/%s/normal.jpg" % nome)
	if com_rugosidade:
		m.roughness_texture = load("res://texturas/%s/rugosidade.jpg" % nome)
	m.roughness = 1.0 if com_rugosidade else 0.9
	m.uv1_scale = Vector3(escala, escala, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if OS.has_feature("mobile") else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m
