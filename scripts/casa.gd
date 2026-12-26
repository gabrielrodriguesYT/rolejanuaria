extends Node3D
## A casa do jogador (uma em cada cidade): mansão moderna de 2 andares num platô de concreto, com garagem para todas
## as motos e os carros, piscina, área gourmet, terraço em cima da garagem e a suíte com a cama (o sono vem depois).
## O jogador nasce aqui, a pé, toda vez que abre o jogo (scripts/jogo.gd). Feita do zero (não existe de verdade).
## Coordenadas locais: x ao longo da rua, -z é a frente (portão na rua), +z os fundos; y = 0 é o piso do térreo.
## Colisão própria por andar (scripts/a_pe.gd pergunta altura() e bateu() com a altura de quem anda); a moto e o resto
## do jogo usam o térreo pelo scripts/mapa.gd (altura e fixo).

const Malha := preload("res://scripts/malha.gd")
const Moto := preload("res://scripts/moto.gd")

## centro do lote, giro (graus, -z local = rua) e altura do piso = a da rua na frente (procurados num terreno livre)
const LUGARES := {
	januaria = {centro = Vector2(298, 390), giro = 50.0, piso = 13.05}, # na barranca do São Francisco, fundos pro rio
	bonito = {centro = Vector2(380, 212), giro = 330.0, piso = 153.25},
	maria = {centro = Vector2(-208, 104), giro = 135.0, piso = 39.25},
}
const MEIO := Vector2(32.0, 22.0) # meio lote
const ANDAR := 4.0 # piso do 1º andar
const TETO := 7.9 # em cima da laje do telhado

var piso := 0.0
var centro := Vector2.ZERO
var giro := 0.0
var _ex := Vector2.RIGHT
var _ez := Vector2.DOWN
var _paredes: Array[PackedFloat32Array] = [] # [x0, z0, x1, z1, y0, y1] local: onde não se passa (por altura)
var _pisos: Array[PackedFloat32Array] = [] # [x0, z0, x1, z1, h0, h1, eixo]: chão (eixo 1 = rampa em +x: a escada)
var _grupos := {} # [material, zona] -> Malha
var _mats := {}
var _luzes: Array[Light3D] = []
var _props := {} # modelo -> nó da moto/carro parado na garagem
var _cores := {} # cor -> material (peças redondas)
var _espera := 0.0
var _carregando := {} # arquivo -> já pediu pra carregar
var mapa: Node3D
var jogo_moto: Node3D # a moto de verdade do jogador (scripts/moto.gd): a dela não aparece parada


static func tem(regiao: String) -> bool:
	return LUGARES.has(regiao)


## Antes dos blocos do mapa: o chão do lote fica plano na altura do piso e sem mato nascendo dentro.
static func preparar(m: Node3D) -> void:
	if not tem(m.regiao):
		return
	var d: Dictionary = LUGARES[m.regiao]
	var g := deg_to_rad(d.giro)
	var ex := Vector2(cos(g), -sin(g))
	var ez := Vector2(sin(g), cos(g))
	var c: Vector2 = d.centro
	for j in m.nz:
		var z: float = m.origem.y + j * m.passo
		if absf(z - c.y) > 60.0:
			continue
		for i in m.nx:
			var x: float = m.origem.x + i * m.passo
			var l := Vector2(x, z) - c
			var lx := absf(l.dot(ex))
			var lz := absf(l.dot(ez))
			if lx < MEIO.x + 6.0 and lz < MEIO.y + 6.0:
				m.relevo[j * m.nx + i] = d.piso - 0.25 # o platô cobre; em volta o barranco desce até o chão de verdade
	m._sem_plantas.append([c, g, MEIO.x + 3.0, MEIO.y + 3.0])


func montar(m: Node3D) -> void:
	mapa = m
	name = "Casa"
	var d: Dictionary = LUGARES[m.regiao]
	piso = d.piso
	centro = d.centro
	giro = deg_to_rad(d.giro)
	_ex = Vector2(cos(giro), -sin(giro))
	_ez = Vector2(sin(giro), cos(giro))
	position = Vector3(centro.x, piso, centro.y)
	rotation.y = giro
	_materiais()
	_lote()
	_terreo()
	_garagem()
	_andar_de_cima()
	_fora()
	for k: Array in _grupos:
		var mesh := ArrayMesh.new()
		(_grupos[k] as Malha).gravar(mesh, _mats[k[0]])
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.visibility_range_end = 700.0 if k[1] == "fora" or k[0] == "reboco" else 150.0 # os móveis de dentro só de perto
		if k[0] in ["vidro", "agua", "luz"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	for p: Vector2 in [Vector2(-30, -19.5), Vector2(-6, -19.5), Vector2(10, -20), Vector2(18, -20), Vector2(30, -19.5),
			Vector2(30, 0), Vector2(-30, 8), Vector2(29, 20), Vector2(-29, 20), Vector2(3, 20.5)]:
		var w := mundo(p)
		mapa.plantar("palmeira", w.x, w.z, 0.9 + fmod(absf(p.x), 0.3), p.x)


# ---------- coordenadas e colisão ----------

func mundo(l: Vector2, y := 0.0) -> Vector3:
	var w := centro + _ex * l.x + _ez * l.y
	return Vector3(w.x, piso + y, w.y)


func local(x: float, z: float) -> Vector2:
	var d := Vector2(x, z) - centro
	return Vector2(d.dot(_ex), d.dot(_ez))


func dentro(x: float, z: float) -> bool:
	var l := local(x, z)
	return absf(l.x) < MEIO.x + 0.3 and absf(l.y) < MEIO.y + 0.3


## Altura do chão debaixo de quem está em `y` (sobe degrau de até meio metro; não pula pro andar de cima).
func altura(x: float, z: float, y: float) -> float:
	var l := local(x, z)
	var yl := y - piso
	var melhor := 0.0
	for p in _pisos:
		if l.x < p[0] or l.x > p[2] or l.y < p[1] or l.y > p[3]:
			continue
		var h: float = p[4] if p[6] == 0.0 else lerpf(p[4], p[5], (l.x - p[0]) / (p[2] - p[0]))
		if h <= yl + 0.5 and h > melhor:
			melhor = h
	return piso + melhor


## Tem parede (ou móvel) na altura do corpo de quem está com os pés em `y`?
func bateu(x: float, z: float, y: float) -> bool:
	var l := local(x, z)
	var yl := y - piso
	for p in _paredes:
		if l.x > p[0] and l.x < p[2] and l.y > p[1] and l.y < p[3] and yl + 0.3 < p[5] and yl + 1.7 > p[4]:
			return true
	return false


## Onde o jogador aparece ao abrir o jogo: do lado da cama, olhando o rio pela parede de vidro.
func nascer() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, giro + PI), mundo(Vector2(21.0, 4.6), ANDAR))


# ---------- garagem: uma vaga pra cada moto e carro ----------

func _vagas() -> Dictionary:
	var v := {}
	var i := 0 # motos lado a lado no fundo
	var k := 0 # carros na frente da garagem
	for nome: String in Moto.MOTOS:
		if nome == "caminhao":
			v[nome] = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-14.0, 0, -18.2)) # no pátio da frente
		elif Moto.MOTOS[nome].get("carro", false):
			v[nome] = Transform3D(Basis(), Vector3(-21.0 + 6.5 * k, 0, -8.0))
			k += 1
		else:
			v[nome] = Transform3D(Basis(), Vector3(-26.6 + i * 1.55, 0, 7.6))
			i += 1
	return v


