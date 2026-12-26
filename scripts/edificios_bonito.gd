extends RefCounted
## Prédios de Bonito de Minas modelados pelas fotos do Street View e do Google Maps (dez/2026), no lugar da casa
## genérica (como scripts/edificios.gd faz em Januária):
## - Escola Estadual Professor Henrique de Matos (Av. José Borges Monteiro): muro comprido branco em cima e chapisco
##   cinza embaixo com painéis pintados e concertina, portão azul aberto com a placa verde do nome e a faixa "escola de
##   tempo integral", a placa do governo de Minas; dentro, os pavilhões térreos de telha (blocos do satélite) e a quadra
##   coberta de zinco. Os pavilhões não aparecem da rua: branco com barrado azul é chute (o portão é azul).
## - Igreja Bom Jesus (praça): fachada branca de frontão com três vãos altos azul-escuros e a cruz.
## - Prefeitura: térrea branca com varanda de pilares e o letreiro.
## - Lojas com foto (FACHADAS): cor da parede, andares, toldo e o letreiro de verdade. As outras ficam com a casa
##   genérica e a placa do nome (scripts/mapa.gd).

const Edificios := preload("res://scripts/edificios.gd")
const Malha := preload("res://scripts/malha.gd")
const ESCOLA := "Escola Estadual Professor Henrique de Matos"
const PANO_PORTAO := Vector2(121.5, 21.5) # onde o Street View olha o portão (lat -15.32329, lon -44.75613)

## nome -> [parede, andares, letreiro, cor do texto, fundo do letreiro, toldo (ou Color(0,0,0,0)), galpão]
const FACHADAS := {
	"Comercial D e D": [Color(0.86, 0.86, 0.84), 1, "COMERCIAL D e D", Color(0.08, 0.25, 0.65), Color(0.96, 0.96, 0.96), Color(0, 0, 0, 0), true],
	"Supermix Araújo": [Color(0.95, 0.95, 0.93), 1, "SUPER ARAÚJO", Color(0.1, 0.25, 0.7), Color(0.97, 0.97, 0.97), Color(0.75, 0.1, 0.1), false],
	"Papelaria Brazão e Vieira": [Color(0.9, 0.87, 0.8), 1, "PAPELARIA BRAZÃO E VIEIRA", Color(0.1, 0.3, 0.6), Color(0.97, 0.96, 0.92), Color(0, 0, 0, 0), false],
	"Loja da Mary": [Color(0.86, 0.45, 0.55), 1, "Loja da Mary", Color(0.45, 0.25, 0.2), Color(0.97, 0.96, 0.94), Color(0, 0, 0, 0), false],
	"Elisa Closet": [Color(0.78, 0.12, 0.12), 1, "ELISA CLOSET", Color(1, 1, 1), Color(0.55, 0.06, 0.08), Color(0, 0, 0, 0), false],
	"Lojão Pague Menos": [Color(0.9, 0.85, 0.72), 2, "PAGUE MENOS", Color(0.98, 0.97, 0.94), Color(0.42, 0.3, 0.22), Color(0.55, 0.55, 0.55), false],
	"Comercial Araújo": [Color(0.95, 0.95, 0.93), 1, "COMERCIAL ARAÚJO", Color(0.8, 0.1, 0.1), Color(0.97, 0.97, 0.97), Color(0.1, 0.25, 0.65), false],
	"Donna Lis Boutique": [Color(0.92, 0.86, 0.74), 2, "Donna Lis Boutique", Color(0.75, 0.25, 0.5), Color(0.98, 0.93, 0.95), Color(0, 0, 0, 0), false],
	"Supermercado Cristo Rei": [Color(0.82, 0.82, 0.8), 1, "SUPERMERCADO CRISTO REI", Color(0.05, 0.45, 0.2), Color(0.96, 0.96, 0.95), Color(0, 0, 0, 0), false],
	"Farmax Popular": [Color(0.82, 0.12, 0.12), 1, "FARMAX POPULAR", Color(0.8, 0.08, 0.08), Color(0.98, 0.98, 0.98), Color(0, 0, 0, 0), false],
	"Bradesco": [Color(0.95, 0.95, 0.93), 2, "BRADESCO", Color(1, 1, 1), Color(0.8, 0.07, 0.15), Color(0.8, 0.07, 0.15), false],
	"Hotel Sertão Gerais": [Color(0.95, 0.95, 0.93), 2, "HOTEL SERTÃO GERAIS", Color(0.1, 0.2, 0.5), Color(0.97, 0.97, 0.97), Color(0.15, 0.35, 0.7), false],
}


