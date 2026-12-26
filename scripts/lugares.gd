extends RefCounted
## Praças e escolas de Januária pelo contorno do OSM (dados/januaria/lugares.json, de tools/osm/preparar.py):
## - praça: piso de calçada acompanhando o chão, canteiro de grama no meio das grandes, bancos de concreto na borda e
##   palmeiras em volta; na Praça Getúlio Vargas, a fonte da flor de lótus (pétalas verde-azuladas no lago redondo com
##   a cerquinha de arcos brancos) e o letreiro colorido JANUÁRIA, como nas fotos;
## - escola estadual: muro branco com barrado azul em volta do terreno, portão do lado da rua e a placa com o nome.

const Malha := preload("res://scripts/malha.gd")
const ARQUIVO := "lugares.json" # em mapa.PASTA
const LOTUS := "Praça Getúlio Vargas"
const CORES_LETREIRO := [Color(0.95, 0.45, 0.05), Color(0.98, 0.7, 0.05), Color(0.9, 0.2, 0.1), Color(0.98, 0.55, 0.0)]


static func montar(mapa: Node3D) -> Node3D:
	var no := Node3D.new()
	no.name = "PracasEscolas"
	if not FileAccess.file_exists(mapa.PASTA + ARQUIVO):
		return no
	for l: Array in JSON.parse_string(FileAccess.get_file_as_string(mapa.PASTA + ARQUIVO)):
		var pts := PackedVector2Array()
		for q in l[2]:
			pts.append(Vector2(q[0], q[1]))
		if Geometry2D.is_polygon_clockwise(pts):
			pts.reverse()
		# cada lugar na sua malha: a câmera descarta o que está fora da tela
		var g := {piso = Malha.new(), grama = Malha.new(), concreto = Malha.new(), tinta = Malha.new(), paredes = Malha.new(), agua = Malha.new()}
		if l[0] == "praca":
			_praca(mapa, g, no, pts, l[1])
		elif l[0] == "escola" and l[1] != "" and l[1] != preload("res://scripts/edificios_bonito.gd").ESCOLA: # essa é feita à mão
			_escola(mapa, g, no, pts, l[1])
		var mesh := ArrayMesh.new()
		g.piso.gravar(mesh, mapa.mat_calcada)
		g.grama.gravar(mesh, mapa.mat_tinta)
		g.concreto.gravar(mesh, mapa.mat_concreto)
		g.tinta.gravar(mesh, mapa.mat_tinta)
		g.paredes.gravar(mesh, mapa.mat_parede, true)
		g.agua.gravar(mesh, mapa.mat_agua)
		if mesh.get_surface_count() > 0:
			var mi := MeshInstance3D.new()
			mi.name = l[1] if l[1] != "" else "Praca"
			mi.mesh = mesh
			no.add_child(mi)
	return no


