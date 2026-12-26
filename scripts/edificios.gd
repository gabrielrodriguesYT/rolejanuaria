extends RefCounted
## Prédios de Januária modelados pelas fotos do Google Maps, no lugar do contorno genérico (scripts/mapa.gd pula a
## casa e mantém a placa da loja):
## - Prefeitura (Pça. Artur Bernardes): térrea comprida, branca, com barrado azul e friso azul na platibanda;
## - Catedral Nossa Senhora das Dores: paredes de tijolo, venezianas brancas e a torre-agulha de concreto na frente;
## - Hospital Municipal (R. Cel. Serrão): dois andares brancos com a fachada de cima azul e o nome;
## - Mercado Municipal: galpão de pé-direito alto, creme, barrado vermelho-terra, cornija e telhado de zinco;
## - Supermercado Bom Preço: térreo de granito cinza, faixa grafite do letreiro e andar de cima branco;
## - Supermercados BH: galpão com a fachada azul do letreiro;
## - Igreja de Nossa Senhora do Rosário (Brejo do Amparo, 1688, tombada pelo IEPHA): caiada de branco, torre única à
##   esquerda com coroamento piramidal de pedra, frontão triangular com cruz, porta e janela do coro de madeira, varanda
##   lateral de esteios e o cruzeiro de madeira no adro de terra (pelas fotos; ali não tem Street View).

const Malha := preload("res://scripts/malha.gd")
const ARQUIVO_PRACAS := "res://dados/januaria/lugares.json"


static func montar(mapa: Node3D) -> Node3D:
	var no := Node3D.new()
	no.name = "Edificios"
	var achados := {}
	for nome: String in ["Prefeitura Municipal de Januária", "Hospital Municipal de Januária", "Mercado Municipal de Januária",
			"Supermercado Bom Preço", "Supermercados BH", "Catedral Nossa Senhora das Dores"]:
		achados[nome] = _casa_de(mapa, nome)
	# a prefeitura e o hospital estão marcados no lugar errado no OSM/Overture: casas conferidas no satélite
	achados["Prefeitura Municipal de Januária"] = 3327
	achados["Hospital Municipal de Januária"] = 4610
	var g := {paredes = Malha.new(), tinta = Malha.new(), telhas = Malha.new(), zinco = Malha.new(), laje = Malha.new()}
	_prefeitura(mapa, g, no, achados["Prefeitura Municipal de Januária"])
	_hospital(mapa, g, no, achados["Hospital Municipal de Januária"])
	_mercado(mapa, g, no, achados["Mercado Municipal de Januária"])
	_bom_preco(mapa, g, achados["Supermercado Bom Preço"])
	_bh(mapa, g, achados["Supermercados BH"])
	_catedral(mapa, g, no)
	_rosario(mapa, no)
	var mesh := ArrayMesh.new()
	g.paredes.gravar(mesh, mapa.mat_parede, true)
	g.tinta.gravar(mesh, mapa.mat_tinta)
	g.telhas.gravar(mesh, mapa.mat_telha)
	g.zinco.gravar(mesh, mapa.mat_zinco)
	g.laje.gravar(mesh, mapa.mat_concreto)
	var mi := MeshInstance3D.new()
	mi.name = "Predios"
	mi.mesh = mesh
	no.add_child(mi)
	return no


## A casa (índice em casas.bin) do estabelecimento com esse nome; a maior, se tiver mais de uma.
static func _casa_de(mapa: Node3D, nome: String) -> int:
	var melhor := -1
	var area := 0.0
	for lista: Array in mapa._estabelecimentos.values():
		for e: Array in lista:
			var k := int(e[2])
			var a: float = mapa.casas[k * mapa.CC + 3] * mapa.casas[k * mapa.CC + 4]
			if e[0] == nome and a > area:
				area = a
				melhor = k
	return melhor


