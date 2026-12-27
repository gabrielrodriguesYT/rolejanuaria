extends RefCounted
## O campus do IFNMG Januária por dentro (o pórtico fica em scripts/marcos.gd), modelado pelo satélite (Google Maps
## 19z) e pelas fotos do lugar:
## - ginásio poliesportivo: salmão com pilares vermelho-tijolo, cobogó no alto e telhado curvo de zinco; dá pra entrar
##   de moto pelos portões, e dentro tem quadra pintada com as linhas, tabelas de basquete, traves e arquibancada;
## - área de estudo aberta: telhado de quatro águas sobre pilares, piso de cimento, mesas e bancos de concreto;
## - prédio branco de faixa vermelha, administração com pátio no meio e o prédio de salas de dois andares (creme,
##   faixa e pilares verdes, branco em cima); o pavilhão do EAD de tijolo aparente (scripts/mapa.gd desenha);
## - pátios de bloquete, palmeiras-imperiais no canteiro das avenidas e as árvores grandes do campus.

const Malha := preload("res://scripts/malha.gd")
const PASTA := "res://dados/januaria/"

# [x, z do centro (m do mapa), comprimento, largura, rumo do lado comprido (graus; 0 = leste, 90 = sul)]
const GINASIO := [-554.0, -4408.0, 45.0, 29.0, 20.6]
const ESTUDO := [-605.0, -4437.0, 12.5, 12.5, 23.0]
const BRANCO := [-549.4, -4460.4, 38.5, 25.7, -59.0]
const ADMINISTRACAO := Vector2(-699.0, -4477.0) # pino "IFNMG - Campus Januária": prédio do pátio
const SALAS := Vector2(-741.0, -4408.0) # prédio do ensino médio/técnico
const EAD := Vector2(-554.0, -4367.0) # pino do prédio do EAD
const NUCLEO := Rect2(-790.0, -4600.0, 370.0, 300.0) # onde ficam as árvores grandes do campus

const SALMAO := Color(0.88, 0.62, 0.5)
const VERMELHO := Color(0.62, 0.3, 0.24)
const QUADRA := Color(0.24, 0.42, 0.62) # quadra azul
const FORA_QUADRA := Color(0.55, 0.3, 0.24) # piso em volta, vermelho-cerâmica
const LINHA := Color(0.95, 0.95, 0.93)
const LINHA_BASQUETE := Color(0.95, 0.78, 0.15)


static func montar(mapa: Node3D) -> Node3D:
	var no := Node3D.new()
	no.name = "CampusIF"
	var g := {paredes = Malha.new(), telhas = Malha.new(), zinco = Malha.new(), concreto = Malha.new(), tinta = Malha.new(),
		bloquete = Malha.new()}
	for k in mapa.predios.size(): # os contornos do satélite que viram prédio feito à mão aqui
		var meio: Vector2 = mapa._centro(mapa.predios[k][0])
		for d: Array in [GINASIO, BRANCO, ESTUDO]:
			var e := _eixos(d)
			var l: Vector2 = (meio - e[0]).rotated(e[1])
			if absf(l.x) < d[2] * 0.5 + 3.0 and absf(l.y) < d[3] * 0.5 + 3.0:
				mapa.predios_especiais[k] = true
	for d: Array in [GINASIO, BRANCO, ESTUDO]: # as batidas do contorno antigo saem; cada um registra as suas
		var e := _eixos(d)
		mapa.liberar(e[0].x, e[0].y, e[1], d[2] * 0.5 + 3.0, d[3] * 0.5 + 3.0)
	_ginasio(mapa, g, no)
	_area_estudo(mapa, g)
	_predio_branco(mapa, g)
	for k in mapa.predios.size():
		var pts: PackedVector2Array = mapa.predios[k][0]
		if int(mapa.predios[k][2]) != 2:
			continue
		if Geometry2D.is_point_in_polygon(ADMINISTRACAO, pts):
			mapa.predios_especiais[k] = true
			_administracao(mapa, g, pts)
		elif Geometry2D.is_point_in_polygon(SALAS, pts):
			mapa.predios_especiais[k] = true
			_salas(mapa, g, pts, no)
	var ead := -1 # o pavilhão mais perto do pino do EAD é de tijolo aparente
	var perto := 40.0
	for k in mapa.predios.size():
		var d: float = mapa._centro(mapa.predios[k][0]).distance_to(EAD)
		if int(mapa.predios[k][2]) == 2 and d < perto:
			perto = d
			ead = k
	if ead >= 0:
		mapa.predios_tijolo[ead] = true
	_palmeiras(mapa)
	_arvores(mapa)
	var mesh := ArrayMesh.new()
	g.paredes.gravar(mesh, mapa.mat_parede, true)
	g.telhas.gravar(mesh, mapa.mat_telha)
	g.zinco.gravar(mesh, mapa.mat_zinco)
	g.concreto.gravar(mesh, mapa.mat_concreto)
	g.tinta.gravar(mesh, mapa.mat_tinta)
	var bloquete := StandardMaterial3D.new()
	bloquete.vertex_color_use_as_albedo = true
	bloquete.albedo_color = Color(0.78, 0.74, 0.7) # concreto encardido de sol e poeira
	bloquete.albedo_texture = load("res://texturas/bloquete/cor.png")
	bloquete.normal_enabled = true
	bloquete.normal_texture = load("res://texturas/bloquete/normal.png")
	bloquete.roughness = 0.9
	bloquete.uv1_scale = Vector3(2.0, 2.0, 1.0) # a textura tem 2 m (o UV do chão repete a cada 4 m)
	bloquete.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if OS.has_feature("mobile") else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	g.bloquete.gravar(mesh, bloquete)
	var mi := MeshInstance3D.new()
	mi.name = "Predios"
	mi.mesh = mesh
	no.add_child(mi)
	return no