## Lugar de verdade (no mundo) da vaga desse modelo.
func vaga(nome: String) -> Transform3D:
	var t: Transform3D = _vagas().get(nome, Transform3D(Basis(), Vector3(-10, 0, -8)))
	return global_transform * t


## A moto/carro parado mais perto (até 2 m) de onde a pessoa está, ou "".
func parado_perto(p: Vector3) -> String:
	var melhor := ""
	var dist := 2.0
	for nome: String in _props:
		var d := (_props[nome] as Node3D).global_position.distance_to(p)
		if d < dist:
			dist = d
			melhor = nome
	return melhor


## Põe paradas nas vagas as compradas que não são a que o jogador está usando (só perto da casa: cada modelo pesa).
func _process(delta: float) -> void:
	_espera -= delta
	if mapa == null or mapa.alvo == null or _espera > 0.0:
		return
	_espera = 0.3 # não precisa a cada quadro
	var eu: Vector3 = mapa.alvo.global_position
	# luzes: só com o jogador dentro e só as 6 mais perto (no celular cada luz pesa em tudo que ela toca)
	var ordem := _luzes.duplicate()
	ordem.sort_custom(func(a: Light3D, b: Light3D) -> bool: return a.global_position.distance_squared_to(eu) < b.global_position.distance_squared_to(eu))
	var la_dentro := dentro(eu.x, eu.z)
	for i in ordem.size():
		ordem[i].visible = la_dentro and i < 6
	var perto := eu.distance_to(global_position) < 70.0
	for nome: String in Moto.MOTOS:
		var quer: bool = perto and Moto.tem(nome) and jogo_moto != null and nome != jogo_moto.moto_nome
		if quer and not _props.has(nome):
			var arq := _arquivo(nome)
			if not _carregando.has(arq):
				_carregando[arq] = true
				ResourceLoader.load_threaded_request(arq) # carrega em outra thread: o jogo não engasga
			if ResourceLoader.load_threaded_get_status(arq) == ResourceLoader.THREAD_LOAD_LOADED:
				_props[nome] = _parada(nome, ResourceLoader.load_threaded_get(arq))
				return # põe uma por vez
		if not quer and _props.has(nome):
			_props[nome].queue_free()
			_props.erase(nome)


func _arquivo(nome: String) -> String:
	var dados: Dictionary = Moto.MOTOS[nome]
	if not dados.has("modelo"):
		return "res://cenas/moto.scn"
	return "res://modelos/%s/%s.glb" % ["carros" if dados.get("carro", false) else "motos", dados.modelo]


func _parada(nome: String, cena_pronta: PackedScene) -> Node3D:
	var no := Node3D.new()
	var dados: Dictionary = Moto.MOTOS[nome]
	var t: Transform3D = _vagas()[nome]
	if not dados.get("carro", false):
		t = t * Transform3D(Basis(Vector3.BACK, 0.1), Vector3.ZERO) # no descanso, um pouco deitada
	no.transform = t
	add_child(no)
	var modelo: Node3D
	if dados.has("modelo"):
		modelo = cena_pronta.instantiate()
	else: # a CG é a da própria cena da moto: só as peças, sem o script rodar
		var cena: Node = cena_pronta.instantiate()
		modelo = cena.get_node("Visual")
		cena.remove_child(modelo)
		cena.free()
		for n: String in ["Piloto", "Direcao/MaoE", "Direcao/MaoD"]:
			if modelo.has_node(n):
				modelo.get_node(n).free()
		modelo.position = Vector3.ZERO
	no.add_child(modelo)
	for gi: GeometryInstance3D in modelo.find_children("*", "GeometryInstance3D", true, false):
		gi.visibility_range_end = 45.0
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # parada na garagem coberta: sombra não aparece
	return no


# ---------- materiais e peças ----------

func _materiais() -> void:
	var novo := func(rugoso: float, metal := 0.0) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = rugoso
		m.metallic = metal
		return m
	_mats.reboco = novo.call(0.85)
	_mats.marmore = novo.call(0.35)
	_mats.madeira = novo.call(0.5)
	_mats.tecido = novo.call(1.0)
	_mats.metal = novo.call(0.25, 0.9)
	_mats.pedra = mapa.mat_concreto
	_mats.grama = novo.call(1.0)
	var veios := NoiseTexture2D.new() # mármore: manchas suaves em cima da cor
	veios.seamless = true
	veios.width = 512
	veios.height = 512
	var ruido := FastNoiseLite.new()
	ruido.frequency = 0.004
	ruido.fractal_octaves = 5
	veios.noise = ruido
	var rampa := Gradient.new()
	rampa.set_color(0, Color(0.82, 0.82, 0.84))
	rampa.set_color(1, Color(1, 1, 1))
	veios.color_ramp = rampa
	_mats.marmore.albedo_texture = veios
	var fibra := NoiseTexture2D.new() # madeira: listras compridas
	fibra.seamless = true
	fibra.width = 256
	fibra.height = 256
	var r2 := FastNoiseLite.new()
	r2.frequency = 0.02
	fibra.noise = r2
	var rampa2 := Gradient.new()
	rampa2.set_color(0, Color(0.75, 0.72, 0.7))
	rampa2.set_color(1, Color(1, 1, 1))
	fibra.color_ramp = rampa2
	_mats.madeira.albedo_texture = fibra
	_mats.madeira.uv1_scale = Vector3(0.3, 6.0, 1.0)
	var vidro: StandardMaterial3D = novo.call(0.05, 0.4)
	vidro.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vidro.albedo_color = Color(1, 1, 1, 0.28)
	vidro.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats.vidro = vidro
	var agua: StandardMaterial3D = novo.call(0.05)
	agua.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	agua.albedo_color = Color(1, 1, 1, 0.7)
	agua.emission_enabled = true
	agua.emission = Color(0.05, 0.3, 0.4)
	_mats.agua = agua
	var luz := StandardMaterial3D.new()
	luz.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	luz.vertex_color_use_as_albedo = true
	_mats.luz = luz


func _lin(r: float, g: float, b: float) -> Color:
	return Color(r, g, b).srgb_to_linear()


## Caixa visual: centro e meias medidas locais. zona separa as malhas (pra cada uma pegar as luzes de perto).
func cx(mat: String, c: Vector3, h: Vector3, cor: Color, zona := "") -> void:
	if zona == "":
		zona = "cima" if c.y > ANDAR - 0.2 else "baixo"
	var k := [mat, zona]
	if not _grupos.has(k):
		_grupos[k] = Malha.new()
	(_grupos[k] as Malha).caixa(c, h, 0.0, cor, false)


## Faixa de luz no chão ligando os pontos (retas em x ou z), com setas "›" a cada 1,2 m mostrando o sentido.
func caminho(pontos: Array, y: float) -> void:
	var cor := _lin(1.0, 0.75, 0.2)
	for i in pontos.size() - 1:
		var a: Vector2 = pontos[i]
		var b: Vector2 = pontos[i + 1]
		var d := b - a
		var giro := atan2(-d.y, d.x) # o x da caixa aponta pro sentido
		var meio := (a + b) * 0.5
		_seta(Vector3(meio.x, y + 0.08, meio.y), giro, cor, y, Vector3(d.length() * 0.5, 0.005, 0.05)) # acima do piso de madeira (topo em +0,06)
		var t := 0.6
		while t < d.length():
			var p := a + d.normalized() * t
			for lado: float in [-1.0, 1.0]: # duas pernas da seta
				var g := giro + lado * PI / 4
				var c := Vector3(p.x, y + 0.08, p.y) - Basis(Vector3.UP, g).x * 0.15
				_seta(c, g, cor, y)
			t += 1.2