## Medidas da casa k: centro, eixos (ez aponta pros fundos; a frente fica em -ez), largura, fundo e chão.
static func _medidas(mapa: Node3D, k: int) -> Dictionary:
	var o: int = k * mapa.CC
	var c := Vector3(mapa.casas[o], 0, mapa.casas[o + 1])
	var bs := Basis(Vector3.UP, mapa.casas[o + 2])
	var w: float = mapa.casas[o + 3]
	var d: float = mapa.casas[o + 4]
	var cantos := [c + (-bs.x * w - bs.z * d) * 0.5, c + (bs.x * w - bs.z * d) * 0.5, c + (bs.x * w + bs.z * d) * 0.5, c + (-bs.x * w + bs.z * d) * 0.5]
	var piso := INF
	for p: Vector3 in cantos:
		piso = minf(piso, mapa.chao(p.x, p.z))
	return {c = c, ex = bs.x, ez = bs.z, w = w, d = d, giro = mapa.casas[o + 2], cantos = cantos, piso = piso}


## As quatro paredes de y0 a y1 (estilo da frente e dos outros lados, do shaders/parede.gdshader).
static func _paredes(g: Dictionary, m: Dictionary, y1: float, cor: Color, frente: float, lados: float, semente := 0.0) -> void:
	var y0: float = m.piso - 0.4
	for f in 4:
		var a: Vector3 = m.cantos[f]
		var b: Vector3 = m.cantos[(f + 1) % 4]
		var largura := a.distance_to(b)
		var normal := Vector3.UP.cross(b - a).normalized()
		var uvs := [Vector2(0, y0 - m.piso), Vector2(largura, y0 - m.piso), Vector2(largura, y1 - m.piso), Vector2(0, y1 - m.piso)]
		g.paredes.quad(Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, y1, b.z), Vector3(a.x, y1, a.z), normal, cor, uvs,
			Vector2(frente if f == 0 else lados, semente))


## Faixa saliente em volta do prédio (barrado, friso, cornija): de y0 a y1, `fora` metros pra fora da parede.
static func _faixa(g: Dictionary, m: Dictionary, y0: float, y1: float, fora: float, cor: Color, so_frente := false) -> void:
	for f in (1 if so_frente else 4):
		var a: Vector3 = m.cantos[f]
		var b: Vector3 = m.cantos[(f + 1) % 4]
		var normal := Vector3.UP.cross(b - a).normalized()
		var meio := (a + b) * 0.5 + normal * fora * 0.5
		var giro := atan2(-(b - a).z, (b - a).x)
		g.tinta.caixa(Vector3(meio.x, (y0 + y1) * 0.5, meio.z), Vector3(a.distance_to(b) * 0.5 + fora, (y1 - y0) * 0.5, fora * 0.5), giro, cor.srgb_to_linear())


static func _laje(g: Dictionary, m: Dictionary, y: float) -> void:
	g.laje.quad(m.cantos[0] + Vector3.UP * y, m.cantos[1] + Vector3.UP * y, m.cantos[2] + Vector3.UP * y, m.cantos[3] + Vector3.UP * y,
		Vector3.UP, Color(0.62, 0.6, 0.57).srgb_to_linear())