# ---------- geometria ----------

## [centro, giro (pro mapa.parede e Basis), eixo comprido, eixo curto] de uma medida [x, z, comp, larg, rumo].
static func _eixos(d: Array) -> Array:
	var giro := -deg_to_rad(d[4])
	var b := Basis(Vector3.UP, giro)
	return [Vector2(d[0], d[1]), giro, b.x, b.z]


static func _em(c: Vector2, ex: Vector3, ez: Vector3, lx: float, lz: float) -> Vector3:
	return Vector3(c.x, 0, c.y) + ex * lx + ez * lz


## Parede vertical de a até b (só x/z contam), de y0 a y1, dos dois lados. UV: metros ao longo e altura desde y0.
static func _parede(m: Malha, a: Vector3, b: Vector3, y0: float, y1: float, cor: Color, estilo: Vector2, base := -INF) -> void:
	var largura := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
	var chao := y0 if base == -INF else base
	var normal := Vector3.UP.cross(b - a).normalized()
	var uvs := [Vector2(0, y0 - chao), Vector2(largura, y0 - chao), Vector2(largura, y1 - chao), Vector2(0, y1 - chao)]
	for lado: float in [1.0, -1.0]:
		m.quad(Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, y1, b.z), Vector3(a.x, y1, a.z), normal * lado, cor, uvs, estilo)


## Piso acompanhando o chão (células de `passo` m) num retângulo local, `acima` do terreno.
static func _piso(mapa: Node3D, m: Malha, c: Vector2, ex: Vector3, ez: Vector3, x0: float, x1: float, z0: float, z1: float,
		acima: float, cor: Color, passo := 2.0, pular := Callable()) -> void:
	var nx := maxi(1, ceili((x1 - x0) / passo))
	var nz := maxi(1, ceili((z1 - z0) / passo))
	for i in nx:
		for j in nz:
			var lx0 := lerpf(x0, x1, float(i) / nx)
			var lx1 := lerpf(x0, x1, float(i + 1) / nx)
			var lz0 := lerpf(z0, z1, float(j) / nz)
			var lz1 := lerpf(z0, z1, float(j + 1) / nz)
			var q := [_em(c, ex, ez, lx0, lz0), _em(c, ex, ez, lx1, lz0), _em(c, ex, ez, lx1, lz1), _em(c, ex, ez, lx0, lz1)]
			if pular.is_valid():
				var meio: Vector3 = (q[0] + q[2]) * 0.5
				if pular.call(meio.x, meio.z):
					continue
			for k in 4:
				q[k].y = mapa.chao(q[k].x, q[k].z) + acima
			m.quad(q[0], q[1], q[2], q[3], Vector3.UP, cor)


## Linha pintada no chão (polilinha em coordenadas locais).
static func _linha(mapa: Node3D, m: Malha, c: Vector2, ex: Vector3, ez: Vector3, pts: Array, largura: float, cor: Color) -> void:
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var lado: Vector2 = (b - a).orthogonal().normalized() * largura * 0.5
		var q := [_em(c, ex, ez, a.x - lado.x, a.y - lado.y), _em(c, ex, ez, b.x - lado.x, b.y - lado.y),
			_em(c, ex, ez, b.x + lado.x, b.y + lado.y), _em(c, ex, ez, a.x + lado.x, a.y + lado.y)]
		for k in 4:
			q[k].y = mapa.chao(q[k].x, q[k].z) + 0.09
		m.quad(q[0], q[1], q[2], q[3], Vector3.UP, cor)


static func _arco(centro: Vector2, raio: float, a0: float, a1: float, n := 16) -> Array:
	var pts := []
	for i in n + 1:
		pts.append(centro + Vector2.from_angle(lerpf(a0, a1, float(i) / n)) * raio)
	return pts


static func _retangulo(x0: float, z0: float, x1: float, z1: float) -> Array:
	return [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1), Vector2(x0, z0)]


static func _chao_min(mapa: Node3D, pts: Array) -> Array: # [mais baixo, mais alto] do terreno nesses pontos
	var baixo := INF
	var alto := -INF
	for p: Vector3 in pts:
		var y: float = mapa.chao(p.x, p.z)
		baixo = minf(baixo, y)
		alto = maxf(alto, y)
	return [baixo, alto]


static func _bater(mapa: Node3D, c: Vector2, ex: Vector3, ez: Vector3, giro: float, lx: float, lz: float, mx: float, mz: float) -> void:
	var p := _em(c, ex, ez, lx, lz)
	mapa.parede(p.x, p.z, giro, mx, mz)


