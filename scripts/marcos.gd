extends RefCounted
## Lugares de Januária modelados à parte (referência: Street View e fotos de 2026), postos onde o OSM/Maps diz:
## Honda Jamesmoto (Av. Cônego Ramiro Leite), Star Motos Yamaha (R. Cel. Serrão), Terminal Rodoviário,
## portaria do IFNMG Campus Januária (o campus por dentro em scripts/campus_if.gd) e o Autódromo do Sertão (arquibancada, boxes e pórtico de largada).
## Sem logotipos das marcas: só as cores das fachadas e o nome das lojas.

const Malha := preload("res://scripts/malha.gd")
const CampusIF := preload("res://scripts/campus_if.gd")
const Lugares := preload("res://scripts/lugares.gd")
const Edificios := preload("res://scripts/edificios.gd")


static func montar(mapa: Node3D) -> Node3D:
	var no := Node3D.new()
	no.name = "Marcos"
	var m: Dictionary = mapa.marcos
	no.add_child(_honda(mapa, m.honda))
	no.add_child(_yamaha(mapa, m.yamaha))
	if m.has("rodoviaria_contorno"):
		no.add_child(_rodoviaria(mapa, m.rodoviaria_contorno))
	if m.has("if_contorno") and m.has("portaria_if"):
		no.add_child(_if(mapa, m))
		no.add_child(CampusIF.montar(mapa))
	no.add_child(_autodromo(mapa, m.autodromo))
	no.add_child(Lugares.montar(mapa))
	no.add_child(Edificios.montar(mapa))
	for filho in no.get_children():
		for mi in filho.find_children("*", "GeometryInstance3D", true, false):
			mi.visibility_range_end = 900.0
	return no


static func _lin(c: Color) -> Color:
	return c.srgb_to_linear()


## Onde a loja encosta na rua: [ponto na beira da calçada, normal pra dentro do lote, direção da rua].
static func _frente(mapa: Node3D, x: float, z: float) -> Array:
	var melhor := -1
	var dist := INF
	var c: Vector2i = mapa._celula(x, z)
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			for k in mapa._grade_vias.get(c + Vector2i(dx, dz), []):
				var o: int = k * mapa.CV
				if int(mapa.vias[o + 7]) > 2:
					continue
				var a := Vector2(mapa.vias[o], mapa.vias[o + 1])
				var b := Vector2(mapa.vias[o + 3], mapa.vias[o + 4])
				var p := Geometry2D.get_closest_point_to_segment(Vector2(x, z), a, b)
				if p.distance_to(Vector2(x, z)) < dist:
					dist = p.distance_to(Vector2(x, z))
					melhor = k
	var o: int = melhor * mapa.CV
	var a := Vector2(mapa.vias[o], mapa.vias[o + 1])
	var b := Vector2(mapa.vias[o + 3], mapa.vias[o + 4])
	var p := Geometry2D.get_closest_point_to_segment(Vector2(x, z), a, b)
	var dentro := (Vector2(x, z) - p).normalized()
	if dentro == Vector2.ZERO:
		dentro = (b - a).orthogonal().normalized()
	var beira: Vector2 = p + dentro * (mapa.vias[o + 6] + 2.2)
	return [Vector3(beira.x, 0, beira.y), Vector3(dentro.x, 0, dentro.y), Vector3((b - a).normalized().x, 0, (b - a).normalized().y)]


static func _texto(pai: Node3D, texto: String, pos: Vector3, giro: float, tamanho: int, cor := Color.WHITE) -> void:
	var l := Label3D.new()
	l.text = texto
	l.font_size = tamanho
	l.pixel_size = 0.01
	l.modulate = cor
	l.outline_size = 0
	l.double_sided = false
	l.position = pos
	l.rotation.y = giro
	pai.add_child(l)


static func _malha(pai: Node3D, nome: String, m: Malha, mapa: Node3D) -> void:
	var mesh := ArrayMesh.new()
	m.gravar(mesh, mapa.mat_concreto) # concreto de foto tingido: fachadas não ficam chapadas
	var mi := MeshInstance3D.new()
	mi.name = nome
	mi.mesh = mesh
	pai.add_child(mi)


## Loja de frente pra rua: devolve [nó, malha, base, giro] com o x local ao longo da rua e -z pra calçada.
static func _loja(mapa: Node3D, x: float, z: float, largura: float, fundo: float, nome: String) -> Array:
	var f := _frente(mapa, x, z)
	var dentro: Vector3 = f[1]
	var giro := atan2(dentro.x, dentro.z) # z local aponta pra dentro do lote
	var beira: Vector3 = f[0]
	var centro := beira + dentro * (fundo * 0.5 + 0.5)
	var no := Node3D.new()
	no.name = nome
	no.position = Vector3(centro.x, mapa.chao(beira.x, beira.z), centro.z)
	no.rotation.y = giro
	mapa.parede(centro.x, centro.z, giro, largura * 0.5, fundo * 0.5)
	return [no, Malha.new(), giro]


