extends Control
## Mapa grande, no jeito do Google Maps (abre tocando no GPS; o jogo pausa enquanto aberto).
## Fundo pintado (dados/januaria/mapa_fundo.png), ruas e casas em vetor (mapa_vias.bin, casas.bin) que afinam e engrossam
## com o zoom, e por cima os estabelecimentos com ícone da categoria e os nomes das ruas, sem encavalar: o mais
## importante ganha o lugar, e o resto aparece chegando mais perto. Busca e filtros em cima, zoom e "onde estou" no canto,
## e tocar num lugar abre o cartão com a rota.

const Icones := preload("res://scripts/icones_mapa.gd")
const MPX := 8.0 # metros por pixel da imagem (tools/osm/preparar.py)
const ZOOM_MIN := 0.25 # pixels da tela por pixel da imagem
const ZOOM_MAX := 7.0
const AZUL := Color("#1a73e8")
const TEXTO := Color("#202124")
const TEXTO_2 := Color("#5f6368")
const CHAO := Color("#e8eee2") # fora da imagem: o mesmo verde-claro do mato
# lugares do jogo: marco (meta.json), nome, ícone, cor
const LUGARES := [["if", "IFNMG Campus Januária", Icones.ESCOLA, Color("#1e8e3e")],
	["honda", "Honda Jamesmoto", Icones.MOTO, Color("#d93025")],
	["yamaha", "Star Motos Yamaha", Icones.MOTO, Color("#1a3a9e")],
	["rodoviaria", "Rodoviária", Icones.ONIBUS, Color("#5f6368")],
	["autodromo", "Autódromo do Sertão", Icones.BANDEIRA, Color("#e8710a")],
	["ponte", "Ponte do São Francisco", Icones.PONTE, Color("#1a73e8")],
	["portal_bonito", "Entrada de Bonito de Minas", Icones.BANDEIRA, Color("#188038")],
	["portal_janu", "Voltar pra Januária", Icones.BANDEIRA, Color("#188038")],
	["portal_maria", "Entrada de Pedras de Maria da Cruz", Icones.BANDEIRA, Color("#188038")],
	["igreja_bonito", "Praça Bom Jesus", Icones.ESCOLA, Color("#1e8e3e")],
	["centro_maria", "Centro de Pedras de Maria da Cruz", Icones.IGREJA, Color("#1e8e3e")]]
# tipo da via (Via em scripts/mapa.gd): [largura (m), borda de cada lado (m), miolo, borda, zoom pro nome aparecer]
const VIAS := {
	4: [5.0, 0.0, Color("#e4dac6"), Color.TRANSPARENT, 4.5], 3: [6.0, 0.0, Color("#e4dac6"), Color.TRANSPARENT, 4.0],
	2: [8.0, 1.6, Color.WHITE, Color("#c4cad3"), 2.6], 7: [8.0, 1.6, Color.WHITE, Color("#c4cad3"), 2.6],
	1: [12.0, 2.0, Color("#fff3c4"), Color("#dcc070"), 1.2], 0: [15.0, 2.5, Color("#fde293"), Color("#f0ae36"), 0.9],
	6: [15.0, 2.5, Color("#fde293"), Color("#f0ae36"), 0.9], 5: [12.0, 0.0, Color("#9aa0a6"), Color.TRANSPARENT, 1.0],
}
const ORDEM_VIAS := [4, 3, 2, 7, 1, 0, 6, 5] # as maiores por cima
const FILTROS := ["comida", "mercado", "posto", "farmacia", "saude", "escola", "banco", "loterica", "motos", "loja",
	"academia", "beleza", "hotel", "igreja"]
# zoom a partir do qual aparece o ícone, pela importância (1 a 7) do lugar
const ZOOM_ICONE := [3.6, 2.8, 2.1, 1.5, 1.0, 0.6, 0.25]
const CELULA := 64.0 # grade da colisão dos rótulos (px da tela)

var mapa: Node3D
var moto: Node3D
var outros := {} # id -> moto dos outros jogadores no multijogador (scripts/jogo.gd)
var _fundo: Texture2D
var _fundo_anexo: Texture2D # a estrada pro Bonito (mapa.anexo), em outra escala
var _limite := Rect2() # pixels com mapa (o fundo e o da estrada)
var _zoom := 2.0
var _centro := Vector2.ZERO # pixel da imagem no meio da tela
var _toques := {} # índice -> posição (pra pinça)
var _arrastou := 0.0
var _montado := false
var _lojas: Array[Dictionary] = [] # os estabelecimentos, mais importantes antes
var _fixos: Array[Dictionary] = [] # os lugares do jogo
var _ruas: Array = [] # [tipo, nome, pontos (px), caixa (px)]
var _nomes_ruas: Array[Dictionary] = [] # uma por nome, pra busca
var _filtro := "" # ramo escolhido nos filtros ("" = todos)
var _escolhido := {} # o lugar do cartão
var _alvos: Array = [] # [retângulo na tela, lugar] do que foi desenhado (pra tocar)
var _grade := {} # célula -> retângulos já ocupados por ícones e nomes
var _larguras := {} # texto e tamanho -> largura (cache)
var _rotulos_ruas: Array = [] # [zoom mínimo, nome, pontos (px), caixa (px)]: os trechos de mesmo nome emendados
var _icones: Array = [] # o que cabe na tela agora: [posição, raio, lugar]
var _textos: Array = [] # [posição, texto, tamanho, cor]
var _nomes_rua: Array = [] # [meio, ângulo, nome, largura]
var _pontos: Array = [] # [posição, cor]
var _mv := PackedVector2Array() # malha em construção
var _mc := PackedColorArray()
var _mi := PackedInt32Array()
var _negrito := FontVariation.new()
var _fonte: Font
var _camada: Node2D # fundo, casas e ruas, no espaço da imagem (só a posição e a escala mudam)
var _casas: Node2D
var _sobre: Control # ícones, nomes, rota, jogadores e a moto
var _busca: LineEdit
var _apagar: Button
var _caixa_lista: PanelContainer
var _lista: VBoxContainer
var _chips := {} # ramo -> botão
var _cartao: PanelContainer
var _cartao_icone: Control
var _cartao_desenho := [Icones.MARCADOR, AZUL]
var _cartao_nome: Label
var _cartao_sub: Label
var _botao_rota: Button
var _interface: Array[Control] = [] # busca, filtros, botões e cartão: tocar neles não é tocar no mapa
var _botao_ir: Button
var _botao_limpar: Button
var _cartao_fechar: Button


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS # funciona com o jogo pausado
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_fonte = get_theme_default_font()
	_negrito.base_font = _fonte
	_negrito.variation_embolden = 0.7
	_camada = Node2D.new()
	add_child(_camada)
	_camada.draw.connect(func() -> void:
		if _fundo_anexo:
			_camada.draw_texture_rect(_fundo_anexo, Rect2(_px2(mapa.anexo.origem), _fundo_anexo.get_size() * mapa.anexo.mpx / MPX), false)
		_camada.draw_texture(_fundo, Vector2.ZERO))
	_casas = Node2D.new()
	_camada.add_child(_casas)
	_sobre = Control.new()
	_sobre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sobre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sobre)
	_sobre.draw.connect(_desenhar_sobre)
	_montar_interface()


