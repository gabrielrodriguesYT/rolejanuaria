extends RefCounted
## Gera o mapa: terreno do sertão com serra em volta, uma estrada fechada com curvas, subidas e descidas,
## e a vegetação do cerrado (árvores, sisal, folhagens, capim, flores, pedras, cupinzeiros e mandacarus),
## no estilo low poly de example/2.jpeg e example/3.jpeg. Usado por tools/gerar_modelos.gd.

const M := preload("res://tools/malhas.gd")
const MAPA := 1400.0
const PASSO := 5.0
const N := 281 # MAPA / PASSO + 1
const CHUNK := 175.0
const QUADROS := 35 # CHUNK / PASSO
const BALDE := 16.0 # célula do índice espacial da estrada
const MEIA_PISTA := 3.9
const ESPACO_PISTA := 2.0 # distância entre pontos do centro da estrada

var alturas := PackedFloat32Array() # altura do chão (estrada + terreno) que a moto usa
var pista := PackedVector2Array() # centro da estrada (x, z) a cada 2 m
var obstaculos := PackedVector3Array() # (x, z, raio) de troncos, mandacarus e cupinzeiros: bater derruba
var inicio := Transform3D()
var _alt_pista := PackedFloat32Array()
var _dist := PackedFloat32Array() # distância de cada ponto da grade até a estrada
var _baldes := {}
var _relevo := FastNoiseLite.new()
var _serra := FastNoiseLite.new()
var _manchas := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()


func gerar() -> Node3D:
	_relevo.seed = 7
	_relevo.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_relevo.frequency = 0.0022
	_relevo.fractal_octaves = 4
	_serra.seed = 11
	_serra.frequency = 0.006
	_manchas.seed = 3
	_manchas.frequency = 0.012
	_rng.seed = 2026
	_tracar_pista()
	_grade()
	var mundo := Node3D.new()
	mundo.name = "Mundo"
	mundo.add_child(_terreno())
	mundo.add_child(_estrada())
	mundo.add_child(_vegetacao())
	return mundo


# ---------- relevo e estrada ----------