static func montar(mapa: Node3D) -> Node3D:
	var no := Node3D.new()
	no.name = "EdificiosBonito"
	var g := {paredes = Malha.new(), tinta = Malha.new(), telhas = Malha.new(), zinco = Malha.new(), laje = Malha.new()}
	for nome: String in FACHADAS:
		var k := Edificios._casa_de(mapa, nome)
		if k >= 0:
			_loja(mapa, g, no, k, FACHADAS[nome])
	_igreja(mapa, g, no, Edificios._casa_de(mapa, "Igreja Bom Jesus"))
	_prefeitura(mapa, g, no, Edificios._casa_de(mapa, "Prefeitura Municipal"))
	_escola(mapa, g, no)
	var mesh := ArrayMesh.new()
	g.paredes.gravar(mesh, mapa.mat_parede, true)
	g.tinta.gravar(mesh, mapa.mat_tinta)
	g.telhas.gravar(mesh, mapa.mat_telha)
	g.zinco.gravar(mesh, mapa.mat_zinco)
	g.laje.gravar(mesh, mapa.mat_concreto)
	var mi := MeshInstance3D.new()
	mi.name = "Predios"
	mi.mesh = mesh
	mi.visibility_range_end = 900.0
	no.add_child(mi)
	return no


## Texto do tamanho que cabe na largura da frente.
static func _tamanho(texto: String, largura: float) -> int:
	return clampi(int(largura * 0.85 / (texto.length() * 0.0062)), 18, 70)


static func _loja(mapa: Node3D, g: Dictionary, no: Node3D, k: int, f: Array) -> void:
	mapa.casas_especiais[k] = false
	var m := Edificios._medidas(mapa, k)
	var andares: int = f[1]
	var topo: float = m.piso + (3.8 if andares == 1 else 6.6) + (1.6 if f[6] else 0.0)
	var cor: Color = f[0]
	Edificios._paredes(g, m, topo + 1.0, cor.srgb_to_linear(), 6.0 if f[6] else 1.0, 3.0, float(k % 97))
	if andares == 2: # laje entre os andares, saliente
		Edificios._faixa(g, m, m.piso + 3.25, m.piso + 3.45, 0.08, cor.darkened(0.12), true)
	var toldo: Color = f[5]
	if toldo.a > 0.0:
		Edificios._faixa(g, m, m.piso + 2.85, m.piso + 3.05, 1.0, toldo, true)
	Edificios._faixa(g, m, topo - 0.15, topo + 0.95, 0.1, f[4], true) # painel do letreiro
	Edificios._faixa(g, m, topo + 0.95, topo + 1.05, 0.12, cor.darkened(0.1)) # capa da platibanda
	if f[6]:
		Edificios._telhado(g.zinco, m, topo + 0.6, 0.0, 0.12, Color(0.62, 0.64, 0.66).srgb_to_linear())
	else:
		Edificios._laje(g, m, topo)
	Edificios._letreiro(no, m, f[2], topo - m.piso + 0.4, _tamanho(f[2], m.w), f[3])