# ---------- ginásio ----------

static func _ginasio(mapa: Node3D, g: Dictionary, no: Node3D) -> void:
	var e := _eixos(GINASIO)
	var c: Vector2 = e[0]
	var giro: float = e[1]
	var ex: Vector3 = e[2]
	var ez: Vector3 = e[3]
	var meio_c: float = GINASIO[2] * 0.5
	var meio_l: float = GINASIO[3] * 0.5
	var cantos := [_em(c, ex, ez, -meio_c, -meio_l), _em(c, ex, ez, meio_c, -meio_l), _em(c, ex, ez, meio_c, meio_l), _em(c, ex, ez, -meio_c, meio_l)]
	var faixa := _chao_min(mapa, cantos)
	var y0: float = faixa[0] - 0.4
	var topo: float = faixa[1] + 7.0
	var flecha := 4.5 # quanto o arco do telhado sobe acima das paredes
	var cor := SALMAO.srgb_to_linear()
	var estilo := Vector2(7.0, topo - y0)
	var porta_frente := 3.0 # meia largura do portão do lado comprido (de frente pra rua)
	var porta_fundo := 3.5 # meia largura dos portões das cabeceiras
	var alto_porta := y0 + 0.4 + 4.5
	# lados compridos: o de trás inteiro; o da frente (z+, pra rua) com o portão no meio
	_parede(g.paredes, cantos[0], cantos[1], y0, topo, cor, estilo)
	_parede(g.paredes, cantos[3], _em(c, ex, ez, -porta_frente, meio_l), y0, topo, cor, estilo)
	_parede(g.paredes, _em(c, ex, ez, porta_frente, meio_l), cantos[2], y0, topo, cor, estilo, y0)
	_parede(g.paredes, _em(c, ex, ez, -porta_frente, meio_l), _em(c, ex, ez, porta_frente, meio_l), alto_porta, topo, cor, estilo, y0)
	_bater(mapa, c, ex, ez, giro, 0.0, -meio_l, meio_c, 0.2)
	_bater(mapa, c, ex, ez, giro, -(meio_c + porta_frente) * 0.5, meio_l, (meio_c - porta_frente) * 0.5, 0.2)
	_bater(mapa, c, ex, ez, giro, (meio_c + porta_frente) * 0.5, meio_l, (meio_c - porta_frente) * 0.5, 0.2)
	# cabeceiras: portão no meio e o oitão em arco em cima
	for s: float in [-1.0, 1.0]:
		var x := s * meio_c
		_parede(g.paredes, _em(c, ex, ez, x, -meio_l), _em(c, ex, ez, x, -porta_fundo), y0, topo, cor, estilo)
		_parede(g.paredes, _em(c, ex, ez, x, porta_fundo), _em(c, ex, ez, x, meio_l), y0, topo, cor, estilo, y0)
		_parede(g.paredes, _em(c, ex, ez, x, -porta_fundo), _em(c, ex, ez, x, porta_fundo), alto_porta, topo, cor, estilo, y0)
		_bater(mapa, c, ex, ez, giro, x, -(meio_l + porta_fundo) * 0.5, 0.2, (meio_l - porta_fundo) * 0.5)
		_bater(mapa, c, ex, ez, giro, x, (meio_l + porta_fundo) * 0.5, 0.2, (meio_l - porta_fundo) * 0.5)
		var n := 14
		for i in n:
			var z0 := lerpf(-meio_l, meio_l, float(i) / n)
			var z1 := lerpf(-meio_l, meio_l, float(i + 1) / n)
			var a := _em(c, ex, ez, x, z0)
			var b := _em(c, ex, ez, x, z1)
			var h0 := topo + flecha * (1.0 - pow(z0 / meio_l, 2.0))
			var h1 := topo + flecha * (1.0 - pow(z1 / meio_l, 2.0))
			var normal := ex * s
			var uvs := [Vector2(z0 + meio_l, topo - y0), Vector2(z1 + meio_l, topo - y0), Vector2(z1 + meio_l, h1 - y0), Vector2(z0 + meio_l, h0 - y0)]
			for lado: float in [1.0, -1.0]:
				g.paredes.quad(Vector3(a.x, topo, a.z), Vector3(b.x, topo, b.z), Vector3(b.x, h1, b.z), Vector3(a.x, h0, a.z), normal * lado, cor, uvs, estilo)
	# telhado curvo de zinco, com beiral
	var beiral := 0.8
	var n_arco := 16
	var largo := meio_l + beiral
	for i in n_arco:
		var z0 := lerpf(-largo, largo, float(i) / n_arco)
		var z1 := lerpf(-largo, largo, float(i + 1) / n_arco)
		var h0 := topo + flecha * (1.0 - pow(z0 / meio_l, 2.0)) + 0.05
		var h1 := topo + flecha * (1.0 - pow(z1 / meio_l, 2.0)) + 0.05
		var p0 := _em(c, ex, ez, -meio_c - 0.6, z0)
		var p1 := _em(c, ex, ez, meio_c + 0.6, z0)
		var p2 := _em(c, ex, ez, meio_c + 0.6, z1)
		var p3 := _em(c, ex, ez, -meio_c - 0.6, z1)
		var inclina := (h0 - h1) / (z1 - z0)
		var normal := (ez * inclina + Vector3.UP).normalized()
		g.zinco.quad(Vector3(p0.x, h0, p0.z), Vector3(p1.x, h0, p1.z), Vector3(p2.x, h1, p2.z), Vector3(p3.x, h1, p3.z), normal, Color(0.82, 0.83, 0.84))
	# piso: cerâmica vermelha em volta, quadra azul com as linhas
	_piso(mapa, g.tinta, c, ex, ez, -meio_c + 0.2, meio_c - 0.2, -meio_l + 0.2, meio_l - 0.2, 0.05, FORA_QUADRA.srgb_to_linear(), 3.0)
	var zq := 1.2 # a quadra fica um pouco pra frente: a arquibancada ocupa o fundo
	var qc := 16.0
	var ql := 8.5
	_piso(mapa, g.tinta, c, ex, ez, -qc, qc, zq - ql, zq + ql, 0.07, QUADRA.srgb_to_linear(), 2.0)
	var branco := LINHA.srgb_to_linear()
	var amarelo := LINHA_BASQUETE.srgb_to_linear()
	_linha(mapa, g.tinta, c, ex, ez, _retangulo(-qc, zq - ql, qc, zq + ql), 0.08, branco)
	_linha(mapa, g.tinta, c, ex, ez, [Vector2(0, zq - ql), Vector2(0, zq + ql)], 0.08, branco)
	_linha(mapa, g.tinta, c, ex, ez, _arco(Vector2(0, zq), 3.0, 0.0, TAU, 24), 0.08, branco)
	for s: float in [-1.0, 1.0]:
		# área do goleiro do futsal: dois quartos de círculo de 6 m a partir das traves, ligados por uma reta
		var gol := Vector2(s * qc, zq)
		_linha(mapa, g.tinta, c, ex, ez, _arco(gol + Vector2(0, -1.58), 6.0, -PI * 0.5, -PI * 0.5 - s * PI * 0.5, 8), 0.08, branco)
		_linha(mapa, g.tinta, c, ex, ez, _arco(gol + Vector2(0, 1.58), 6.0, PI * 0.5 + s * PI * 0.5, PI * 0.5, 8), 0.08, branco)
		_linha(mapa, g.tinta, c, ex, ez, [gol + Vector2(-s * 6.0, -1.58), gol + Vector2(-s * 6.0, 1.58)], 0.08, branco)
		# garrafão, meia-lua do lance livre e linha de três do basquete (amarelo)
		_linha(mapa, g.tinta, c, ex, ez, _retangulo(s * qc, zq - 2.45, s * (qc - 5.8), zq + 2.45), 0.06, amarelo)
		var lado := PI * 0.5 if s > 0.0 else -PI * 0.5
		_linha(mapa, g.tinta, c, ex, ez, _arco(Vector2(s * (qc - 5.8), zq), 1.8, lado, lado + PI, 12), 0.06, amarelo)
		var tres := [Vector2(s * qc, zq + 6.75)] + _arco(Vector2(s * (qc - 1.6), zq), 6.75, lado, lado + PI, 20) + [Vector2(s * qc, zq - 6.75)]
		_linha(mapa, g.tinta, c, ex, ez, tres, 0.06, amarelo)
		# trave de futsal (3 x 2 m), tabela de basquete atrás
		for z: float in [-1.5, 1.5]:
			var pe := _em(c, ex, ez, s * (qc + 0.04), zq + z)
			var y: float = mapa.chao(pe.x, pe.z)
			g.tinta.caixa(Vector3(pe.x, y + 1.0, pe.z), Vector3(0.04, 1.0, 0.04), giro, branco)
		var travessao := _em(c, ex, ez, s * (qc + 0.04), zq)
		g.tinta.caixa(Vector3(travessao.x, mapa.chao(travessao.x, travessao.z) + 2.0, travessao.z), Vector3(0.04, 0.04, 1.54), giro, branco)
		var poste := _em(c, ex, ez, s * (qc + 1.6), zq)
		var yp: float = mapa.chao(poste.x, poste.z)
		g.tinta.caixa(Vector3(poste.x, yp + 1.7, poste.z), Vector3(0.09, 1.7, 0.09), giro, Color(0.05, 0.12, 0.3))
		var braco := _em(c, ex, ez, s * (qc + 0.9), zq)
		g.tinta.caixa(Vector3(braco.x, yp + 3.35, braco.z), Vector3(0.75, 0.06, 0.06), giro, Color(0.05, 0.12, 0.3))
		var tabela := _em(c, ex, ez, s * (qc + 0.15), zq)
		g.tinta.caixa(Vector3(tabela.x, yp + 3.4, tabela.z), Vector3(0.03, 0.53, 0.9), giro, Color(0.92, 0.92, 0.92))
		for k in 10: # aro laranja
			var a := TAU * k / 10.0
			var p := _em(c, ex, ez, s * (qc - 0.08) - s * (0.23 + cos(a) * 0.23), zq + sin(a) * 0.23)
			g.tinta.caixa(Vector3(p.x, yp + 3.05, p.z), Vector3(0.05, 0.012, 0.05), giro, Color(0.85, 0.3, 0.05))
		_bater(mapa, c, ex, ez, giro, s * (qc + 1.6), zq, 0.15, 0.15)
		_bater(mapa, c, ex, ez, giro, s * (qc + 0.04), zq - 1.5, 0.08, 0.08)
		_bater(mapa, c, ex, ez, giro, s * (qc + 0.04), zq + 1.5, 0.08, 0.08)
	# arquibancada de concreto no fundo, quatro degraus
	var degraus := 4
	for k in degraus:
		var z := -meio_l + 0.3 + 0.4 + (degraus - 1 - k) * 0.8
		var p := _em(c, ex, ez, 0.0, z)
		var y: float = mapa.chao(p.x, p.z)
		var alto := (k + 1) * 0.45
		g.concreto.caixa(Vector3(p.x, y - 0.2 + (alto + 0.2) * 0.5, p.z), Vector3(15.0, (alto + 0.2) * 0.5, 0.4), giro, Color(0.85, 0.85, 0.83))
	_bater(mapa, c, ex, ez, giro, 0.0, -meio_l + 0.3 + degraus * 0.4, 15.0, degraus * 0.4)
	# luminárias penduradas no telhado
	for i in 3:
		for j in 2:
			var p := _em(c, ex, ez, -12.0 + i * 12.0, -5.0 + j * 10.0)
			g.tinta.caixa(Vector3(p.x, topo + 2.2, p.z), Vector3(0.6, 0.06, 0.25), giro, Color(0.95, 0.95, 0.9))
	# placa em cima do portão da frente
	var placa := _em(c, ex, ez, 0.0, meio_l + 0.06)
	var texto := Label3D.new()
	texto.text = "GINÁSIO POLIESPORTIVO"
	texto.font_size = 72
	texto.outline_size = 0
	texto.modulate = VERMELHO.darkened(0.2)
	texto.pixel_size = 0.006
	texto.position = Vector3(placa.x, topo - 2.4, placa.z) + ez * 0.02
	texto.rotation.y = giro
	no.add_child(texto)
	mapa._sem_plantas.append([c, giro, meio_c + 0.5, meio_l + 0.5])
	_piso(mapa, g.bloquete, c, ex, ez, -meio_c - 3.0, meio_c + 3.0, -meio_l - 3.0, meio_l + 3.0, 0.03, Color.WHITE, 2.0,
		func(x: float, z: float) -> bool: return mapa.via_em(x, z) >= 0 or mapa._coberto(x, z))


