extends Node3D
## Semáforos dos cruzamentos (marcos.sinais, de tools/osm/preparar.py): pendurados num cabo de aço esticado entre as
## casas dos dois lados da rua, sem poste no chão. Dois tempos: as ruas de uma direção abrem enquanto as da outra
## fecham.

const ALTURA := 5.5 # do cabo no meio da rua
const RAIO := 20.0 # onde procura as ruas que chegam no cruzamento
enum Cor {VERDE, AMARELO, VERMELHO}
# fases: [cor do grupo 0, cor do grupo 1, duração]
const FASES := [[Cor.VERDE, Cor.VERMELHO, 14.0], [Cor.AMARELO, Cor.VERMELHO, 3.0], [Cor.VERMELHO, Cor.VERMELHO, 2.0],
	[Cor.VERMELHO, Cor.VERDE, 14.0], [Cor.VERMELHO, Cor.AMARELO, 3.0], [Cor.VERMELHO, Cor.VERMELHO, 2.0]]
const CICLO := 38.0 # soma das durações
const CORES := [Color(0.1, 1.0, 0.35), Color(1.0, 0.65, 0.05), Color(1.0, 0.08, 0.05)]

var mapa: Node3D
var moto: Node3D
var carteira: Node
var _sinais := [] # {centro, bracos: [{dir, meia, parada, grupo, lampadas}], tempo, fase, antes}
var _acesa := [] # material de cada cor acesa
var _apagada := []


func montar(m: Node3D, a_moto: Node3D, a_carteira: Node) -> void:
	mapa = m
	moto = a_moto
	carteira = a_carteira
	for c in CORES:
		var acesa := StandardMaterial3D.new()
		acesa.albedo_color = c
		acesa.emission_enabled = true
		acesa.emission = c
		acesa.emission_energy_multiplier = 4.0
		_acesa.append(acesa)
		var apagada := StandardMaterial3D.new()
		apagada.albedo_color = c.darkened(0.85)
		apagada.roughness = 0.2
		_apagada.append(apagada)
	var escuro := StandardMaterial3D.new()
	escuro.albedo_color = Color(0.03, 0.03, 0.03)
	escuro.roughness = 0.5
	escuro.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in mapa.marcos.get("sinais", []).size():
		var s: Array = mapa.marcos.sinais[i]
		_sinais.append(_cruzamento(Vector2(s[0], s[1]), escuro, i * 7.0))


## Acha as ruas que chegam (sondando um círculo em volta), separa em duas direções e pendura um semáforo em cada.
func _cruzamento(c: Vector2, escuro: Material, atraso: float) -> Dictionary:
	var arcos := [] # [ângulo inicial, ângulo final, meia largura]
	var dentro := false
	for k in 72:
		var ang := k * TAU / 72.0
		var p := c + Vector2.from_angle(ang) * RAIO
		var via: int = mapa.via_em(p.x, p.y)
		if via >= 0 and not dentro:
			arcos.append([ang, ang, mapa.vias[via * mapa.CV + 6]])
		elif via >= 0:
			arcos[-1][1] = ang
		dentro = via >= 0
	if arcos.size() > 1 and dentro and arcos[0][0] == 0.0: # o primeiro arco continua depois de 360°
		arcos[0][0] = arcos[-1][0] - TAU
		arcos.pop_back()
	var bracos := []
	for a in arcos:
		var dir := Vector2.from_angle((a[0] + a[1]) * 0.5)
		var grupo := 0
		if not bracos.is_empty():
			grupo = 0 if absf(dir.dot(bracos[0].dir)) > 0.7 else 1 # mesma direção (ida ou volta) do primeiro: mesmo tempo
		bracos.append({dir = dir, meia = a[2], grupo = grupo})
	for b in bracos: # faixa de parada: antes da rua que cruza
		var cruza := 4.0
		for o in bracos:
			if o.grupo != b.grupo:
				cruza = maxf(cruza, o.meia)
		b.parada = clampf(cruza + 3.0, 7.0, 15.0)
		b.lampadas = _pendurar(c, b, escuro)
	return {centro = c, bracos = bracos, tempo = atraso, fase = -1, antes = Vector2.INF}