## Igreja Bom Jesus: nave branca de 7 m com frontão, telhado de duas águas, três vãos altos azuis e a cruz.
static func _igreja(mapa: Node3D, g: Dictionary, no: Node3D, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = false
	var m := Edificios._medidas(mapa, k)
	var w2: float = m.w * 0.5
	var d2: float = m.d * 0.5
	var P := func(sx: float, y: float, sz: float) -> Vector3: return m.c + m.ex * sx + m.ez * sz + Vector3.UP * (m.piso + y)
	var branco := Color(0.96, 0.96, 0.94).srgb_to_linear()
	var azul := Color(0.1, 0.2, 0.45).srgb_to_linear()
	Edificios._paredes(g, m, m.piso + 7.0, branco, 3.0, 3.0, 5.0)
	var cume := 7.0 + w2 * 0.55
	for sz: float in [-d2, d2]: # frontões
		var n: Vector3 = m.ez * signf(sz)
		g.paredes.tri(P.call(-w2, 7.0, sz), P.call(w2, 7.0, sz), P.call(0.0, cume, sz), n, branco)
	for s: float in [-1.0, 1.0]:
		var n: Vector3 = (m.ex * s * 0.55 + Vector3.UP).normalized()
		g.telhas.quad(P.call(s * (w2 + 0.4), 6.8, -d2 - 0.3), P.call(s * (w2 + 0.4), 6.8, d2 + 0.3), P.call(0.0, cume + 0.05, d2 + 0.3),
			P.call(0.0, cume + 0.05, -d2 - 0.3), n, Color(0.6, 0.34, 0.24).srgb_to_linear())
	for sx: float in [-w2 * 0.55, 0.0, w2 * 0.55]: # porta no meio, janelas altas dos lados (arco simplificado)
		var alto := 4.2 if sx == 0.0 else 3.2
		var base := 0.0 if sx == 0.0 else 1.6
		g.tinta.caixa(P.call(sx, base + alto * 0.5, -d2 - 0.04), Vector3(0.75, alto * 0.5, 0.05), m.giro, azul)
		g.tinta.caixa(P.call(sx, base + alto + 0.1, -d2 - 0.05), Vector3(0.9, 0.1, 0.06), m.giro, branco.darkened(0.08))
	g.tinta.caixa(P.call(0.0, cume + 0.75, -d2), Vector3(0.07, 0.75, 0.07), m.giro, branco) # cruz
	g.tinta.caixa(P.call(0.0, cume + 1.0, -d2), Vector3(0.38, 0.07, 0.07), m.giro, branco)
	g.tinta.caixa(P.call(0.0, 7.1, -d2 - 0.05), Vector3(w2 + 0.1, 0.12, 0.08), m.giro, branco.darkened(0.06)) # cornija


## Prefeitura: térrea branca, varanda de pilares na frente, letreiro azul.
static func _prefeitura(mapa: Node3D, g: Dictionary, no: Node3D, k: int) -> void:
	if k < 0:
		return
	mapa.casas_especiais[k] = false
	var m := Edificios._medidas(mapa, k)
	var topo: float = m.piso + 3.8
	var branco := Color(0.95, 0.94, 0.9)
	Edificios._paredes(g, m, topo + 0.8, branco.srgb_to_linear(), 1.0, 3.0, 7.0)
	Edificios._faixa(g, m, m.piso - 0.3, m.piso + 0.6, 0.05, Color(0.75, 0.6, 0.45)) # barrado de pedra
	Edificios._faixa(g, m, topo, topo + 0.8, 1.8, branco, true) # laje da varanda, com a platibanda do letreiro
	Edificios._laje(g, m, topo + 0.8)
	var n := int(m.w / 3.5)
	for i in n + 1: # pilares da varanda
		var sx: float = -m.w * 0.5 + 0.3 + (m.w - 0.6) * i / maxf(n, 1)
		var p: Vector3 = m.c + m.ex * sx - m.ez * (m.d * 0.5 + 1.6)
		g.tinta.caixa(Vector3(p.x, m.piso + 1.9, p.z), Vector3(0.14, 1.95, 0.14), m.giro, branco.srgb_to_linear())
		mapa.parede(p.x, p.z, 0.0, 0.15, 0.15)
	var frente: Vector3 = m.c - m.ez * (m.d * 0.5 + 1.83)
	_texto(no, Vector3(frente.x, topo + 0.4, frente.z), m.giro + PI, "PREFEITURA MUNICIPAL DE BONITO DE MINAS",
		mini(_tamanho("PREFEITURA MUNICIPAL DE BONITO DE MINAS", m.w), 60), Color(0.1, 0.25, 0.55))


# ---------- escola ----------

static func _escola(mapa: Node3D, g: Dictionary, no: Node3D) -> void:
	var pts := PackedVector2Array()
	for l: Array in JSON.parse_string(FileAccess.get_file_as_string(mapa.PASTA + "lugares.json")):
		if l[0] == "escola" and l[1] == ESCOLA:
			for q in l[2]:
				pts.append(Vector2(q[0], q[1]))
	if pts.size() < 3:
		return
	var c := Vector2.ZERO
	for p in pts:
		c += p / pts.size()
	# muros do mapa dentro do terreno saem: a escola tem o muro dela
	for k in mapa.muros.size() / mapa.CM:
		var o: int = k * mapa.CM
		var meio := Vector2(mapa.muros[o] + mapa.muros[o + 2], mapa.muros[o + 1] + mapa.muros[o + 3]) * 0.5
		if Geometry2D.is_point_in_polygon(meio, pts) or _perto_da_borda(meio, pts, 2.0):
			mapa.muros_especiais[k] = true
			var dir := Vector2(mapa.muros[o + 2] - mapa.muros[o], mapa.muros[o + 3] - mapa.muros[o + 1])
			mapa.liberar(meio.x, meio.y, atan2(-dir.y, dir.x), dir.length() * 0.5 + 0.05, 0.2) # sem a batida dele também
	# os blocos: o maior lado-a-lado de ~32 x 17 é a quadra coberta, o resto são pavilhões de salas
	for k in mapa.casas.size() / mapa.CC:
		var o: int = k * mapa.CC
		if not Geometry2D.is_point_in_polygon(Vector2(mapa.casas[o], mapa.casas[o + 1]), pts):
			continue
		var m := Edificios._medidas(mapa, k)
		mapa.casas_especiais[k] = false
		if absf(m.w - 32.6) < 1.0 and absf(m.d - 17.1) < 1.0: # a do satélite, no fundo do terreno
			_quadra(mapa, g, m)
		else:
			_pavilhao(g, m, k)
	# muro: o lado da rua (onde o Street View olha o portão) com o portão; os outros lisos
	var rua := 0
	var perto := INF
	for i in pts.size():
		var d := Geometry2D.get_closest_point_to_segment(PANO_PORTAO, pts[i], pts[(i + 1) % pts.size()]).distance_to(PANO_PORTAO)
		if d < perto:
			perto = d
			rua = i
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var fora := Vector2(-(b - a).y, (b - a).x).normalized()
		if fora.dot((a + b) * 0.5 - c) < 0.0:
			fora = -fora
		var portao := -1.0
		if i == rua:
			portao = Geometry2D.get_closest_point_to_segment(PANO_PORTAO, a, b).distance_to(a)
		_muro(mapa, g, no, a, b, fora, portao, i == rua)


static func _perto_da_borda(p: Vector2, pts: PackedVector2Array, d: float) -> bool:
	for i in pts.size():
		if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()]).distance_to(p) < d:
			return true
	return false