# ---------- área de estudo ----------

static func _area_estudo(mapa: Node3D, g: Dictionary) -> void:
	var e := _eixos(ESTUDO)
	var c: Vector2 = e[0]
	var giro: float = e[1]
	var ex: Vector3 = e[2]
	var ez: Vector3 = e[3]
	var m: float = ESTUDO[2] * 0.5
	var cantos := [_em(c, ex, ez, -m, -m), _em(c, ex, ez, m, -m), _em(c, ex, ez, m, m), _em(c, ex, ez, -m, m)]
	var faixa := _chao_min(mapa, cantos)
	var beiral: float = faixa[1] + 3.1
	var cume := beiral + 1.8
	var b := m + 0.7
	var topo := Vector3(c.x, cume, c.y)
	var beira := [_em(c, ex, ez, -b, -b), _em(c, ex, ez, b, -b), _em(c, ex, ez, b, b), _em(c, ex, ez, -b, b)]
	for i in 4:
		var a: Vector3 = beira[i] + Vector3.UP * beiral
		var d: Vector3 = beira[(i + 1) % 4] + Vector3.UP * beiral
		var fora := ((a + d) * 0.5 - topo)
		fora.y = 0.0
		g.zinco.tri(a, d, topo, (fora.normalized() * 0.6 + Vector3.UP).normalized(), Color(0.7, 0.71, 0.72))
	var pilar := Color(0.93, 0.93, 0.9).srgb_to_linear()
	for i in 3:
		for j in 3:
			if i == 1 and j == 1:
				continue
			var p := _em(c, ex, ez, -m + 0.3 + i * (m - 0.3), -m + 0.3 + j * (m - 0.3))
			var y: float = mapa.chao(p.x, p.z)
			g.tinta.caixa(Vector3(p.x, (y + beiral) * 0.5, p.z), Vector3(0.14, (beiral - y) * 0.5, 0.14), giro, pilar)
			mapa.parede(p.x, p.z, giro, 0.18, 0.18)
	_piso(mapa, g.concreto, c, ex, ez, -m, m, -m, m, 0.08, Color(0.88, 0.88, 0.86), 2.5)
	var concreto := Color(0.8, 0.8, 0.78)
	for i in 2: # duas fileiras de três mesas com banco dos dois lados
		for j in 3:
			var p := _em(c, ex, ez, -3.0 + i * 6.0, -3.8 + j * 3.8)
			var y: float = mapa.chao(p.x, p.z)
			g.concreto.caixa(Vector3(p.x, y + 0.74, p.z), Vector3(0.9, 0.04, 0.45), giro, concreto)
			g.concreto.caixa(Vector3(p.x, y + 0.37, p.z), Vector3(0.12, 0.37, 0.25), giro, concreto)
			for s: float in [-1.0, 1.0]:
				var bp := p + ez * s * 0.85
				g.concreto.caixa(Vector3(bp.x, y + 0.44, bp.z), Vector3(0.9, 0.03, 0.17), giro, concreto)
				g.concreto.caixa(Vector3(bp.x, y + 0.22, bp.z), Vector3(0.1, 0.22, 0.12), giro, concreto)
			mapa.parede(p.x, p.z, giro, 0.95, 1.05)
	mapa._sem_plantas.append([c, giro, m + 0.3, m + 0.3])
	_piso(mapa, g.bloquete, c, ex, ez, -m - 4.0, m + 4.0, -m - 4.0, m + 4.0, 0.03, Color.WHITE, 2.0,
		func(x: float, z: float) -> bool: return mapa.via_em(x, z) >= 0 or mapa._coberto(x, z))