func abrir() -> void:
	if not _montado:
		_montar()
	visible = true
	get_tree().paused = true
	_centro = _px(moto.global_position)
	_zoom = 2.2
	_atualizar()


func fechar() -> void:
	visible = false
	_caixa_lista.hide()
	_busca.release_focus()
	get_tree().paused = false


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), CHAO)


# ---------- coordenadas: mundo (x, z em metros) -> pixel da imagem -> tela ----------

func _px(p: Vector3) -> Vector2:
	return Vector2((p.x - mapa.origem.x) / MPX, (p.z - mapa.origem.y) / MPX)


func _px2(p: Vector2) -> Vector2:
	return (p - mapa.origem) / MPX


func _tela(px: Vector2) -> Vector2:
	return size * 0.5 + (px - _centro) * _zoom


func _de_tela(t: Vector2) -> Vector2:
	return _centro + (t - size * 0.5) / _zoom


func _atualizar() -> void:
	_centro = _centro.clamp(_limite.position, _limite.end)
	_camada.position = size * 0.5 - _centro * _zoom
	_camada.scale = Vector2(_zoom, _zoom)
	_casas.modulate.a = clampf((_zoom - 1.8) / 1.2, 0.0, 1.0) # as casas aparecem chegando perto
	_casas.visible = _casas.modulate.a > 0.0
	_sobre.queue_redraw()
	_atualizar_cartao()


# ---------- dados e malhas (uma vez, na primeira abertura) ----------

func _montar() -> void:
	_montado = true
	_fundo = load(mapa.PASTA + "mapa_fundo.png")
	_limite = Rect2(Vector2.ZERO, _fundo.get_size())
	if not mapa.anexo.is_empty():
		_fundo_anexo = load(mapa.anexo.pasta + "mapa_fundo.png")
		_limite = _limite.merge(Rect2(_px2(mapa.anexo.origem), _fundo_anexo.get_size() * mapa.anexo.mpx / MPX))
	_camada.queue_redraw()
	for l in mapa.lojas:
		var c := Icones.classificar(l[1], l[2])
		_lojas.append({pos = l[0], px = _px2(l[0]), nome = l[1], icone = c[0], cor = c[1], importancia = c[2], sub = c[3],
			ramo = l[2], busca = Icones.normalizar(l[1])})
	_lojas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.importancia > b.importancia)
	for l in LUGARES:
		var pos := _marco(l[0])
		if pos != Vector2.INF:
			_fixos.append({pos = pos, px = _px2(pos), nome = l[1], icone = l[2], cor = l[3], importancia = 9,
				sub = "Lugar do jogo", ramo = "", busca = Icones.normalizar(l[1])})
	# ruas: pontos em pixels da imagem, com o nome (meta.json "ruas")
	var maior := {} # nome -> [pontos, posição do meio] do maior trecho com esse nome
	for pasta: String in [mapa.PASTA] + ([mapa.anexo.pasta] if not mapa.anexo.is_empty() else []):
		_ler_ruas(pasta, maior)
	for nome: String in maior:
		var pos: Vector2 = maior[nome][1]
		_nomes_ruas.append({pos = pos, px = _px2(pos), nome = nome, icone = Icones.RUA, cor = TEXTO_2, importancia = 0,
			sub = "Rua", ramo = "", busca = Icones.normalizar(nome)})
	_emendar_ruas()
	# ruas em vetor: todas as bordas, depois todos os miolos (as ruas se emendam nos cruzamentos)
	for camada in 2:
		for tipo: int in ORDEM_VIAS:
			var e: Array = VIAS[tipo]
			var meia: float = (e[0] * 0.5 + (e[1] if camada == 0 else 0.0)) / MPX
			var cor: Color = e[3] if camada == 0 else e[2]
			if cor.a == 0.0:
				continue
			for r in _ruas:
				if r[0] == tipo:
					_faixa(r[2], meia, cor)
	var malha_vias := _fechar_malha()
	# casas (retângulos de casas.bin) e prédios de contorno torto
	var cinza := Color("#e0e2e6")
	var casas: PackedFloat32Array = mapa.casas
	for k in casas.size() / 8:
		var o := k * 8
		var c := _px2(Vector2(casas[o], casas[o + 1]))
		var ex := Vector2(casas[o + 3] * 0.5 / MPX, 0).rotated(-casas[o + 2])
		var ez := Vector2(0, casas[o + 4] * 0.5 / MPX).rotated(-casas[o + 2])
		var b := _mv.size()
		_mv.append_array(PackedVector2Array([c - ex - ez, c + ex - ez, c + ex + ez, c - ex + ez]))
		_mc.append_array(PackedColorArray([cinza, cinza, cinza, cinza]))
		_mi.append_array(PackedInt32Array([b, b + 1, b + 2, b, b + 2, b + 3]))
	for p: Array in mapa.predios:
		var contorno := PackedVector2Array()
		for q: Vector2 in p[0]:
			contorno.append(_px2(q))
		var tri := Geometry2D.triangulate_polygon(contorno)
		var b := _mv.size()
		for q in contorno:
			_mv.append(q)
			_mc.append(cinza)
		for t in tri:
			_mi.append(b + t)
	var malha_casas := _fechar_malha()
	_casas.draw.connect(func() -> void: _casas.draw_mesh(malha_casas, null))
	var vias_no := Node2D.new() # depois das casas
	_camada.add_child(vias_no)
	vias_no.draw.connect(func() -> void: vias_no.draw_mesh(malha_vias, null))