## Pavilhão de salas: térreo branco, barrado azul, janelas basculantes, telhado de telha cerâmica com beiral.
static func _pavilhao(g: Dictionary, m: Dictionary, k: int) -> void:
	var topo: float = m.piso + 3.1
	Edificios._paredes(g, m, topo, Color(0.95, 0.95, 0.92).srgb_to_linear(), 3.0, 3.0, float(k % 97))
	Edificios._faixa(g, m, m.piso - 0.3, m.piso + 1.1, 0.04, Color(0.12, 0.3, 0.62))
	Edificios._telhado(g.telhas, m, topo, 0.7, 0.32, Color(0.62, 0.36, 0.25).srgb_to_linear())


## Quadra coberta: pilares de concreto a cada ~5 m, telhado de zinco, piso pintado com as linhas.
static func _quadra(mapa: Node3D, g: Dictionary, m: Dictionary) -> void:
	mapa.liberar(m.c.x, m.c.z, m.giro, m.w * 0.5, m.d * 0.5) # aberta dos lados: dá pra entrar
	var alto: float = m.piso + 7.0
	var cinza := Color(0.72, 0.72, 0.7).srgb_to_linear()
	var longo: bool = m.w >= m.d
	var comp: float = m.w if longo else m.d
	var larg: float = m.d if longo else m.w
	var n := int(comp / 5.0)
	for i in n + 1:
		for s: float in [-1.0, 1.0]:
			var a: float = -comp * 0.5 + comp * i / n
			var p: Vector3 = m.c + (m.ex * a + m.ez * s * larg * 0.5 if longo else m.ez * a + m.ex * s * larg * 0.5)
			g.tinta.caixa(Vector3(p.x, (m.piso - 0.3 + alto) * 0.5, p.z), Vector3(0.18, (alto - m.piso + 0.3) * 0.5, 0.18), m.giro, cinza)
			mapa.parede(p.x, p.z, 0.0, 0.2, 0.2)
	Edificios._telhado(g.zinco, m, alto, 0.6, 0.15, Color(0.66, 0.68, 0.7).srgb_to_linear())
	var piso: float = m.piso + 0.06
	g.tinta.quad(m.cantos[0] + Vector3.UP * piso, m.cantos[1] + Vector3.UP * piso, m.cantos[2] + Vector3.UP * piso, m.cantos[3] + Vector3.UP * piso,
		Vector3.UP, Color(0.2, 0.42, 0.35).srgb_to_linear())
	var centro: Vector3 = m.c + Vector3.UP * (piso + 0.01)
	g.tinta.caixa(centro, Vector3(0.06 if longo else larg * 0.45, 0.005, larg * 0.45 if longo else 0.06), m.giro, Color(0.95, 0.95, 0.95).srgb_to_linear())