func _seta(c: Vector3, giro: float, cor: Color, y: float, meia := Vector3(0.2, 0.005, 0.04)) -> void:
	var k := ["luz", "cima" if y > ANDAR - 0.2 else "baixo"]
	if not _grupos.has(k):
		_grupos[k] = Malha.new()
	(_grupos[k] as Malha).caixa(c, meia, giro, cor, false)


## Caixa que também bate (móvel, parede, guarda-corpo).
func solido(mat: String, c: Vector3, h: Vector3, cor: Color) -> void:
	cx(mat, c, h, cor)
	_paredes.append(PackedFloat32Array([c.x - h.x, c.z - h.z, c.x + h.x, c.z + h.z, c.y - h.y, c.y + h.y]))


func chao(x0: float, z0: float, x1: float, z1: float, h: float, h1 := -1.0) -> void:
	_pisos.append(PackedFloat32Array([x0, z0, x1, z1, h, h if h1 < 0.0 else h1, 0.0 if h1 < 0.0 else 1.0]))


## Parede reta (em x ou em z) de y0 a y1 com vãos [de, até, topo do vão, peitoril]: o que sobra bate; peitoril > 0
## põe vidro no vão (janela, também bate); peitoril < 0 = vão aberto (porta).
func parede(a: Vector2, b: Vector2, y0: float, y1: float, esp: float, mat: String, cor: Color, vaos := []) -> void:
	var em_x := absf(b.y - a.y) < 0.01
	var ini := minf(a.x, b.x) if em_x else minf(a.y, b.y)
	var fim := maxf(a.x, b.x) if em_x else maxf(a.y, b.y)
	var fixo := a.y if em_x else a.x
	var pedaco := func(s0: float, s1: float, h0: float, h1: float, m: String, c: Color, bate: bool) -> void:
		if s1 - s0 < 0.01 or h1 - h0 < 0.01:
			return
		var meio := Vector3((s0 + s1) * 0.5, (h0 + h1) * 0.5, fixo) if em_x else Vector3(fixo, (h0 + h1) * 0.5, (s0 + s1) * 0.5)
		var meia := Vector3((s1 - s0) * 0.5, (h1 - h0) * 0.5, esp * 0.5) if em_x else Vector3(esp * 0.5, (h1 - h0) * 0.5, (s1 - s0) * 0.5)
		if m == "vidro":
			meia = meia * Vector3(1, 1, 0.3) if em_x else meia * Vector3(0.3, 1, 1)
		if bate:
			solido(m, meio, meia, c)
		else:
			cx(m, meio, meia, c)
	var s := ini
	var ordem := vaos.duplicate()
	ordem.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	for v: Array in ordem:
		pedaco.call(s, v[0], y0, y1, mat, cor, true)
		pedaco.call(v[0], v[1], v[2], y1, mat, cor, true) # em cima do vão
		if v[3] > 0.0:
			pedaco.call(v[0], v[1], y0, y0 + v[3], mat, cor, true) # embaixo da janela
			pedaco.call(v[0], v[1], y0 + v[3], v[2], "vidro", _lin(0.75, 0.85, 0.9), true)
			pedaco.call(v[0] - 0.03, v[0] + 0.03, y0 + v[3], v[2], "metal", _lin(0.12, 0.12, 0.13), false) # caixilho preto
			pedaco.call(v[1] - 0.03, v[1] + 0.03, y0 + v[3], v[2], "metal", _lin(0.12, 0.12, 0.13), false)
		s = v[1]
	pedaco.call(s, fim, y0, y1, mat, cor, true)


