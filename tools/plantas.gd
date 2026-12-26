extends RefCounted
## Plantas com textura de foto pro mapa (scripts/mapa.gd): árvore do cerrado (tronco com casca, copa de cartões com
## folhas recortadas por transparência), moita, capim e pedra. Sisal, flor, cupinzeiro e mandacaru continuam os de
## tools/mundo.gd (só cor). Cada malha já leva o material na superfície (o mapa não usa material_override).

const Mundo := preload("res://tools/mundo.gd")

var mat_casca: StandardMaterial3D
var mat_folha: StandardMaterial3D
var mat_capim: StandardMaterial3D
var mat_pedra: StandardMaterial3D
var mat_cor: StandardMaterial3D


func _init() -> void:
	mat_casca = StandardMaterial3D.new()
	mat_casca.albedo_texture = load("res://texturas/casca/cor.jpg")
	mat_casca.normal_enabled = true
	mat_casca.normal_texture = load("res://texturas/casca/normal.jpg")
	mat_casca.roughness = 0.95
	mat_casca.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_folha = StandardMaterial3D.new()
	mat_folha.albedo_texture = load("res://texturas/folhas/galho.png")
	mat_folha.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat_folha.alpha_scissor_threshold = 0.45
	mat_folha.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_folha.vertex_color_use_as_albedo = true
	mat_folha.roughness = 0.8
	mat_folha.backlight_enabled = true # luz passando pelas folhas
	mat_folha.backlight = Color(0.25, 0.3, 0.1)
	mat_capim = mat_folha.duplicate()
	mat_capim.albedo_texture = load("res://texturas/capim.png")
	mat_capim.alpha_scissor_threshold = 0.5
	mat_pedra = StandardMaterial3D.new()
	mat_pedra.albedo_texture = load("res://texturas/pedra/cor.jpg")
	mat_pedra.normal_enabled = true
	mat_pedra.normal_texture = load("res://texturas/pedra/normal.jpg")
	mat_pedra.roughness = 0.9
	mat_cor = StandardMaterial3D.new()
	mat_cor.vertex_color_use_as_albedo = true
	mat_cor.vertex_color_is_srgb = true
	mat_cor.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_cor.roughness = 0.85


## Todas as malhas por nome (os mesmos nomes de scripts/mapa.gd PLANTAS).
func todas() -> Dictionary:
	var velho := Mundo.new()
	var d := {"moita": moita(1.7, 5), "folhagem": moita(1.0, 3), "capim": capim(), "pedra": pedra(),
		"sisal": _com_material(velho._sisal()), "flor": _com_material(velho._flor()),
		"cupinzeiro": _com_material(velho._cupinzeiro()), "mandacaru": _com_material(velho._mandacaru())}
	for i in 3:
		d["arvore%d" % i] = arvore(i, false)
		d["arvore%d_longe" % i] = arvore(i, true)
	d["palmeira"] = palmeira(false)
	d["palmeira_longe"] = palmeira(true)
	return d


func _com_material(m: Mesh) -> Mesh:
	m.surface_set_material(0, mat_cor)
	return m


## Árvores no tamanho das de Januária: 0 do cerrado (torta, copa rala, ~5 m), 1 copa redonda e fechada como mangueira
## (~8 m), 2 alta (~10 m). Tronco com casca de foto e copa de muitos cartões de folha de ~1,5 m (folha no tamanho certo).
## A mesma variação sai igual de perto e de longe (a de longe tem menos cartões).
func arvore(variacao: int, longe: bool) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 100 + variacao
	var forma: Array = [[4.5, 2.8, 1.6, 0.5, 0.17], [3.2, 4.2, 3.0, 0.7, 0.28], [6.5, 3.4, 2.4, 0.6, 0.24]][variacao]
	var altura_tronco: float = forma[0] # onde a copa começa a abrir
	var raio_copa: float = forma[1]
	var alto_copa: float = forma[2]
	var achatar: float = forma[3]
	var grossura: float = forma[4]
	var topo := Vector3(r.randf_range(-0.6, 0.6), altura_tronco, r.randf_range(-0.6, 0.6))
	var lados := 4 if longe else 7
	var tronco := SurfaceTool.new()
	tronco.begin(Mesh.PRIMITIVE_TRIANGLES)
	_galho(tronco, [Vector3.ZERO, Vector3(r.randf_range(-0.3, 0.3), altura_tronco * 0.5, r.randf_range(-0.3, 0.3)), topo], grossura, grossura * 0.6, lados)
	var centro_copa := topo + Vector3.UP * alto_copa * 0.6
	var galhos := 3 if variacao == 0 else 4
	for k in galhos:
		var ang := k * TAU / galhos + r.randf() * 0.6
		var fim := centro_copa + Vector3(cos(ang) * raio_copa * 0.6, r.randf_range(-0.3, 0.6) * alto_copa, sin(ang) * raio_copa * 0.6)
		_galho(tronco, [topo, topo.lerp(fim, 0.5) + Vector3.UP * 0.3, fim], grossura * 0.5, grossura * 0.2, lados)
	tronco.generate_tangents()
	var malha := tronco.commit()
	malha.surface_set_material(0, mat_casca)
	var folhas := SurfaceTool.new()
	folhas.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := int(raio_copa * raio_copa * (1.6 if variacao != 0 else 1.1)) * (1 if longe else 2) # copa fechada com o mínimo de cartões
	for i in n:
		# ponto dentro de um elipsoide (mais denso na casca, onde bate o sol)
		var d := Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized() * pow(r.randf(), 0.35)
		var p := centro_copa + Vector3(d.x * raio_copa, d.y * alto_copa * (1.0 - achatar * 0.3), d.z * raio_copa)
		_tufo(folhas, p, 1.5 if not longe else 2.6, 1, r, 0.5, centro_copa)
	folhas.commit(malha)
	malha.surface_set_material(1, mat_folha)
	return malha


