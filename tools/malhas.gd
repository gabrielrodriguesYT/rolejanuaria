extends RefCounted
## Formas 3D usadas pelo gerador (sem Blender): torno, superfície esticada (loft), tubo em curva e peça recortada.
## Todas devolvem ArrayMesh com normais suaves; a frente de cada triângulo é ajustada pela normal desejada.


## Triângulo com a frente virada para o lado das normais (o Godot desenha a face em sentido horário).
static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	if (c - a).cross(b - a).dot(na + nb + nc) < 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	st.set_normal(na)
	st.add_vertex(a)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.add_vertex(c)


static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3) -> void:
	tri(st, a, b, c, na, nb, nc)
	tri(st, a, c, d, na, nc, nd)


## Revolução de um perfil (raio, altura) em volta do eixo X (rodas, tampas) ou Y (capacete, botões).
## O lado de fora do perfil fica à direita de quem percorre os pontos; ponto repetido = quina viva.
static func torno(perfil: PackedVector2Array, lados := 24, eixo_x := true, ang0 := 0.0, ang1 := TAU) -> ArrayMesh:
	var n := perfil.size()
	var normais_seg: Array = []
	for i in n - 1:
		var d := perfil[i + 1] - perfil[i]
		normais_seg.append(null if d.length_squared() < 1e-12 else Vector2(d.y, -d.x).normalized())
	var normais := PackedVector2Array()
	for i in n:
		var soma := Vector2.ZERO
		if i > 0 and normais_seg[i - 1] != null:
			soma += normais_seg[i - 1]
		if i < n - 1 and normais_seg[i] != null:
			soma += normais_seg[i]
		normais.append(soma.normalized())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in lados:
		var a0 := lerpf(ang0, ang1, float(j) / lados)
		var a1 := lerpf(ang0, ang1, float(j + 1) / lados)
		for i in n - 1:
			if normais_seg[i] == null:
				continue
			quad(st, _girar(perfil[i], a0, eixo_x), _girar(perfil[i + 1], a0, eixo_x),
				_girar(perfil[i + 1], a1, eixo_x), _girar(perfil[i], a1, eixo_x),
				_girar(normais[i], a0, eixo_x), _girar(normais[i + 1], a0, eixo_x),
				_girar(normais[i + 1], a1, eixo_x), _girar(normais[i], a1, eixo_x))
	return st.commit()


static func _girar(v: Vector2, ang: float, eixo_x: bool) -> Vector3:
	var c := cos(ang) * v.x
	var s := sin(ang) * v.x
	return Vector3(v.y, c, s) if eixo_x else Vector3(c, v.y, s)


## Perfil de anel/disco (de r0 a r1, altura h0 a h1) com quinas vivas, para usar no torno.
static func anel(r0: float, r1: float, h0: float, h1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(r0, h0), Vector2(r1, h0), Vector2(r1, h0), Vector2(r1, h1),
		Vector2(r1, h1), Vector2(r0, h1), Vector2(r0, h1), Vector2(r0, h0)])


