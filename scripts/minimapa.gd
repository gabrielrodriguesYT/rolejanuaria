extends Control
## GPS no canto da tela, no jeito do Google Maps: o mapa de Januária (dados/januaria/minimapa.png, 8 m por pixel)
## girando com a moto, a rota azul, os lugares do jogo, os jogadores e os estabelecimentos mais importantes por perto,
## com ícone e sem encavalar. Tocar abre o mapa grande (scripts/mapa_tela.gd).

const Icones := preload("res://scripts/icones_mapa.gd")
const Tela := preload("res://scripts/mapa_tela.gd")
const MPX := 8.0 # metros por pixel da imagem (igual a tools/osm/preparar.py)
const ESCALA := 1.6 # pixels da tela por pixel da imagem
const MAX_LOJAS := 12 # ícones de estabelecimento de uma vez no GPS

var mapa: Node3D
var moto: Node3D
var tela_grande: Control # scripts/mapa_tela.gd
var outros := {} # id -> moto dos outros jogadores no multijogador (scripts/jogo.gd)
var _imagem: Texture2D # minimapa.png da região (mapa.PASTA)
var _imagem_anexo: Texture2D # a estrada pro Bonito (mapa.anexo)
var _lojas: Array = [] # [px, ícone, cor, importância] de cada estabelecimento
var _falta := -1.0 # metros até o destino
var _conta := 0.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _gui_input(evento: InputEvent) -> void:
	var tocou: bool = (evento is InputEventScreenTouch or evento is InputEventMouseButton) and evento.pressed
	if tocou and tela_grande:
		tela_grande.abrir()
		accept_event()


func _process(delta: float) -> void:
	_conta -= delta
	if _conta <= 0.0 and mapa:
		_conta = 0.5 # a rota é conferida (e refeita, se saiu dela) duas vezes por segundo
		_falta = mapa.gps(moto.global_position)
		if _falta >= 0.0 and _falta < 25.0:
			mapa.limpar_rota() # chegou
			_falta = -1.0
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Tela.CHAO)
	if mapa == null or moto == null or mapa.nx == 0:
		return
	if _imagem == null:
		_imagem = load(mapa.PASTA + "minimapa.png")
		if not mapa.anexo.is_empty():
			_imagem_anexo = load(mapa.anexo.pasta + "minimapa.png")
	if _lojas.is_empty():
		for l in mapa.lojas:
			var c := Icones.classificar(l[1], l[2])
			_lojas.append([(l[0] - mapa.origem) / MPX, c[0], c[1], c[2]])
	var meio := size * 0.5
	var p := moto.global_position
	var rumo := moto.global_rotation.y # 0 = olhando pro norte (-z)
	var px := Vector2((p.x - mapa.origem.x) / MPX, (p.z - mapa.origem.y) / MPX) # pixel da moto na imagem
	draw_set_transform(meio, rumo, Vector2(ESCALA, ESCALA))
	if _imagem_anexo:
		var k: float = mapa.anexo.mpx / MPX
		draw_texture_rect(_imagem_anexo, Rect2((mapa.anexo.origem - mapa.origem) / MPX - px, _imagem_anexo.get_size() * k), false)
	draw_texture(_imagem, -px)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var na_tela := func(q: Vector2) -> Vector2: return meio + (q - px).rotated(rumo) * ESCALA
	if mapa.caminho.size() > 1:
		var linha := PackedVector2Array()
		for q in mapa.caminho:
			linha.append(na_tela.call((q - mapa.origem) / MPX))
		draw_polyline(linha, Color("#185abc"), 6.0, true)
		draw_polyline(linha, Color("#4285f4"), 4.0, true)
	# estabelecimentos: os mais importantes e mais perto primeiro, sem encostar um no outro
	var ocupados: Array[Rect2] = [Rect2(meio - Vector2(16, 16), Vector2(32, 32))]
	var alcance := size.length() * 0.5 / ESCALA
	var perto := _lojas.filter(func(l: Array) -> bool: return l[0].distance_to(px) < alcance)
	perto.sort_custom(func(a: Array, b: Array) -> bool:
		return a[3] * 100.0 - a[0].distance_to(px) > b[3] * 100.0 - b[0].distance_to(px))
	var postos := 0
	for l in perto:
		var t: Vector2 = na_tela.call(l[0])
		var r := Rect2(t - Vector2(10, 10), Vector2(20, 20))
		if not Rect2(Vector2.ZERO, size).encloses(r) or ocupados.any(func(o: Rect2) -> bool: return o.intersects(r)):
			continue
		ocupados.append(r)
		Icones.bolinha(self, t, 7.5, l[1], l[2])
		postos += 1
		if postos >= MAX_LOJAS:
			break
	# lugares do jogo e os outros jogadores: longe, ficam na borda apontando a direção
	var borda := size.x * 0.5 - 14.0
	for l: Array in Tela.LUGARES:
		if not mapa.marcos.has(l[0]):
			continue
		var m: Array = mapa.marcos[l[0]]
		var t: Vector2 = na_tela.call((Vector2(m[0], m[1]) - mapa.origem) / MPX) - meio
		if t.length() > borda:
			t = t.normalized() * borda
		Icones.bolinha(self, meio + t, 10.0, l[2], l[3])
	var fonte := get_theme_default_font()
	var rede := get_node("/root/Rede")
	for id in outros: # bolinha com o número
		var t: Vector2 = na_tela.call(Vector2((outros[id].global_position.x - mapa.origem.x) / MPX,
			(outros[id].global_position.z - mapa.origem.y) / MPX)) - meio
		if t.length() > borda:
			t = t.normalized() * borda
		draw_circle(meio + t, 11.5, Color.WHITE, true, -1.0, true)
		draw_circle(meio + t, 9.5, Color("#00a3d9"), true, -1.0, true)
		draw_string(fonte, meio + t + Vector2(-10, 5), str(rede.numeros.get(id, "?")), HORIZONTAL_ALIGNMENT_CENTER, 20, 14, Color.WHITE)
	# a moto: seta azul de navegação, sempre apontando pra cima
	draw_circle(meio, 18.0, Color(0.26, 0.52, 0.96, 0.18), true, -1.0, true)
	var seta := PackedVector2Array([Vector2(0, -12), Vector2(9, 9), Vector2(0, 4), Vector2(-9, 9)])
	var contorno := PackedVector2Array()
	for q in seta:
		contorno.append(meio + q * 1.35)
	draw_colored_polygon(contorno, Color.WHITE)
	for k in seta.size():
		seta[k] += meio
	draw_colored_polygon(seta, Tela.AZUL)
	if _falta >= 0.0:
		draw_rect(Rect2(0, size.y - 26, size.x, 26), Color(0.1, 0.45, 0.91, 0.92))
		var km := "%.1f km" % (_falta / 1000.0)
		draw_string(fonte, Vector2(6, size.y - 7), km, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 12, 15, Color.WHITE)
		var nome: String = mapa.nome_destino if mapa.nome_destino != "" else "Destino"
		if nome.length() > 15:
			nome = nome.left(14) + "…"
		draw_string(fonte, Vector2(6, size.y - 7), nome, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	else:
		draw_rect(Rect2(0, size.y - 22, size.x, 22), Color(1, 1, 1, 0.8))
		draw_string(fonte, Vector2(6, size.y - 6), "toque pra abrir o mapa", HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, 13, Tela.TEXTO_2)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35), false, 2.0)