## Cabo de parede a parede na faixa de parada, e o semáforo em cima da mão de quem chega, virado pra ele.
func _pendurar(c: Vector2, b: Dictionary, escuro: Material) -> Array:
	var dir: Vector2 = b.dir
	var lado := Vector2(-dir.y, dir.x)
	var parada: float = b.parada
	var meia: float = b.meia
	var meio := c + dir * (parada + 1.0)
	var pontas := []
	for s: float in [1.0, -1.0]:
		var achou: Vector2 = meio + lado * s * (meia + 7.0) # sem parede perto: o cabo vai até onde estaria a fachada
		var d: float = meia + 0.5
		while d < 25.0:
			var q: Vector2 = meio + lado * s * d
			if mapa.bateu(q.x, q.y):
				achou = q
				break
			d += 0.5
		pontas.append(achou)
	var chao: float = mapa.altura(meio.x, meio.y)
	var malha := ImmediateMesh.new()
	malha.surface_begin(Mesh.PRIMITIVE_TRIANGLES, escuro)
	var pa := Vector3(pontas[0].x, chao + ALTURA + 0.6, pontas[0].y)
	var pb := Vector3(pontas[1].x, chao + ALTURA + 0.6, pontas[1].y)
	var n := 10
	for k in n: # cabo com barriga
		var t0 := float(k) / n
		var t1 := float(k + 1) / n
		var q0 := pa.lerp(pb, t0) + Vector3.DOWN * 0.6 * 4.0 * t0 * (1.0 - t0)
		var q1 := pa.lerp(pb, t1) + Vector3.DOWN * 0.6 * 4.0 * t1 * (1.0 - t1)
		_tubo(malha, q0, q1, 0.012)
	for p in [pa, pb]: # chumbador na parede
		_caixa(malha, p, Vector3(0.06, 0.06, 0.06), Basis.IDENTITY)
	# semáforo: no meio da faixa de quem chega (mão direita), pendurado num braço curto
	var direita := Vector2(dir.y, -dir.x) # à direita de quem vem andando pro centro
	var cabo_t := clampf(((meio + direita * meia * 0.5) - pontas[0]).length() / maxf((pontas[1] - pontas[0]).length(), 0.1), 0.05, 0.95)
	var topo := pa.lerp(pb, cabo_t) + Vector3.DOWN * 0.6 * 4.0 * cabo_t * (1.0 - cabo_t)
	var base := Basis(Vector3.UP, atan2(dir.x, dir.y)) # z local = pra fora do cruzamento (de frente pra quem chega)
	var corpo := topo + Vector3.DOWN * 0.75
	_tubo(malha, topo, corpo + Vector3.UP * 0.5, 0.02)
	_caixa(malha, corpo, Vector3(0.17, 0.5, 0.13), base)
	_caixa(malha, corpo - base.z * 0.02, Vector3(0.3, 0.62, 0.02), base) # anteparo preto atrás
	var lampadas := []
	for i in 3: # vermelho em cima, amarelo, verde embaixo
		var centro_l := corpo + Vector3.UP * (0.3 - i * 0.3) + base.z * 0.14
		_caixa(malha, centro_l + base.z * 0.08 + Vector3.UP * 0.1, Vector3(0.13, 0.015, 0.09), base) # pala
		var l := MeshInstance3D.new()
		var esfera := SphereMesh.new()
		esfera.radius = 0.1
		esfera.height = 0.12
		esfera.radial_segments = 12
		esfera.rings = 4
		l.mesh = esfera
		l.position = centro_l
		l.basis = base * Basis(Vector3.RIGHT, PI / 2.0)
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(l)
		lampadas.append(l)
	malha.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = malha
	add_child(mi)
	lampadas.reverse() # índice = Cor: verde, amarelo, vermelho
	return lampadas


func _tubo(m: ImmediateMesh, a: Vector3, b: Vector3, r: float) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized() * r
	var w := d.cross(u).normalized() * r
	for par in [[u, w], [w, -u], [-u, -w], [-w, u]]:
		var e0: Vector3 = par[0]
		var e1: Vector3 = par[1]
		for p in [a + e0, b + e0, b + e1, a + e0, b + e1, a + e1]:
			m.surface_add_vertex(p)


func _caixa(m: ImmediateMesh, c: Vector3, meia: Vector3, b: Basis) -> void:
	var ex := b.x * meia.x
	var ey := b.y * meia.y
	var ez := b.z * meia.z
	for f in [[ex, ey, ez], [-ex, ez, ey], [ey, ez, ex], [-ey, ex, ez], [ez, ex, ey], [-ez, ey, ex]]:
		var n: Vector3 = f[0]
		var s: Vector3 = f[1]
		var t: Vector3 = f[2]
		var q := [c + n - s - t, c + n + s - t, c + n + s + t, c + n - s + t]
		for i in [0, 1, 2, 0, 2, 3]:
			m.surface_add_vertex(q[i])


func cor(s: Dictionary, grupo: int) -> int:
	return FASES[s.fase][grupo]


func _process(delta: float) -> void:
	for s in _sinais:
		s.tempo += delta
		var t := fmod(s.tempo, CICLO)
		var f := 0
		while t > FASES[f][2]:
			t -= FASES[f][2]
			f += 1
		if f != s.fase:
			s.fase = f
			for b in s.bracos:
				for i in 3:
					b.lampadas[i].material_override = _acesa[i] if cor(s, b.grupo) == i else _apagada[i]