func _altura_natural(x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var h := _relevo.get_noise_2d(x, z) * 22.0
	h += smoothstep(470.0, 690.0, r) * (50.0 + _serra.get_noise_2d(x, z) * 35.0) # serra em volta do mapa
	return h


## Estrada fechada (dá pra rodar pra sempre): círculo deformado com curvas de vários raios.
func _curva(t: float) -> Vector2:
	var r := 330.0 + 90.0 * sin(2.0 * t + 0.7) + 45.0 * sin(3.0 * t + 2.1) + 18.0 * sin(7.0 * t)
	return Vector2(cos(t), sin(t)) * r


func _tracar_pista() -> void:
	var passos := 20000
	var resto := 0.0
	pista.append(_curva(0.0))
	for k in range(1, passos + 1):
		var a := _curva(TAU * (k - 1) / passos)
		var b := _curva(TAU * k / passos)
		var seg := a.distance_to(b)
		var andado := 0.0
		while resto + seg - andado >= ESPACO_PISTA:
			andado += ESPACO_PISTA - resto
			pista.append(a.lerp(b, andado / seg))
			resto = 0.0
		resto += seg - andado
	if pista[-1].distance_to(pista[0]) < ESPACO_PISTA * 0.5:
		pista.remove_at(pista.size() - 1)
	var n := pista.size()
	# altura da estrada: o relevo suavizado (rampas de no máximo uns 8%)
	for p in pista:
		_alt_pista.append(_altura_natural(p.x, p.y))
	for vez in 3:
		var suave := PackedFloat32Array()
		for i in n:
			var soma := 0.0
			for j in range(-30, 31):
				soma += _alt_pista[(i + j + n) % n]
			suave.append(soma / 61.0)
		_alt_pista = suave
	for i in n:
		var chave := Vector2i(floori(pista[i].x / BALDE), floori(pista[i].y / BALDE))
		if not _baldes.has(chave):
			_baldes[chave] = PackedInt32Array()
		_baldes[chave].append(i)
	# largada: mão direita, olhando no sentido da estrada
	var t := (pista[1] - pista[0]).normalized()
	var rumo := atan2(-t.x, -t.y)
	var direita := Vector3(cos(rumo), 0, -sin(rumo))
	inicio = Transform3D(Basis(Vector3.UP, rumo), Vector3(pista[0].x, _alt_pista[0], pista[0].y) + direita * 1.9)


## Distância até a estrada e índice do ponto mais perto (só procura até ~32 m; longe devolve INF).
func _perto(x: float, z: float) -> Vector2:
	var cx := floori(x / BALDE)
	var cz := floori(z / BALDE)
	var melhor := Vector2(INF, -1)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var chave := Vector2i(cx + dx, cz + dz)
			if not _baldes.has(chave):
				continue
			for i in _baldes[chave]:
				var d := Vector2(x, z).distance_to(pista[i])
				if d < melhor.x:
					melhor = Vector2(d, i)
	return melhor


func _grade() -> void:
	for iz in N:
		for ix in N:
			var x := -MAPA / 2.0 + ix * PASSO
			var z := -MAPA / 2.0 + iz * PASSO
			var h := _altura_natural(x, z)
			var perto := _perto(x, z)
			if perto.y >= 0:
				h = lerpf(_alt_pista[int(perto.y)], h, smoothstep(5.0, 28.0, perto.x)) # terreno encosta na estrada
			alturas.append(h)
			_dist.append(perto.x)


func altura(x: float, z: float) -> float:
	var gx := clampf((x + MAPA / 2.0) / PASSO, 0.0, N - 1.001)
	var gz := clampf((z + MAPA / 2.0) / PASSO, 0.0, N - 1.001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var a := alturas[iz * N + ix]
	var b := alturas[iz * N + ix + 1]
	var c := alturas[(iz + 1) * N + ix]
	var d := alturas[(iz + 1) * N + ix + 1]
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)


# ---------- terreno ----------

func _terreno() -> Node3D:
	var no := Node3D.new()
	no.name = "Terreno"
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true # cores escolhidas "no olho", não lineares
	mat.albedo_texture = _textura_terra()
	mat.normal_enabled = true
	mat.normal_texture = _textura_terra(true)
	mat.normal_scale = 0.6
	mat.roughness = 1.0
	var partes := (N - 1) / QUADROS
	for cz in partes:
		for cx in partes:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for iz in range(cz * QUADROS, (cz + 1) * QUADROS):
				for ix in range(cx * QUADROS, (cx + 1) * QUADROS):
					var cantos := [Vector2i(ix, iz), Vector2i(ix + 1, iz), Vector2i(ix + 1, iz + 1), Vector2i(ix, iz + 1)]
					for tri in [[0, 1, 2], [0, 2, 3]]:
						var p := [_ponto_render(cantos[tri[0]]), _ponto_render(cantos[tri[1]]), _ponto_render(cantos[tri[2]])]
						if (p[2] - p[0]).cross(p[1] - p[0]).y < 0.0: # frente da face pra cima
							tri = [tri[0], tri[2], tri[1]]
						for k in tri:
							var g: Vector2i = cantos[k]
							st.set_color(_cor_terreno(g))
							st.set_uv(Vector2(g.x, g.y) * PASSO * 0.25)
							st.set_normal(_normal_grade(g))
							st.add_vertex(_ponto_render(g))
			st.index() # vértices iguais viram um só: arquivo bem menor
			var mi := MeshInstance3D.new()
			mi.name = "Terreno_%d_%d" % [cx, cz]
			mi.mesh = st.commit()
			mi.material_override = mat
			mi.visibility_range_end = 560.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # o chão só recebe sombra
			no.add_child(mi)
	return no


func _ponto_render(g: Vector2i) -> Vector3:
	var i := g.y * N + g.x
	var afundar := clampf((5.8 - _dist[i]) / 1.4, 0.0, 1.0) * 0.25 # fica por baixo da estrada
	return Vector3(-MAPA / 2.0 + g.x * PASSO, alturas[i] - afundar, -MAPA / 2.0 + g.y * PASSO)


func _normal_grade(g: Vector2i) -> Vector3:
	var x0 := clampi(g.x - 1, 0, N - 1)
	var x1 := clampi(g.x + 1, 0, N - 1)
	var z0 := clampi(g.y - 1, 0, N - 1)
	var z1 := clampi(g.y + 1, 0, N - 1)
	var dhx := alturas[g.y * N + x1] - alturas[g.y * N + x0]
	var dhz := alturas[z1 * N + g.x] - alturas[z0 * N + g.x]
	return Vector3(-dhx / ((x1 - x0) * PASSO), 1.0, -dhz / ((z1 - z0) * PASSO)).normalized()


func _cor_terreno(g: Vector2i) -> Color:
	var x := -MAPA / 2.0 + g.x * PASSO
	var z := -MAPA / 2.0 + g.y * PASSO
	var h := alturas[g.y * N + g.x]
	var terra := Color(0.8, 0.43, 0.24) # chão vermelho rachado
	var capim := Color(0.66, 0.6, 0.34) # capim seco
	var cor := terra.lerp(capim, smoothstep(0.0, 0.35, _manchas.get_noise_2d(x, z)) * 0.8)
	cor = cor.lerp(Color(0.56, 0.47, 0.4), smoothstep(25.0, 60.0, h)) # pedra na serra
	return cor.darkened(0.08 * (1.0 + _relevo.get_noise_2d(x * 7.0, z * 7.0)))


## Textura procedural de terra rachada (as rachaduras são as bordas das células do ruído).
func _textura_terra(normal := false) -> NoiseTexture2D:
	var ruido := FastNoiseLite.new()
	ruido.noise_type = FastNoiseLite.TYPE_CELLULAR
	ruido.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	ruido.frequency = 0.03
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = ruido
	if normal:
		tex.as_normal_map = true
		tex.bump_strength = 6.0
	else:
		var rampa := Gradient.new()
		rampa.offsets = PackedFloat32Array([0.0, 0.06, 0.2, 1.0])
		rampa.colors = PackedColorArray([Color(0.45, 0.45, 0.45), Color(0.85, 0.85, 0.85), Color(1, 1, 1), Color(0.95, 0.95, 0.95)])
		tex.color_ramp = rampa
	return tex


# ---------- estrada ----------

func _estrada() -> Node3D:
	var no := Node3D.new()
	no.name = "Estrada"
	var asfalto := StandardMaterial3D.new()
	asfalto.vertex_color_use_as_albedo = true
	asfalto.vertex_color_is_srgb = true
	asfalto.albedo_texture = _textura_asfalto()
	asfalto.roughness = 0.85
	var faixas := StandardMaterial3D.new()
	faixas.vertex_color_use_as_albedo = true
	faixas.vertex_color_is_srgb = true
	faixas.roughness = 0.6
	var n := pista.size()
	var cinza := Color(0.24, 0.24, 0.26)
	var cascalho := Color(0.66, 0.45, 0.32)
	for inicio_trecho in range(0, n, 50):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sf := SurfaceTool.new()
		sf.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(inicio_trecho, mini(inicio_trecho + 50, n)):
			var j := (i + 1) % n
			# acostamento de cascalho, asfalto, acostamento
			for faixa in [[-5.6, -MEIA_PISTA, cascalho, -0.08, 0.0], [-MEIA_PISTA, MEIA_PISTA, cinza, 0.0, 0.0], [MEIA_PISTA, 5.6, cascalho, 0.0, -0.08]]:
				_tira(st, i, j, faixa[0], faixa[1], faixa[3], faixa[4], faixa[2], 0.0)
			_tira(sf, i, j, -3.72, -3.57, 0.0, 0.0, Color(0.95, 0.95, 0.95), 0.012) # bordas brancas
			_tira(sf, i, j, 3.57, 3.72, 0.0, 0.0, Color(0.95, 0.95, 0.95), 0.012)
			if i % 6 < 2: # faixa amarela tracejada no meio
				_tira(sf, i, j, -0.08, 0.08, 0.0, 0.0, Color(0.95, 0.75, 0.1), 0.012)
		for par in [[st, asfalto, "Asfalto"], [sf, faixas, "Faixas"]]:
			var mi := MeshInstance3D.new()
			mi.name = "%s_%d" % [par[2], inicio_trecho]
			mi.mesh = par[0].commit()
			mi.material_override = par[1]
			mi.visibility_range_end = 600.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			no.add_child(mi)
	return no


## Tira da estrada entre os pontos i e j, de `a` a `b` metros do centro (negativo = esquerda).
func _tira(st: SurfaceTool, i: int, j: int, a: float, b: float, dy_a: float, dy_b: float, cor: Color, acima: float) -> void:
	var cantos := []
	for k in [i, j]:
		var n := pista.size()
		var t := (pista[(k + 1) % n] - pista[(k - 1 + n) % n]).normalized()
		var lado := Vector2(-t.y, t.x)
		for off in [[a, dy_a], [b, dy_b]]:
			var p: Vector2 = pista[k] + lado * float(off[0])
			cantos.append(Vector3(p.x, _alt_pista[k] + float(off[1]) + acima, p.y))
	var uv := func(k: int) -> Vector2: return Vector2([a, b, a, b][k] * 0.25, [i, i, j, j][k] * ESPACO_PISTA * 0.25)
	st.set_color(cor)
	var cima: Vector3 = (cantos[2] - cantos[0]).cross(cantos[1] - cantos[0]).normalized()
	if cima.y < 0.0:
		cima = -cima
	for tri in [[0, 1, 3], [0, 3, 2]]:
		var p := [cantos[tri[0]], cantos[tri[1]], cantos[tri[2]]]
		if (p[2] - p[0]).cross(p[1] - p[0]).y < 0.0: # frente pra cima
			tri = [tri[0], tri[2], tri[1]]
		for k in tri:
			st.set_uv(uv.call(k))
			st.set_normal(cima)
			st.add_vertex(cantos[k])


func _textura_asfalto() -> NoiseTexture2D:
	var ruido := FastNoiseLite.new()
	ruido.frequency = 0.25
	ruido.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = ruido
	var rampa := Gradient.new()
	rampa.offsets = PackedFloat32Array([0.0, 1.0])
	rampa.colors = PackedColorArray([Color(0.82, 0.82, 0.82), Color(1.0, 1.0, 1.0)])
	tex.color_ramp = rampa
	return tex


# ---------- vegetação ----------

func _vegetacao() -> Node3D:
	var no := Node3D.new()
	no.name = "Vegetacao"
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true # cores escolhidas "no olho", não lineares
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED # folhas finas: os dois lados aparecem
	mat.roughness = 0.85
	# [nome, malhas (variações), quantidade, distância mínima da estrada, escala, alcance de visão, faz sombra, raio pra bater,
	#  tamanho do bloco, malhas simples pra longe (ou []), distância da troca]
	# Leve pro celular: o alcance conta do centro de cada bloco, então bloco pequeno = só desenha o que está perto.
	var tipos := [
		["Arvore", [_arvore(0), _arvore(1), _arvore(2)], 4500, 9.0, Vector2(0.8, 1.5), 300.0, true, 0.3,
			87.5, [_arvore(0, true), _arvore(1, true), _arvore(2, true)], 110.0],
		["Moita", [_moita()], 4500, 6.5, Vector2(0.7, 1.5), 140.0, false, 0.0, 70.0, [], 0.0],
		["Sisal", [_sisal()], 5000, 6.0, Vector2(0.7, 1.3), 100.0, false, 0.0, 50.0, [], 0.0],
		["Folhagem", [_folhagem()], 5000, 6.0, Vector2(0.7, 1.3), 90.0, false, 0.0, 50.0, [], 0.0],
		["Capim", [_capim()], 40000, 6.0, Vector2(0.7, 1.4), 55.0, false, 0.0, 35.0, [], 0.0],
		["Flor", [_flor()], 3000, 6.0, Vector2(0.8, 1.2), 50.0, false, 0.0, 35.0, [], 0.0],
		["Pedra", [_pedra()], 1200, 6.0, Vector2(0.3, 1.6), 160.0, false, 0.0, 70.0, [], 0.0],
		["Cupinzeiro", [_cupinzeiro()], 250, 8.0, Vector2(0.7, 1.5), 240.0, true, 0.55, 87.5, [], 0.0],
		["Mandacaru", [_mandacaru()], 200, 9.0, Vector2(0.8, 1.3), 260.0, true, 0.25, 87.5, [], 0.0],
	]
	for tipo in tipos:
		var por_chunk := {} # chave -> [transforms por variação]
		var feitos := 0
		var tentativas := 0
		while feitos < tipo[2] and tentativas < tipo[2] * 4:
			tentativas += 1
			var x := _rng.randf_range(-MAPA / 2.0 + 5.0, MAPA / 2.0 - 5.0)
			var z := _rng.randf_range(-MAPA / 2.0 + 5.0, MAPA / 2.0 - 5.0)
			if _rng.randf() > 0.3 + 0.7 * smoothstep(-0.3, 0.4, _manchas.get_noise_2d(x * 1.7, z * 1.7)): # em moitas, não espalhado igual
				continue
			if _perto(x, z).x < tipo[3]:
				continue
			var s := _rng.randf_range(tipo[4].x, tipo[4].y)
			var base := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.85, 1.15), s))
			var xf := Transform3D(base, Vector3(x, altura(x, z) - 0.05, z))
			var chave := Vector2i(floori((x + MAPA / 2.0) / tipo[8]), floori((z + MAPA / 2.0) / tipo[8]))
			if not por_chunk.has(chave):
				por_chunk[chave] = []
				for v in tipo[1].size():
					por_chunk[chave].append([])
			por_chunk[chave][_rng.randi() % tipo[1].size()].append(xf)
			if tipo[7] > 0.0:
				obstaculos.append(Vector3(x, z, tipo[7] * s))
			feitos += 1
		for chave in por_chunk:
			for v in tipo[1].size():
				var lista: Array = por_chunk[chave][v]
				if lista.is_empty():
					continue
				var cores := PackedColorArray()
				for k in lista.size():
					cores.append(Color.WHITE.darkened(_rng.randf() * 0.18))
				var longe: Array = tipo[9]
				# perto: malha cheia (com sombra); longe: malha simples, sem sombra
				var niveis := [[tipo[1][v], 0.0, tipo[10] if not longe.is_empty() else tipo[5], tipo[6], ""]]
				if not longe.is_empty():
					niveis.append([longe[v], tipo[10], tipo[5], false, "Longe"])
				for nivel in niveis:
					var mm := MultiMesh.new()
					mm.transform_format = MultiMesh.TRANSFORM_3D
					mm.use_colors = true
					mm.mesh = nivel[0]
					mm.instance_count = lista.size()
					for k in lista.size():
						mm.set_instance_transform(k, lista[k])
						mm.set_instance_color(k, cores[k])
					var mmi := MultiMeshInstance3D.new()
					mmi.name = "%s%s%d_%d_%d" % [tipo[0], nivel[4], v, chave.x, chave.y]
					mmi.multimesh = mm
					mmi.material_override = mat
					mmi.visibility_range_begin = nivel[1]
					mmi.visibility_range_end = nivel[2]
					if not nivel[3]:
						mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					no.add_child(mmi)
	return no