## Telhado de quatro águas (malha de telha ou de zinco), com beiral.
static func _telhado(malha: Malha, m: Dictionary, y: float, beiral: float, inclinacao: float, cor: Color) -> void:
	var w2: float = m.w * 0.5 + beiral
	var d2: float = m.d * 0.5 + beiral
	var p := func(sx: float, sz: float, sy: float) -> Vector3: return m.c + m.ex * sx + m.ez * sz + Vector3.UP * (y + sy)
	var sobe: float = minf(w2, d2) * inclinacao
	var curto := minf(w2, d2)
	var ex: Vector3 = m.ex
	var ez: Vector3 = m.ez
	if w2 >= d2:
		var r0: Vector3 = p.call(-(w2 - curto), 0.0, sobe)
		var r1: Vector3 = p.call(w2 - curto, 0.0, sobe)
		malha.quad(p.call(-w2, -d2, 0.0), p.call(w2, -d2, 0.0), r1, r0, (-ez + Vector3.UP).normalized(), cor)
		malha.quad(p.call(-w2, d2, 0.0), p.call(w2, d2, 0.0), r1, r0, (ez + Vector3.UP).normalized(), cor.darkened(0.08))
		malha.tri(p.call(-w2, -d2, 0.0), p.call(-w2, d2, 0.0), r0, (-ex + Vector3.UP).normalized(), cor.darkened(0.04))
		malha.tri(p.call(w2, -d2, 0.0), p.call(w2, d2, 0.0), r1, (ex + Vector3.UP).normalized(), cor.darkened(0.04))
	else:
		var r0: Vector3 = p.call(0.0, -(d2 - curto), sobe)
		var r1: Vector3 = p.call(0.0, d2 - curto, sobe)
		malha.quad(p.call(-w2, -d2, 0.0), p.call(-w2, d2, 0.0), r1, r0, (-ex + Vector3.UP).normalized(), cor)
		malha.quad(p.call(w2, -d2, 0.0), p.call(w2, d2, 0.0), r1, r0, (ex + Vector3.UP).normalized(), cor.darkened(0.08))
		malha.tri(p.call(-w2, -d2, 0.0), p.call(w2, -d2, 0.0), r0, (-ez + Vector3.UP).normalized(), cor.darkened(0.04))
		malha.tri(p.call(-w2, d2, 0.0), p.call(w2, d2, 0.0), r1, (ez + Vector3.UP).normalized(), cor.darkened(0.04))


## Letreiro de texto colado na frente, centrado, a `altura` metros do chão.
static func _letreiro(no: Node3D, m: Dictionary, texto: String, altura: float, tamanho: int, cor: Color) -> void:
	var l := Label3D.new()
	l.text = texto
	l.font_size = tamanho
	l.pixel_size = 0.01
	l.outline_size = 0
	l.modulate = cor
	l.double_sided = false
	var frente: Vector3 = m.c - m.ez * (m.d * 0.5 + 0.12)
	l.position = Vector3(frente.x, m.piso + altura, frente.z)
	l.rotation.y = m.giro + PI
	l.visibility_range_end = 250.0
	no.add_child(l)


# ---------- prédios ----------