# ---------- prédio branco de faixa vermelha ----------

static func _predio_branco(mapa: Node3D, g: Dictionary) -> void:
	var e := _eixos(BRANCO)
	var c: Vector2 = e[0]
	var giro: float = e[1]
	var ex: Vector3 = e[2]
	var ez: Vector3 = e[3]
	var mc: float = BRANCO[2] * 0.5
	var ml: float = BRANCO[3] * 0.5
	var cantos := [_em(c, ex, ez, -mc, -ml), _em(c, ex, ez, mc, -ml), _em(c, ex, ez, mc, ml), _em(c, ex, ez, -mc, ml)]
	var faixa := _chao_min(mapa, cantos)
	var y0: float = faixa[0] - 0.4
	var topo: float = faixa[1] + 6.0
	var cor := Color(0.95, 0.95, 0.93).srgb_to_linear()
	for i in 4:
		var a: Vector3 = cantos[i]
		var b: Vector3 = cantos[(i + 1) % 4]
		var normal := Vector3.UP.cross(b - a).normalized()
		if normal.dot(a - Vector3(c.x, 0, c.y)) < 0.0:
			normal = -normal
		var largura := a.distance_to(b)
		g.paredes.quad(Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, topo, b.z), Vector3(a.x, topo, a.z), normal, cor,
			[Vector2(0, 0), Vector2(largura, 0), Vector2(largura, topo - y0), Vector2(0, topo - y0)], Vector2(9.0, topo - y0))
	var laje := Color(0.6, 0.6, 0.6).srgb_to_linear()
	g.tinta.quad(cantos[0] + Vector3.UP * (topo - 0.5), cantos[1] + Vector3.UP * (topo - 0.5), cantos[2] + Vector3.UP * (topo - 0.5),
		cantos[3] + Vector3.UP * (topo - 0.5), Vector3.UP, laje)
	# entrada: pórtico vermelho na frente (lado z+)
	var vermelho := Color(0.6, 0.05, 0.04)
	for s: float in [-1.0, 1.0]:
		var p := _em(c, ex, ez, s * 3.0, ml + 2.5)
		var y: float = mapa.chao(p.x, p.z)
		g.tinta.caixa(Vector3(p.x, (y + topo - 1.0) * 0.5, p.z), Vector3(0.3, (topo - 1.0 - y) * 0.5, 0.3), giro, vermelho)
		mapa.parede(p.x, p.z, giro, 0.32, 0.32)
	var viga := _em(c, ex, ez, 0.0, ml + 1.3)
	g.tinta.caixa(Vector3(viga.x, topo - 0.8, viga.z), Vector3(3.3, 0.3, 1.5), giro, vermelho)
	mapa.parede(c.x, c.y, giro, mc, ml)
	mapa._sem_plantas.append([c, giro, mc + 0.5, ml + 0.5])
	for s: float in [-1.0, 1.0]: # palmeiras na frente, como na foto
		for k in 2:
			var p := _em(c, ex, ez, s * (8.0 + k * 9.0), ml + 6.0)
			if mapa.via_em(p.x, p.z) < 0:
				mapa.plantar("palmeira", p.x, p.z, 0.85 + k * 0.1, k * 1.3)
	_piso(mapa, g.bloquete, c, ex, ez, -mc - 3.0, mc + 3.0, -ml - 3.0, ml + 9.0, 0.03, Color.WHITE, 2.0,
		func(x: float, z: float) -> bool: return mapa.via_em(x, z) >= 0 or mapa._coberto(x, z))