## O OSM corta as ruas em pedaços curtos (de esquina a esquina): emenda os de mesmo nome que se tocam, pro nome caber.

## Ruas de mapa_vias.bin da pasta (a região ou o anexo da estrada) em _ruas; guarda o maior trecho de cada nome.
func _ler_ruas(pasta: String, maior: Dictionary) -> void:
	var nomes: Array = JSON.parse_string(FileAccess.get_file_as_string(pasta + "meta.json")).get("ruas", [])
	var v := FileAccess.get_file_as_bytes(pasta + "mapa_vias.bin").to_float32_array()
	var i := 0
	while i < v.size():
		var n := int(v[i + 2])
		var pts := PackedVector2Array()
		for k in n:
			pts.append(Vector2((v[i + 3 + k * 2] - mapa.origem.x) / MPX, (v[i + 4 + k * 2] - mapa.origem.y) / MPX))
		var caixa := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			caixa = caixa.expand(p)
		var nome: String = nomes[int(v[i + 1])] if v[i + 1] >= 0.0 else ""
		_ruas.append([int(v[i]), nome, pts, caixa])
		if nome != "" and (not maior.has(nome) or maior[nome][0] < n):
			maior[nome] = [n, Vector2(v[i + 3 + (n / 2) * 2], v[i + 4 + (n / 2) * 2])]
		i += 3 + n * 2


func _emendar_ruas() -> void:
	var por_nome := {} # nome -> [[tipo, pontos]...]
	for r in _ruas:
		if r[1] != "":
			por_nome.get_or_add(r[1], []).append([r[0], r[2]])
	for nome: String in por_nome:
		var pedacos: Array = por_nome[nome]
		while not pedacos.is_empty():
			var primeiro: Array = pedacos.pop_back()
			var zoom: float = VIAS[primeiro[0]][4]
			var cadeia: PackedVector2Array = primeiro[1]
			var achou := true
			while achou:
				achou = false
				for k in pedacos.size():
					var p: PackedVector2Array = pedacos[k][1]
					var invertido := p.duplicate()
					invertido.reverse()
					if p[0].distance_to(cadeia[cadeia.size() - 1]) < 1.0:
						cadeia = cadeia + p.slice(1)
					elif p[p.size() - 1].distance_to(cadeia[cadeia.size() - 1]) < 1.0:
						cadeia = cadeia + invertido.slice(1)
					elif p[p.size() - 1].distance_to(cadeia[0]) < 1.0:
						cadeia = p + cadeia.slice(1)
					elif p[0].distance_to(cadeia[0]) < 1.0:
						cadeia = invertido + cadeia.slice(1)
					else:
						continue
					zoom = minf(zoom, VIAS[pedacos[k][0]][4])
					pedacos.remove_at(k)
					achou = true
					break
			var caixa := Rect2(cadeia[0], Vector2.ZERO)
			for q in cadeia:
				caixa = caixa.expand(q)
			_rotulos_ruas.append([zoom, nome, cadeia, caixa])


## Faixa com cantos em meia-esquadria e pontas redondas (a rua em vetor) na malha em construção.
func _faixa(pts: PackedVector2Array, meia: float, cor: Color) -> void:
	var n := pts.size()
	if n < 2:
		return
	var b := _mv.size()
	for k in n:
		var d1 := (pts[k] - pts[k - 1]).normalized() if k > 0 else (pts[1] - pts[0]).normalized()
		var d2 := (pts[k + 1] - pts[k]).normalized() if k < n - 1 else d1
		var t := (d1 + d2).normalized()
		if t == Vector2.ZERO:
			t = d1
		var normal := Vector2(-t.y, t.x)
		var esquadria := meia / maxf(normal.dot(Vector2(-d1.y, d1.x)), 0.5)
		_mv.append(pts[k] + normal * esquadria)
		_mv.append(pts[k] - normal * esquadria)
		_mc.append(cor)
		_mc.append(cor)
	for k in n - 1:
		var o := b + k * 2
		_mi.append_array(PackedInt32Array([o, o + 1, o + 2, o + 1, o + 3, o + 2]))
	_ponta(pts[0], meia, cor)
	_ponta(pts[n - 1], meia, cor)


func _ponta(c: Vector2, meia: float, cor: Color) -> void:
	var b := _mv.size()
	_mv.append(c)
	_mc.append(cor)
	for k in 8:
		_mv.append(c + Vector2(meia, 0).rotated(TAU * k / 8.0))
		_mc.append(cor)
		_mi.append_array(PackedInt32Array([b, b + 1 + k, b + 1 + (k + 1) % 8]))


func _fechar_malha() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _mv
	arrays[Mesh.ARRAY_COLOR] = _mc
	arrays[Mesh.ARRAY_INDEX] = _mi
	var malha := ArrayMesh.new()
	malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mv = PackedVector2Array()
	_mc = PackedColorArray()
	_mi = PackedInt32Array()
	return malha


func _marco(nome: String) -> Vector2:
	if nome == "ponte" and mapa.regiao == "januaria":
		return Vector2(-3256.0, 11702.0) # meio da ponte da BR-135 (tools/osm/pontes.json)
	if not mapa.marcos.has(nome):
		return Vector2.INF
	var m: Array = mapa.marcos[nome]
	return Vector2(m[0], m[1])


# ---------- o que vai por cima: rota, ícones, nomes, jogadores e a moto ----------