static func _prefeitura(mapa: Node3D, g: Dictionary, no: Node3D, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = false
	var m := _medidas(mapa, k)
	var topo: float = m.piso + 5.2
	var branco := Color(0.95, 0.95, 0.93).srgb_to_linear()
	_paredes(g, m, topo + 0.9, branco, 0.0, 3.0, 11.0)
	var azul := Color(0.12, 0.3, 0.62)
	_faixa(g, m, m.piso + 3.1, topo + 0.85, 0.03, Color(0.95, 0.95, 0.93)) # parede lisa acima das janelas (é térrea)
	_faixa(g, m, m.piso - 0.3, m.piso + 0.8, 0.05, azul) # barrado azul
	_faixa(g, m, topo + 0.15, topo + 0.6, 0.04, azul) # friso azul da platibanda
	_faixa(g, m, topo + 0.85, topo + 1.0, 0.12, Color(0.95, 0.95, 0.93)) # capa da platibanda
	_laje(g, m, topo)
	_letreiro(no, m, "PREFEITURA MUNICIPAL DE JANUÁRIA", 4.75, 48, Color(0.1, 0.25, 0.55))


static func _hospital(mapa: Node3D, g: Dictionary, no: Node3D, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = false
	var m := _medidas(mapa, k)
	var topo: float = m.piso + 7.2
	_paredes(g, m, topo + 0.6, Color(0.95, 0.95, 0.95).srgb_to_linear(), 2.0, 3.0, 5.0)
	var azul := Color(0.1, 0.35, 0.72)
	_faixa(g, m, m.piso + 3.4, topo + 0.6, 0.15, azul, true) # fachada de cima azul
	_faixa(g, m, m.piso + 3.2, m.piso + 3.4, 0.6, Color(0.9, 0.9, 0.9), true) # marquise
	_laje(g, m, topo)
	_letreiro(no, m, "HOSPITAL MUNICIPAL DE JANUÁRIA", 6.2, 64, Color.WHITE)
	var frente: Vector3 = m.c - m.ez * (m.d * 0.5 + 0.2) + m.ex * (m.w * 0.35) # cruz vermelha na fachada azul
	var vermelho := Color(0.85, 0.1, 0.1).srgb_to_linear()
	g.tinta.caixa(frente + Vector3.UP * (m.piso + 4.8), Vector3(0.6, 0.18, 0.05), m.giro, vermelho)
	g.tinta.caixa(frente + Vector3.UP * (m.piso + 4.8), Vector3(0.18, 0.6, 0.05), m.giro, vermelho)


static func _mercado(mapa: Node3D, g: Dictionary, no: Node3D, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = false
	var m := _medidas(mapa, k)
	var topo: float = m.piso + 6.0
	_paredes(g, m, topo + 1.0, Color(0.9, 0.85, 0.72).srgb_to_linear(), 1.0, 1.0, 21.0)
	_faixa(g, m, m.piso - 0.3, m.piso + 1.2, 0.05, Color(0.62, 0.28, 0.2)) # barrado vermelho-terra
	_faixa(g, m, topo + 0.2, topo + 0.5, 0.18, Color(0.88, 0.83, 0.7)) # cornija
	_faixa(g, m, topo + 0.9, topo + 1.05, 0.1, Color(0.88, 0.83, 0.7))
	_telhado(g.zinco, m, topo + 0.4, -0.3, 0.18, Color.WHITE)
	_letreiro(no, m, "MERCADO MUNICIPAL", 6.6, 80, Color(0.45, 0.2, 0.12))


static func _bom_preco(mapa: Node3D, g: Dictionary, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = true
	var m := _medidas(mapa, k)
	var topo: float = m.piso + 8.0
	_paredes(g, m, topo + 0.6, Color(0.95, 0.95, 0.94).srgb_to_linear(), 2.0, 3.0, 3.0)
	_faixa(g, m, m.piso - 0.3, m.piso + 3.0, 0.12, Color(0.55, 0.55, 0.55), true) # granito do térreo
	_faixa(g, m, m.piso + 3.0, m.piso + 4.4, 0.3, Color(0.15, 0.16, 0.18), true) # faixa grafite do letreiro
	_laje(g, m, topo)


static func _bh(mapa: Node3D, g: Dictionary, k: int) -> void:
	if k < 0:
		return
	var m := _medidas(mapa, k)
	var o: int = k * mapa.CC
	var alto: float = m.piso + mapa.casas[o + 5]
	_faixa(g, m, alto - 2.2, alto + 0.8, 0.25, Color(0.0, 0.3, 0.62), true) # fachada azul do letreiro
	_faixa(g, m, m.piso + 3.2, m.piso + 3.5, 1.8, Color(0.0, 0.3, 0.62), true) # marquise da entrada


## Catedral: no contorno da igreja do OSM perto da praça Artur Bernardes; a torre fica no lado que dá pra praça.
static func _catedral(mapa: Node3D, g: Dictionary, no: Node3D) -> void:
	var alvo := Vector2(14, 137)
	var k := -1
	for i in mapa.predios.size():
		if int(mapa.predios[i][2]) == 1 and mapa._centro(mapa.predios[i][0]).distance_to(alvo) < 15.0:
			k = i
	if k < 0:
		return
	mapa.predios_especiais[k] = true
	var caixa: Array = mapa._caixa_minima(mapa.predios[k][0])
	var c := Vector3(caixa[0].x, 0, caixa[0].y)
	var bs := Basis(Vector3.UP, caixa[1])
	var meia: Vector2 = caixa[2]
	var ex := bs.x
	var ez := bs.z
	if meia.x > meia.y: # ez no sentido comprido (da porta pro altar)
		var t := ex
		ex = ez
		ez = t
		meia = Vector2(meia.y, meia.x)
	var praca := alvo
	if FileAccess.file_exists(ARQUIVO_PRACAS):
		for l: Array in JSON.parse_string(FileAccess.get_file_as_string(ARQUIVO_PRACAS)):
			if l[1] == "Praça Artur Bernardes":
				praca = Vector2.ZERO
				for q in l[2]:
					praca += Vector2(q[0], q[1])
				praca /= l[2].size()
	if ez.dot(Vector3(praca.x - c.x, 0, praca.y - c.z)) > 0.0:
		ez = -ez # a frente (-ez) olha pra praça
		ex = -ex
	var m := {c = c, ex = ex, ez = ez, w = meia.x * 2.0, d = meia.y * 2.0, giro = atan2(ex.z, ex.x) * -1.0,
		cantos = [c + (-ex * meia.x - ez * meia.y), c + (ex * meia.x - ez * meia.y), c + (ex * meia.x + ez * meia.y), c + (-ex * meia.x + ez * meia.y)]}
	var piso := INF
	for p: Vector3 in m.cantos:
		piso = minf(piso, mapa.chao(p.x, p.z))
	m.piso = piso
	var topo := piso + 11.0
	_paredes(g, m, topo, Color(1, 1, 1, 0.0), 3.0, 3.0) # alfa 0: tijolo aparente
	_telhado(g.telhas, m, topo, 0.6, 0.35, Color(0.85, 0.82, 0.8).srgb_to_linear())
	var creme := Color(0.9, 0.86, 0.76)
	for f in [0, 1, 3]: # venezianas brancas: réguas deitadas no alto das paredes
		var a: Vector3 = m.cantos[f]
		var b: Vector3 = m.cantos[(f + 1) % 4]
		var normal := Vector3.UP.cross(b - a).normalized()
		var meio := (a + b) * 0.5 + normal * 0.08
		for r in 7:
			g.tinta.caixa(Vector3(meio.x, piso + 6.0 + r * 0.55, meio.z), Vector3(a.distance_to(b) * 0.42, 0.06, 0.08),
				-atan2((b - a).z, (b - a).x), Color(0.93, 0.93, 0.9).srgb_to_linear())
	# pilares creme na frente e a torre-agulha: prisma de base triangular afinando até a ponta, com as quinas marrons
	var frente: Vector3 = c - ez * meia.y
	for s: float in [-1.0, -0.33, 0.33, 1.0]:
		var p := frente + ex * meia.x * 0.9 * s - ez * 0.3
		g.tinta.caixa(Vector3(p.x, piso + 2.6, p.z), Vector3(0.35, 3.0, 0.35), m.giro, creme.srgb_to_linear())
	var base := frente - ez * 2.0
	var alto := 26.0
	var pontos := [base - ex * 2.2, base + ex * 2.2, base + ez * 1.6]
	var ponta := base + ez * 0.3 + Vector3.UP * (piso + alto)
	for i in 3:
		var a: Vector3 = pontos[i] + Vector3.UP * (piso - 0.3)
		var b: Vector3 = pontos[(i + 1) % 3] + Vector3.UP * (piso - 0.3)
		var normal: Vector3 = (a + b) * 0.5 - (pontos[0] + pontos[1] + pontos[2]) / 3.0
		normal.y = 0.0
		g.tinta.tri(a, b, ponta, normal.normalized(), creme.srgb_to_linear() if i == 0 else creme.darkened(0.08).srgb_to_linear())
	for i in [0, 1]: # as quinas marrons da frente, inclinadas da base até a ponta
		var a: Vector3 = pontos[i] + Vector3.UP * piso
		var lado := (ponta - a).normalized().cross(-ez).normalized() * 0.18
		g.tinta.quad(a - lado - ez * 0.02, a + lado - ez * 0.02, ponta + lado * 0.2, ponta - lado * 0.2, -ez, Color(0.45, 0.28, 0.18).srgb_to_linear())
	mapa.parede(base.x, base.z, m.giro, 2.2, 1.0)
	g.tinta.caixa(ponta + Vector3.UP * 1.0, Vector3(0.08, 1.0, 0.08), m.giro, creme.srgb_to_linear()) # cruz na ponta
	g.tinta.caixa(ponta + Vector3.UP * 1.3, Vector3(0.45, 0.08, 0.08), m.giro, creme.srgb_to_linear())


## Igreja do Rosário: a fachada olha pro sul, pra estrada de terra; a torre fica à esquerda de quem olha a fachada.
const ROSARIO := Vector2(-3191.0, -6133.0) # -15,432909 -44,391746 (Google Maps)


static func _rosario(mapa: Node3D, no: Node3D) -> void:
	# malha própria: longe do centro, numa malha só com os outros prédios o corte por distância a esconderia
	var g := {paredes = Malha.new(), tinta = Malha.new(), telhas = Malha.new(), laje = Malha.new()}
	var c := ROSARIO
	var piso: float = mapa.chao(c.x, c.y + 11.0) # o chão na porta
	var baixo := INF
	for d: Vector2 in [Vector2(-8, -12), Vector2(8, -12), Vector2(-8, 12), Vector2(8, 12)]:
		baixo = minf(baixo, mapa.chao(c.x + d.x, c.y + d.y))
	var b := baixo - piso - 0.4 # as paredes descem até abaixo do chão mais baixo: nada fica no ar
	var P := func(x: float, y: float, z: float) -> Vector3: return Vector3(c.x + x, piso + y, c.y + z)
	var caiado := Color(0.95, 0.94, 0.9).srgb_to_linear()
	var pedra := Color(0.5, 0.49, 0.46).srgb_to_linear()
	var madeira := Color(0.33, 0.2, 0.11).srgb_to_linear()
	var escuro := Color(0.06, 0.05, 0.05).srgb_to_linear()
	var telha := Color(0.6, 0.34, 0.24).srgb_to_linear()
	# nave: 9 x 22 m, paredes de 7,5 m, frontão triangular na frente e atrás
	g.paredes.caixa(P.call(0, (b + 7.5) * 0.5, 0), Vector3(4.5, (7.5 - b) * 0.5, 11.0), 0.0, caiado)
	for z: float in [11.0, -11.0]:
		var n := Vector3(0, 0, signf(z))
		g.paredes.tri(P.call(-4.5, 7.5, z), P.call(4.5, 7.5, z), P.call(0, 10.8, z), n, caiado)
	g.paredes.caixa(P.call(0, 7.6, 11.08), Vector3(4.7, 0.14, 0.12), 0.0, caiado.darkened(0.06)) # cornija
	g.tinta.caixa(P.call(0, 11.45, 11.0), Vector3(0.07, 0.6, 0.07), 0.0, pedra) # cruz do frontão
	g.tinta.caixa(P.call(0, 11.65, 11.0), Vector3(0.32, 0.07, 0.07), 0.0, pedra)
	# telhado de duas águas, com beiral
	for s: float in [-1.0, 1.0]:
		var n := Vector3(s * 0.69, 0.72, 0).normalized()
		g.telhas.quad(P.call(s * 5.2, 7.25, -11.6), P.call(s * 5.2, 7.25, 11.25), P.call(0, 10.85, 11.25), P.call(0, 10.85, -11.6), n, telha.darkened(0.06 if s > 0 else 0.0))
	# porta e janela do coro (madeira), janelas da nave dos dois lados
	g.tinta.caixa(P.call(0, 1.8, 11.04), Vector3(1.0, 1.8, 0.05), 0.0, madeira)
	g.tinta.caixa(P.call(0, 3.75, 11.04), Vector3(1.15, 0.12, 0.06), 0.0, pedra) # verga
	g.tinta.caixa(P.call(0, 5.6, 11.04), Vector3(0.6, 0.8, 0.05), 0.0, madeira)
	for s: float in [-1.0, 1.0]:
		for z: float in [-7.0, -1.0, 5.0]:
			g.tinta.caixa(P.call(s * 4.53, 4.4, z), Vector3(0.05, 0.75, 0.5), 0.0, madeira)
	# torre à esquerda (oeste), encostada na nave, um pouco à frente: base quadrada, cornija e pirâmide de pedra
	var tx := -6.3
	var tz := 9.6
	g.paredes.caixa(P.call(tx, (b + 11.5) * 0.5, tz), Vector3(1.8, (11.5 - b) * 0.5, 1.8), 0.0, caiado)
	g.paredes.caixa(P.call(tx, 11.6, tz), Vector3(1.98, 0.14, 1.98), 0.0, caiado.darkened(0.06))
	var topo: Vector3 = P.call(tx, 15.2, tz)
	var cantos := [P.call(tx - 1.95, 11.74, tz - 1.95), P.call(tx + 1.95, 11.74, tz - 1.95), P.call(tx + 1.95, 11.74, tz + 1.95), P.call(tx - 1.95, 11.74, tz + 1.95)]
	for i in 4:
		var a: Vector3 = cantos[i]
		var d: Vector3 = cantos[(i + 1) % 4]
		var centro_base: Vector3 = P.call(tx, 11.74, tz)
		var n: Vector3 = ((a + d) * 0.5 - centro_base).normalized() + Vector3.UP * 0.6
		g.tinta.tri(a, d, topo, n.normalized(), pedra)
	g.tinta.caixa(topo + Vector3.UP * 0.45, Vector3(0.05, 0.45, 0.05), 0.0, pedra)
	for lado: Vector3 in [Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]: # aberturas do sino
		var meio: Vector3 = (P.call(tx, 10.0, tz) as Vector3) + lado * 1.82
		g.tinta.caixa(meio, Vector3(0.5 if lado.z != 0.0 else 0.03, 0.75, 0.03 if lado.z != 0.0 else 0.5), 0.0, escuro)
	g.tinta.caixa(P.call(tx, 5.8, tz + 1.82), Vector3(0.4, 0.6, 0.03), 0.0, madeira) # janelinha da torre
	# varanda do lado direito (leste): esteios de madeira e uma água de telha encostada na nave
	for z in range(-9, 10, 3):
		g.tinta.caixa(P.call(7.4, (b + 3.4) * 0.5, z), Vector3(0.1, (3.4 - b) * 0.5, 0.1), 0.0, madeira)
	g.telhas.quad(P.call(4.5, 5.2, -10.2), P.call(4.5, 5.2, 10.2), P.call(7.8, 3.35, 10.2), P.call(7.8, 3.35, -10.2), Vector3(0.49, 0.87, 0).normalized(), telha)
	# cruzeiro de madeira no adro, à frente e à esquerda
	var cz := Vector3(-3.5, 0, 19.0)
	g.laje.caixa(P.call(cz.x, 0.35, cz.z), Vector3(0.7, 0.35 - b * 0.5, 0.7), 0.0, pedra)
	g.tinta.caixa(P.call(cz.x, 4.2, cz.z), Vector3(0.12, 3.6, 0.12), 0.0, madeira.darkened(0.3))
	g.tinta.caixa(P.call(cz.x, 6.0, cz.z), Vector3(1.1, 0.12, 0.12), 0.0, madeira.darkened(0.3))
	mapa.parede(c.x, c.y, 0.0, 4.6, 11.1)
	mapa.parede(c.x + tx, c.y + tz, 0.0, 1.9, 1.9)
	mapa.parede(c.x + cz.x, c.y + cz.z, 0.0, 0.6, 0.6)
	mapa._sem_plantas.append([c + Vector2(0, 4), 0.0, 9.0, 17.0])
	var mesh := ArrayMesh.new()
	g.paredes.gravar(mesh, mapa.mat_parede, true)
	g.tinta.gravar(mesh, mapa.mat_tinta)
	g.telhas.gravar(mesh, mapa.mat_telha)
	g.laje.gravar(mesh, mapa.mat_concreto)
	var mi := MeshInstance3D.new()
	mi.name = "IgrejaRosario"
	mi.mesh = mesh
	no.add_child(mi)