## Palmeira-imperial (~13 m), como as dos canteiros do IF: estipe liso e reto, palmito verde no alto e um leque
## de folhas compridas arqueando pra fora (cada folha: faixa de cartões de folha seguindo a curva).
func palmeira(longe: bool) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 77
	var alto := 11.5
	var lados := 5 if longe else 9
	var tronco := SurfaceTool.new()
	tronco.begin(Mesh.PRIMITIVE_TRIANGLES)
	_galho(tronco, [Vector3.ZERO, Vector3(0, 0.6, 0), Vector3(0, alto * 0.5, 0), Vector3(0, alto, 0)], 0.3, 0.2, lados)
	tronco.generate_tangents()
	var malha := tronco.commit()
	malha.surface_set_material(0, mat_casca)
	var verde := SurfaceTool.new() # palmito: o pescoço verde liso logo abaixo das folhas
	verde.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in lados:
		var a0 := TAU * k / lados
		var a1 := TAU * (k + 1) / lados
		var q := [Vector3(cos(a0) * 0.21, alto, sin(a0) * 0.21), Vector3(cos(a1) * 0.21, alto, sin(a1) * 0.21),
			Vector3(cos(a1) * 0.17, alto + 1.6, sin(a1) * 0.17), Vector3(cos(a0) * 0.17, alto + 1.6, sin(a0) * 0.17)]
		for idx in [0, 2, 1, 0, 3, 2]:
			verde.set_color(Color(0.36, 0.45, 0.22))
			verde.set_normal(Vector3(q[idx].x, 0, q[idx].z).normalized())
			verde.add_vertex(q[idx])
	verde.commit(malha)
	malha.surface_set_material(1, mat_cor)
	var folhas := SurfaceTool.new()
	folhas.begin(Mesh.PRIMITIVE_TRIANGLES)
	var topo := Vector3(0, alto + 1.5, 0)
	var quantas := 10 if longe else 18
	for f in quantas:
		var ang := f * TAU / quantas + r.randf_range(-0.15, 0.15)
		var dir := Vector3(cos(ang), 0, sin(ang))
		var lado := Vector3(-dir.z, 0, dir.x)
		var subida := r.randf_range(0.2, 0.9) # as de cima apontam pro céu, as de baixo caem
		var pts := []
		var gomos := 5 if longe else 8
		for k in gomos + 1: # a folha: sobe e cai num arco de ~4,5 m
			var t := float(k) / gomos
			pts.append(topo + dir * t * 4.6 + Vector3.UP * (subida * 2.0 * t - 3.6 * t * t))
		for k in gomos:
			var largura := 0.5 * sin(PI * (k + 0.5) / gomos) + 0.12
			var a: Vector3 = pts[k]
			var b: Vector3 = pts[k + 1]
			var cor := Color(1, 1, 1).darkened(r.randf() * 0.2)
			_cartao(folhas, a - lado * largura, a + lado * largura, b + lado * largura, b - lado * largura, cor, Vector3.ZERO, topo - Vector3.UP * 1.5)
	folhas.commit(malha)
	malha.surface_set_material(2, mat_folha)
	return malha