## Primeiro decide onde cabe cada coisa (o mais importante antes, nada encostando em nada nem na barra de busca, nos
## botões ou no cartão); depois desenha em camadas: rota, pontinhos, nomes de rua, ícones, nomes, jogadores e a moto.
func _desenhar_sobre() -> void:
	if not _montado:
		return
	_alvos.clear()
	_grade.clear()
	_icones.clear()
	_textos.clear()
	_nomes_rua.clear()
	_pontos.clear()
	var tela := Rect2(Vector2.ZERO, size).grow(30.0)
	_ocupar(Rect2(0, 0, size.x, 76)) # busca e filtros
	_ocupar(Rect2(size.x - 86, size.y - 216, 86, 216)) # zoom e "onde estou"
	_ocupar(Rect2(size.x - 280, size.y - 44, 194, 44)) # régua de escala
	if _cartao.visible:
		_ocupar(_cartao.get_rect().grow(8.0))
	var eu := _tela(_px(moto.global_position))
	_ocupar(Rect2(eu - Vector2(22, 22), Vector2(44, 44)))
	for id in outros:
		_ocupar(Rect2(_tela(_px(outros[id].global_position)) - Vector2(17, 17), Vector2(34, 34)))
	if not _escolhido.is_empty():
		var a := _tela(_escolhido.px)
		_ocupar(Rect2(a - Vector2(18, 50), Vector2(36, 52)))
		_ocupar(_rotulo(a + Vector2(20, -30), _escolhido.nome, 17, 0))
	for l in _fixos:
		_lugar(l, 14.0, true, true, tela)
	_nomes_das_ruas(true) # avenidas e rodovias primeiro
	# os importantes (mercados, postos, saúde, escolas, bancos) antes dos nomes das ruas; o resto depois
	var depois_das_ruas := false
	for l in _lojas:
		if not depois_das_ruas and l.importancia < 4:
			depois_das_ruas = true
			if _filtro == "":
				_nomes_das_ruas(false)
		var no_filtro: bool = l.ramo == _filtro
		if _filtro != "" and not no_filtro:
			continue
		var minimo: float = ZOOM_ICONE[clampi(l.importancia - 1, 0, 6)]
		if no_filtro or _zoom >= minimo:
			_lugar(l, 11.0, _zoom >= (1.0 if no_filtro else minimo + 1.0), false, tela)
	if not depois_das_ruas or _filtro != "":
		_nomes_das_ruas(false)
	# desenho
	if mapa.caminho.size() > 1: # rota azul do Google
		var linha := PackedVector2Array()
		for p in mapa.caminho:
			linha.append(_tela(_px2(p)))
		_sobre.draw_polyline(linha, Color("#185abc"), 10.0, true)
		_sobre.draw_polyline(linha, Color("#4285f4"), 7.0, true)
	for p: Array in _pontos: # resultado do filtro que não coube: pontinho, como no Google
		_sobre.draw_circle(p[0], 5.0, Color.WHITE, true, -1.0, true)
		_sobre.draw_circle(p[0], 3.6, p[1], true, -1.0, true)
	for n: Array in _nomes_rua:
		_sobre.draw_set_transform(n[0], n[1])
		_sobre.draw_string_outline(_fonte, Vector2(-n[3] * 0.5, 4.5), n[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(1, 1, 1, 0.95))
		_sobre.draw_string(_fonte, Vector2(-n[3] * 0.5, 4.5), n[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXTO_2)
	_sobre.draw_set_transform(Vector2.ZERO)
	for i: Array in _icones:
		Icones.bolinha(_sobre, i[0], i[1], i[2].icone, i[2].cor)
	for t: Array in _textos:
		_texto(t[0], t[1], t[2], t[3], true)
	var rede := get_node("/root/Rede")
	for id in outros:
		var o := _tela(_px(outros[id].global_position))
		_sobre.draw_circle(o, 15.0, Color.WHITE, true, -1.0, true)
		_sobre.draw_circle(o, 12.5, Color("#00a3d9"), true, -1.0, true)
		_sobre.draw_string(_negrito, o + Vector2(-14, 6), str(rede.numeros.get(id, "?")), HORIZONTAL_ALIGNMENT_CENTER, 28, 17, Color.WHITE)
	_seta(eu, -moto.global_rotation.y)
	if not _escolhido.is_empty():
		var a := _tela(_escolhido.px)
		Icones.alfinete(_sobre, a, _escolhido.icone)
		_texto(a + Vector2(22, -24), _escolhido.nome, 17, Color("#c5221f"), true)
	_escala()


## Lugar no mapa: o ícone, se couber (com folga), e o nome à direita ou à esquerda, se couber também. Resultado do
## filtro que não cabe vira pontinho; `forcar` põe o ícone mesmo encostando (os lugares do jogo).
func _lugar(l: Dictionary, raio: float, com_nome: bool, forcar: bool, tela: Rect2) -> void:
	if is_same(l, _escolhido):
		return
	var t := _tela(l.px)
	if not tela.has_point(t):
		return
	var r := Rect2(t - Vector2(raio + 6, raio + 6), Vector2(raio + 6, raio + 6) * 2.0)
	if not forcar and not _livre(r):
		if l.ramo == _filtro:
			_pontos.append([t, l.cor])
		return
	if com_nome: # o nome é conferido antes de o próprio ícone ocupar o lugar (senão ele mesmo atrapalharia)
		var tam := 15 if raio > 12.0 else 14
		var direita := _rotulo(t + Vector2(raio + 5, 0), l.nome, tam, 0)
		var esquerda := _rotulo(t - Vector2(raio + 5, 0), l.nome, tam, 1)
		var cabe := func(c: Rect2) -> bool: return Rect2(Vector2.ZERO, size).encloses(c) and _livre(c.grow(4.0))
		var caixa := direita if cabe.call(direita) else (esquerda if cabe.call(esquerda) else Rect2())
		if caixa.has_area():
			_ocupar(caixa.grow(4.0))
			_alvos.append([caixa, l])
			_textos.append([caixa.position + Vector2(2, caixa.size.y * 0.5 + tam * 0.36), _curto(l.nome), tam, l.cor.darkened(0.12)])
	_ocupar(r)
	_alvos.append([r, l])
	_icones.append([t, raio, l])


## Retângulo do nome encostado em `ancora` (0: começa nela; 1: termina nela), centrado na altura.
func _rotulo(ancora: Vector2, nome: String, tam: int, lado: int) -> Rect2:
	var w := _largura(_curto(nome), tam) + 4.0
	return Rect2(ancora - Vector2(w * lado, tam * 0.7), Vector2(w, tam * 1.4))


func _texto(pos: Vector2, texto: String, tam: int, cor: Color, negrito := false) -> void:
	var f: Font = _negrito if negrito else _fonte
	_sobre.draw_string_outline(f, pos, texto, HORIZONTAL_ALIGNMENT_LEFT, -1, tam, 5, Color(1, 1, 1, 0.95))
	_sobre.draw_string(f, pos, texto, HORIZONTAL_ALIGNMENT_LEFT, -1, tam, cor)


func _curto(nome: String) -> String:
	return nome if nome.length() <= 26 else nome.left(25).strip_edges() + "…"


func _largura(texto: String, tam: int) -> float:
	var chave := texto + str(tam)
	if not _larguras.has(chave):
		_larguras[chave] = _negrito.get_string_size(texto, HORIZONTAL_ALIGNMENT_LEFT, -1, tam).x
	return _larguras[chave]


## Nomes das ruas deitados ao longo delas (de novo a cada ~500 px nas compridas), onde não encostam em nada.
func _nomes_das_ruas(maiores: bool) -> void:
	var tela := Rect2(Vector2.ZERO, size)
	for r in _rotulos_ruas:
		var nome: String = r[1]
		if _zoom < r[0] or (r[0] <= 1.2) != maiores:
			continue
		var caixa: Rect2 = r[3]
		if not Rect2(_tela(caixa.position), caixa.size * _zoom).grow(20.0).intersects(tela):
			continue
		var pts := PackedVector2Array()
		var acum := PackedFloat32Array([0.0])
		for p: Vector2 in r[2]:
			pts.append(_tela(p))
		for k in range(1, pts.size()):
			acum.append(acum[k - 1] + pts[k].distance_to(pts[k - 1]))
		var total := acum[acum.size() - 1]
		var w := _fonte.get_string_size(nome, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		if total < w + 40.0:
			continue
		var vezes := maxi(1, int(total / 520.0))
		for q in vezes:
			var s := total * (q + 0.5) / vezes
			var a := _ao_longo(pts, acum, s - w * 0.5)
			var b := _ao_longo(pts, acum, s + w * 0.5)
			var meio := _ao_longo(pts, acum, s)
			if a.distance_to(b) < w * 0.92 or not tela.has_point(meio): # curva demais pra escrever
				continue
			var ang := wrapf((b - a).angle(), -PI * 0.5, PI * 0.5)
			var ocupa := Rect2(meio, Vector2.ZERO)
			for c in [Vector2(-w * 0.5 - 3, -9), Vector2(w * 0.5 + 3, -9), Vector2(w * 0.5 + 3, 9), Vector2(-w * 0.5 - 3, 9)]:
				ocupa = ocupa.expand(meio + c.rotated(ang))
			if not _livre(ocupa):
				continue
			_ocupar(ocupa)
			_nomes_rua.append([meio, ang, nome, w])


func _ao_longo(pts: PackedVector2Array, acum: PackedFloat32Array, s: float) -> Vector2:
	s = clampf(s, 0.0, acum[acum.size() - 1])
	var k := 1
	while k < acum.size() - 1 and acum[k] < s:
		k += 1
	var trecho := maxf(acum[k] - acum[k - 1], 0.001)
	return pts[k - 1].lerp(pts[k], (s - acum[k - 1]) / trecho)


func _livre(r: Rect2) -> bool:
	for cy in range(floori(r.position.y / CELULA), floori(r.end.y / CELULA) + 1):
		for cx in range(floori(r.position.x / CELULA), floori(r.end.x / CELULA) + 1):
			for o: Rect2 in _grade.get(Vector2i(cx, cy), []):
				if o.intersects(r):
					return false
	return true


func _ocupar(r: Rect2) -> void:
	for cy in range(floori(r.position.y / CELULA), floori(r.end.y / CELULA) + 1):
		for cx in range(floori(r.position.x / CELULA), floori(r.end.x / CELULA) + 1):
			_grade.get_or_add(Vector2i(cx, cy), []).append(r)


## Seta azul de navegação do Google, com o halo claro em volta.
func _seta(c: Vector2, rumo: float) -> void:
	_sobre.draw_circle(c, 26.0, Color(0.26, 0.52, 0.96, 0.18), true, -1.0, true)
	var forma := PackedVector2Array([Vector2(0, -15), Vector2(11, 11), Vector2(0, 5), Vector2(-11, 11)])
	var borda := PackedVector2Array()
	for p in forma:
		borda.append(c + (p * 1.3).rotated(rumo))
	_sobre.draw_colored_polygon(borda, Color.WHITE)
	for k in forma.size():
		forma[k] = c + forma[k].rotated(rumo)
	_sobre.draw_colored_polygon(forma, AZUL)


## Régua de escala no canto de baixo, à esquerda dos botões de zoom.
func _escala() -> void:
	var metros := 10.0
	for m in [10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0]:
		metros = m
		if m / MPX * _zoom >= 70.0:
			break
	var w := metros / MPX * _zoom
	var fim := Vector2(size.x - 96.0, size.y - 22.0)
	var ini := fim - Vector2(w, 0)
	var texto := ("%d km" % int(metros / 1000.0)) if metros >= 1000.0 else ("%d m" % int(metros))
	for cor_larg in [[Color.WHITE, 5.0], [TEXTO_2, 2.0]]:
		_sobre.draw_polyline(PackedVector2Array([ini - Vector2(0, 7), ini, fim, fim - Vector2(0, 7)]), cor_larg[0], cor_larg[1])
	_texto(Vector2(ini.x, fim.y - 10.0), texto, 13, TEXTO_2)


# ---------- toque, arrasto e zoom ----------

func _gui_input(evento: InputEvent) -> void:
	if evento is InputEventScreenTouch:
		if evento.pressed:
			_toques[evento.index] = evento.position
			if _toques.size() == 1:
				_arrastou = 0.0
		else:
			_toques.erase(evento.index)
			if _toques.is_empty() and _arrastou < 30.0: # o dedo sempre treme um pouco: até ~30 px ainda é toque, não arrasto
				_tocar(evento.position)
	elif evento is InputEventScreenDrag:
		if _toques.size() >= 2 and _toques.has(evento.index):
			var outro: Vector2 = _toques[_toques.keys().filter(func(i: int) -> bool: return i != evento.index)[0]]
			var antes := outro.distance_to(_toques[evento.index])
			_toques[evento.index] = evento.position
			if antes > 1.0:
				_zoom_em(outro.distance_to(evento.position) / antes, (outro + evento.position) * 0.5)
			_arrastou += 100.0 # pinça nunca vira toque
		else:
			_toques[evento.index] = evento.position
			_centro -= evento.relative / _zoom
			_arrastou += evento.relative.length()
			_atualizar()
	elif evento is InputEventMouseButton and evento.device != InputEvent.DEVICE_ID_EMULATION: # o mouse "de mentira" que o Godot gera do toque já veio como toque acima
		if evento.button_index == MOUSE_BUTTON_WHEEL_UP and evento.pressed:
			_zoom_em(1.15, evento.position)
		elif evento.button_index == MOUSE_BUTTON_WHEEL_DOWN and evento.pressed:
			_zoom_em(1.0 / 1.15, evento.position)
		elif evento.button_index == MOUSE_BUTTON_LEFT:
			if evento.pressed:
				_arrastou = 0.0
			elif _arrastou < 6.0:
				_tocar(evento.position)
	elif evento is InputEventMouseMotion and evento.button_mask & MOUSE_BUTTON_MASK_LEFT and evento.device != InputEvent.DEVICE_ID_EMULATION:
		_centro -= evento.relative / _zoom
		_arrastou += evento.relative.length()
		_atualizar()


## Zoom mantendo parado o ponto do mapa que está sob `foco` (o meio da pinça, o cursor).
func _zoom_em(fator: float, foco: Vector2) -> void:
	var antes := _de_tela(foco)
	_zoom = clampf(_zoom * fator, ZOOM_MIN, ZOOM_MAX)
	_centro = antes - (foco - size * 0.5) / _zoom
	_atualizar()


func _tocar(t: Vector2) -> void:
	# no celular o toque num botão (Rotas, busca, cartão) também chega aqui: não é toque no mapa
	for c: Control in _interface:
		if c.is_visible_in_tree() and c.get_global_rect().has_point(t + get_global_rect().position):
			return
	_caixa_lista.hide()
	_busca.release_focus()
	for k in range(_alvos.size() - 1, -1, -1):
		if _alvos[k][0].has_point(t):
			_escolher(_alvos[k][1], false)
			return
	if not _escolhido.is_empty(): # toque no vazio com o cartão aberto: fecha o cartão
		_escolher({}, false)
		return
	var px := _de_tela(t) # toque no vazio: marca um ponto, como o alfinete do Google
	_escolher({pos = px * MPX + mapa.origem, px = px, nome = "Ponto marcado", icone = Icones.MARCADOR,
		cor = Color("#ea4335"), sub = ""}, false)


## Escolheu um lugar (tocou, marcou ou achou na busca): já traça a rota até ele, num toque só.
func _escolher(l: Dictionary, centralizar := true) -> void:
	_escolhido = l
	_caixa_lista.hide()
	_busca.release_focus()
	if centralizar and not l.is_empty():
		_centro = l.px
		_zoom = maxf(_zoom, 3.2)
	if not l.is_empty():
		_rota()
	_atualizar()


# ---------- busca, filtros, botões e cartão ----------

func _montar_interface() -> void:
	var topo := HBoxContainer.new()
	topo.position = Vector2(16, 14)
	topo.add_theme_constant_override("separation", 10)
	add_child(topo)
	_interface.append(topo)
	topo.add_child(_redondo(Icones.VOLTAR, fechar))
	var barra := PanelContainer.new()
	barra.custom_minimum_size = Vector2(380, 54)
	barra.add_theme_stylebox_override("panel", _estilo(Color.WHITE, 27, 6, Color.TRANSPARENT, 6.0))
	topo.add_child(barra)
	var linha := HBoxContainer.new()
	barra.add_child(linha)
	var lupa := TextureRect.new()
	lupa.texture = Icones.textura(Icones.LUPA)
	lupa.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lupa.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	lupa.custom_minimum_size = Vector2(40, 26)
	lupa.modulate = TEXTO_2
	linha.add_child(lupa)
	_busca = LineEdit.new()
	_busca.placeholder_text = "Pesquise aqui"
	_busca.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_busca.add_theme_font_size_override("font_size", 20)
	_busca.add_theme_color_override("font_color", TEXTO)
	_busca.add_theme_color_override("font_placeholder_color", TEXTO_2)
	_busca.add_theme_color_override("caret_color", AZUL)
	for estado in ["normal", "focus", "read_only"]:
		_busca.add_theme_stylebox_override(estado, StyleBoxEmpty.new())
	_busca.text_changed.connect(_pesquisar)
	_busca.focus_entered.connect(func() -> void: _pesquisar(_busca.text))
	_busca.text_submitted.connect(func(_t: String) -> void:
		if _lista.get_child_count() > 0 and _lista.get_child(0) is Button:
			_lista.get_child(0).pressed.emit())
	linha.add_child(_busca)
	_apagar = _icone_plano(Icones.FECHAR, func() -> void:
		_busca.text = ""
		_caixa_lista.hide()
		_busca.release_focus()
		_apagar.hide())
	_apagar.hide()
	linha.add_child(_apagar)
	# filtros por categoria, deslizando de lado
	var rolagem := ScrollContainer.new()
	rolagem.anchor_right = 1.0
	rolagem.offset_left = 16 + 54 + 10 + 380 + 12
	rolagem.offset_right = -16
	rolagem.offset_top = 16
	rolagem.offset_bottom = 66
	rolagem.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rolagem.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(rolagem)
	_interface.append(rolagem)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	rolagem.add_child(chips)
	for ramo: String in FILTROS:
		var r: Array = Icones.RAMOS[ramo]
		var b := Button.new()
		b.text = r[1]
		b.icon = Icones.textura(r[2])
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_PASS # deixa o arrasto chegar na rolagem
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_constant_override("icon_max_width", 22)
		b.add_theme_constant_override("h_separation", 6)
		for cor in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(cor, r[0])
		b.pressed.connect(_filtrar.bind(ramo))
		chips.add_child(b)
		_chips[ramo] = b
	_pintar_chips()
	# resultados da busca, embaixo da barra
	_caixa_lista = PanelContainer.new()
	_caixa_lista.position = Vector2(80, 76)
	_caixa_lista.custom_minimum_size.x = 380
	_caixa_lista.add_theme_stylebox_override("panel", _estilo(Color.WHITE, 14, 8, Color.TRANSPARENT, 6.0))
	_caixa_lista.hide()
	add_child(_caixa_lista)
	_interface.append(_caixa_lista)
	_lista = VBoxContainer.new()
	_lista.add_theme_constant_override("separation", 0)
	_caixa_lista.add_child(_lista)
	# zoom e "onde estou", no canto de baixo à direita
	var lado := VBoxContainer.new()
	lado.anchor_left = 1.0
	lado.anchor_right = 1.0
	lado.anchor_top = 1.0
	lado.anchor_bottom = 1.0
	lado.offset_left = -70
	lado.offset_right = -16
	lado.offset_top = -200
	lado.offset_bottom = -16
	lado.alignment = BoxContainer.ALIGNMENT_END
	lado.add_theme_constant_override("separation", 10)
	add_child(lado)
	_interface.append(lado)
	lado.add_child(_redondo(Icones.MIRA, _onde_estou, AZUL))
	lado.add_child(_redondo(Icones.MAIS, func() -> void: _zoom_em(1.6, size * 0.5)))
	lado.add_child(_redondo(Icones.MENOS, func() -> void: _zoom_em(1.0 / 1.6, size * 0.5)))
	# cartão do lugar escolhido (ou da rota), embaixo à esquerda
	_cartao = PanelContainer.new()
	_cartao.anchor_top = 1.0
	_cartao.anchor_bottom = 1.0
	_cartao.offset_left = 16
	_cartao.offset_right = 16 + 500
	_cartao.offset_top = -16
	_cartao.offset_bottom = -16
	_cartao.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_cartao.custom_minimum_size.x = 500
	_cartao.add_theme_stylebox_override("panel", _estilo(Color.WHITE, 18, 10, Color.TRANSPARENT, 16.0))
	_cartao.hide()
	add_child(_cartao)
	_interface.append(_cartao)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_cartao.add_child(h)
	_cartao_icone = Control.new()
	_cartao_icone.custom_minimum_size = Vector2(48, 48)
	_cartao_icone.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_cartao_icone.draw.connect(func() -> void: Icones.bolinha(_cartao_icone, Vector2(24, 24), 20.0, _cartao_desenho[0], _cartao_desenho[1]))
	h.add_child(_cartao_icone)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	h.add_child(v)
	_cartao_nome = Label.new()
	_cartao_nome.add_theme_font_override("font", _negrito)
	_cartao_nome.add_theme_font_size_override("font_size", 22)
	_cartao_nome.add_theme_color_override("font_color", TEXTO)
	_cartao_nome.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cartao_nome.custom_minimum_size.x = 50
	v.add_child(_cartao_nome)
	_cartao_sub = Label.new()
	_cartao_sub.add_theme_font_size_override("font_size", 16)
	_cartao_sub.add_theme_color_override("font_color", TEXTO_2)
	_cartao_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cartao_sub.custom_minimum_size.x = 50
	v.add_child(_cartao_sub)
	var botoes := HBoxContainer.new()
	botoes.add_theme_constant_override("separation", 10)
	v.add_child(botoes)
	_botao_rota = _pilula("Rotas", Icones.ROTA, true, _rota)
	_botao_ir = _pilula("Ir agora", Icones.MOTO, true, fechar)
	_botao_limpar = _pilula("Limpar rota", Icones.FECHAR, false, func() -> void:
		mapa.limpar_rota()
		_atualizar())
	for b in [_botao_rota, _botao_ir, _botao_limpar]:
		botoes.add_child(b)
	_cartao_fechar = _icone_plano(Icones.FECHAR, func() -> void: _escolher({}, false))
	h.add_child(_cartao_fechar)


func _onde_estou() -> void:
	_centro = _px(moto.global_position)
	_atualizar()


func _atualizar_cartao() -> void:
	var rota: bool = mapa.caminho.size() > 1
	_cartao.visible = not _escolhido.is_empty() or rota
	if not _escolhido.is_empty():
		var d := Vector2(moto.global_position.x, moto.global_position.z).distance_to(_escolhido.pos)
		_cartao_nome.text = _escolhido.nome
		_cartao_sub.text = (_escolhido.sub + "  ·  " if _escolhido.sub != "" else "") + _distancia(d) + " de você"
		_cartao_desenho = [_escolhido.icone, _escolhido.cor]
	elif rota:
		var total := 0.0
		for k in range(1, mapa.caminho.size()):
			total += mapa.caminho[k].distance_to(mapa.caminho[k - 1])
		_cartao_nome.text = "Rota até " + (mapa.nome_destino if mapa.nome_destino != "" else "o ponto marcado")
		_cartao_sub.text = _distancia(total) + " pelas ruas  ·  siga a linha azul no GPS"
		_cartao_desenho = [Icones.ROTA, AZUL]
	_botao_rota.visible = not _escolhido.is_empty()
	_botao_ir.visible = _escolhido.is_empty() and rota
	_botao_limpar.visible = _escolhido.is_empty() and rota
	_cartao_fechar.visible = not _escolhido.is_empty()
	_cartao_icone.queue_redraw()
	_cartao.reset_size()


func _rota() -> void:
	var nome: String = _escolhido.nome if _escolhido.icone != Icones.MARCADOR else ""
	if mapa.tracar_rota(moto.global_position, _escolhido.pos, nome):
		_escolhido = {}
		_atualizar()
	else:
		_cartao_sub.text = "Não achei caminho pelas ruas até aqui"


func _filtrar(ramo: String) -> void:
	_filtro = "" if _filtro == ramo else ramo
	_pintar_chips()
	if _filtro != "":
		_zoom = minf(_zoom, 1.6) # de longe, pra ver onde ficam todos
	_atualizar()


func _pintar_chips() -> void:
	for ramo: String in _chips:
		var b: Button = _chips[ramo]
		var ativo := ramo == _filtro
		var e := _estilo(Color("#e8f0fe") if ativo else Color.WHITE, 18, 3, AZUL if ativo else Color("#dadce0"), 9.0)
		e.content_margin_left = 12
		e.content_margin_right = 14
		for estado in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
			b.add_theme_stylebox_override(estado, e)
		for cor in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(cor, Color("#1967d2") if ativo else TEXTO)


func _pesquisar(texto: String) -> void:
	_apagar.visible = texto != ""
	for f in _lista.get_children():
		f.queue_free()
	var q := Icones.normalizar(texto.strip_edges())
	var eu := Vector2(moto.global_position.x, moto.global_position.z)
	var achados: Array[Dictionary] = []
	if q == "":
		_titulo_lista("Lugares do jogo")
		achados.assign(_fixos)
	else:
		var palavras := q.split(" ", false)
		for grupo: Array[Dictionary] in [_fixos, _lojas, _nomes_ruas]:
			for l in grupo:
				if Array(palavras).all(func(p: String) -> bool: return l.busca.contains(p)):
					achados.append(l)
		# quem começa com o que foi digitado vem antes; depois, os mais perto
		achados.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ia: bool = a.busca.begins_with(q)
			var ib: bool = b.busca.begins_with(q)
			if ia != ib:
				return ia
			return eu.distance_squared_to(a.pos) < eu.distance_squared_to(b.pos))
		achados.resize(mini(achados.size(), 7))
		if achados.is_empty():
			_titulo_lista("Nada encontrado com \"%s\"" % texto.strip_edges())
	for l in achados:
		var b := Button.new()
		b.text = "%s   ·   %s" % [_curto(l.nome), _distancia(eu.distance_to(l.pos))]
		b.icon = Icones.textura(l.icone)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(380, 48)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_constant_override("icon_max_width", 24)
		b.add_theme_constant_override("h_separation", 12)
		var normal := _estilo(Color.WHITE, 8, 0, Color.TRANSPARENT, 10.0)
		var cima := _estilo(Color("#f1f3f4"), 8, 0, Color.TRANSPARENT, 10.0)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("focus", normal)
		b.add_theme_stylebox_override("hover", cima)
		b.add_theme_stylebox_override("pressed", cima)
		for cor in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(cor, TEXTO)
		for cor in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			b.add_theme_color_override(cor, l.cor)
		b.pressed.connect(_escolher.bind(l))
		_lista.add_child(b)
	_caixa_lista.show()
	_caixa_lista.reset_size()


func _titulo_lista(texto: String) -> void:
	var t := Label.new()
	t.text = texto
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_color_override("font_color", TEXTO_2)
	var margem := MarginContainer.new()
	margem.add_theme_constant_override("margin_left", 12)
	margem.add_theme_constant_override("margin_top", 6)
	margem.add_theme_constant_override("margin_bottom", 4)
	margem.add_child(t)
	_lista.add_child(margem)


func _distancia(m: float) -> String:
	if m < 1000.0:
		return "%d m" % (roundi(m / 10.0) * 10)
	return ("%.1f km" % (m / 1000.0)).replace(".", ",")


func _estilo(cor: Color, raio: int, sombra: int, borda: Color, margem: float) -> StyleBoxFlat:
	var e := StyleBoxFlat.new()
	e.bg_color = cor
	e.set_corner_radius_all(raio)
	e.anti_aliasing = true
	e.set_content_margin_all(margem)
	if sombra > 0:
		e.shadow_size = sombra
		e.shadow_color = Color(0, 0, 0, 0.18)
		e.shadow_offset = Vector2(0, 2)
	if borda.a > 0.0:
		e.border_color = borda
		e.set_border_width_all(1)
	return e


## Botão branco redondo com sombra (voltar, zoom, onde estou).
func _redondo(icone: int, acao: Callable, cor := TEXTO_2) -> Button:
	var b := Button.new()
	b.icon = Icones.textura(icone)
	b.custom_minimum_size = Vector2(54, 54)
	b.focus_mode = Control.FOCUS_NONE
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 28)
	var e := _estilo(Color.WHITE, 27, 6, Color.TRANSPARENT, 0.0)
	var apertado := _estilo(Color("#f1f3f4"), 27, 6, Color.TRANSPARENT, 0.0)
	b.add_theme_stylebox_override("normal", e)
	b.add_theme_stylebox_override("hover", e)
	b.add_theme_stylebox_override("focus", e)
	b.add_theme_stylebox_override("pressed", apertado)
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, cor)
	b.pressed.connect(acao)
	return b