# ---------- administração (pátio no meio) e prédio de salas ----------

static func _administracao(mapa: Node3D, g: Dictionary, pts: PackedVector2Array) -> void:
	var caixa: Array = mapa._caixa_minima(pts)
	var c: Vector2 = caixa[0]
	var giro: float = caixa[1]
	var b := Basis(Vector3.UP, giro)
	var ex := b.x
	var ez := b.z
	var fora: Vector2 = caixa[2]
	var dentro := fora * 0.3 # o pátio
	var cantos := [_em(c, ex, ez, -fora.x, -fora.y), _em(c, ex, ez, fora.x, -fora.y), _em(c, ex, ez, fora.x, fora.y), _em(c, ex, ez, -fora.x, fora.y)]
	var faixa := _chao_min(mapa, cantos)
	var y0: float = faixa[0] - 0.4
	var topo: float = faixa[1] + 4.2
	var cor := SALMAO.srgb_to_linear()
	var estilo := Vector2(4.0, 3.0)
	var anel := [fora, dentro]
	for r in 2:
		var h: Vector2 = anel[r]
		var q := [_em(c, ex, ez, -h.x, -h.y), _em(c, ex, ez, h.x, -h.y), _em(c, ex, ez, h.x, h.y), _em(c, ex, ez, -h.x, h.y)]
		for i in 4:
			var a: Vector3 = q[i]
			var d: Vector3 = q[(i + 1) % 4]
			var normal := Vector3.UP.cross(d - a).normalized()
			var pra_fora := normal.dot((a + d) * 0.5 - Vector3(c.x, 0, c.y)) > 0.0
			if pra_fora != (r == 0):
				normal = -normal
			var largura := a.distance_to(d)
			g.paredes.quad(Vector3(a.x, y0, a.z), Vector3(d.x, y0, d.z), Vector3(d.x, topo, d.z), Vector3(a.x, topo, a.z), normal, cor,
				[Vector2(0, 0), Vector2(largura, 0), Vector2(largura, topo - y0), Vector2(0, topo - y0)], estilo)
	# telhado em anel: cumeeira no meio do anel, uma água pra fora e outra pro pátio
	var telha := Color(0.92, 0.88, 0.85).srgb_to_linear()
	var meio := (fora + dentro) * 0.5
	var cume := topo + (fora.x - dentro.x) * 0.35
	var aneis := [fora + Vector2(0.6, 0.6), meio, dentro - Vector2(0.6, 0.6)]
	var alturas := [topo - 0.2, cume, topo - 0.2]
	for parte in 2:
		var h0: Vector2 = aneis[parte]
		var h1: Vector2 = aneis[parte + 1]
		var y_a: float = alturas[parte]
		var y_b: float = alturas[parte + 1]
		var sx := [-1.0, 1.0, 1.0, -1.0]
		var sz := [-1.0, -1.0, 1.0, 1.0]
		for i in 4:
			var j := (i + 1) % 4
			var a0 := _em(c, ex, ez, sx[i] * h0.x, sz[i] * h0.y) + Vector3.UP * y_a
			var a1 := _em(c, ex, ez, sx[j] * h0.x, sz[j] * h0.y) + Vector3.UP * y_a
			var b1 := _em(c, ex, ez, sx[j] * h1.x, sz[j] * h1.y) + Vector3.UP * y_b
			var b0 := _em(c, ex, ez, sx[i] * h1.x, sz[i] * h1.y) + Vector3.UP * y_b
			var lado := ((a0 + a1) * 0.5 - (b0 + b1) * 0.5)
			lado.y = 0.0
			var normal := (lado.normalized() * (0.5 if parte == 0 else -0.5) + Vector3.UP).normalized()
			g.telhas.quad(a0, a1, b1, b0, normal, telha)
	# pátio: palmeiras e bloquete em volta do prédio
	var pc := _em(c, ex, ez, 0.0, 0.0)
	mapa.plantar("palmeira", pc.x + ex.x * 1.5, pc.z + ex.z * 1.5, 0.75)
	mapa.plantar("folhagem", pc.x - ex.x * 2.0, pc.z - ex.z * 2.0, 1.4)
	_piso(mapa, g.bloquete, c, ex, ez, -fora.x - 9.0, fora.x + 9.0, -fora.y - 9.0, fora.y + 9.0, 0.03, Color.WHITE, 2.0,
		func(x: float, z: float) -> bool: return mapa.via_em(x, z) >= 0)
	for s: float in [-1.0, 1.0]: # palmeiras na frente, como nas fotos
		for k in 2:
			var p := _em(c, ex, ez, s * (fora.x * 0.5 + k * 6.0), fora.y + 5.0)
			if mapa.via_em(p.x, p.z) < 0:
				mapa.plantar("palmeira", p.x, p.z, 0.8 + k * 0.15, s + k)