## Acrescenta uma malha (com transformação e cor) na planta sendo montada, com faces planas (low poly).
func _somar(st: SurfaceTool, malha: Mesh, xf: Transform3D, cor: Color) -> void:
	var arr := malha.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx := PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] != null:
		idx = arr[Mesh.ARRAY_INDEX]
	else:
		for k in v.size():
			idx.append(k)
	st.set_color(cor)
	for k in range(0, idx.size(), 3):
		var a := xf * v[idx[k]]
		var b := xf * v[idx[k + 1]]
		var c := xf * v[idx[k + 2]]
		var f := (c - a).cross(b - a)
		if f.length_squared() < 1e-12:
			continue
		f = f.normalized()
		if f.dot(xf.basis * (nrm[idx[k]] + nrm[idx[k + 1]] + nrm[idx[k + 2]])) < 0.0:
			f = -f
		M.tri(st, a, b, c, f, f, f)


func _esfera_baixa(lados := 7, aneis := 3) -> SphereMesh:
	var s := SphereMesh.new()
	s.radial_segments = lados
	s.rings = aneis
	return s


## Árvore do cerrado de galhos tortos e copa achatada (como em example/2.jpeg).
## `simples`: a mesma árvore com bem menos faces, pra longe (mesma semente, mesma forma).
func _arvore(variacao: int, simples := false) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 100 + variacao
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var casca := Color(0.36, 0.26, 0.2)
	var verdes := [Color(0.42, 0.52, 0.25), Color(0.58, 0.62, 0.33), Color(0.35, 0.46, 0.22), Color(0.5, 0.56, 0.28)]
	var alta := variacao == 2
	var topo := Vector3(r.randf_range(-0.4, 0.4), (3.6 if alta else 2.2) + r.randf() * 0.4, r.randf_range(-0.4, 0.4))
	var lados := 3 if simples else 6
	var copa := _esfera_baixa(5, 2) if simples else _esfera_baixa()
	_somar(st, M.tubo([Vector3.ZERO, Vector3(0.08, topo.y * 0.45, 0.0), topo], 0.15, lados, false), Transform3D(), casca)
	var galhos := 2 if alta else 3
	for k in galhos:
		var ang := k * TAU / galhos + r.randf() * 0.8
		var fim := topo + Vector3(cos(ang) * r.randf_range(0.9, 1.5), r.randf_range(0.6, 1.3), sin(ang) * r.randf_range(0.9, 1.5))
		_somar(st, M.tubo([topo, topo.lerp(fim, 0.5) + Vector3(0, 0.25, 0), fim], 0.07, lados, false), Transform3D(), casca)
		var tam := r.randf_range(0.9, 1.4)
		_somar(st, copa, Transform3D(Basis().scaled(Vector3(1.3, 0.55, 1.3) * tam), fim + Vector3(0, 0.3, 0)), verdes[r.randi() % 4])
	_somar(st, copa, Transform3D(Basis().scaled(Vector3(1.5, 0.6, 1.5)), topo + Vector3(0, 0.7, 0)), verdes[r.randi() % 4])
	return st.commit()