## Peça redonda (planta, luminária, almofada) com cor própria.
func redondo(malha: Mesh, pos: Vector3, cor: Color, escala := Vector3.ONE, brilha := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = malha
	mi.position = pos
	mi.scale = escala
	var chave := [cor, brilha]
	if not _cores.has(chave):
		var m := StandardMaterial3D.new()
		m.albedo_color = cor
		m.roughness = 0.6
		if brilha:
			m.emission_enabled = true
			m.emission = cor
			m.emission_energy_multiplier = 2.0
		_cores[chave] = m
	mi.material_override = _cores[chave]
	mi.visibility_range_end = 50.0 # peça pequena: de longe nem aparece
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func luz(pos: Vector3, cor: Color, energia := 1.2, alcance := 9.0) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = cor
	l.light_energy = energia
	l.omni_range = alcance
	l.shadow_enabled = false
	add_child(l)
	_luzes.append(l)


func planta(pos: Vector3, alto := 1.2) -> void:
	var vaso := CylinderMesh.new()
	vaso.top_radius = 0.28
	vaso.bottom_radius = 0.22
	vaso.height = 0.5
	redondo(vaso, pos + Vector3(0, 0.25, 0), _lin(0.12, 0.12, 0.12))
	var folha := SphereMesh.new()
	folha.radius = 0.45
	folha.height = 0.9
	for k in 3:
		redondo(folha, pos + Vector3(0.12 * (k - 1), 0.6 + alto * 0.35 * (k + 1) / 3.0, 0.1 * (k % 2)), _lin(0.13, 0.36 + 0.05 * k, 0.15),
			Vector3(0.9, alto * 0.8, 0.9))


# ---------- partes ----------

const BRANCO := Color(0.86, 0.85, 0.82)
const MADEIRA := Color(0.36, 0.22, 0.13)
const CARVALHO := Color(0.62, 0.45, 0.28)
const PRETO := Color(0.03, 0.03, 0.035)
const DOURADO := Color(0.75, 0.55, 0.25)
const CROMO := Color(0.8, 0.8, 0.82)


func _lote() -> void:
	var pedra := _lin(0.55, 0.52, 0.47)
	# o platô: corpo de concreto e a camada de cima em volta da piscina (x 6..24, z 14.5..20)
	cx("pedra", Vector3(0, -7.0, 0), Vector3(MEIO.x, 5.4, MEIO.y), pedra, "fora")
	for r: Array in [[-32, 6, -22, 22], [24, 32, -22, 22], [6, 24, -22, 14.5], [6, 24, 20, 22]]:
		cx("pedra", Vector3((r[0] + r[1]) * 0.5, -0.8, (r[2] + r[3]) * 0.5), Vector3((r[1] - r[0]) * 0.5, 0.8, (r[3] - r[2]) * 0.5), pedra, "fora")
	var grama := _lin(0.2, 0.42, 0.12)
	cx("grama", Vector3(0, 0.01, 0), Vector3(MEIO.x, 0.01, MEIO.y), grama, "fora")
	# muros: frente com o portão (x -24..-4) e o portãozinho (12..16); lados; fundo de vidro (a vista do rio)
	parede(Vector2(-32, -21.85), Vector2(32, -21.85), 0, 2.4, 0.3, "reboco", BRANCO, [[-24, -4, 2.4, -1], [12, 16, 2.4, -1]])
	for x: float in [-31.85, 31.85]:
		parede(Vector2(x, -22), Vector2(x, 21.8), 0, 2.4, 0.3, "reboco", BRANCO)
	solido("vidro", Vector3(0, 0.6, 21.85), Vector3(MEIO.x, 0.55, 0.03), _lin(0.75, 0.85, 0.9))
	cx("metal", Vector3(0, 1.17, 21.85), Vector3(MEIO.x, 0.03, 0.05), CROMO, "fora")
	for x in range(-30, 31, 4): # arandelas no muro da frente e caixa de correio
		cx("luz", Vector3(x, 2.0, -21.68), Vector3(0.12, 0.2, 0.03), _lin(1.0, 0.85, 0.6), "fora")
	for x: float in [-24.5, -3.5, 11.5, 16.5]: # pilares do portão de pedra escura
		cx("pedra", Vector3(x, 1.5, -21.85), Vector3(0.5, 1.5, 0.5), _lin(0.22, 0.2, 0.19), "fora")
	cx("madeira", Vector3(14, 2.7, -21.2), Vector3(2.5, 0.08, 1.2), MADEIRA, "fora") # cobertura do portãozinho
	var placa := Label3D.new()
	placa.text = "CASA"
	placa.font_size = 64
	placa.pixel_size = 0.01
	placa.position = Vector3(14, 2.2, -22.03)
	placa.rotation.y = PI
	placa.modulate = Color(0.85, 0.7, 0.4)
	add_child(placa)


func _terreo() -> void:
	var fora := _lin(0.92, 0.91, 0.88)
	var y1 := 3.7
	# piso: porcelanato/mármore na casa, epóxi cinza na garagem, pedra no pátio da frente
	cx("marmore", Vector3(15, 0.03, -2), Vector3(13, 0.03, 12), _lin(0.93, 0.92, 0.89))
	cx("pedra", Vector3(-13, 0.03, -18), Vector3(15, 0.03, 4), _lin(0.42, 0.41, 0.4), "fora") # entrada dos carros
	cx("pedra", Vector3(14, 0.03, -18), Vector3(2, 0.03, 4), _lin(0.75, 0.72, 0.66), "fora") # caminho até a porta
	# paredes de fora do térreo
	parede(Vector2(-28, -14), Vector2(28, -14), 0, y1, 0.3, "reboco", fora,
		[[-25, -1, 3.3, -1], [4, 10, 2.6, 1.1], [13, 15, 3.0, -1], [16.5, 27.6, y1, 0.05]])
	parede(Vector2(-28, 10), Vector2(2, 10), 0, y1, 0.3, "reboco", fora, [[-24, -6, 3.3, 2.3]])
	parede(Vector2(2, 10), Vector2(28, 10), 0, y1, 0.3, "reboco", fora, [[2.2, 18, y1, 0.02], [18, 22, 3.2, -1], [22, 27.8, y1, 0.02]])
	parede(Vector2(-28, -14), Vector2(-28, 10), 0, y1, 0.3, "reboco", fora, [[-10, 6, 3.3, 2.3]])
	parede(Vector2(28, -14), Vector2(28, 10), 0, y1, 0.3, "reboco", fora, [[-8, 8, 3.2, 0.5]])
	parede(Vector2(2, -14), Vector2(2, 10), 0, y1, 0.3, "reboco", BRANCO, [[-3, -1.6, 2.4, -1]]) # garagem | casa
	# laje entre os andares (com o vão da escada: x 17..26, z -13.7..-11.8) e o forro com sanca de LED
	for r: Array in [[-28, 28, -11.8, 10], [-28, 17, -14, -11.8], [26, 28, -14, -11.8]]:
		cx("reboco", Vector3((r[0] + r[1]) * 0.5, 3.85, (r[2] + r[3]) * 0.5), Vector3((r[1] - r[0]) * 0.5, 0.15, (r[3] - r[2]) * 0.5), BRANCO, "cima")
	for r: Array in [[2.4, 27.6, -11.4], [2.4, 27.6, 9.6]]:
		cx("luz", Vector3((r[0] + r[1]) * 0.5, 3.66, r[2]), Vector3((r[1] - r[0]) * 0.5, 0.02, 0.04), _lin(1.0, 0.86, 0.65))
	# escada flutuante de madeira junto da fachada de vidro (sobe em +x), corrimão de vidro
	chao(17, -13.7, 26, -11.8, 0.0, ANDAR)
	for k in 18:
		var x := 17.25 + k * 0.5
		cx("madeira", Vector3(x, (k + 1) * ANDAR / 18.0 - 0.06, -12.75), Vector3(0.26, 0.06, 0.92), CARVALHO, "baixo")
	cx("vidro", Vector3(21.5, 2.6, -11.78), Vector3(4.5, 2.6, 0.02), _lin(0.75, 0.85, 0.9), "baixo")
	_paredes.append(PackedFloat32Array([16.8, -11.85, 26.0, -11.7, 0.6, 9.0])) # não cai do lado da escada
	_paredes.append(PackedFloat32Array([16.8, -13.8, 17.0, -11.8, 2.0, 9.0])) # só lá em cima (não cai no vão); embaixo é a saída da escada
	# hall de entrada: aparador dourado, espelho redondo, lustre
	solido("marmore", Vector3(11.6, 0.45, -13.4), Vector3(1.2, 0.45, 0.25), _lin(0.95, 0.94, 0.92))
	cx("metal", Vector3(11.6, 1.9, -13.82), Vector3(0.6, 0.6, 0.02), DOURADO)
	luz(Vector3(14, 3.2, -11.5), Color(1.0, 0.85, 0.65), 1.0, 7.0)
	# cozinha: bancada em L preta com tampo de mármore, ilha com banquetas, geladeira inox, coifa
	solido("madeira", Vector3(2.65, 0.45, -9.2), Vector3(0.35, 0.45, 4.3), PRETO)
	cx("marmore", Vector3(2.65, 0.92, -9.2), Vector3(0.38, 0.03, 4.3), _lin(0.95, 0.95, 0.95))
	solido("madeira", Vector3(6.6, 0.45, -13.5), Vector3(3.6, 0.45, 0.35), PRETO)
	cx("marmore", Vector3(6.6, 0.92, -13.5), Vector3(3.6, 0.03, 0.38), _lin(0.95, 0.95, 0.95))
	cx("madeira", Vector3(2.5, 2.4, -9.2), Vector3(0.2, 0.5, 4.3), PRETO) # armários de cima
	solido("metal", Vector3(2.65, 1.05, -4.4), Vector3(0.45, 1.05, 0.55), CROMO) # geladeira
	solido("madeira", Vector3(7, 0.47, -8.75), Vector3(1.6, 0.47, 0.75), _lin(0.12, 0.12, 0.13)) # ilha
	cx("marmore", Vector3(7, 0.97, -8.75), Vector3(1.75, 0.04, 0.85), _lin(0.97, 0.96, 0.95))
	for k in 3:
		var banco := CylinderMesh.new()
		banco.top_radius = 0.2
		banco.bottom_radius = 0.2
		banco.height = 0.08
		redondo(banco, Vector3(5.9 + k * 1.1, 0.75, -7.45), _lin(0.55, 0.38, 0.22))
		cx("metal", Vector3(5.9 + k * 1.1, 0.37, -7.45), Vector3(0.03, 0.37, 0.03), DOURADO)
		var pendente := SphereMesh.new()
		pendente.radius = 0.16
		pendente.height = 0.32
		redondo(pendente, Vector3(6.0 + k * 1.0, 2.5, -8.75), Color(1.0, 0.85, 0.6), Vector3.ONE, true)
		cx("metal", Vector3(6.0 + k * 1.0, 3.1, -8.75), Vector3(0.01, 0.55, 0.01), PRETO)
	cx("metal", Vector3(6.6, 0.96, -13.5), Vector3(0.4, 0.01, 0.25), PRETO) # cooktop
	luz(Vector3(7, 3.2, -9), Color(1.0, 0.9, 0.75), 1.1, 8.0)
	# jantar: mesa de madeira escura para 8, cadeiras de veludo, lustre dourado
	solido("madeira", Vector3(7, 0.74, 1.5), Vector3(2.2, 0.04, 0.9), MADEIRA)
	cx("metal", Vector3(7, 0.36, 1.5), Vector3(1.6, 0.36, 0.08), DOURADO)
	for k in 4:
		for s: float in [-1.0, 1.0]:
			cx("tecido", Vector3(5.3 + k * 1.15, 0.45, 1.5 + s * 1.25), Vector3(0.24, 0.05, 0.24), _lin(0.12, 0.28, 0.24))
			cx("tecido", Vector3(5.3 + k * 1.15, 0.85, 1.5 + s * 1.47), Vector3(0.24, 0.36, 0.04), _lin(0.12, 0.28, 0.24))
	var lustre := TorusMesh.new()
	lustre.inner_radius = 0.6
	lustre.outer_radius = 0.7
	redondo(lustre, Vector3(7, 2.7, 1.5), DOURADO, Vector3(1.6, 1, 1), true)
	luz(Vector3(7, 2.6, 1.5), Color(1.0, 0.82, 0.55), 1.2, 8.0)
	# sala: sofá em L cinza, poltronas, mesa de centro de mármore, tapete, painel de madeira com TV e lareira
	cx("tecido", Vector3(21, 0.015, 1.5), Vector3(4.2, 0.015, 3.2), _lin(0.72, 0.68, 0.6)) # tapete
	solido("tecido", Vector3(19.5, 0.25, 4.6), Vector3(3.2, 0.25, 0.55), _lin(0.4, 0.4, 0.42))
	cx("tecido", Vector3(19.5, 0.65, 5.05), Vector3(3.2, 0.25, 0.12), _lin(0.4, 0.4, 0.42))
	solido("tecido", Vector3(16.4, 0.25, 2.0), Vector3(0.55, 0.25, 2.2), _lin(0.4, 0.4, 0.42))
	cx("tecido", Vector3(15.95, 0.65, 2.0), Vector3(0.12, 0.25, 2.2), _lin(0.4, 0.4, 0.42))
	for k in 5: # almofadas
		cx("tecido", Vector3(17.2 + k * 1.2, 0.62, 4.85), Vector3(0.25, 0.2, 0.08), [_lin(0.8, 0.7, 0.45), _lin(0.15, 0.3, 0.3)][k % 2])
	solido("marmore", Vector3(20.5, 0.2, 1.6), Vector3(1.3, 0.2, 0.7), _lin(0.95, 0.95, 0.95))
	cx("metal", Vector3(20.5, 0.42, 1.6), Vector3(0.25, 0.02, 0.15), DOURADO) # bandeja
	for z: float in [-2.6, 0.4]:
		solido("tecido", Vector3(23.6, 0.35, z), Vector3(0.5, 0.35, 0.5), _lin(0.55, 0.38, 0.2))
	cx("madeira", Vector3(27.6, 1.85, 1.0), Vector3(0.12, 1.85, 5.0), MADEIRA) # painel ripado
	for k in 20:
		cx("madeira", Vector3(27.45, 1.85, -3.8 + k * 0.5), Vector3(0.04, 1.85, 0.1), CARVALHO)
	cx("luz", Vector3(27.35, 1.3, 1.0), Vector3(0.05, 0.85, 1.6), _lin(0.02, 0.03, 0.05)) # TV de 85"
	cx("metal", Vector3(27.33, 1.3, 1.0), Vector3(0.04, 0.9, 1.65), PRETO)
	solido("marmore", Vector3(27.2, 0.25, 1.0), Vector3(0.35, 0.25, 2.5), _lin(0.12, 0.12, 0.12)) # rack
	cx("luz", Vector3(27.2, 0.52, 1.0), Vector3(0.3, 0.02, 2.4), _lin(1.0, 0.6, 0.2)) # lareira de LED
	planta(Vector3(26.5, 0, 8.5), 1.8)
	planta(Vector3(14.6, 0, 8.6), 1.4)
	planta(Vector3(26.6, 0, -6.5), 1.6)
	luz(Vector3(20, 3.2, 2), Color(1.0, 0.88, 0.7), 1.3, 10.0)
	# bar com garrafas e banquetas
	solido("madeira", Vector3(13.6, 0.55, 8.9), Vector3(1.6, 0.55, 0.5), MADEIRA)
	for k in 8:
		var garrafa := CylinderMesh.new()
		garrafa.top_radius = 0.03
		garrafa.bottom_radius = 0.05
		garrafa.height = 0.32
		redondo(garrafa, Vector3(12.3 + k * 0.35, 1.27, 9.1), [_lin(0.35, 0.15, 0.05), _lin(0.1, 0.25, 0.1), CROMO][k % 3])
	# lavabo
	parede(Vector2(2.2, 6.8), Vector2(6, 6.8), 0, y1, 0.2, "reboco", BRANCO, [[4.4, 5.4, 2.3, -1]])
	parede(Vector2(6, 6.8), Vector2(6, 10), 0, y1, 0.2, "reboco", BRANCO)
	solido("marmore", Vector3(3.2, 0.42, 9.6), Vector3(0.7, 0.05, 0.3), _lin(0.1, 0.1, 0.1))
	cx("metal", Vector3(3.2, 1.6, 9.82), Vector3(0.5, 0.5, 0.01), _lin(0.6, 0.62, 0.65))


func _garagem() -> void:
	cx("marmore", Vector3(-13, 0.03, -2), Vector3(15, 0.03, 12), _lin(0.22, 0.23, 0.25)) # epóxi brilhante
	for k in 20: # faixas das vagas no chão
		cx("luz", Vector3(-27.375 + k * 1.55, 0.065, 7.6), Vector3(0.025, 0.005, 1.4), _lin(0.85, 0.85, 0.85))
	for x: float in [-23.6, -17.4, -11.1]:
		cx("luz", Vector3(x, 0.065, -8), Vector3(0.04, 0.005, 2.8), _lin(0.85, 0.85, 0.85))
	for x: float in [-24, -16, -8, -1]: # trilhos de LED no teto
		cx("luz", Vector3(x, 3.66, -2), Vector3(0.05, 0.02, 11), _lin(0.9, 0.95, 1.0))
	# parede de ferramentas, bancada, pneus empilhados, letreiro
	solido("madeira", Vector3(-27.5, 0.45, -6), Vector3(0.4, 0.45, 2.5), _lin(0.6, 0.06, 0.05))
	cx("metal", Vector3(-27.8, 1.8, -6), Vector3(0.03, 0.7, 2.5), _lin(0.3, 0.3, 0.32))
	for k in 6:
		cx("metal", Vector3(-27.7, 1.3 + (k % 3) * 0.35, -7.8 + k * 0.7), Vector3(0.05, 0.12, 0.04), CROMO)
	var pneu := TorusMesh.new()
	pneu.inner_radius = 0.22
	pneu.outer_radius = 0.34
	for k in 4:
		redondo(pneu, Vector3(-27.3, 0.12 + k * 0.24, -11.5), _lin(0.05, 0.05, 0.05))
	var neon := Label3D.new()
	neon.text = "GARAGEM"
	neon.font_size = 140
	neon.pixel_size = 0.01
	neon.modulate = Color(0.2, 0.9, 1.0)
	neon.position = Vector3(-13, 2.8, 9.8)
	neon.rotation.y = PI
	neon.shaded = false
	add_child(neon)
	for x: float in [-22, -12, -3]:
		luz(Vector3(x, 3.3, 0), Color(0.95, 0.97, 1.0), 1.2, 11.0)
	cx("luz", Vector3(-13, 3.45, -14.25), Vector3(12, 0.03, 0.12), _lin(1.0, 0.9, 0.7), "fora") # LED em cima do portão


func _andar_de_cima() -> void:
	var y0 := ANDAR
	var y1 := 7.6
	chao(-28, -11.8, 28, 10, ANDAR)
	chao(-28, -14, 17, -11.8, ANDAR)
	chao(26, -14, 28, -11.8, ANDAR)
	chao(8, 10, 28, 12.5, ANDAR) # varanda
	cx("madeira", Vector3(11, y0 + 0.03, -2), Vector3(17, 0.03, 12), _lin(0.55, 0.4, 0.25)) # piso de madeira
	cx("pedra", Vector3(-17, y0 + 0.03, -2), Vector3(11, 0.03, 12), _lin(0.62, 0.6, 0.56), "fora") # terraço
	cx("madeira", Vector3(18, y0 - 0.15, 11.25), Vector3(10, 0.15, 1.25), CARVALHO, "fora") # varanda
	var fora := _lin(0.92, 0.91, 0.88)
	var ripado := _lin(0.42, 0.28, 0.16)
	# paredes de fora: madeira ripada na frente, vidro nos fundos (o rio), porta pro terraço
	parede(Vector2(-6, -14), Vector2(28, -14), y0, y1, 0.3, "madeira", ripado, [[-3, 3, 6.6, 1.0], [6, 9, 6.6, 1.0], [11, 15.5, 6.6, 1.0], [16.5, 27.6, y1, 0.02]])
	parede(Vector2(-6, 10), Vector2(28, 10), y0, y1, 0.3, "reboco", fora, [[-5.8, 13.8, y1, 0.02], [14.2, 18, y1, 0.02], [18, 20, 6.8, -1], [20, 27.8, y1, 0.02]])
	parede(Vector2(-6, -14), Vector2(-6, 10), y0, y1, 0.3, "reboco", fora, [[-11, -5, 6.6, 1.0], [-1, 0.6, 6.4, -1], [3, 8, 6.6, 1.0]])
	parede(Vector2(28, -14), Vector2(28, 10), y0, y1, 0.3, "reboco", fora, [[-6, 4, 6.6, 0.9]])
	# telhado plano com beiral fino e LED embaixo
	cx("reboco", Vector3(11, TETO - 0.15, -1.2), Vector3(17.8, 0.15, 13.6), BRANCO, "fora")
	cx("luz", Vector3(11, TETO - 0.31, 12.35), Vector3(17.6, 0.02, 0.05), _lin(1.0, 0.85, 0.6), "fora")
	cx("luz", Vector3(11, TETO - 0.31, -14.75), Vector3(17.6, 0.02, 0.05), _lin(1.0, 0.85, 0.6), "fora")
	# guarda-corpos de vidro: vão da escada, varanda, terraço
	solido("vidro", Vector3(21.5, y0 + 0.55, -11.75), Vector3(4.5, 0.55, 0.02), _lin(0.75, 0.85, 0.9))
	solido("vidro", Vector3(18, y0 + 0.55, 12.45), Vector3(10, 0.55, 0.02), _lin(0.75, 0.85, 0.9))
	for x: float in [8.05, 27.95]:
		solido("vidro", Vector3(x, y0 + 0.55, 11.25), Vector3(0.02, 0.55, 1.25), _lin(0.75, 0.85, 0.9))
	solido("vidro", Vector3(-17, y0 + 0.55, -13.9), Vector3(11, 0.55, 0.02), _lin(0.75, 0.85, 0.9))
	solido("vidro", Vector3(-17, y0 + 0.55, 9.9), Vector3(11, 0.55, 0.02), _lin(0.75, 0.85, 0.9))
	solido("vidro", Vector3(-27.9, y0 + 0.55, -2), Vector3(0.02, 0.55, 12), _lin(0.75, 0.85, 0.9))
	for z: float in [-13.9, 9.9]:
		cx("metal", Vector3(-17, y0 + 1.12, z), Vector3(11, 0.02, 0.04), CROMO, "fora")
	# terraço: espreguiçadeiras, jacuzzi, ombrelone, floreiras
	for k in 4:
		solido("madeira", Vector3(-25 + k * 1.6, y0 + 0.22, 6.5), Vector3(0.4, 0.15, 1.0), _lin(0.85, 0.85, 0.82))
		cx("tecido", Vector3(-25 + k * 1.6, y0 + 0.5, 7.2), Vector3(0.38, 0.2, 0.3), _lin(0.95, 0.95, 0.93), "fora")
	solido("marmore", Vector3(-12, y0 + 0.45, 5.5), Vector3(1.6, 0.45, 1.6), _lin(0.9, 0.9, 0.9))
	cx("agua", Vector3(-12, y0 + 0.82, 5.5), Vector3(1.4, 0.06, 1.4), _lin(0.3, 0.75, 0.9), "fora")
	var guarda_sol := CylinderMesh.new()
	guarda_sol.top_radius = 0.02
	guarda_sol.bottom_radius = 1.6
	guarda_sol.height = 0.5
	redondo(guarda_sol, Vector3(-20, y0 + 2.6, 3), _lin(0.92, 0.9, 0.84))
	cx("metal", Vector3(-20, y0 + 1.2, 3), Vector3(0.03, 1.2, 0.03), CROMO, "fora")
	for p: Vector3 in [Vector3(-27, y0, -13), Vector3(-7, y0, -13), Vector3(-27, y0, 9), Vector3(-7, y0, 9)]:
		planta(p, 1.3)
	# corredor z -9..-7 e paredes de dentro
	var branco := BRANCO
	parede(Vector2(-6, -9), Vector2(16.5, -9), y0, y1, 0.2, "reboco", branco, [[1.5, 2.7, 6.4, -1], [6.4, 7.4, 6.4, -1], [12.4, 13.6, 6.4, -1]])
	for x: float in [4.0, 10.0, 16.5]:
		parede(Vector2(x, -14), Vector2(x, -9), y0, y1, 0.2, "reboco", branco)
	parede(Vector2(-6, -7), Vector2(28, -7), y0, y1, 0.2, "reboco", branco, [[2, 3.2, 6.4, -1], [9, 10.2, 6.4, -1], [15.0, 18.7, 6.6, -1]])
	for x: float in [6.0, 14.0]:
		parede(Vector2(x, -7), Vector2(x, 10), y0, y1, 0.2, "reboco", branco)
	for k in 5: # quadros no corredor e luz de LED
		cx("reboco", Vector3(-3 + k * 5.5, y0 + 1.7, -8.88), Vector3(0.7, 0.5, 0.02), [_lin(0.7, 0.3, 0.2), _lin(0.2, 0.4, 0.6), _lin(0.85, 0.7, 0.3), _lin(0.3, 0.5, 0.3), _lin(0.15, 0.15, 0.2)][k])
		cx("metal", Vector3(-3 + k * 5.5, y0 + 1.7, -8.9), Vector3(0.75, 0.55, 0.01), DOURADO)
	cx("luz", Vector3(11, y1 - 0.02, -8), Vector3(16.5, 0.02, 0.05), _lin(1.0, 0.88, 0.7))
	luz(Vector3(11, 7.1, -8), Color(1.0, 0.88, 0.7), 0.9, 9.0)
	# suíte master: cama king com cabeceira estofada e LED, mesas de cabeceira, poltronas olhando o rio
	parede(Vector2(19, 0), Vector2(23, 0), y0, y1, 0.25, "reboco", branco)
	parede(Vector2(23, -7), Vector2(23, 0), y0, y1, 0.2, "reboco", branco, [[-3.2, -2.1, 6.4, -1]])
	parede(Vector2(23, 0), Vector2(28, 0), y0, y1, 0.2, "reboco", branco)
	parede(Vector2(14, -2), Vector2(19, -2), y0, y1, 0.2, "reboco", branco, [[15.6, 18.7, 6.4, -1]])
	parede(Vector2(19, -7), Vector2(19, -2), y0, y1, 0.2, "reboco", branco)
	cx("tecido", Vector3(21, y0 + 1.3, 0.2), Vector3(2.4, 1.0, 0.08), _lin(0.55, 0.47, 0.4)) # cabeceira
	cx("luz", Vector3(21, y0 + 2.35, 0.25), Vector3(2.4, 0.02, 0.03), _lin(1.0, 0.8, 0.55))
	solido("madeira", Vector3(21, y0 + 0.2, 1.6), Vector3(1.1, 0.2, 1.3), MADEIRA) # base da cama
	cx("tecido", Vector3(21, y0 + 0.5, 1.6), Vector3(1.05, 0.12, 1.25), _lin(0.97, 0.96, 0.94)) # colchão e lençol
	cx("tecido", Vector3(21, y0 + 0.63, 2.3), Vector3(1.07, 0.02, 0.6), _lin(0.2, 0.22, 0.3)) # manta
	for s: float in [-0.5, 0.5]:
		cx("tecido", Vector3(21 + s, y0 + 0.72, 0.55), Vector3(0.4, 0.1, 0.18), _lin(0.98, 0.98, 0.97))
	for x: float in [19.3, 22.7]:
		solido("madeira", Vector3(x, y0 + 0.28, 0.45), Vector3(0.3, 0.28, 0.25), MADEIRA)
		var abajur := CylinderMesh.new()
		abajur.top_radius = 0.12
		abajur.bottom_radius = 0.17
		abajur.height = 0.25
		redondo(abajur, Vector3(x, y0 + 0.85, 0.45), Color(1.0, 0.9, 0.7), Vector3.ONE, true)
	cx("tecido", Vector3(21, y0 + 0.02, 2.5), Vector3(2.0, 0.015, 2.0), _lin(0.85, 0.82, 0.76)) # tapete
	solido("tecido", Vector3(21, y0 + 0.25, 3.3), Vector3(1.0, 0.25, 0.25), _lin(0.55, 0.47, 0.4)) # pufe no pé da cama
	for x: float in [24.5, 26.5]:
		solido("tecido", Vector3(x, y0 + 0.35, 8.0), Vector3(0.5, 0.35, 0.5), _lin(0.85, 0.82, 0.75))
	solido("marmore", Vector3(25.5, y0 + 0.25, 8.0), Vector3(0.3, 0.25, 0.3), _lin(0.95, 0.95, 0.95))
	solido("madeira", Vector3(14.35, y0 + 0.45, 4), Vector3(0.3, 0.45, 1.5), MADEIRA) # cômoda e TV
	cx("luz", Vector3(14.15, y0 + 1.7, 4), Vector3(0.03, 0.55, 1.0), _lin(0.02, 0.03, 0.05))
	planta(Vector3(27, y0, 1), 1.5)
	luz(Vector3(21, 7.1, 4), Color(1.0, 0.85, 0.65), 1.0, 9.0)
	# banheiro da suíte: banheira de imersão, bancada dupla com espelho, box de vidro
	cx("marmore", Vector3(25.5, y0 + 0.04, -3.5), Vector3(2.5, 0.02, 3.5), _lin(0.85, 0.84, 0.82))
	solido("marmore", Vector3(26.2, y0 + 0.3, -5.5), Vector3(1.1, 0.3, 0.6), _lin(0.98, 0.98, 0.98))
	cx("agua", Vector3(26.2, y0 + 0.55, -5.5), Vector3(0.95, 0.03, 0.45), _lin(0.6, 0.8, 0.9))
	solido("marmore", Vector3(23.4, y0 + 0.45, -3.8), Vector3(0.3, 0.45, 1.5), _lin(0.15, 0.15, 0.15))
	cx("metal", Vector3(23.13, y0 + 1.7, -3.8), Vector3(0.01, 0.6, 1.4), _lin(0.6, 0.62, 0.65))
	cx("luz", Vector3(23.13, y0 + 2.35, -3.8), Vector3(0.02, 0.03, 1.4), _lin(1.0, 0.95, 0.85))
	solido("vidro", Vector3(26.6, y0 + 1.1, -1.4), Vector3(1.2, 1.1, 0.02), _lin(0.75, 0.85, 0.9))
	cx("metal", Vector3(27.6, y0 + 2.3, -0.6), Vector3(0.15, 0.02, 0.15), CROMO)
	luz(Vector3(25.5, 7.1, -3.5), Color(1.0, 0.95, 0.85), 0.8, 6.0)
	# closet: prateleiras com LED, ilha de gavetas, roupas coloridas
	# armário na parede do lado (na frente das portas tampava a saída do quarto)
	solido("madeira", Vector3(14.35, y0 + 1.2, -4.5), Vector3(0.25, 1.2, 2.2), MADEIRA)
	for k in 10:
		cx("tecido", Vector3(14.62, y0 + 1.4, -6.3 + k * 0.4), Vector3(0.03, 0.45, 0.12),
			[_lin(0.1, 0.1, 0.12), _lin(0.85, 0.85, 0.82), _lin(0.2, 0.3, 0.55), _lin(0.6, 0.15, 0.15)][k % 4])
	solido("madeira", Vector3(16.3, y0 + 0.45, -4.5), Vector3(0.7, 0.45, 0.5), _lin(0.12, 0.12, 0.12))
	cx("vidro", Vector3(16.3, y0 + 0.92, -4.5), Vector3(0.7, 0.02, 0.5), _lin(0.75, 0.85, 0.9))
	# caminho de luz no chão: da cama até a escada; embaixo, da escada até a porta da rua
	caminho([Vector2(21, 3.4), Vector2(18.1, 3.4), Vector2(18.1, -8), Vector2(27, -8), Vector2(27, -12.75), Vector2(26, -12.75)], y0)
	caminho([Vector2(17.2, -12.75), Vector2(14, -12.75), Vector2(14, -15.5)], 0.0)
	# quarto de hóspedes
	solido("madeira", Vector3(10, y0 + 0.22, 7.8), Vector3(0.9, 0.22, 1.1), CARVALHO)
	cx("tecido", Vector3(10, y0 + 0.5, 7.8), Vector3(0.85, 0.1, 1.05), _lin(0.92, 0.9, 0.86))
	cx("tecido", Vector3(10, y0 + 1.1, 9.8), Vector3(1.0, 0.6, 0.08), _lin(0.3, 0.42, 0.38))
	solido("madeira", Vector3(6.4, y0 + 0.38, 0), Vector3(0.3, 0.38, 0.8), CARVALHO) # escrivaninha
	planta(Vector3(13.3, y0, -6.2), 1.2)
	luz(Vector3(10, 7.1, 2), Color(1.0, 0.88, 0.7), 0.8, 8.0)
	# sala de jogos: mesa de sinuca, fliperamas, sofá e TV
	solido("madeira", Vector3(0, y0 + 0.4, 2), Vector3(1.4, 0.4, 0.8), MADEIRA)
	cx("tecido", Vector3(0, y0 + 0.81, 2), Vector3(1.25, 0.01, 0.65), _lin(0.05, 0.35, 0.15))
	for k in 2:
		solido("madeira", Vector3(-5.4, y0 + 0.9, -4.5 + k * 1.2), Vector3(0.35, 0.9, 0.45), [_lin(0.6, 0.05, 0.1), _lin(0.1, 0.15, 0.6)][k])
		cx("luz", Vector3(-5.04, y0 + 1.25, -4.5 + k * 1.2), Vector3(0.02, 0.25, 0.3), [_lin(0.2, 0.9, 0.4), _lin(1.0, 0.4, 0.8)][k])
	solido("tecido", Vector3(0, y0 + 0.25, 8.6), Vector3(2.2, 0.25, 0.5), _lin(0.12, 0.12, 0.14))
	cx("luz", Vector3(0, y0 + 1.5, -6.85), Vector3(1.4, 0.8, 0.03), _lin(0.02, 0.03, 0.05))
	luz(Vector3(0, 7.1, 2), Color(0.9, 0.85, 1.0), 1.0, 9.0)
	# cinema: telão, duas fileiras de poltronas vermelhas, teto de estrelinhas
	cx("luz", Vector3(-1, y0 + 1.8, -13.8), Vector3(2.6, 1.2, 0.02), _lin(0.1, 0.18, 0.35))
	for r in 2:
		for k in 4:
			solido("tecido", Vector3(-4 + k * 1.6, y0 + 0.35 + r * 0.2, -11.0 + r * 1.3), Vector3(0.55, 0.35, 0.5), _lin(0.45, 0.04, 0.06))
	for k in 30:
		cx("luz", Vector3(-5.6 + fmod(k * 3.7, 9.2), y1 - 0.02, -13.6 + fmod(k * 1.9, 4.4)), Vector3(0.03, 0.01, 0.03), Color(1, 1, 1))
	# banheiro social e escritório
	solido("marmore", Vector3(7, y0 + 0.45, -13.6), Vector3(1.2, 0.45, 0.3), _lin(0.95, 0.95, 0.95))
	cx("metal", Vector3(7, y0 + 1.7, -13.82), Vector3(0.8, 0.5, 0.01), _lin(0.6, 0.62, 0.65))
	solido("madeira", Vector3(13.2, y0 + 0.38, -12.2), Vector3(1.4, 0.38, 0.6), MADEIRA)
	cx("madeira", Vector3(16.3, y0 + 1.3, -11.5), Vector3(0.2, 1.3, 2.3), CARVALHO) # estante
	for k in 8:
		cx("tecido", Vector3(16.15, y0 + 0.6 + (k % 4) * 0.55, -12.8 + (k / 4) * 2.2), Vector3(0.05, 0.18, 0.6), [_lin(0.5, 0.1, 0.1), _lin(0.1, 0.2, 0.4), DOURADO][k % 3])
	luz(Vector3(13, 7.1, -11.5), Color(1.0, 0.9, 0.75), 0.8, 7.0)
	luz(Vector3(-1, 7.1, -11.5), Color(0.5, 0.6, 1.0), 0.5, 7.0)


func _fora() -> void:
	# deck de madeira nos fundos, piscina com borda branca e luz embaixo d'água, espreguiçadeiras
	cx("madeira", Vector3(15, 0.04, 11.75), Vector3(13, 0.04, 1.75), CARVALHO, "fora")
	cx("marmore", Vector3(15, 0.04, 17.25), Vector3(9.5, 0.04, 3.25), _lin(0.95, 0.94, 0.9), "fora")
	cx("marmore", Vector3(15, -1.58, 17.25), Vector3(9, 0.03, 2.75), _lin(0.35, 0.7, 0.85), "fora") # fundo azul
	for r: Array in [[Vector3(15, -0.8, 14.52), Vector3(9, 0.8, 0.02)], [Vector3(15, -0.8, 19.98), Vector3(9, 0.8, 0.02)],
			[Vector3(6.02, -0.8, 17.25), Vector3(0.02, 0.8, 2.75)], [Vector3(23.98, -0.8, 17.25), Vector3(0.02, 0.8, 2.75)]]:
		cx("marmore", r[0], r[1], _lin(0.4, 0.75, 0.88), "fora")
	cx("agua", Vector3(15, -0.16, 17.25), Vector3(9, 0.02, 2.75), _lin(0.15, 0.55, 0.75), "fora")
	_paredes.append(PackedFloat32Array([6, 14.5, 24, 20, -3, 1])) # não entra na piscina
	luz(Vector3(15, -1.0, 17.25), Color(0.3, 0.8, 1.0), 1.5, 9.0)
	for k in 5:
		solido("madeira", Vector3(8 + k * 3.5, 0.22, 21.0), Vector3(0.4, 0.15, 0.7), _lin(0.85, 0.85, 0.82))
		cx("tecido", Vector3(8 + k * 3.5, 0.45, 20.6), Vector3(0.38, 0.12, 0.25), _lin(0.95, 0.95, 0.93), "fora")
	# área gourmet: pergolado, churrasqueira de pedra, mesa grande, sofás externos
	for p: Vector2 in [Vector2(-26, 12.5), Vector2(-2, 12.5), Vector2(-26, 20.5), Vector2(-2, 20.5)]:
		solido("madeira", Vector3(p.x, 1.5, p.y), Vector3(0.15, 1.5, 0.15), MADEIRA)
	for k in 25:
		cx("madeira", Vector3(-26 + k * 1.0, 3.05, 16.5), Vector3(0.06, 0.08, 4.2), MADEIRA, "fora")
	cx("luz", Vector3(-14, 2.95, 16.5), Vector3(12, 0.02, 0.04), _lin(1.0, 0.8, 0.5), "fora")
	solido("pedra", Vector3(-25, 0.5, 16.5), Vector3(0.6, 0.5, 2.5), _lin(0.3, 0.28, 0.26))
	cx("marmore", Vector3(-25, 1.02, 16.5), Vector3(0.65, 0.03, 2.5), _lin(0.08, 0.08, 0.08), "fora")
	solido("pedra", Vector3(-25.3, 1.8, 16.5), Vector3(0.4, 0.8, 0.7), _lin(0.3, 0.28, 0.26)) # churrasqueira
	cx("luz", Vector3(-24.88, 1.45, 16.5), Vector3(0.02, 0.2, 0.45), _lin(1.0, 0.35, 0.05), "fora")
	solido("madeira", Vector3(-17, 0.74, 16.5), Vector3(2.8, 0.05, 0.9), MADEIRA)
	for k in 5:
		for s: float in [-1.0, 1.0]:
			cx("tecido", Vector3(-19.4 + k * 1.2, 0.45, 16.5 + s * 1.25), Vector3(0.25, 0.05, 0.25), _lin(0.85, 0.82, 0.75), "fora")
	solido("tecido", Vector3(-8, 0.3, 15), Vector3(2.0, 0.3, 0.6), _lin(0.85, 0.82, 0.75))
	solido("tecido", Vector3(-8, 0.3, 18.5), Vector3(2.0, 0.3, 0.6), _lin(0.85, 0.82, 0.75))
	solido("marmore", Vector3(-8, 0.2, 16.75), Vector3(0.9, 0.2, 0.6), _lin(0.15, 0.15, 0.15))
	luz(Vector3(-14, 2.6, 16.5), Color(1.0, 0.8, 0.55), 1.0, 12.0)
	# jardim da frente: postes de luz no caminho
	for z: float in [-20, -17, -14.8]:
		for x: float in [11.6, 16.4]:
			cx("metal", Vector3(x, 0.4, z), Vector3(0.05, 0.4, 0.05), PRETO, "fora")
			cx("luz", Vector3(x, 0.85, z), Vector3(0.07, 0.07, 0.07), _lin(1.0, 0.85, 0.6), "fora")