static func _centroide(pts: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / pts.size()


static func _area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		a += pts[i].cross(pts[(i + 1) % pts.size()])
	return absf(a) * 0.5


## Piso em células de `passo` m dentro do polígono, fora das ruas, `acima` do chão.
static func _piso(mapa: Node3D, m: Malha, pts: PackedVector2Array, passo: float, acima: float, cor: Color, dentro := Callable()) -> void:
	var caixa := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		caixa = caixa.expand(p)
	var x := caixa.position.x
	while x < caixa.end.x:
		var z := caixa.position.y
		while z < caixa.end.y:
			var meio := Vector2(x + passo * 0.5, z + passo * 0.5)
			if Geometry2D.is_point_in_polygon(meio, pts) and mapa.via_em(meio.x, meio.y) < 0 and (not dentro.is_valid() or dentro.call(meio)):
				var q := [Vector3(x, 0, z), Vector3(x + passo, 0, z), Vector3(x + passo, 0, z + passo), Vector3(x, 0, z + passo)]
				for k in 4:
					q[k].y = mapa.chao(q[k].x, q[k].z) + acima
				m.quad(q[0], q[1], q[2], q[3], Vector3.UP, cor)
			z += passo
		x += passo


# ---------- praças ----------

static func _praca(mapa: Node3D, g: Dictionary, no: Node3D, pts: PackedVector2Array, nome: String) -> void:
	var area := _area(pts)
	if area < 150.0 or area > 40000.0:
		return
	var c := _centroide(pts)
	var caixa: Array = mapa._caixa_minima(pts) # sem capim e pedra nascendo no piso (as palmeiras são postas abaixo)
	mapa._sem_plantas.append([caixa[0], caixa[1], caixa[2].x - 1.0, caixa[2].y - 1.0])
	var miolo := Geometry2D.offset_polygon(pts, -6.0)
	var lotus := nome == LOTUS
	var tem_grama := area > 900.0 and not miolo.is_empty() and not lotus
	var lago := 7.5 # raio do lago da fonte
	_piso(mapa, g.piso, pts, 2.0, 0.07, Color(0.93, 0.92, 0.9), func(p: Vector2) -> bool:
		if lotus and p.distance_to(c) < lago + 0.6:
			return false
		return not tem_grama or not Geometry2D.is_point_in_polygon(p, miolo[0]))
	if lotus: # anel de grama em volta do lago
		var anel_grama := func(p: Vector2) -> bool: return p.distance_to(c) > lago + 0.6 and p.distance_to(c) < lago + 3.0
		_piso(mapa, g.grama, pts, 1.0, 0.09, Color(0.2, 0.36, 0.1).srgb_to_linear(), anel_grama)
	if tem_grama:
		_piso(mapa, g.grama, miolo[0], 2.0, 0.09, Color(0.2, 0.36, 0.1).srgb_to_linear())
		# meio-fio do canteiro
		var m: PackedVector2Array = miolo[0]
		for i in m.size():
			var a := m[i]
			var b := m[(i + 1) % m.size()]
			var comp := a.distance_to(b)
			var meio := (a + b) * 0.5
			var giro := -(b - a).angle()
			g.concreto.caixa(Vector3(meio.x, mapa.chao(meio.x, meio.y) + 0.12, meio.y), Vector3(comp * 0.5, 0.12, 0.08), giro, Color(0.85, 0.85, 0.83))
	# bancos de concreto e palmeiras pela borda, de frente pro meio
	var borda := Geometry2D.offset_polygon(pts, -2.5)
	if borda.is_empty():
		return
	var anel: PackedVector2Array = borda[0]
	var andado := 0.0
	var proximo := 6.0
	var palmeira := true
	for i in anel.size():
		var a := anel[i]
		var b := anel[(i + 1) % anel.size()]
		var comp := a.distance_to(b)
		while proximo < andado + comp:
			var p := a.lerp(b, (proximo - andado) / comp)
			if mapa.via_em(p.x, p.y) < 0:
				var pra_dentro := (c - p).normalized()
				if palmeira:
					mapa.plantar("palmeira", p.x, p.y, 0.6 + fmod(absf(p.x * 0.37), 0.2), p.y)
				else:
					var giro := -pra_dentro.angle() + PI * 0.5
					var y: float = mapa.chao(p.x, p.y)
					g.concreto.caixa(Vector3(p.x, y + 0.42, p.y), Vector3(0.9, 0.05, 0.22), giro, Color(0.82, 0.82, 0.8))
					for s: float in [-0.65, 0.65]:
						var pe := p + Vector2(s, 0).rotated(-giro)
						g.concreto.caixa(Vector3(pe.x, y + 0.2, pe.y), Vector3(0.08, 0.2, 0.18), giro, Color(0.78, 0.78, 0.76))
					mapa.parede(p.x, p.y, giro, 0.95, 0.3)
				palmeira = not palmeira
			proximo += 7.0
		andado += comp
	if lotus:
		_fonte_lotus(mapa, g, no, c, lago)
		_letreiro(mapa, no, pts, c)


## Fonte da Praça Getúlio Vargas: lago redondo com borda de concreto, cerquinha de arcos brancos e a flor de lótus de
## pétalas pontudas verde-azuladas (anel de fora maior e aberto, anel de dentro mais fechado).
static func _fonte_lotus(mapa: Node3D, g: Dictionary, no: Node3D, c: Vector2, raio: float) -> void:
	var y: float = mapa.chao(c.x, c.y)
	var lados := 32
	for k in lados: # água e borda
		var a0 := TAU * k / lados
		var a1 := TAU * (k + 1) / lados
		var p0 := c + Vector2.from_angle(a0) * raio
		var p1 := c + Vector2.from_angle(a1) * raio
		g.agua.tri(Vector3(c.x, y + 0.25, c.y), Vector3(p0.x, y + 0.25, p0.y), Vector3(p1.x, y + 0.25, p1.y), Vector3.UP, Color.WHITE)
		var meio := (p0 + p1) * 0.5
		g.concreto.caixa(Vector3(meio.x, y + 0.25, meio.y), Vector3(p0.distance_to(p1) * 0.55, 0.3, 0.25), -(p1 - p0).angle(), Color(0.86, 0.86, 0.84))
		# cerquinha: um arco branco por lado, logo fora da borda
		var f0 := c + Vector2.from_angle(a0) * (raio + 0.8)
		var f1 := c + Vector2.from_angle(a1) * (raio + 0.8)
		var arco := []
		for s in 7:
			var t := s / 6.0
			var p := f0.lerp(f1, t)
			arco.append(Vector3(p.x, y + 0.08 + sin(t * PI) * 0.5, p.y))
		for s in 6:
			var a: Vector3 = arco[s]
			var b: Vector3 = arco[s + 1]
			g.tinta.caixa((a + b) * 0.5, Vector3(a.distance_to(b) * 0.5, 0.02, 0.02), -(Vector2(b.x, b.z) - Vector2(a.x, a.z)).angle(), Color(0.95, 0.95, 0.95))
	mapa.parede(c.x, c.y, 0.0, raio + 0.9, raio + 0.9)
	mapa._sem_plantas.append([c, 0.0, raio + 1.0, raio + 1.0])
	var azul := Color(0.12, 0.55, 0.55).srgb_to_linear()
	var claro := Color(0.55, 0.85, 0.85).srgb_to_linear()
	var base := Vector3(c.x, y + 0.3, c.y)
	for anel in 2:
		var n := 8
		var r0 := 1.2 if anel == 0 else 0.6
		var alto := 4.2 if anel == 0 else 5.4
		var abre := 3.6 if anel == 0 else 2.2
		for k in n:
			var ang := TAU * (k + anel * 0.5) / n
			var dir := Vector3(cos(ang), 0, sin(ang))
			var lado := Vector3(-dir.z, 0, dir.x)
			var largura := 2.0 if anel == 0 else 1.5
			var pe_a := base + dir * r0 - lado * largura * 0.35
			var pe_b := base + dir * r0 + lado * largura * 0.35
			var ponta := base + dir * abre + Vector3.UP * alto
			var lado_a := base + dir * (r0 + abre) * 0.55 - lado * largura + Vector3.UP * alto * 0.45
			var lado_b := base + dir * (r0 + abre) * 0.55 + lado * largura + Vector3.UP * alto * 0.45
			var normal := (dir - Vector3.UP * 0.4).normalized()
			# pétala: losango dobrado no meio (o vinco claro, as bordas escuras), visto dos dois lados
			for frente: float in [1.0, -1.0]:
				g.tinta.tri(pe_a, lado_a, ponta, normal * frente, azul)
				g.tinta.tri(pe_b, lado_b, ponta, normal * frente, azul.lerp(claro, 0.25))
				g.tinta.tri(pe_a, pe_b, ponta, normal * frente, claro)
	# luz verde-azulada no meio, como à noite nas fotos (de dia quase não aparece)
	var luz := OmniLight3D.new()
	luz.light_color = Color(0.4, 0.9, 0.85)
	luz.light_energy = 0.6
	luz.omni_range = 9.0
	luz.position = Vector3(c.x, y + 2.0, c.y)
	luz.distance_fade_enabled = true
	luz.distance_fade_begin = 200.0
	no.add_child(luz)


## Letreiro JANUÁRIA de letras coloridas sobre a base branca, na borda da praça que dá pra rua mais perto.
static func _letreiro(mapa: Node3D, no: Node3D, pts: PackedVector2Array, c: Vector2) -> void:
	var melhor := Vector2.ZERO
	var perto := INF
	for i in pts.size(): # o meio de lado mais perto de rua
		var meio := (pts[i] + pts[(i + 1) % pts.size()]) * 0.5
		for d in [4.0, 8.0, 12.0]:
			var q: Vector2 = meio + (meio - c).normalized() * d
			if mapa.via_em(q.x, q.y) >= 0 and d < perto:
				perto = d
				melhor = meio
	if perto == INF:
		melhor = (pts[0] + pts[1]) * 0.5
	var p := melhor + (c - melhor).normalized() * 4.0
	var y: float = mapa.chao(p.x, p.y)
	var olha := (melhor - c).normalized() # o letreiro olha pra rua
	var giro := atan2(olha.x, olha.y)
	var base := MeshInstance3D.new()
	var caixa := BoxMesh.new()
	caixa.size = Vector3(7.6, 0.6, 1.0)
	base.mesh = caixa
	var branco := StandardMaterial3D.new()
	branco.albedo_color = Color(0.95, 0.95, 0.93)
	base.material_override = branco
	base.position = Vector3(p.x, y + 0.3, p.y)
	base.rotation.y = giro
	no.add_child(base)
	var letras := "JANUÁRIA"
	for i in letras.length():
		var l := Label3D.new()
		l.text = letras[i]
		l.font_size = 260
		l.outline_size = 24
		l.outline_modulate = Color(0.55, 0.12, 0.04)
		l.modulate = CORES_LETREIRO[i % CORES_LETREIRO.size()]
		l.pixel_size = 0.005
		l.double_sided = true
		var x := (i - (letras.length() - 1) * 0.5) * 0.9
		l.position = base.position + Vector3(x, 0.95, 0.0).rotated(Vector3.UP, giro)
		l.rotation.y = giro
		no.add_child(l)
	mapa.parede(p.x, p.y, -giro, 3.8, 0.5)


# ---------- escolas ----------

## Muro de 2 m em volta do terreno (branco com barrado azul), aberto no lado da rua com o portão, e a placa do nome.
static func _escola(mapa: Node3D, g: Dictionary, no: Node3D, pts: PackedVector2Array, nome: String) -> void:
	var c := _centroide(pts)
	var portao := -1 # o lado com mais rua na frente
	var melhor := 0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var fora := (a + b) * 0.5 - c
		var conta := 0
		for t in [0.25, 0.5, 0.75]:
			var q: Vector2 = a.lerp(b, t) + fora.normalized() * 7.0
			if mapa.via_em(q.x, q.y) >= 0:
				conta += 1
		if conta > melhor:
			melhor = conta
			portao = i
	var cor := Color(0.95, 0.95, 0.93).srgb_to_linear()
	cor.a = 1.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var comp := a.distance_to(b)
		var dir := (b - a) / comp
		var trechos := [[0.0, comp]]
		if i == portao and comp > 8.0:
			trechos = [[0.0, comp * 0.5 - 2.5], [comp * 0.5 + 2.5, comp]]
		for t: Array in trechos:
			var s: float = t[0]
			while s < t[1] - 0.1: # em pedaços de até 6 m, pulando onde passa rua
				var s1 := minf(s + 6.0, t[1])
				var p0 := a + dir * s
				var p1 := a + dir * s1
				var meio := (p0 + p1) * 0.5
				if mapa.via_em(meio.x, meio.y) < 0 and not mapa.bateu(meio.x, meio.y):
					var y0 := minf(mapa.chao(p0.x, p0.y), mapa.chao(p1.x, p1.y)) - 0.3
					var y1 := maxf(mapa.chao(p0.x, p0.y), mapa.chao(p1.x, p1.y)) + 2.0
					var normal := Vector3(-dir.y, 0, dir.x)
					for lado: float in [1.0, -1.0]:
						g.paredes.quad(Vector3(p0.x, y0, p0.y), Vector3(p1.x, y0, p1.y), Vector3(p1.x, y1, p1.y), Vector3(p0.x, y1, p0.y), normal * lado, cor,
							[Vector2(s, 0), Vector2(s1, 0), Vector2(s1, y1 - y0), Vector2(s, y1 - y0)], Vector2(5.0, -1.0))
					var capa := Color(0.1, 0.25, 0.6)
					g.tinta.caixa(Vector3(meio.x, y1 + 0.04, meio.y), Vector3((s1 - s) * 0.5, 0.04, 0.14), -dir.angle(), capa)
					g.tinta.caixa(Vector3(meio.x, y0 + 0.3 + 0.45, meio.y), Vector3((s1 - s) * 0.5, 0.45, 0.13), -dir.angle(), capa) # barrado
					mapa.parede(meio.x, meio.y, -dir.angle(), (s1 - s) * 0.5, 0.15)
				s = s1
	if portao < 0:
		return
	# placa em cima do portão: branca com o nome em azul
	var a := pts[portao]
	var b := pts[(portao + 1) % pts.size()]
	var meio := (a + b) * 0.5
	var fora := Vector2(-(b - a).y, (b - a).x).normalized()
	if fora.dot(meio - c) < 0.0:
		fora = -fora
	var y: float = mapa.chao(meio.x, meio.y)
	var giro := atan2(fora.x, fora.y)
	var placa := MeshInstance3D.new()
	var caixa := BoxMesh.new()
	caixa.size = Vector3(6.4, 1.1, 0.1)
	placa.mesh = caixa
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.96, 0.96, 0.94)
	placa.material_override = mat
	placa.position = Vector3(meio.x, y + 3.0, meio.y)
	placa.rotation.y = giro
	no.add_child(placa)
	for s: float in [-1.0, 1.0]:
		var pe := meio + (b - a).normalized() * 2.6 * s
		var poste := MeshInstance3D.new()
		var cx := BoxMesh.new()
		cx.size = Vector3(0.18, 3.5, 0.18)
		poste.mesh = cx
		poste.material_override = mat
		poste.position = Vector3(pe.x, mapa.chao(pe.x, pe.y) + 1.75, pe.y)
		no.add_child(poste)
		mapa.parede(pe.x, pe.y, 0.0, 0.15, 0.15)
	var texto := Label3D.new()
	texto.text = nome.replace("Escola Estadual", "E. E.").to_upper()
	texto.font_size = 64
	texto.pixel_size = 0.0045
	texto.width = 1300.0
	texto.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texto.outline_size = 0
	texto.modulate = Color(0.05, 0.22, 0.55)
	texto.position = placa.position + Vector3(fora.x, 0, fora.y) * 0.06
	texto.rotation.y = giro
	no.add_child(texto)