## Muro de 2,6 m: chapisco cinza embaixo, branco em cima, concertina no alto; do lado da rua, painéis pintados e o
## portão azul (aberto pra dentro) com a placa verde, a faixa do tempo integral e a placa do governo de Minas.
static func _muro(mapa: Node3D, g: Dictionary, no: Node3D, a: Vector2, b: Vector2, fora: Vector2, portao: float, da_rua: bool) -> void:
	var comp := a.distance_to(b)
	var dir := (b - a) / comp
	var giro := -dir.angle()
	var chapisco := Color(0.55, 0.53, 0.48).srgb_to_linear()
	var branco := Color(0.95, 0.95, 0.93).srgb_to_linear()
	var trechos := [[0.0, comp]]
	if portao >= 0.0:
		trechos = [[0.0, portao - 1.9], [portao + 1.9, comp]]
	for t: Array in trechos:
		var s: float = t[0]
		while s < t[1] - 0.1:
			var s1 := minf(s + 4.0, t[1])
			var p0 := a + dir * s
			var p1 := a + dir * s1
			var meio := (p0 + p1) * 0.5
			if mapa.via_em(meio.x, meio.y) < 0:
				var y0 := minf(mapa.chao(p0.x, p0.y), mapa.chao(p1.x, p1.y)) - 0.4
				var y := maxf(mapa.chao(p0.x, p0.y), mapa.chao(p1.x, p1.y))
				var meia := (s1 - s) * 0.5
				g.tinta.caixa(Vector3(meio.x, (y0 + y + 1.3) * 0.5, meio.y), Vector3(meia, (y + 1.3 - y0) * 0.5, 0.1), giro, chapisco)
				g.tinta.caixa(Vector3(meio.x, y + 1.95, meio.y), Vector3(meia, 0.65, 0.1), giro, branco)
				g.tinta.caixa(Vector3(meio.x, y + 2.68, meio.y), Vector3(meia, 0.08, 0.01), giro, Color(0.25, 0.25, 0.27).srgb_to_linear()) # concertina
				for q: float in [0.0, 1.0]: # suportes da concertina
					var pq := p0.lerp(p1, q)
					g.tinta.caixa(Vector3(pq.x, y + 2.75, pq.y), Vector3(0.02, 0.2, 0.02), giro, Color(0.3, 0.3, 0.32).srgb_to_linear())
				if da_rua and int(s / 4.0) % 5 == 2: # painel pintado no chapisco
					var f := meio + fora * 0.105
					g.tinta.caixa(Vector3(f.x, y + 0.75, f.y), Vector3(minf(meia, 1.8), 0.45, 0.005), giro,
						[Color(0.75, 0.55, 0.35), Color(0.45, 0.6, 0.7), Color(0.8, 0.7, 0.4)][int(s) % 3].srgb_to_linear())
				mapa.parede(meio.x, meio.y, giro, meia, 0.15)
			s = s1
	if portao < 0.0:
		return
	var pp := a + dir * portao
	var y: float = mapa.chao(pp.x, pp.y)
	var azul := Color(0.15, 0.3, 0.7).srgb_to_linear()
	var verde := Color(0.55, 0.72, 0.6).srgb_to_linear()
	for s: float in [-1.0, 1.0]: # pilares verde-água e as folhas do portão abertas pra dentro
		var pil := pp + dir * 1.9 * s
		g.tinta.caixa(Vector3(pil.x, y + 1.25, pil.y), Vector3(0.2, 1.65, 0.2), giro, verde)
		var folha := pp + dir * 1.75 * s - fora * 0.9
		g.tinta.caixa(Vector3(folha.x, y + 1.25, folha.y), Vector3(0.03, 1.25, 0.88), giro, azul)
		mapa.parede(pil.x, pil.y, 0.0, 0.22, 0.22)
	var placa := pp + fora * 0.12
	g.tinta.caixa(Vector3(placa.x, y + 3.25, placa.y), Vector3(2.5, 0.5, 0.06), giro, verde)
	g.tinta.caixa(Vector3(placa.x + fora.x * 0.02, y + 3.05, placa.y + fora.y * 0.02), Vector3(0.95, 0.22, 0.05), giro, Color(0.9, 0.75, 0.15).srgb_to_linear())
	var rot := atan2(fora.x, fora.y)
	_texto(no, Vector3(placa.x + fora.x * 0.09, y + 3.55, placa.y + fora.y * 0.09), rot, "E. E. PROFESSOR HENRIQUE DE MATOS", 30, Color(0.05, 0.2, 0.1))
	_texto(no, Vector3(placa.x + fora.x * 0.1, y + 3.05, placa.y + fora.y * 0.1), rot, "ESCOLA DE TEMPO INTEGRAL", 14, Color(0.35, 0.1, 0.45))
	var placa_lado := pp + dir * 2.4 + fora * 0.11
	g.tinta.caixa(Vector3(placa_lado.x, y + 1.6, placa_lado.y), Vector3(0.45, 0.14, 0.01), giro, Color(0.1, 0.1, 0.1).srgb_to_linear())
	# placa do governo de Minas, branca, em dois postes atrás do muro
	var gov := a + dir * minf(portao + 9.0, comp - 2.0) - fora * 1.0
	g.tinta.caixa(Vector3(gov.x, y + 4.0, gov.y), Vector3(1.9, 0.8, 0.05), giro, branco)
	for s: float in [-1.0, 1.0]:
		var pe := gov + dir * 1.5 * s
		g.tinta.caixa(Vector3(pe.x, y + 1.6, pe.y), Vector3(0.05, 1.6, 0.05), giro, Color(0.4, 0.4, 0.42).srgb_to_linear())
	_texto(no, Vector3(gov.x + fora.x * 0.06, y + 4.15, gov.y + fora.y * 0.06), rot, "MINAS GERAIS", 30, Color(0.55, 0.55, 0.6))


static func _texto(no: Node3D, pos: Vector3, rot: float, texto: String, tamanho: int, cor: Color) -> void:
	var l := Label3D.new()
	l.text = texto
	l.font_size = tamanho
	l.pixel_size = 0.01
	l.outline_size = 0
	l.modulate = cor
	l.double_sided = false
	l.position = pos
	l.rotation.y = rot
	l.visibility_range_end = 250.0
	no.add_child(l)