static func _honda(mapa: Node3D, m: Array) -> Node3D:
	var w := 12.0
	var d := 16.0
	var l := _loja(mapa, m[0], m[1], w, d, "HondaJamesmoto")
	var no: Node3D = l[0]
	var g: Malha = l[1]
	var branco := _lin(Color(0.95, 0.95, 0.95))
	var vermelho := _lin(Color(0.82, 0.06, 0.08))
	var cinza := _lin(Color(0.7, 0.7, 0.7))
	var vidro := _lin(Color(0.12, 0.14, 0.18))
	g.caixa(Vector3(0, 3.6, 0), Vector3(w / 2, 4.0, d / 2), 0.0, branco) # prédio de 2 andares, branco
	var f := -d / 2 - 0.02 # a fachada
	g.caixa(Vector3(0, 4.6, f - 0.35), Vector3(w / 2 + 0.2, 0.6, 0.35), 0.0, vermelho) # faixa vermelha
	g.caixa(Vector3(0, 5.6, f - 0.2), Vector3(w / 2, 0.4, 0.2), 0.0, cinza) # faixa cinza de cima
	g.caixa(Vector3(0, 0.15, f - 0.05), Vector3(w / 2, 0.15, 0.05), 0.0, vermelho) # rodapé vermelho
	for s: float in [-1.0, 1.0]: # duas vitrines de vidro com caixilho de alumínio
		g.caixa(Vector3(s * 2.9, 1.95, f - 0.03), Vector3(2.3, 1.65, 0.03), 0.0, vidro)
		g.caixa(Vector3(s * 2.9, 3.62, f - 0.06), Vector3(2.35, 0.05, 0.05), 0.0, cinza)
		g.caixa(Vector3(s * 2.9, 1.95, f - 0.06), Vector3(0.04, 1.65, 0.05), 0.0, cinza)
	g.caixa(Vector3(-2.0, 6.9, f - 0.03), Vector3(0.8, 0.5, 0.03), 0.0, vidro) # janela de cima
	_texto(no, "JAMES MOTO SHOP", Vector3(0, 4.6, f - 0.72), PI, 96)
	_malha(no, "Fachada", g, mapa)
	return no


static func _yamaha(mapa: Node3D, m: Array) -> Node3D:
	var w := 14.0
	var d := 18.0
	var l := _loja(mapa, m[0], m[1], w, d, "StarMotos")
	var no: Node3D = l[0]
	var g: Malha = l[1]
	var acm := _lin(Color(0.78, 0.79, 0.8))
	var preto := _lin(Color(0.08, 0.08, 0.09))
	var azul := _lin(Color(0.06, 0.1, 0.32))
	var vidro := _lin(Color(0.1, 0.13, 0.17))
	g.caixa(Vector3(0, 4.0, 0), Vector3(w / 2, 4.4, d / 2), 0.0, acm) # fachada de alumínio composto prata
	var f := -d / 2 - 0.02
	g.caixa(Vector3(-w / 2 + 1.6, 4.0, f - 0.1), Vector3(1.6, 4.4, 0.1), 0.0, preto) # coluna preta da esquerda
	g.caixa(Vector3(1.4, 3.1, f - 0.04), Vector3(4.6, 3.0, 0.04), 0.0, vidro) # vidro alto (pé-direito duplo)
	for i in 6:
		g.caixa(Vector3(-3.2 + i * 1.84, 3.1, f - 0.08), Vector3(0.05, 3.0, 0.05), 0.0, acm)
	g.caixa(Vector3(1.4, 6.9, f - 0.2), Vector3(4.6, 0.55, 0.2), 0.0, azul) # placa azul-escura
	_texto(no, "STAR MOTOS", Vector3(1.4, 6.9, f - 0.42), PI, 110)
	for i in 5: # motos paradas na calçada, como no Street View (só a silhueta)
		var x := -4.5 + i * 2.2
		g.caixa(Vector3(x, 0.55, f - 2.6), Vector3(0.12, 0.35, 0.95), 0.25, preto)
		g.caixa(Vector3(x, 0.95, f - 2.5), Vector3(0.18, 0.12, 0.4), 0.25, azul)
	_malha(no, "Fachada", g, mapa)
	return no