func moita(tamanho: float, cartoes: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = int(tamanho * 100)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tufo(st, Vector3(0, tamanho * 0.42, 0), tamanho, cartoes, r, 0.9)
	var m := st.commit()
	m.surface_set_material(0, mat_folha)
	return m


## Capim: três cartões em pé, cruzados.
func capim() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 7
	for k in 3: # cartões desencontrados (não cruzam todos no meio) e de alturas diferentes: touceira, não cone
		var ang := k * PI / 3.0 + r.randf_range(-0.3, 0.3)
		var d := Vector3(cos(ang), 0, sin(ang)) * r.randf_range(0.35, 0.5)
		var desvio := Vector3(r.randf_range(-0.2, 0.2), 0, r.randf_range(-0.2, 0.2))
		var alto := Vector3.UP * r.randf_range(0.55, 0.85)
		var cor := Color(1, 1, 1).darkened(k * 0.08)
		_cartao(st, desvio - d, desvio + d, desvio + d + alto, desvio - d + alto, cor, Vector3.UP)
	var m := st.commit()
	m.surface_set_material(0, mat_capim)
	return m


## Pedra: esfera amassada com textura de rocha.
func pedra() -> ArrayMesh:
	var esfera := SphereMesh.new()
	esfera.radial_segments = 10
	esfera.rings = 6
	esfera.radius = 0.5
	esfera.height = 0.6
	var arr := esfera.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ruido := FastNoiseLite.new()
	ruido.frequency = 1.6
	for i in v.size():
		v[i] *= 1.0 + 0.3 * ruido.get_noise_3dv(v[i] * 2.0)
		v[i].y = maxf(v[i].y, -0.05)
	arr[Mesh.ARRAY_VERTEX] = v
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	st.generate_tangents()
	var m := st.commit()
	m.surface_set_material(0, mat_pedra)
	return m


## Galho/tronco: tubo afinando pelos pontos, com UV de casca (1 volta = 1 repetição).
func _galho(st: SurfaceTool, pts: Array, r0: float, r1: float, lados: int) -> void:
	var aneis := []
	var comprimento := 0.0
	for i in pts.size():
		if i > 0:
			comprimento += pts[i].distance_to(pts[i - 1])
		var dir: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var lado := dir.cross(Vector3.FORWARD if absf(dir.z) < 0.9 else Vector3.RIGHT).normalized()
		var outro := dir.cross(lado)
		var raio := lerpf(r0, r1, float(i) / (pts.size() - 1))
		var anel := []
		for k in lados + 1:
			var a := TAU * k / lados
			var n := (lado * cos(a) + outro * sin(a))
			anel.append([pts[i] + n * raio, n, Vector2(float(k) / lados, comprimento / 1.2)])
		aneis.append(anel)
	for i in aneis.size() - 1:
		for k in lados:
			var q := [aneis[i][k], aneis[i][k + 1], aneis[i + 1][k + 1], aneis[i + 1][k]]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal(q[idx][1])
				st.set_uv(q[idx][2])
				st.add_vertex(q[idx][0])


## Tufo de folhas: cartões cruzados em volta de `centro`, com normais saindo do centro (sombreado de copa).
func _tufo(st: SurfaceTool, centro: Vector3, tamanho: float, cartoes: int, r: RandomNumberGenerator, achatar: float, centro_copa := Vector3.INF) -> void:
	var meio_copa := centro if centro_copa == Vector3.INF else centro_copa
	for k in cartoes:
		var giro := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(-0.7, 0.7))
		var meio := centro + Vector3(r.randf_range(-0.3, 0.3), r.randf_range(-0.2, 0.2), r.randf_range(-0.3, 0.3)) * tamanho
		var u := giro.x * tamanho * 0.75
		var w := giro.y * tamanho * 0.75 * (0.6 + achatar * 0.4)
		var cor := Color(1, 1, 1).darkened(r.randf() * 0.25)
		_cartao(st, meio - u - w, meio + u - w, meio + u + w, meio - u + w, cor, Vector3.ZERO, meio_copa)


func _cartao(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, cor: Color, normal: Vector3, centro := Vector3.INF) -> void:
	var pts := [a, b, c, d]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for idx in [0, 2, 1, 0, 3, 2]:
		var p: Vector3 = pts[idx]
		st.set_color(cor)
		st.set_uv(uvs[idx])
		var nrm := normal
		if centro != Vector3.INF:
			nrm = ((p - centro) + Vector3.UP * 0.6).normalized()
		st.set_normal(nrm)
		st.add_vertex(p)