## Superfície esticada por seções superelípticas: cada seção é [centro, meia_largura, meia_altura, (expoente)].
## A largura segue o eixo X; a altura fica perpendicular ao caminho (transporte paralelo, sem torcer). Fecha as pontas.
static func loft(secoes: Array, lados := 20, expoente := 2.5) -> ArrayMesh:
	var n := secoes.size()
	var aneis: Array[PackedVector3Array] = []
	var tangentes: Array[Vector3] = []
	var eixo_y := Vector3.ZERO
	for i in n:
		var c: Vector3 = secoes[i][0]
		var t: Vector3 = (secoes[mini(i + 1, n - 1)][0] - secoes[maxi(i - 1, 0)][0]).normalized()
		if i == 0:
			var ref := Vector3.RIGHT if absf(t.dot(Vector3.RIGHT)) < 0.9 else Vector3.UP
			eixo_y = ref.cross(t).normalized()
		else:
			eixo_y = (eixo_y - t * eixo_y.dot(t)).normalized()
		var eixo_x := t.cross(eixo_y)
		var e: float = secoes[i][3] if secoes[i].size() > 3 else expoente
		var anel_pts := PackedVector3Array()
		for j in lados:
			var ang := TAU * j / lados
			var x := signf(cos(ang)) * pow(absf(cos(ang)), 2.0 / e) * float(secoes[i][1])
			var y := signf(sin(ang)) * pow(absf(sin(ang)), 2.0 / e) * float(secoes[i][2])
			anel_pts.append(c + eixo_x * x + eixo_y * y)
		aneis.append(anel_pts)
		tangentes.append(t)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normais: Array[PackedVector3Array] = []
	for i in n:
		var ns := PackedVector3Array()
		var centro: Vector3 = secoes[i][0]
		for j in lados:
			var ao_redor := aneis[i][(j + 1) % lados] - aneis[i][(j - 1 + lados) % lados]
			var ao_longo := aneis[mini(i + 1, n - 1)][j] - aneis[maxi(i - 1, 0)][j]
			var nrm := ao_redor.cross(ao_longo).normalized()
			if nrm.dot(aneis[i][j] - centro) < 0.0:
				nrm = -nrm
			ns.append(nrm)
		normais.append(ns)
	for i in n - 1:
		for j in lados:
			var k := (j + 1) % lados
			quad(st, aneis[i][j], aneis[i + 1][j], aneis[i + 1][k], aneis[i][k],
				normais[i][j], normais[i + 1][j], normais[i + 1][k], normais[i][k])
	for ponta in [0, n - 1]:
		var centro: Vector3 = secoes[ponta][0]
		var nrm: Vector3 = -tangentes[ponta] if ponta == 0 else tangentes[ponta]
		for j in lados:
			tri(st, centro, aneis[ponta][j], aneis[ponta][(j + 1) % lados], nrm, nrm, nrm)
	return st.commit()


## Tubo redondo seguindo pontos (escapamento, guidão, quadro, cabos). Com `suave`, as curvas são arredondadas.
static func tubo(pontos: Array, raio: float, lados := 12, suave := true) -> ArrayMesh:
	var caminho := catmull(pontos, 6) if suave and pontos.size() > 2 else pontos
	var secoes := []
	for p in caminho:
		secoes.append([p, raio, raio, 2.0])
	return loft(secoes, lados)


## Tubo com raio variando ao longo do caminho: pontos = [[posição, raio], ...] (braços, pernas, ponteira).
static func tubo_conico(pontos: Array, lados := 14) -> ArrayMesh:
	var secoes := []
	for p in pontos:
		secoes.append([p[0], p[1], p[1], 2.0])
	return loft(secoes, lados)


static func catmull(p: Array, passos: int) -> Array:
	var saida := []
	for i in p.size() - 1:
		var p0: Vector3 = p[maxi(i - 1, 0)]
		var p1: Vector3 = p[i]
		var p2: Vector3 = p[i + 1]
		var p3: Vector3 = p[mini(i + 2, p.size() - 1)]
		for k in passos:
			var t := float(k) / passos
			saida.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
	saida.append(p[-1])
	return saida


## Mola helicoidal entre a e b (amortecedores).
static func mola(a: Vector3, b: Vector3, raio: float, fio: float, voltas: float) -> ArrayMesh:
	var eixo := (b - a)
	var base := Basis(Quaternion(Vector3.UP, eixo.normalized()))
	var pts := []
	var passos := int(voltas * 12)
	for i in passos + 1:
		var t := float(i) / passos
		var ang := TAU * voltas * t
		pts.append(a + eixo * t + base * Vector3(cos(ang) * raio, 0, sin(ang) * raio))
	return tubo(pts, fio, 6, false)