func _moita() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var p := Vector3(cos(k * 2.1) * 0.35, 0.25, sin(k * 2.1) * 0.35)
		_somar(st, _esfera_baixa(6, 3), Transform3D(Basis().scaled(Vector3(0.55, 0.45, 0.55)), p), [Color(0.4, 0.5, 0.25), Color(0.48, 0.55, 0.3), Color(0.36, 0.45, 0.24)][k])
	return st.commit()


## Folha fina em forma de lança, arqueada (sisal, capim).
func _lamina(st: SurfaceTool, ang: float, elevacao: float, comprimento: float, largura: float, cor: Color) -> void:
	var dir := Vector3(cos(ang) * cos(elevacao), sin(elevacao), sin(ang) * cos(elevacao))
	var lado := Vector3(-sin(ang), 0, cos(ang)) * largura
	var base := Vector3(0, 0.03, 0)
	var meio := base + dir * comprimento * 0.5
	var ponta := base + dir * comprimento - Vector3(0, comprimento * 0.25 * (1.0 - sin(elevacao)), 0)
	var cima := lado.cross(dir).normalized()
	if cima.y < 0.0:
		cima = -cima
	st.set_color(cor)
	M.quad(st, base + lado, base - lado, meio - lado * 0.7, meio + lado * 0.7, cima, cima, cima, cima)
	st.set_color(cor.lightened(0.15))
	M.tri(st, meio + lado * 0.7, meio - lado * 0.7, ponta, cima, cima, cima)