## Terminal Rodoviário (Av. Cônego Ramiro Leite, 848; Street View mai/2026): pátio dos ônibus lá embaixo da descida,
## com a cobertura de aço cinza sobre pilares (dá pra entrar de moto por baixo), o prédio do terminal num lado,
## ônibus nas plataformas e a rotatória com o monumento de pilares brancos na frente.
const MONUMENTO_RODOVIARIA := Vector2(-750.0, -1052.0) # Street View: na esquina do pátio com a Av. Cônego Ramiro Leite


static func _rodoviaria(mapa: Node3D, contorno: Array) -> Node3D:
	var pts := PackedVector2Array()
	for p in contorno:
		pts.append(Vector2(p[0], p[1]))
	var caixa: Array = mapa._caixa_minima(pts)
	var c: Vector2 = caixa[0]
	var giro: float = caixa[1]
	var meia: Vector2 = caixa[2]
	var no := Node3D.new()
	no.name = "Rodoviaria"
	var y: float = mapa.chao(c.x, c.y)
	no.position = Vector3(c.x, y, c.y)
	no.rotation.y = giro
	var mundo := func(local: Vector2) -> Vector2: return c + local.rotated(-giro)
	# o contorno do satélite tinha virado um prédio de tijolo (e casas) dentro do pátio, com as batidas deles:
	# saem, e só fica o que é feito aqui
	var dentro := func(w: Vector2) -> bool:
		var l := (w - c).rotated(giro)
		return absf(l.x) < meia.x + 2.0 and absf(l.y) < meia.y + 2.0
	for k in mapa.predios.size():
		if dentro.call(mapa._centro(mapa.predios[k][0])):
			mapa.predios_especiais[k] = true
	for k in mapa.casas.size() / mapa.CC:
		if dentro.call(Vector2(mapa.casas[k * mapa.CC], mapa.casas[k * mapa.CC + 1])):
			mapa.casas_especiais[k] = false
	mapa.liberar(c.x, c.y, giro, meia.x + 2.0, meia.y + 2.0)
	mapa._sem_plantas.append([c, giro, meia.x + 1.0, meia.y + 1.0])
	var g := Malha.new()
	var metal := _lin(Color(0.5, 0.52, 0.55))
	# piso do pátio: concreto acompanhando o chão (a moto anda no chão do terreno ali); de 1 m em 1 m pra seguir
	# a dobra dos triângulos do terreno na descida sem o chão furar o piso
	var piso := Malha.new()
	var passo := 1.0
	var nx := int(meia.x * 2.0 / passo) + 1
	var nz := int(meia.y * 2.0 / passo) + 1
	for i in nx:
		for j in nz:
			var q := []
			for d in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				var l := Vector2(-meia.x + (i + d.x) * meia.x * 2.0 / nx, -meia.y + (j + d.y) * meia.y * 2.0 / nz)
				var w: Vector2 = mundo.call(l)
				q.append(Vector3(l.x, mapa.chao(w.x, w.y) - y + 0.05, l.y))
			piso.quad(q[0], q[1], q[2], q[3], Vector3.UP, _lin(Color(0.72, 0.71, 0.69)))
	# Street View (mai/2026): o pátio é plano, mais baixo que a avenida; uma cobertura grande de aço com a faixa de
	# telha canelada clara em volta e o forro escuro, sobre UMA fileira de colunas brancas redondas no meio (com a
	# cabeça em Y), o prédio azul do terminal embaixo dela, ônibus brancos encostados, grade branca na beira do lado da
	# avenida e o monumento branco (4 lâminas segurando um funil) na esquina.
	var longo_x := meia.x >= meia.y # a cobertura vai ao longo do lado comprido
	var ao_longo := func(u: float, v: float) -> Vector2: return Vector2(u, v) if longo_x else Vector2(v, u)
	var giro_l := 0.0 if longo_x else PI / 2.0
	var comp := minf(maxf(meia.x, meia.y) - 6.0, 30.0) # meio comprimento da cobertura
	var larg := minf(minf(meia.x, meia.y) - 4.0, 12.0) # meia largura
	var teto := 7.5 # acima do pátio
	var branco := _lin(Color(0.93, 0.93, 0.91))
	var telha := _lin(Color(0.82, 0.83, 0.84))
	var forro := _lin(Color(0.16, 0.17, 0.19))
	var meio3 := func(u: float, v: float, y: float) -> Vector3:
		var l: Vector2 = ao_longo.call(u, v)
		return Vector3(l.x, y, l.y)
	var tam3 := func(u: float, y: float, v: float) -> Vector3: return Vector3(u, y, v) if longo_x else Vector3(v, y, u)
	g.caixa(meio3.call(0, 0, teto + 0.06), tam3.call(comp, 0.06, larg), 0.0, telha) # aço claro em cima
	g.caixa(meio3.call(0, 0, teto - 0.04), tam3.call(comp, 0.04, larg), 0.0, forro, false) # forro escuro embaixo
	# faixa de telha canelada em volta: tiras verticais claras e escuras alternadas
	var faixa := 0.6
	for lado: float in [-1.0, 1.0]:
		g.caixa(meio3.call(0, lado * larg, teto + faixa * 0.5), tam3.call(comp, faixa, 0.04), 0.0, telha)
		g.caixa(meio3.call(lado * comp, 0, teto + faixa * 0.5), tam3.call(0.04, faixa, larg), 0.0, telha)
		var k := -comp
		while k < comp:
			g.caixa(meio3.call(k, lado * (larg + 0.03), teto + faixa * 0.5), tam3.call(0.06, faixa, 0.02), 0.0, telha.darkened(0.25))
			k += 0.5
	# colunas brancas no meio, a cada 10 m, com a cabeça em Y segurando o forro
	var u := -comp + 4.0
	while u <= comp - 4.0:
		var lp: Vector2 = ao_longo.call(u, 0.0)
		var wp: Vector2 = mundo.call(lp)
		var base: float = mapa.chao(wp.x, wp.y) - y
		g.caixa(Vector3(lp.x, (base + teto - 1.2) * 0.5, lp.y), Vector3(0.28, (teto - 1.2 - base) * 0.5, 0.28), 0.0, branco)
		for s: float in [-1.0, 1.0]:
			var braco: Vector2 = ao_longo.call(u, s * 0.9)
			g.caixa(Vector3(braco.x, teto - 0.6, braco.y), tam3.call(0.18, 0.62, 0.95), giro_l, branco)
		mapa.parede(wp.x, wp.y, giro, 0.35, 0.35)
		u += 10.0
	# prédio azul do terminal embaixo da cobertura, de um lado da fileira de colunas
	var lado_predio := -larg * 0.5
	var cp: Vector2 = ao_longo.call(0.0, lado_predio)
	var wcp: Vector2 = mundo.call(cp)
	var chao_pred: float = mapa.chao(wcp.x, wcp.y) - y
	var azul := _lin(Color(0.13, 0.33, 0.68))
	g.caixa(Vector3(cp.x, chao_pred + 1.75, cp.y), tam3.call(comp * 0.45, 1.75, 2.6), 0.0, azul)
	g.caixa(Vector3(cp.x, chao_pred + 3.6, cp.y), tam3.call(comp * 0.47, 0.12, 2.8), 0.0, branco)
	for i in range(-int(comp * 0.45 / 3.2), int(comp * 0.45 / 3.2)): # vidros dos guichês e lanchonetes
		var gp: Vector2 = ao_longo.call(i * 3.2 + 1.6, lado_predio + 2.62)
		g.caixa(Vector3(gp.x, chao_pred + 1.5, gp.y), tam3.call(1.2, 1.0, 0.03), 0.0, _lin(Color(0.05, 0.06, 0.07)))
	var rot: Vector2 = ao_longo.call(0.0, lado_predio + 2.64)
	_texto(no, "TERMINAL RODOVIÁRIO DE JANUÁRIA", Vector3(rot.x, chao_pred + 3.05, rot.y), giro_l + (0.0 if longo_x else PI), 60, Color.WHITE)
	mapa.parede(wcp.x, wcp.y, giro + giro_l, comp * 0.45, 2.6)
	# ônibus brancos do outro lado das colunas
	for i in 3:
		var lp: Vector2 = ao_longo.call(-comp * 0.6 + i * comp * 0.6, larg * 0.55)
		var wp: Vector2 = mundo.call(lp)
		var base: float = mapa.chao(wp.x, wp.y) - y
		var cor := _lin([Color(0.94, 0.94, 0.95), Color(0.92, 0.92, 0.9), Color(0.85, 0.2, 0.15)][i])
		g.caixa(Vector3(lp.x, base + 1.85, lp.y), tam3.call(6.0, 1.55, 1.3), 0.0, cor)
		for s: float in [-1.0, 1.0]: # janelas escuras dos dois lados
			var jp: Vector2 = ao_longo.call(-comp * 0.6 + i * comp * 0.6, larg * 0.55 + s * 1.31)
			g.caixa(Vector3(jp.x, base + 2.45, jp.y), tam3.call(5.2, 0.4, 0.02), 0.0, _lin(Color(0.06, 0.08, 0.1)))
		mapa.parede(wp.x, wp.y, giro + giro_l, 6.0, 1.3)
	# grade branca na beira do lado da avenida (oeste), com a passagem do meio aberta (a rampa de pedestres)
	var oeste := -1.0 if mundo.call(ao_longo.call(0, -1)).x < mundo.call(ao_longo.call(0, 1)).x else 1.0
	var beira := (minf(meia.x, meia.y) - 0.5) * oeste
	var t := -maxf(meia.x, meia.y) + 1.0
	while t < maxf(meia.x, meia.y) - 1.0:
		if absf(t) > 2.5:
			var gp: Vector2 = ao_longo.call(t, beira)
			var wgp: Vector2 = mundo.call(gp)
			var gb: float = mapa.chao(wgp.x, wgp.y) - y
			g.caixa(Vector3(gp.x, gb + 0.55, gp.y), Vector3(0.03, 0.55, 0.03), 0.0, branco)
			g.caixa(Vector3(gp.x, gb + 1.08, gp.y), tam3.call(1.0, 0.025, 0.025), 0.0, branco)
			g.caixa(Vector3(gp.x, gb + 0.55, gp.y), tam3.call(1.0, 0.02, 0.02), 0.0, branco)
			mapa.parede(wgp.x, wgp.y, giro + giro_l, 1.0, 0.1)
		t += 2.0
	# monumento na esquina com a avenida: 4 lâminas brancas segurando um funil branco, ~13 m
	var wm := MONUMENTO_RODOVIARIA
	var ym: float = mapa.chao(wm.x, wm.y) - y
	var lm := (wm - c).rotated(giro)
	for i in 4:
		var a := i * TAU / 4.0 + PI / 4.0
		var lam := Vector2(lm.x + cos(a) * 0.9, lm.y + sin(a) * 0.9)
		g.caixa(Vector3(lam.x, ym + 4.5, lam.y), Vector3(0.45, 4.5, 0.08), a + PI / 2.0, branco)
	for k in 8: # funil: anéis cada vez mais largos
		var r := 1.0 + k * 0.17
		var yk := ym + 9.0 + k * 0.5
		for i in 12:
			var a := i * TAU / 12.0
			g.caixa(Vector3(lm.x + cos(a) * r, yk, lm.y + sin(a) * r), Vector3(r * 0.27, 0.26, 0.06), -a + PI / 2.0, branco)
	g.caixa(Vector3(lm.x, ym + 0.15, lm.y), Vector3(2.2, 0.15, 2.2), 0.0, _lin(Color(0.75, 0.74, 0.72)))
	mapa.parede(wm.x, wm.y, 0.0, 1.4, 1.4)
	_malha(no, "Terminal", g, mapa)
	var mesh := ArrayMesh.new()
	piso.gravar(mesh, mapa.mat_concreto)
	var mi := MeshInstance3D.new()
	mi.name = "Patio"
	mi.mesh = mesh
	no.add_child(mi)
	return no