func _icone_plano(icone: int, acao: Callable) -> Button:
	var b := Button.new()
	b.icon = Icones.textura(icone)
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(44, 44)
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 22)
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, TEXTO_2)
	b.pressed.connect(acao)
	return b


## Botão de pílula do cartão: azul cheio (ação principal) ou branco com borda.
func _pilula(texto: String, icone: int, cheio: bool, acao: Callable) -> Button:
	var b := Button.new()
	b.text = texto
	b.icon = Icones.textura(icone)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_constant_override("icon_max_width", 20)
	b.add_theme_constant_override("h_separation", 8)
	var e := _estilo(AZUL if cheio else Color.WHITE, 20, 0, Color.TRANSPARENT if cheio else Color("#dadce0"), 9.0)
	e.content_margin_left = 16
	e.content_margin_right = 18
	var apertado := e.duplicate() as StyleBoxFlat
	apertado.bg_color = AZUL.darkened(0.15) if cheio else Color("#f1f3f4")
	for estado in ["normal", "hover", "focus"]:
		b.add_theme_stylebox_override(estado, e)
	b.add_theme_stylebox_override("pressed", apertado)
	var frente := Color.WHITE if cheio else AZUL
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "icon_normal_color",
			"icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, frente)
	b.pressed.connect(acao)
	return b


func _unhandled_input(evento: InputEvent) -> void:
	if visible and evento.is_action_pressed("ui_cancel"):
		fechar()
		get_viewport().set_input_as_handled()