func _sisal() -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 21
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 14:
		_lamina(st, k * TAU / 14.0 + r.randf() * 0.3, r.randf_range(0.35, 1.25), r.randf_range(0.5, 0.85), 0.05,
			Color(0.3, 0.42, 0.31).lerp(Color(0.38, 0.5, 0.36), r.randf()))
	return st.commit()


func _capim() -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 31
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 11:
		_lamina(st, r.randf() * TAU, r.randf_range(0.9, 1.4), r.randf_range(0.3, 0.6), 0.018,
			Color(0.68, 0.65, 0.32).lerp(Color(0.5, 0.56, 0.28), r.randf()))
	return st.commit()


## Folhagem larga (folhas em losango caídas pra fora).
func _folhagem() -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 41
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 8:
		var ang := k * TAU / 8.0 + r.randf() * 0.4
		var dir := Vector3(cos(ang), 0, sin(ang))
		var lado := Vector3(-sin(ang), 0, cos(ang)) * 0.11
		var base := Vector3(0, 0.08, 0)
		var meio := dir * 0.28 + Vector3(0, 0.32 + r.randf() * 0.1, 0)
		var ponta := dir * 0.55 + Vector3(0, 0.18, 0)
		var cor := Color(0.5, 0.56, 0.3).lerp(Color(0.62, 0.64, 0.36), r.randf())
		st.set_color(cor)
		M.quad(st, base, meio + lado, ponta, meio - lado, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP)
	return st.commit()