## Portaria do IF (fotos do campus, 2024): pórtico de aço verde atravessando a rua com a placa branca do Instituto
## Federal em cima, guarita de tijolo aparente com laje de concreto e pilares verdes, portões verdes abertos e o
## muro baixo verde com o nome do campus.
static func _if(mapa: Node3D, m: Dictionary) -> Node3D:
	var p: Array = m.portaria_if
	var pos := Vector2(p[0], p[1])
	var centro := Vector2.ZERO
	for q in m.if_contorno:
		centro += Vector2(q[0], q[1])
	centro /= m.if_contorno.size()
	# a rua da portaria: entre as que saem daqui, a que aponta mais pro meio do campus
	var pra_dentro := (centro - pos).normalized()
	var melhor := -2.0
	var meia := 3.5
	for k in 72:
		var d := Vector2.from_angle(k * TAU / 72.0)
		var q := pos + d * 14.0
		var via: int = mapa.via_em(q.x, q.y)
		if via >= 0 and d.dot((centro - pos).normalized()) > melhor:
			melhor = d.dot((centro - pos).normalized())
			pra_dentro = d
			meia = mapa.vias[via * mapa.CV + 6]
	var no := Node3D.new()
	no.name = "PortariaIF"
	var base := pos + pra_dentro * 10.0
	no.position = Vector3(base.x, mapa.altura(base.x, base.y) - 0.05, base.y)
	no.rotation.y = atan2(pra_dentro.x, pra_dentro.y) # z local: pra dentro do campus; x local: atravessa a rua
	var giro := no.rotation.y
	var verde := _lin(Color(0.16, 0.5, 0.2))
	var aco := Malha.new()
	var vao := meia + 1.2
	for s: float in [-1.0, 1.0]: # pilares do pórtico
		aco.caixa(Vector3(s * vao, 2.6, 0), Vector3(0.22, 2.6, 0.22), 0.0, verde)
		var pilar := base + Vector2(s * vao, 0).rotated(-giro)
		mapa.parede(pilar.x, pilar.y, giro, 0.25, 0.25)
	aco.caixa(Vector3(0, 5.35, 0), Vector3(vao + 0.3, 0.25, 0.25), 0.0, verde) # viga
	aco.caixa(Vector3(0, 6.0, 0), Vector3(2.6, 0.55, 0.12), 0.0, verde) # moldura da placa
	var placa := Malha.new()
	placa.caixa(Vector3(0, 6.0, -0.02), Vector3(2.45, 0.45, 0.12), 0.0, _lin(Color(0.96, 0.96, 0.94)))
	# símbolo dos Institutos Federais na placa: círculo vermelho e quadrados verdes
	var vermelho := _lin(Color(0.8, 0.1, 0.1))
	for i in 3:
		for j in 3:
			var c := Vector3(-2.05 + i * 0.26, 6.28 - j * 0.26, -0.16)
			placa.caixa(c, Vector3(0.11, 0.11, 0.02), 0.0, vermelho if i == 0 and j == 0 else verde)
			placa.caixa(c + Vector3(0, 0, 0.32), Vector3(0.11, 0.11, 0.02), 0.0, vermelho if i == 0 and j == 0 else verde)
	for lado: float in [-1.0, 1.0]: # o letreiro dos dois lados (quem entra e quem sai)
		var z := -0.17 * lado
		var gira := PI if lado > 0.0 else 0.0
		_texto(no, "INSTITUTO FEDERAL", Vector3(0.25 * lado, 6.17, z), gira, 44, verde)
		_texto(no, "Norte de Minas Gerais · Campus Januária", Vector3(0.25 * lado, 5.85, z), gira, 22, _lin(Color(0.2, 0.2, 0.2)))
	# portões de grade verdes, abertos, encostados no muro
	for s: float in [-1.0, 1.0]:
		for k in 16:
			aco.caixa(Vector3(s * (vao + 0.4 + k * 0.12), 1.0, 0.3), Vector3(0.015, 1.0, 0.015), 0.0, verde)
		aco.caixa(Vector3(s * (vao + 1.3), 1.95, 0.3), Vector3(0.95, 0.04, 0.03), 0.0, verde)
		aco.caixa(Vector3(s * (vao + 1.3), 0.08, 0.3), Vector3(0.95, 0.04, 0.03), 0.0, verde)
		# alambrado verde baixo seguindo pros lados
		aco.caixa(Vector3(s * (vao + 9.0), 1.0, 0.3), Vector3(6.6, 0.02, 0.02), 0.0, verde)
		for k in 7:
			aco.caixa(Vector3(s * (vao + 2.6 + k * 2.1), 0.75, 0.3), Vector3(0.04, 0.75, 0.04), 0.0, verde)
		var cerca := base + Vector2(s * (vao + 9.0), 0.3).rotated(-giro)
		mapa.parede(cerca.x, cerca.y, giro, 6.8, 0.15)
	# guarita: à esquerda de quem entra, tijolo aparente, janelas de vidro, laje com beiral e pilares verdes
	var gx := -(vao + 4.0)
	var guarita := Malha.new()
	var tijolo := Color(1, 1, 1, 0.0) # alfa 0: tijolo aparente no shaders/parede.gdshader
	var gw := 1.9
	var gd := 1.6
	var pts := [Vector3(gx - gw, 0, -gd), Vector3(gx + gw, 0, -gd), Vector3(gx + gw, 0, gd), Vector3(gx - gw, 0, gd)]
	for f in 4:
		var a: Vector3 = pts[f]
		var b: Vector3 = pts[(f + 1) % 4]
		var largura := a.distance_to(b)
		guarita.quad(a, b, b + Vector3.UP * 2.7, a + Vector3.UP * 2.7, Vector3.UP.cross(b - a).normalized(), tijolo,
			[Vector2(0, 0), Vector2(largura, 0), Vector2(largura, 2.7), Vector2(0, 2.7)], Vector2(3.0, 11.0))
	_malha_parede(no, "Guarita", guarita, mapa)
	aco.caixa(Vector3(gx, 2.8, 0), Vector3(gw + 0.9, 0.1, gd + 0.9), 0.0, _lin(Color(0.55, 0.22, 0.15))) # laje com beiral
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			aco.caixa(Vector3(gx + sx * (gw + 0.6), 1.35, sz * (gd + 0.6)), Vector3(0.12, 1.35, 0.12), 0.0, verde)
	var vidro := Malha.new()
	vidro.caixa(Vector3(gx + gw + 0.01, 1.6, 0), Vector3(0.02, 0.5, 1.2), 0.0, _lin(Color(0.04, 0.05, 0.06)))
	vidro.caixa(Vector3(gx, 1.6, -gd - 0.01), Vector3(1.4, 0.5, 0.02), 0.0, _lin(Color(0.04, 0.05, 0.06)))
	var gp := base + Vector2(gx, 0).rotated(-giro)
	mapa.parede(gp.x, gp.y, giro, gw + 0.2, gd + 0.2)
	# muro baixo verde com o nome, logo depois da entrada, à direita
	var muro_x := vao + 6.0
	aco.caixa(Vector3(muro_x, 0.6, 12.0), Vector3(4.5, 0.6, 0.2), 0.0, verde)
	_texto(no, "INSTITUTO FEDERAL DO NORTE DE MINAS GERAIS", Vector3(muro_x, 0.85, 11.78), PI, 26, Color(0.95, 0.95, 0.9))
	_texto(no, "CAMPUS JANUÁRIA", Vector3(muro_x, 0.45, 11.78), PI, 34, Color(0.95, 0.95, 0.9))
	var mp := base + Vector2(muro_x, 12.0).rotated(-giro)
	mapa.parede(mp.x, mp.y, giro, 4.5, 0.25)
	var tinta := StandardMaterial3D.new() # aço pintado: um pouco de brilho
	tinta.vertex_color_use_as_albedo = true
	tinta.roughness = 0.45
	tinta.metallic = 0.3
	var mesh := ArrayMesh.new()
	aco.gravar(mesh, tinta)
	placa.gravar(mesh, mapa.mat_telhado)
	vidro.gravar(mesh, mapa.mat_tinta)
	var mi := MeshInstance3D.new()
	mi.name = "Portico"
	mi.mesh = mesh
	no.add_child(mi)
	return no