## Peça recortada: contornos laterais (z, y) extrudados em X de x0 a x1 (carenagens, suportes, raios da roda).
## `chanfro` quebra as quinas das duas faces (peça plástica de verdade não tem quina viva).
static func prisma(contornos: Array, x0: float, x1: float, chanfro := 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := minf(chanfro, (x1 - x0) * 0.4)
	for contorno: PackedVector2Array in contornos:
		var area := 0.0
		for i in contorno.size():
			area += contorno[i].cross(contorno[(i + 1) % contorno.size()])
		var lado := 1.0 if area > 0.0 else -1.0 # anti-horário: lado de fora fica à direita do contorno
		var tampa := _recuar(contorno, c, lado) if c > 0.0 else contorno
		var idx := Geometry2D.triangulate_polygon(tampa)
		if idx.is_empty():
			push_warning("contorno não triangulou: %s" % contorno)
		for k in range(0, idx.size(), 3):
			var a := tampa[idx[k]]
			var b := tampa[idx[k + 1]]
			var d := tampa[idx[k + 2]]
			for x in [x0, x1]:
				var nrm := Vector3.RIGHT * signf(x - (x0 + x1) / 2.0)
				tri(st, Vector3(x, a.y, a.x), Vector3(x, b.y, b.x), Vector3(x, d.y, d.x), nrm, nrm, nrm)
		for i in contorno.size():
			var j := (i + 1) % contorno.size()
			var a := contorno[i]
			var b := contorno[j]
			var fora := _fora(a, b, lado)
			var nrm := Vector3(0, fora.y, fora.x)
			quad(st, Vector3(x0 + c, a.y, a.x), Vector3(x1 - c, a.y, a.x), Vector3(x1 - c, b.y, b.x), Vector3(x0 + c, b.y, b.x), nrm, nrm, nrm, nrm)
			if c > 0.0:
				var ta := tampa[i]
				var tb := tampa[j]
				var n0 := (nrm + Vector3.LEFT).normalized()
				var n1 := (nrm + Vector3.RIGHT).normalized()
				quad(st, Vector3(x0, ta.y, ta.x), Vector3(x0 + c, a.y, a.x), Vector3(x0 + c, b.y, b.x), Vector3(x0, tb.y, tb.x), n0, n0, n0, n0)
				quad(st, Vector3(x1 - c, a.y, a.x), Vector3(x1, ta.y, ta.x), Vector3(x1, tb.y, tb.x), Vector3(x1 - c, b.y, b.x), n1, n1, n1, n1)
	return st.commit()


## Normal (z, y) apontando pra fora do contorno na aresta a→b.
static func _fora(a: Vector2, b: Vector2, lado: float) -> Vector2:
	var d := (b - a).normalized()
	return Vector2(d.y, -d.x) * lado


## Contorno encolhido `d` pra dentro (mesma quantidade de pontos, quinas em meia-esquadria).
static func _recuar(pts: PackedVector2Array, d: float, lado: float) -> PackedVector2Array:
	var saida := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var n1 := _fora(pts[(i - 1 + n) % n], pts[i], lado)
		var n2 := _fora(pts[i], pts[(i + 1) % n], lado)
		var meio := (n1 + n2).normalized()
		saida.append(pts[i] - meio * d / maxf(meio.dot(n2), 0.4))
	return saida


## Caixa com cantos arredondados (expoente alto = mais quadrada), centrada na origem.
static func caixa(tamanho: Vector3, e := 4.0, chanfro := 0.15) -> ArrayMesh:
	var h := tamanho / 2.0
	var c := minf(h.z * chanfro * 2.0, h.z * 0.5)
	return loft([
		[Vector3(0, 0, -h.z), h.x * 0.8, h.y * 0.8, e],
		[Vector3(0, 0, -h.z + c), h.x, h.y, e],
		[Vector3(0, 0, h.z - c), h.x, h.y, e],
		[Vector3(0, 0, h.z), h.x * 0.8, h.y * 0.8, e],
	], 20)


static func esfera(raio: float, lados := 16, aneis := 10) -> ArrayMesh:
	var perfil := PackedVector2Array()
	for i in aneis + 1:
		var a := PI * i / aneis
		perfil.append(Vector2(sin(a) * raio, -cos(a) * raio))
	return torno(perfil, lados, false)