func _flor() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var topo := Vector3(cos(k * 2.3) * 0.08, 0.4 + k * 0.08, sin(k * 2.3) * 0.08)
		_somar(st, M.tubo([Vector3.ZERO, topo], 0.008, 4), Transform3D(), Color(0.35, 0.45, 0.22))
		_somar(st, _esfera_baixa(5, 3), Transform3D(Basis().scaled(Vector3.ONE * 0.05), topo), Color(0.88, 0.14, 0.08))
	return st.commit()


func _pedra() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_somar(st, _esfera_baixa(6, 4), Transform3D(Basis().scaled(Vector3(1.3, 0.6, 0.9)), Vector3(0, 0.15, 0)), Color(0.74, 0.72, 0.74))
	return st.commit()


## Cupinzeiro: montinho de barro vermelho, comum no cerrado do Norte de Minas.
func _cupinzeiro() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var perfil := PackedVector2Array([Vector2(0.55, -0.1), Vector2(0.48, 0.4), Vector2(0.32, 0.85), Vector2(0.14, 1.2), Vector2(0.0, 1.32)])
	_somar(st, M.torno(perfil, 7, false), Transform3D(), Color(0.66, 0.35, 0.2))
	return st.commit()


func _mandacaru() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verde := Color(0.3, 0.47, 0.3)
	_somar(st, M.tubo([Vector3.ZERO, Vector3(0, 2.6, 0)], 0.13, 8), Transform3D(), verde)
	_somar(st, M.tubo([Vector3(0, 1.2, 0), Vector3(0.45, 1.25, 0), Vector3(0.5, 1.5, 0), Vector3(0.5, 2.1, 0)], 0.1, 7), Transform3D(), verde)
	_somar(st, M.tubo([Vector3(0, 1.6, 0), Vector3(-0.4, 1.65, 0), Vector3(-0.42, 1.9, 0), Vector3(-0.42, 2.3, 0)], 0.09, 7), Transform3D(), verde)
	return st.commit()