static func _malha_parede(pai: Node3D, nome: String, m: Malha, mapa: Node3D) -> void:
	var mesh := ArrayMesh.new()
	m.gravar(mesh, mapa.mat_parede, true)
	var mi := MeshInstance3D.new()
	mi.name = nome
	mi.mesh = mesh
	pai.add_child(mi)


## Linha de largada e chegada do autódromo, na frente da arquibancada (scripts/corrida.gd conta as voltas nela):
## [ponto na pista (fim de um trecho), direção da corrida, meia largura da pista].
const LARGADA_AUTODROMO := Vector2(0.0, 160.0) # no x/z local do autódromo (tools/osm/preparar.py): o meio da arquibancada


static func linha_autodromo(mapa: Node3D) -> Array:
	var m: Array = mapa.marcos.autodromo
	var alvo := Vector2(m[0], m[1]) + LARGADA_AUTODROMO.rotated(deg_to_rad(m[3]))
	var melhor := [alvo, Vector2.RIGHT, 6.5]
	var dist := INF
	for k in mapa.vias.size() / mapa.CV:
		var o: int = k * mapa.CV
		if int(mapa.vias[o + 7]) != mapa.Via.AUTODROMO:
			continue
		var a := Vector2(mapa.vias[o], mapa.vias[o + 1])
		var b := Vector2(mapa.vias[o + 3], mapa.vias[o + 4])
		if b.distance_to(alvo) < dist:
			dist = b.distance_to(alvo)
			melhor = [b, (b - a).normalized(), mapa.vias[o + 6]]
	return melhor