static func _salas(mapa: Node3D, g: Dictionary, pts: PackedVector2Array, no: Node3D) -> void:
	var baixo := INF
	var alto := -INF
	for p in pts:
		var y: float = mapa.chao(p.x, p.y)
		baixo = minf(baixo, y)
		alto = maxf(alto, y)
	var y0 := baixo - 0.4
	var topo := baixo + 7.6
	var c: Vector2 = mapa._centro(pts)
	var maior := 0.0
	var frente := []
	for i in pts.size():
		var a := pts[i]
		var d := pts[(i + 1) % pts.size()]
		var largura := a.distance_to(d)
		var normal := Vector3(d.y - a.y, 0, a.x - d.x).normalized()
		if normal.dot(Vector3((a.x + d.x) * 0.5 - c.x, 0, (a.y + d.y) * 0.5 - c.y)) < 0.0:
			normal = -normal
		g.paredes.quad(Vector3(a.x, y0, a.y), Vector3(d.x, y0, d.y), Vector3(d.x, topo, d.y), Vector3(a.x, topo, a.y), normal, Color.WHITE,
			[Vector2(0, 0), Vector2(largura, 0), Vector2(largura, topo - y0), Vector2(0, topo - y0)], Vector2(8.0, topo - y0))
		if largura > maior:
			maior = largura
			frente = [a, d, normal]
	var laje := Color(0.55, 0.55, 0.55).srgb_to_linear()
	for i in range(1, pts.size() - 1):
		g.tinta.tri(Vector3(pts[0].x, topo - 0.6, pts[0].y), Vector3(pts[i].x, topo - 0.6, pts[i].y), Vector3(pts[i + 1].x, topo - 0.6, pts[i + 1].y), Vector3.UP, laje)
	# placa do instituto na faixa verde da fachada maior
	var meio: Vector2 = (frente[0] + frente[1]) * 0.5
	var normal: Vector3 = frente[2]
	var placa := Label3D.new()
	placa.text = "INSTITUTO FEDERAL  ·  Norte de Minas Gerais  ·  Campus Januária"
	placa.font_size = 64
	placa.pixel_size = 0.005
	placa.outline_size = 0
	placa.modulate = Color(0.95, 0.95, 0.93)
	placa.position = Vector3(meio.x, y0 + 0.4 + 3.1, meio.y) + normal * 0.03
	placa.rotation.y = atan2(normal.x, normal.z)
	no.add_child(placa)
	var fundo := MeshInstance3D.new() # a placa branca de fundo verde-escuro
	var caixa := BoxMesh.new()
	caixa.size = Vector3(5.6, 0.45, 0.04)
	fundo.mesh = caixa
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.32, 0.12)
	fundo.material_override = mat
	fundo.position = placa.position - normal * 0.025
	fundo.rotation.y = placa.rotation.y
	no.add_child(fundo)
	_piso(mapa, g.bloquete, c, Vector3.RIGHT, Vector3.BACK, -40.0, 40.0, -40.0, 40.0, 0.03, Color.WHITE, 2.0,
		func(x: float, z: float) -> bool: return mapa.via_em(x, z) >= 0 or Geometry2D.is_point_in_polygon(Vector2(x, z), pts) or \
			(Vector2(x, z) - c).length() > 34.0)