static func _autodromo(mapa: Node3D, m: Array) -> Node3D:
	var giro := deg_to_rad(m[3])
	var c := Vector2(m[0], m[1])
	var no := Node3D.new()
	no.name = "Autodromo"
	var g := Malha.new()
	var paredes := Malha.new()
	var concreto := _lin(Color(0.72, 0.72, 0.7))
	var assento := _lin(Color(0.15, 0.3, 0.7))
	var branco := _lin(Color(0.95, 0.95, 0.95))
	var paraw := func(lx: float, lz: float) -> Vector3: # ponto local do autódromo (como em tools/osm/preparar.py) no mundo
		var p := c + Vector2(lx, lz).rotated(giro)
		return Vector3(p.x, mapa.chao(p.x, p.y), p.y)
	var ang := -giro # giro do Godot em y que leva o x local pra direção da reta
	# arquibancada do lado de fora da reta dos boxes (z local 160): 6 degraus azuis com cobertura
	for i in range(-6, 7):
		var base: Vector3 = paraw.call(i * 24.0, 160.0 + 18.0)
		for degrau in 6:
			g.caixa(base + Vector3(0, 0.45 + degrau * 0.9, 0) + Vector3(0, 0, 0).rotated(Vector3.UP, ang) + (Vector3(0, 0, degrau * 1.4).rotated(Vector3.UP, ang)),
				Vector3(12.0, 0.45 + degrau * 0.9, 0.7), ang, concreto if degrau % 2 else assento)
		g.caixa(base + Vector3(0, 9.5, 0) + Vector3(0, 0, 4.0).rotated(Vector3.UP, ang), Vector3(12.0, 0.15, 5.0), ang, _lin(Color(0.85, 0.85, 0.85)), false)
	var meio: Vector3 = paraw.call(0.0, 160.0 + 21.0)
	mapa.parede(meio.x, meio.z, ang, 156.0, 6.0)
	# prédio dos boxes do lado de dentro da reta, com portas de aço (estilo de comércio do shader)
	var bx: Vector3 = paraw.call(0.0, 160.0 - 24.0)
	var bs := Basis(Vector3.UP, ang)
	var meia := Vector3(110.0, 3.0, 8.0)
	var cantos := [bx + bs * Vector3(-meia.x, 0, -meia.z), bx + bs * Vector3(meia.x, 0, -meia.z), bx + bs * Vector3(meia.x, 0, meia.z), bx + bs * Vector3(-meia.x, 0, meia.z)]
	for f in 4:
		var a: Vector3 = cantos[f]
		var b: Vector3 = cantos[(f + 1) % 4]
		var largura := a.distance_to(b)
		var normal := Vector3.UP.cross(b - a).normalized()
		paredes.quad(a + Vector3.DOWN * 0.5, b + Vector3.DOWN * 0.5, b + Vector3.UP * 6.0, a + Vector3.UP * 6.0, normal, branco,
			[Vector2(0, -0.5), Vector2(largura, -0.5), Vector2(largura, 6.0), Vector2(0, 6.0)], Vector2(1.0 if f == 2 else 3.0, 5.0))
	g.quad(cantos[0] + Vector3.UP * 6.0, cantos[1] + Vector3.UP * 6.0, cantos[2] + Vector3.UP * 6.0, cantos[3] + Vector3.UP * 6.0, Vector3.UP, _lin(Color(0.5, 0.5, 0.5)))
	mapa.parede(bx.x, bx.z, ang, meia.x, meia.z)
	# linha de largada e chegada na frente da arquibancada: pórtico vermelho atravessando a pista e o quadriculado
	var linha := linha_autodromo(mapa)
	var lp: Vector2 = linha[0]
	var ld: Vector2 = linha[1]
	var lado := Vector2(-ld.y, ld.x)
	var meia_pista: float = linha[2]
	var ang_linha := atan2(-ld.y, ld.x) # x local do pórtico ao longo da pista
	var vermelho := _lin(Color(0.85, 0.1, 0.08))
	var chao_linha: float = mapa.altura(lp.x, lp.y)
	for s: float in [-1.0, 1.0]:
		var p := lp + lado * s * (meia_pista + 2.5)
		var yp: float = mapa.chao(p.x, p.y)
		var alto := chao_linha + 8.2 - (yp - 0.3) # do chão (um pouco enterrado) até a viga
		g.caixa(Vector3(p.x, yp - 0.3 + alto * 0.5, p.y), Vector3(0.35, alto * 0.5, 0.35), ang_linha, vermelho)
		mapa.parede(p.x, p.y, ang_linha, 0.4, 0.4)
	var topo := Vector3(lp.x, chao_linha + 8.2, lp.y)
	g.caixa(topo, Vector3(0.5, 0.7, meia_pista + 2.9), ang_linha, vermelho)
	var placa := Node3D.new()
	placa.position = topo
	placa.rotation.y = ang_linha
	_texto(placa, "AUTÓDROMO DO SERTÃO", Vector3(-0.52, 0, 0), -PI / 2.0, 80)
	_texto(placa, "AUTÓDROMO DO SERTÃO", Vector3(0.52, 0, 0), PI / 2.0, 80)
	no.add_child(placa)
	var preto := _lin(Color(0.03, 0.03, 0.03))
	for ix in range(-int(meia_pista), int(meia_pista)):
		for iz in 2:
			var q := lp + lado * (ix + 0.5) + ld * (iz - 0.5)
			g.caixa(Vector3(q.x, mapa.altura(q.x, q.y) + 0.012, q.y), Vector3(0.5, 0.01, 0.5), ang_linha, preto if (ix + iz) % 2 == 0 else branco)
	_malha(no, "Estruturas", g, mapa)
	var mesh := ArrayMesh.new()
	paredes.gravar(mesh, mapa.mat_parede, true)
	var mi := MeshInstance3D.new()
	mi.name = "Boxes"
	mi.mesh = mesh
	no.add_child(mi)
	return no