# ---------- palmeiras dos canteiros e árvores do campus ----------

## Palmeiras-imperiais no meio das avenidas de mão dupla do campus (as duas pistas paralelas do OSM).
static func _palmeiras(mapa: Node3D) -> void:
	var contorno := PackedVector2Array()
	for q in mapa.marcos.if_contorno:
		contorno.append(Vector2(q[0], q[1]))
	var v := FileAccess.get_file_as_bytes(PASTA + "mapa_vias.bin").to_float32_array()
	var linhas := []
	var i := 0
	while i < v.size():
		var n := int(v[i + 2])
		var pts := PackedVector2Array()
		for k in n:
			pts.append(Vector2(v[i + 3 + k * 2], v[i + 4 + k * 2]))
		if int(v[i]) in [1, 2] and Geometry2D.is_point_in_polygon(pts[n / 2], contorno):
			linhas.append(pts)
		i += 3 + n * 2
	var postas := {}
	for a in linhas.size():
		var pa: PackedVector2Array = linhas[a]
		var s := 0.0
		for k in pa.size() - 1:
			var seg := pa[k + 1] - pa[k]
			var comp := seg.length()
			while s < comp:
				var p := pa[k] + seg * (s / comp)
				for b in linhas.size():
					if b == a:
						continue
					var pb: PackedVector2Array = linhas[b]
					for j in pb.size() - 1:
						var q := Geometry2D.get_closest_point_to_segment(p, pb[j], pb[j + 1])
						var d := p.distance_to(q)
						var outro := (pb[j + 1] - pb[j]).normalized()
						if d > 7.0 and d < 16.0 and absf(outro.dot(seg / comp)) > 0.95:
							var meio := (p + q) * 0.5
							var chave := Vector2i(floori(meio.x / 9.0), floori(meio.y / 9.0))
							if not postas.has(chave) and mapa.via_em(meio.x, meio.y) < 0:
								postas[chave] = true
								mapa.plantar("palmeira", meio.x, meio.y, 0.72 + fmod(absf(meio.x), 0.18), meio.y)
				s += 18.0
			s -= comp


## Árvores grandes (mangueiras, oitis) espalhadas no núcleo do campus, fora das ruas, prédios e pátios cobertos.
static func _arvores(mapa: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var postas := 0
	for tentativa in 900:
		var x := NUCLEO.position.x + rng.randf() * NUCLEO.size.x
		var z := NUCLEO.position.y + rng.randf() * NUCLEO.size.y
		var livre := true
		for d: Vector2 in [Vector2.ZERO, Vector2(5, 0), Vector2(-5, 0), Vector2(0, 5), Vector2(0, -5)]:
			if mapa.via_em(x + d.x, z + d.y) >= 0 or mapa.bateu(x + d.x * 0.6, z + d.y * 0.6) or mapa._coberto(x + d.x, z + d.y):
				livre = false
				break
		if not livre:
			continue
		var r := rng.randf()
		var nome := "arvore1" if r < 0.6 else ("arvore2" if r < 0.9 else "arvore0")
		mapa.plantar(nome, x, z, rng.randf_range(0.9, 1.35), rng.randf() * TAU)
		postas += 1
		if postas >= 170:
			break
