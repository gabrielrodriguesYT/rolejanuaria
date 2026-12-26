extends Node3D
## Polícia: estrelas de procurado (até 5), perseguição, PMs a pé trocando tiro e blitz na estrada.
## - Só vira procurado se a polícia VÊ na hora (viatura do trânsito ou da perseguição perto e sem casa no meio):
##   cortar giro ou dar grau perto dela (1 estrela), passar dela a mais de 180 km/h (2), tiro perto (3), acertar um PM (+1),
##   fugir da blitz (3), encomenda suspeita (2); o carro-forte (scripts/trabalhos.gd) já dá 4.
## - Perseguição: a viatura que viu sai do trânsito (scripts/transito.gd pegar_policia) e vem dirigindo de verdade
##   (scripts/condutor.gd): reto se enxerga, pelo rastro do jogador ou pelas ruas; freia nas curvas, bate e para. Com
##   mais estrelas vêm reforços, um por vez, de longe e por trás. A força acompanha a da moto do jogador. Sumir da
##   vista deles por uns 40 a 80 s apaga as estrelas.
## - Jogador caído, a pé ou devagar por uns segundos: os PMs descem e correm; encostou, prende (multa de R$ 250 e perde
##   o que estava levando). Só atiram se o jogador atirou primeiro. Viatura que acerta o jogador derruba.
## - Blitz: de vez em quando, só longe do centro (rodovias e estradas), com placa de FISCALIZAÇÃO 150 m antes;
##   passar direto dá 3 estrelas, parar libera.

const Dinheiro := preload("res://scripts/dinheiro.gd")
const Pessoa := preload("res://scripts/pessoa.gd")
const Condutor := preload("res://scripts/condutor.gd")
const E := preload("res://scripts/estilo.gd")
const MULTA := 250.0
const CENTROS := [Vector2(0, 100), Vector2(-725, -1075)] # praça da catedral e a rodoviária (como scripts/transito.gd)
const LONGE_DO_CENTRO := 1800.0 # blitz só daqui pra fora
const VE := {giro = 35.0, rapido = 45.0, tiro = 90.0, seguindo = 70.0, perto = 25.0}
const MAX_POLICIAIS := 6

signal fugiu
signal preso

var mapa: Node3D
var transito: Node3D
var moto: Node3D
var a_pe: Node3D
var carteira: Node
var estrelas := 0
var vida := 100.0
var impossivel_fugir := false # carro-forte com moto de pouca cavalaria: não tem como escapar
var carga_suspeita := false # levando encomenda suspeita (scripts/trabalhos.gd)
var _perseguidores: Array[Dictionary] = []
var _policiais: Array[Dictionary] = []
var _sem_ver := 0.0
var _devagar := 0.0 # há quantos segundos o jogador está quase parado
var _atirou := false # o jogador atirou primeiro: a polícia pode atirar
var _tregua := 0.0 # acabou de ser preso: uns segundos sem virar procurado
var _prox_reforco := 0.0
var _rastro := PackedVector2Array() # por onde o jogador passou
var _conferir := 0.0
var _desconfiou := {} # nó da viatura -> já olhou a encomenda
var _sirene: AudioStreamWAV
var _tiro: AudioStreamWAV
var _rng := RandomNumberGenerator.new()
var _hud_estrelas: Label
var _hud_vida: ProgressBar
var _aviso: Label
var _tempo_aviso := 0.0
var _piscar := 0.0
var _blitz := {}
var _prox_blitz := 0.0


func montar(m: Node3D, t: Node3D, a_moto: Node3D, o_a_pe: Node3D, a_carteira: Node, hud: CanvasLayer) -> void:
	mapa = m
	transito = t
	moto = a_moto
	a_pe = o_a_pe
	carteira = a_carteira
	transito.policia = self
	_rng.randomize()
	_prox_blitz = _rng.randf_range(150.0, 330.0)
	_sirene = _gerar_sirene()
	_tiro = _gerar_tiro()
	var topo := VBoxContainer.new()
	topo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	topo.offset_left = -220
	topo.offset_right = 220
	topo.offset_top = 156
	topo.alignment = BoxContainer.ALIGNMENT_CENTER
	topo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(topo)
	_hud_estrelas = Label.new()
	_hud_estrelas.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_estrelas.add_theme_font_size_override("font_size", 34)
	_hud_estrelas.add_theme_constant_override("outline_size", 8)
	topo.add_child(_hud_estrelas)
	_hud_vida = ProgressBar.new()
	_hud_vida.custom_minimum_size = Vector2(200, 8)
	_hud_vida.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hud_vida.show_percentage = false
	_hud_vida.max_value = 100.0
	topo.add_child(_hud_vida)
	_aviso = Label.new()
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aviso.add_theme_font_size_override("font_size", 22)
	_aviso.add_theme_constant_override("outline_size", 8)
	_aviso.add_theme_color_override("font_color", E.ALERTA)
	topo.add_child(_aviso)


# ---------- aparência ----------

## Viatura: o carro (modelos/veiculos/viatura.glb) já vem pintado e com giroflex, ganha só as luzes que piscam; a moto
## ganha giroflex atrás e POLÍCIA dos lados. Vermelho e azul, aceso só na perseguição e na blitz.
func vestir(no: Node3D, carro: bool) -> void:
	var caixa := AABB()
	for mi: MeshInstance3D in no.find_children("*", "MeshInstance3D", true, false):
		var c := mi.transform * mi.get_aabb()
		caixa = c if caixa.size == Vector3.ZERO else caixa.merge(c)
	var alto := caixa.end.y
	var giro := Node3D.new()
	giro.name = "Giroflex"
	giro.position = Vector3(0, alto + (0.02 if carro else 0.05), caixa.get_center().z + (0.2 if carro else caixa.size.z * 0.3))
	no.add_child(giro)
	for k in 2:
		var bloco := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.5 if carro else 0.16, 0.1, 0.2 if carro else 0.1)
		bloco.mesh = b
		var m := StandardMaterial3D.new()
		m.albedo_color = [Color(0.9, 0.05, 0.05), Color(0.05, 0.2, 0.95)][k]
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.2
		bloco.material_override = m
		bloco.position.x = (k - 0.5) * (0.52 if carro else 0.17)
		bloco.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if carro: # o carro já tem o giroflex dele no teto: só as luzes piscam
			bloco.free()
		else:
			giro.add_child(bloco)
		var luz := OmniLight3D.new()
		luz.light_color = m.albedo_color
		luz.omni_range = 9.0
		luz.light_energy = 0.0
		luz.position = Vector3((k - 0.5) * (0.52 if carro else 0.17), 0.3, 0)
		giro.add_child(luz)
	for lado in ([] if carro else [-1.0, 1.0]):
		var nome := Label3D.new()
		nome.text = "POLÍCIA"
		nome.font_size = 64
		nome.pixel_size = 0.004 if carro else 0.0025
		nome.outline_size = 0
		nome.modulate = Color.WHITE if carro else Color(0.1, 0.12, 0.3)
		nome.position = Vector3((caixa.size.x * 0.5 + 0.03) * lado + caixa.get_center().x, caixa.position.y + caixa.size.y * (0.42 if carro else 0.55), caixa.get_center().z)
		nome.rotation.y = PI * 0.5 * lado
		no.add_child(nome)


func _giroflex(no: Node3D, aceso: bool) -> void:
	var g := no.get_node_or_null("Giroflex")
	if g == null:
		return
	var fase := fmod(_piscar, 0.5) < 0.25
	var k := 0
	for f in g.get_children():
		if f is OmniLight3D:
			f.light_energy = (3.0 if (k == 0) == fase else 0.0) if aceso else 0.0
			k += 1
		elif f is MeshInstance3D:
			(f.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if aceso and ((f.position.x < 0.0) == fase) else 0.2


# ---------- estrelas ----------

## A polícia viu: sobe pra pelo menos `n` estrelas.
func subir(n: int, motivo: String) -> void:
	n = clampi(n, 1, 5)
	if n <= estrelas or (_tregua > 0.0 and n < 3):
		return
	if estrelas == 0:
		vida = 100.0
		_prox_reforco = 3.0
	estrelas = n
	_sem_ver = 0.0
	_avisar(motivo)


func _avisar(texto: String) -> void:
	_aviso.text = texto
	_tempo_aviso = 4.0


## Onde o jogador está (a pé ou na moto).
func jogador() -> Vector3:
	return a_pe.global_position if a_pe.ativo else moto.global_position


func _vel_jogador() -> float:
	return 0.0 if a_pe.ativo else absf(moto.velocidade)


## Alguma polícia (trânsito, perseguição ou blitz) a menos de `raio` m de `onde`, vendo (sem casa no meio)?
func ve(onde: Vector3, raio: float) -> bool:
	var q := Vector2(onde.x, onde.z)
	for p: Vector3 in _olhos():
		var a := Vector2(p.x, p.z)
		if a.distance_to(q) < raio and not transito._casa_no_meio(a, q):
			return true
	return false


func _olhos() -> Array[Vector3]:
	var r: Array[Vector3] = []
	for v in transito.viaturas():
		r.append(v.no.global_position)
	for c in _perseguidores:
		r.append(c.no.global_position)
	for o in _policiais:
		if not o.morto:
			r.append(o.no.global_position)
	return r


## O jogador atirou (scripts/a_pe.gd).
func tiro(onde: Vector3) -> void:
	if ve(onde, VE.tiro):
		_atirou = true
		subir(3, "A polícia viu o tiro!")


## Algum PM na linha do tiro (como scripts/pedestres.gd alvo_do_tiro).
func alvo_do_tiro(o: Vector3, d: Vector3, alcance: float) -> Dictionary:
	var melhor := {}
	var t_melhor := alcance
	for p in _policiais:
		if p.morto:
			continue
		for parte: Vector2 in [Vector2(1.05, 0.33), Vector2(1.58, 0.17)]:
			var c: Vector3 = p.no.global_position + Vector3.UP * parte.x
			var t := (c - o).dot(d)
			if t > 0.0 and t < t_melhor and (o + d * t).distance_to(c) < parte.y:
				melhor = p
				t_melhor = t
	return melhor


func acertar_policial(p: Dictionary) -> void:
	_atirou = true
	p.vida -= 50.0
	if p.vida <= 0.0 and not p.morto:
		p.morto = true
		p.tempo = 0.0
		p.no.atual = ""
		p.no.tocar("cair", 0.05, 1.0)
		Dinheiro.soltar(self, p.no.global_position)
	subir(estrelas + 1, "Atirou na polícia!")


# ---------- a cada quadro ----------

func _process(delta: float) -> void:
	if mapa == null:
		return
	delta = minf(delta, 0.1)
	_piscar += delta
	_tempo_aviso -= delta
	_aviso.visible = _tempo_aviso > 0.0
	_conferir -= delta
	if _conferir <= 0.0:
		_conferir = 0.2
		_testemunhas()
	_blitz_tick(delta)
	_tregua -= delta
	_marcar_rastro()
	_devagar = _devagar + delta if _vel_jogador() < 4.0 else 0.0
	moto.queda_extra = 2.0 if estrelas > 0 and _perseguidores.any(func(c: Dictionary) -> bool:
		return not c.voltando and c.no.global_position.distance_to(moto.global_position) < 35.0) else 0.0
	for c in _perseguidores.duplicate():
		_mover(c, delta)
	for o in _policiais.duplicate():
		_policial(o, delta)
	if estrelas > 0:
		_reforcos(delta)
		_fuga(delta)
	_hud_estrelas.text = "★".repeat(estrelas) + "☆".repeat(5 - estrelas) if estrelas > 0 else ""
	_hud_estrelas.add_theme_color_override("font_color", E.ALERTA if fmod(_piscar, 0.6) < 0.3 else Color(0.4, 0.55, 1.0))
	if estrelas > 0 and _sem_ver > 1.0:
		_hud_estrelas.text += "\nDespistando... %d s" % ceili(_tempo_pra_despistar() - _sem_ver)
	_hud_vida.visible = estrelas > 0 and _atirou
	_hud_vida.value = vida


## O que a polícia em volta vê o jogador fazer.
func _testemunhas() -> void:
	var p := jogador()
	var v := _vel_jogador()
	if not a_pe.ativo and Input.is_action_pressed("cortar_giro") and ve(p, VE.giro):
		subir(1, "Cortando giro perto da polícia!")
	if not a_pe.ativo and absf(moto.grau) > 0.25 and v > 2.0 and ve(p, VE.rapido):
		subir(1, "Dando grau na frente da polícia!")
	if v > 50.0 and ve(p, VE.rapido): # 180 km/h
		subir(2, "Passou da polícia a %d km/h!" % roundi(v * 3.6))
	if carga_suspeita:
		for via in transito.viaturas():
			var no: Node3D = via.no
			if _desconfiou.has(no) or no.global_position.distance_to(p) > 30.0:
				continue
			_desconfiou[no] = true
			if _rng.randf() < 0.35 and not transito._casa_no_meio(Vector2(no.global_position.x, no.global_position.z), Vector2(p.x, p.z)):
				subir(2, "A polícia desconfiou da encomenda!")
	if estrelas > 0 and _perseguidores.size() < _maximo(): # a viatura do trânsito que vê entra na perseguição
		for via in transito.viaturas():
			var q: Vector3 = via.no.global_position
			if q.distance_to(p) < VE.seguindo and not transito._casa_no_meio(Vector2(q.x, q.z), Vector2(p.x, p.z)):
				var r: Array = transito.pegar_policia(via)
				if not r.is_empty():
					_perseguir(r[0], r[1], via.vel, via.giro)
				break


func _maximo() -> int:
	return estrelas


# ---------- perseguição ----------

## Entra na perseguição a partir de onde está. kmh_moto: final da moto da PM (0 = carro).
func _perseguir(no: Node3D, kmh_moto: float, vel: float, giro: float) -> void:
	var som := AudioStreamPlayer3D.new()
	som.stream = _sirene
	som.unit_size = 14.0
	som.max_distance = 280.0
	som.volume_db = -2.0
	no.add_child(som)
	som.play(_rng.randf() * 1.5) # cada sirene num ponto, senão soam como uma só
	var eh_moto := kmh_moto > 0.0
	var cond := Condutor.new(no, mapa, transito, eh_moto, Vector2(no.position.x, no.position.z), giro, vel)
	cond.lateral = 15.0
	cond.lado = [1.2, -1.2, 0.0, 1.8, -1.8][_perseguidores.size() % 5]
	_perseguidores.append({no = no, cond = cond, carro = not eh_moto, kmh = kmh_moto, rota = 0.0, policiais = [],
		voltando = false, abandonado = false, bateu_jogador = 0.0})


const KMH_VIATURA := 190.0 # final do carro


## Final (m/s): com 1-2 estrelas bem abaixo da moto do jogador (moto rápida some fácil), com 4-5 um pouco acima
## (quem ficou longe corre mais), mas nunca passa da final de verdade do veículo da PM.
func _vmax(c: Dictionary) -> float:
	var teto: float = (KMH_VIATURA if c.carro else c.kmh) / 3.6
	var longe: bool = c.cond.p.distance_to(Vector2(jogador().x, jogador().z)) > 80.0
	var forca := 1.25 if (longe and estrelas >= 3) or impossivel_fugir else 1.0
	var fator: float = [0.7, 0.7, 0.8, 0.95, 1.01, 1.04][clampi(estrelas, 0, 5)]
	return minf(teto, maxf(moto.vel_max * fator, 25.0) * forca)


## Aceleração parecida com a da moto do jogador.
func _acel() -> float:
	var zero_cem: float = moto._esc().get("zero_cem", 9.0)
	return clampf(27.8 / zero_cem * (1.3 if impossivel_fugir else 1.1), 4.5, 12.0)


func _livre(a: Vector2, b: Vector2) -> bool:
	var n := int(a.distance_to(b) / 2.0)
	for k in range(1, n):
		var q := a.lerp(b, float(k) / n)
		if mapa.fixo(q.x, q.y):
			return false
	return true


## Por onde a viatura vai: reto se enxerga o jogador, senão pelo rastro dele, senão pelas ruas.
func _rota(c: Dictionary, alvo: Vector2) -> void:
	var cond: RefCounted = c.cond
	var eu: Vector2 = cond.p
	var d := eu.distance_to(alvo)
	c.rota = 0.3 if d < 60.0 else 0.8
	if d < 60.0 and _livre(eu, alvo):
		cond.seguir(PackedVector2Array([alvo]))
		return
	for i in range(_rastro.size() - 1, -1, -1): # o ponto mais novo do rastro por onde dá pra entrar
		if _rastro[i].distance_to(eu) < 14.0 and _livre(eu, _rastro[i]):
			var pts := _rastro.slice(i)
			pts.append(alvo)
			cond.seguir(pts)
			return
	var g: AStar2D = mapa._grafo
	var ruas := g.get_point_path(g.get_closest_point(eu), g.get_closest_point(alvo))
	if ruas.size() >= 2: # o jogador já passou do penúltimo ponto: não vai até o último e volta
		var ab := ruas[-1] - ruas[-2]
		var t := (alvo - ruas[-2]).dot(ab) / maxf(ab.length_squared(), 0.01)
		if t < 1.0:
			ruas.remove_at(ruas.size() - 1)
	ruas.append(alvo)
	cond.seguir(ruas)


func _mover(c: Dictionary, dt: float) -> void:
	var cond: RefCounted = c.cond
	var alvo3 := jogador()
	var alvo := Vector2(alvo3.x, alvo3.z)
	var dist: float = cond.p.distance_to(alvo)
	_giroflex(c.no, not c.voltando)
	var cam := get_viewport().get_camera_3d()
	if dist > (140.0 if c.voltando or c.abandonado else 420.0) and not _viatura_vista(c, cam):
		_tirar(c) # longe demais e fora da vista: some (vem outra no lugar)
		return
	c.policiais = c.policiais.filter(func(o: Dictionary) -> bool: return _policiais.has(o))
	if not c.policiais.is_empty() and c.policiais.all(func(o: Dictionary) -> bool: return o.morto):
		c.abandonado = true # os PMs dela morreram: fica parada ali
	if c.abandonado or not c.policiais.is_empty():
		cond.dirigir(dt, 0.0, 0.0)
		return
	if c.voltando: # perdeu ou prendeu: vai embora devagar pela rua
		if cond.no_fim():
			var g: AStar2D = mapa._grafo
			var longe: Vector2 = cond.p + (cond.p - alvo).normalized().rotated(_rng.randf_range(-0.6, 0.6)) * 300.0
			cond.seguir(g.get_point_path(g.get_closest_point(cond.p), g.get_closest_point(longe)))
		cond.dirigir(dt, 11.0, 3.0)
		return
	c.rota -= dt
	if c.rota <= 0.0 or cond.bateu:
		var p3: Vector3 = c.no.position
		var some: bool = dist > 70.0 and not transito._visivel([p3], cam)
		if some or not transito.bateu_sem(p3.x, p3.z, cond): # só volta a bater quando não está dentro de nada
			cond.fantasma = some
		_rota(c, alvo)
	var fila := 0 # quem está mais perto encosta primeiro; os outros ficam atrás
	for x in _perseguidores:
		if x != c and not x.voltando and x.cond.p.distance_to(alvo) < dist:
			fila += 1
	var vj := _vel_jogador()
	var parado: bool = vj < 3.0 or moto.caido
	var folga: float = (7.0 if parado or estrelas < 3 or not c.carro or fila > 0 else 2.0) + fila * 4.0
	var quer: float
	if parado:
		quer = clampf((dist - folga) * 0.7, 0.0, 25.0)
	else: # chega aos poucos: no máximo uns 30 a 50 km/h a mais que o jogador
		quer = vj + clampf((dist - folga) * 0.35, -20.0, 25.0 if impossivel_fugir else 12.0 + estrelas * 2.0)
		if dist > 45.0:
			quer = maxf(quer, 28.0)
	cond.dirigir(dt, clampf(quer, 0.0, _vmax(c)), _acel())
	if cond.preso > 7.0: # encalhou: longe da vista, some e vem outra
		if not _viatura_vista(c, cam):
			_tirar(c)
			return
		cond.preso = 4.5
	_bater_no_jogador(c, dt)
	# os PMs descem: jogador caído, a pé, ou devagar faz tempo
	if dist < 24.0 and absf(cond.vel) < 2.0 and cond.caido <= 0.0 and (moto.caido or a_pe.ativo or _devagar > 2.5) \
			and _policiais.size() < MAX_POLICIAIS:
		for k in (2 if c.carro else 1):
			var lado: Vector3 = Vector3(c.no.global_basis.x) * (cond.meia.x + 0.7) * (-1.0 if k == 0 else 1.0)
			var o := _novo_policial(c.no.global_position + lado, true)
			o.viatura = c
			c.policiais.append(o)
		_piloto_da_moto(c, false)


func _piloto_da_moto(c: Dictionary, sim: bool) -> void:
	if c.carro or not is_instance_valid(c.no):
		return
	for f in c.no.get_children():
		if f.has_meta("piloto"):
			f.visible = sim


## A viatura encostou no jogador: forte derruba (no carro, dá o tranco), fraco só segura a viatura.
func _bater_no_jogador(c: Dictionary, dt: float) -> void:
	c.bateu_jogador -= dt
	var cond: RefCounted = c.cond
	if a_pe.ativo:
		return
	var fr3 := -moto.global_basis.z
	var eu: Vector3 = moto.global_position
	for k: float in [-0.9, 0.0, 0.9]:
		var q := eu + fr3 * k * (2.0 if moto.carro else 1.0)
		if not cond.dentro(q.x, q.z, 0.8 if moto.carro else 0.35):
			continue
		var rel: Vector2 = cond.frente() * cond.vel - Vector2(fr3.x, fr3.z) * moto.velocidade
		if c.bateu_jogador <= 0.0:
			c.bateu_jogador = 1.5
			var de_lado := signf(Vector2(fr3.x, fr3.z).cross(cond.p - Vector2(eu.x, eu.z)))
			moto.atropelar(rel.length(), de_lado if de_lado != 0.0 else 1.0)
			if rel.length() > 9.0: # a moto da PM também vai pro chão
				cond.cair(Vector3(cond.frente().x, 0, cond.frente().y))
		cond.vel = minf(cond.vel, maxf(moto.velocidade, 0.0) * 0.9)
		return


## Frente, traseira e meio da viatura: com um ponto só ela sumia com o capô ainda na tela.
func _viatura_vista(c: Dictionary, cam: Camera3D) -> bool:
	return transito._visivel_veiculo({no = c.no, meia = c.cond.meia}, cam)


func _tirar(c: Dictionary) -> void:
	for o: Dictionary in c.policiais:
		if not o.morto:
			_tirar_policial(o)
	_perseguidores.erase(c)
	c.cond.sair()
	c.no.queue_free()


## Reforço: um de cada vez, a cada tantos segundos, de longe (110 a 190 m), por trás do jogador e fora da vista.
func _reforcos(dt: float) -> void:
	_prox_reforco -= dt
	var ativos := _perseguidores.filter(func(c: Dictionary) -> bool: return not c.voltando and not c.abandonado).size()
	if _prox_reforco > 0.0 or ativos >= _maximo():
		return
	_prox_reforco = 0.5
	var p := jogador()
	var eu := Vector2(p.x, p.z)
	var cam := get_viewport().get_camera_3d()
	var tras := Vector2(cam.global_basis.z.x, cam.global_basis.z.z).normalized() # atrás da câmera (a pé ela gira solta)
	var g: AStar2D = mapa._grafo
	var de_frente: bool = estrelas >= 3 and _vel_jogador() > 12.0 and _rng.randf() < 0.5 # corta o caminho
	var rumo_de := -tras if de_frente else tras
	var q := g.get_point_position(g.get_closest_point(eu + rumo_de.rotated(_rng.randf_range(-1.2, 1.2)) * _rng.randf_range(110.0, 190.0)))
	var q3 := Vector3(q.x, mapa.altura(q.x, q.y) + 1.0, q.y)
	# na tela a qualquer distância (numa reta ela aparece bem além do alcance do trânsito) e sem casa na frente: nasce não
	if q.distance_to(eu) < 80.0 or (cam.is_position_in_frustum(q3) and not transito._casa_no_meio(Vector2(cam.global_position.x, cam.global_position.z), q)):
		return
	if transito.bateu(q.x, q.y):
		return
	var rota := g.get_point_path(g.get_closest_point(q), g.get_closest_point(eu))
	if rota.size() < 2:
		return
	var rumo := rota[1] - rota[0]
	var carro := _rng.randf() < (0.65 if estrelas >= 3 else 0.5)
	var r: Array = transito.criar_policia(carro)
	var no: Node3D = r[0]
	no.position = Vector3(q.x, 0, q.y)
	_perseguir(no, r[1], minf(12.0, _vel_jogador() * 0.6), atan2(-rumo.x, -rumo.y))
	_prox_reforco = 7.0 - estrelas


## Por onde o jogador passou (a viatura vai atrás pelo mesmo caminho, sem cortar por dentro das casas).
func _marcar_rastro() -> void:
	var p := jogador()
	var q := Vector2(p.x, p.z)
	if not _rastro.is_empty() and q.distance_to(_rastro[-1]) > 60.0:
		_rastro.clear() # voltou pra pista longe dali
	if _rastro.is_empty() or q.distance_to(_rastro[-1]) > 6.0:
		_rastro.append(q)
		if _rastro.size() > 90:
			_rastro.remove_at(0)


## Longe da vista da polícia por um tempo: escapou.
func _fuga(dt: float) -> void:
	var eu := jogador()
	var colada: bool = _perseguidores.any(func(c: Dictionary) -> bool:
		return not c.voltando and not c.abandonado and c.no.global_position.distance_to(eu) < 90.0)
	var poucas := estrelas <= 2
	colada = colada if not poucas else _perseguidores.any(func(c: Dictionary) -> bool:
		return not c.voltando and not c.abandonado and c.no.global_position.distance_to(eu) < 45.0)
	if colada or ve(eu, 80.0 if poucas else 160.0) or impossivel_fugir: # perto demais não despista, nem atrás de uma casa
		_sem_ver = 0.0
	else:
		_sem_ver += dt
	if _sem_ver > _tempo_pra_despistar():
		estrelas = 0
		_soltar()
		_avisar("Você despistou a polícia")
		fugiu.emit()


## Segundos fora da vista pra despistar: 10 com 1 estrela, 18 com 2, e daí sobe até 80 com 5.
func _tempo_pra_despistar() -> float:
	return [0.0, 10.0, 18.0, 40.0, 60.0, 80.0][clampi(estrelas, 0, 5)]


func prender(motivo: String) -> void:
	if estrelas == 0:
		return
	carteira.multar(MULTA, motivo)
	estrelas = 0
	vida = 100.0
	_tregua = 10.0 # dá tempo de sair dali sem ser procurado de novo
	_soltar()
	preso.emit()


func _soltar() -> void:
	impossivel_fugir = false
	_atirou = false
	_devagar = 0.0
	moto.queda_extra = 0.0
	for c in _perseguidores:
		c.voltando = true
		c.cond.caminho = PackedVector2Array()
		for s: AudioStreamPlayer3D in c.no.find_children("*", "AudioStreamPlayer3D", false, false):
			s.stop()
	for o in _policiais:
		o.hostil = false


# ---------- PMs a pé ----------

func _novo_policial(onde: Vector3, hostil: bool) -> Dictionary:
	var gente := Pessoa.new()
	add_child(gente)
	gente.montar("remy")
	for mi: MeshInstance3D in gente.find_children("*", "MeshInstance3D", true, false): # farda: tudo puxado pro cinza-azulado
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat:
				var nova: StandardMaterial3D = mat.duplicate()
				nova.albedo_color = Color(0.42, 0.47, 0.62)
				mi.set_surface_override_material(i, nova)
	gente.global_position = Vector3(onde.x, mapa.altura(onde.x, onde.z), onde.z)
	var o := {no = gente, vida = 100.0, morto = false, tempo = 0.0, espera = _rng.randf_range(0.8, 1.6), hostil = hostil,
		viatura = {}, armado = false, volta = 0.0}
	_policiais.append(o)
	return o


## O jogador está vendo esse PM? (sumir ou aparecer na frente dele parece teleporte)
func _vendo(gente: Node3D) -> bool:
	return transito._visivel([gente.global_position, gente.global_position + Vector3.UP * 0.8], get_viewport().get_camera_3d())


func _tirar_policial(o: Dictionary) -> void:
	if not _policiais.has(o):
		return
	_policiais.erase(o)
	if is_instance_valid(o.no):
		o.no.queue_free()


## Anda até `ate` a `v` m/s (parede ou carro na frente: escorrega pelo lado).
func _correr(o: Dictionary, ate: Vector3, v: float, dt: float) -> void:
	var gente: Node3D = o.no
	var rel := ate - gente.global_position
	rel.y = 0.0
	if rel.length() < 0.05:
		return
	gente.rotation.y = lerp_angle(gente.rotation.y, atan2(-rel.x, -rel.z), minf(1.0, 10.0 * dt))
	var passo := rel.normalized() * minf(v * dt, rel.length())
	for giro: float in [0.0, 0.8, -0.8, 1.5, -1.5]:
		var q := gente.global_position + passo.rotated(Vector3.UP, giro)
		if not mapa.fixo(q.x, q.z):
			gente.global_position = Vector3(q.x, mapa.altura(q.x, q.z), q.z)
			break
	if o.armado:
		gente.tocar("arma_andar", 0.2, v / 2.2)
	else:
		gente.tocar("correr" if v > 2.5 else "andar", 0.2, v / (4.6 if v > 2.5 else 1.4))


## PM no chão: corre até o jogador e, encostando, prende. Só atira se o jogador atirou primeiro. O jogador fugiu: volta
## pra viatura e a perseguição continua.
func _policial(o: Dictionary, dt: float) -> void:
	var gente: Node3D = o.no
	if not is_instance_valid(gente):
		_policiais.erase(o)
		return
	if o.morto:
		o.tempo += dt
		if o.tempo > 25.0 and not _vendo(gente):
			_tirar_policial(o)
		return
	var alvo := jogador()
	var rel := alvo - gente.global_position
	rel.y = 0.0
	var dist := rel.length()
	var c: Dictionary = o.viatura
	var tem_viatura: bool = not c.is_empty() and is_instance_valid(c.no)
	var foge: bool = not a_pe.ativo and not moto.caido and _vel_jogador() > 5.0 and dist > 9.0
	if o.hostil and estrelas > 0 and not foge:
		o.volta = 0.0
		if o.armado != _atirou:
			o.armado = _atirou
			gente.segurar(o.armado)
		var perto := 1.5 if a_pe.ativo else 2.0
		if dist < perto and _vel_jogador() < 5.0:
			prender("O policial te alcançou")
			return
		if o.armado and a_pe.ativo and dist < 9.0: # trocando tiro: não corre pra cima
			gente.rotation.y = atan2(-rel.x, -rel.z)
			gente.tocar("arma_parado")
		else:
			_correr(o, alvo, 4.4 if not o.armado else 3.0, dt)
		_mirar_e_atirar(o, alvo, dist, dt)
		return
	if tem_viatura: # volta pra viatura
		o.volta += dt
		var porta: Vector3 = c.no.global_position
		# entrou (chegou na porta) ou demorou e o jogador não está olhando: sai de cena
		if Vector2(porta.x - gente.global_position.x, porta.z - gente.global_position.z).length() < 1.9 or (o.volta > 7.0 and not _vendo(gente)):
			_tirar_policial(o)
			_piloto_da_moto(c, true)
		else:
			_correr(o, porta, 4.4, dt)
		return
	if estrelas > 0 and dist < 60.0 and not foge: # o da blitz
		o.hostil = true
	elif dist > 150.0 and (_blitz.is_empty() or not gente in _blitz.nos) and not _vendo(gente):
		_tirar_policial(o)
	else:
		gente.tocar("parado")


func _mirar_e_atirar(o: Dictionary, alvo: Vector3, dist: float, dt: float) -> void:
	o.espera -= dt
	if not o.armado or o.espera > 0.0 or dist > 40.0:
		return
	var gente: Node3D = o.no
	if transito._casa_no_meio(Vector2(gente.global_position.x, gente.global_position.z), Vector2(alvo.x, alvo.z)):
		return
	o.espera = _rng.randf_range(1.1, 2.0)
	_disparo(gente)
	var chance := clampf(0.45 - dist * 0.008, 0.1, 0.45) * (0.5 if _vel_jogador() > 5.0 else 1.0)
	if _rng.randf() < chance:
		vida -= 12.0 if a_pe.ativo else 6.0
		if vida <= 0.0:
			prender("Baleado e preso pela polícia")


func _disparo(gente: Node3D) -> void:
	var s := AudioStreamPlayer3D.new()
	s.stream = _tiro
	s.unit_size = 10.0
	s.volume_db = 2.0
	gente.add_child(s)
	s.position = Vector3.UP * 1.4
	s.play()
	s.finished.connect(s.queue_free)
	var luz := OmniLight3D.new()
	luz.light_color = Color(1.0, 0.8, 0.45)
	luz.omni_range = 5.0
	luz.light_energy = 5.0
	gente.add_child(luz)
	luz.global_position = gente.boca_da_arma()
	get_tree().create_timer(0.06).timeout.connect(luz.queue_free)


# ---------- blitz ----------

func _blitz_tick(dt: float) -> void:
	_prox_blitz -= dt
	if _blitz.is_empty():
		if _prox_blitz <= 0.0 and estrelas == 0:
			_prox_blitz = 30.0 # tenta de novo daqui a pouco, se não deu
			if _montar_blitz():
				_prox_blitz = _rng.randf_range(240.0, 480.0)
		return
	var p := jogador()
	var q: Vector2 = _blitz.pos
	var d := Vector2(p.x, p.z).distance_to(q)
	_blitz.tempo += dt
	for c: Node3D in _blitz.carros:
		_giroflex(c, true)
	if d > 700.0 or _blitz.tempo > 300.0:
		_desmontar_blitz()
		return
	if _blitz.resolvida:
		return
	if d < 90.0: # a ordem de parar: aviso na tela e os PMs virados pro jogador
		if not _blitz.get("mandou", false):
			_blitz.mandou = true
			_avisar("BLITZ! Encoste e pare")
		_tempo_aviso = maxf(_tempo_aviso, 0.5)
		for n in _blitz.nos:
			if is_instance_valid(n) and n is Pessoa:
				var rel: Vector3 = p - n.global_position
				n.rotation.y = atan2(-rel.x, -rel.z)
	if d < 25.0 and _vel_jogador() < 1.5 and not a_pe.ativo:
		_blitz.parado += dt
		if _blitz.parado > 3.0:
			_blitz.resolvida = true
			if carga_suspeita and _rng.randf() < 0.5:
				subir(2, "Acharam a encomenda na blitz!")
			else:
				_avisar("Blitz: documentos ok, pode seguir")
	elif d < 12.0 and _vel_jogador() > 7.0:
		_blitz.resolvida = true
		subir(3, "Furou a blitz!")
		for c in _blitz.parados:
			c.sair()
		_blitz.parados = []
		for c: Node3D in _blitz.carros: # as viaturas da blitz saem atrás
			c.reparent(transito)
			_perseguir(c, 0.0, 0.0, c.rotation.y)
		_blitz.carros = []


## Blitz uns 450 a 700 m na frente do jogador, numa estrada longe do centro e fora da vista.
func _montar_blitz() -> bool:
	var p := jogador()
	var eu := Vector2(p.x, p.z)
	for c: Vector2 in CENTROS:
		if eu.distance_to(c) < LONGE_DO_CENTRO:
			return false
	var g: AStar2D = mapa._grafo
	var fr := Vector2(-sin(moto.rotation.y), -cos(moto.rotation.y))
	var cam := get_viewport().get_camera_3d()
	for tentativa in 30:
		var alvo := eu + fr.rotated(_rng.randf_range(-0.4, 0.4)) * _rng.randf_range(450.0, 700.0)
		var id := g.get_closest_point(alvo)
		var q := g.get_point_position(id)
		if CENTROS.any(func(c: Vector2) -> bool: return q.distance_to(c) < LONGE_DO_CENTRO):
			continue
		var caminho := g.get_point_path(g.get_closest_point(eu), id)
		if caminho.size() < 3:
			continue
		var q3 := Vector3(q.x, mapa.altura(q.x, q.y), q.y)
		if transito._visivel([q3], cam):
			continue
		var dir := (caminho[-1] - caminho[-2]).normalized()
		var lado := Vector2(-dir.y, dir.x)
		_blitz = {pos = q, carros = [], parados = [], nos = [], tempo = 0.0, parado = 0.0, resolvida = false}
		for k in 2: # viaturas paradas no acostamento, uma atrás da outra
			var r: Array = transito.criar_policia(true)
			var no: Node3D = r[0]
			no.reparent(self)
			var em := q + lado * 5.5 + dir * (k * 7.0 - 3.0)
			no.position = Vector3(em.x, mapa.altura(em.x, em.y), em.y)
			_blitz.carros.append(no)
			_blitz.parados.append(Condutor.new(no, mapa, transito, false, em, atan2(dir.x, dir.y)))
		for k in 4: # cones fechando a faixa da direita
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.03
			cm.bottom_radius = 0.17
			cm.height = 0.6
			cone.mesh = cm
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(1.0, 0.42, 0.05)
			cone.material_override = mat
			var em := q + lado * (1.2 + k * 0.9) - dir * (10.0 + k * 3.0)
			cone.position = Vector3(em.x, mapa.altura(em.x, em.y) + 0.3, em.y)
			add_child(cone)
			_blitz.nos.append(cone)
		for k in 2:
			var em := q + lado * (3.5 + k) - dir * 2.0
			var o := _novo_policial(Vector3(em.x, 0, em.y), false)
			o.no.rotation.y = atan2(dir.x, dir.y)
			_blitz.nos.append(o.no)
		# placa 150 m antes, voltando pelo caminho
		var falta := 150.0
		var onde := q
		for i in range(caminho.size() - 1, 0, -1):
			var seg := caminho[i] - caminho[i - 1]
			if seg.length() >= falta:
				onde = caminho[i] - seg.normalized() * falta
				break
			falta -= seg.length()
			onde = caminho[i - 1]
		var placa := _placa("FISCALIZAÇÃO\nPOLICIAL\n150 m")
		var lado_placa := onde + lado * 6.0
		placa.position = Vector3(lado_placa.x, mapa.altura(lado_placa.x, lado_placa.y), lado_placa.y)
		placa.rotation.y = atan2(dir.x, dir.y)
		add_child(placa)
		_blitz.nos.append(placa)
		return true
	return false


func _placa(texto: String) -> Node3D:
	var no := Node3D.new()
	var poste := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.05
	pm.bottom_radius = 0.05
	pm.height = 2.2
	poste.mesh = pm
	poste.position.y = 1.1
	no.add_child(poste)
	var chapa := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(1.8, 1.1, 0.05)
	chapa.mesh = b
	var amarelo := StandardMaterial3D.new()
	amarelo.albedo_color = Color(1.0, 0.82, 0.1)
	chapa.material_override = amarelo
	chapa.position.y = 2.5
	no.add_child(chapa)
	var l := Label3D.new()
	l.text = texto
	l.font_size = 64
	l.pixel_size = 0.0045
	l.modulate = Color.BLACK
	l.outline_size = 0
	l.position = Vector3(0, 2.5, 0.03)
	no.add_child(l)
	return no


func _desmontar_blitz() -> void:
	for c in _blitz.parados:
		c.sair()
	for c: Node3D in _blitz.carros:
		c.queue_free()
	for o in _policiais.duplicate():
		if o.no in _blitz.nos:
			_policiais.erase(o)
	for n in _blitz.nos:
		if is_instance_valid(n):
			n.queue_free()
	_blitz = {}


# ---------- sons sintetizados ----------

## Sirene: o "uuuóóó" subindo e descendo (650 a 1300 Hz), em loop.
func _gerar_sirene() -> AudioStreamWAV:
	var taxa := 22050
	var dur := 1.6
	var n := int(dur * taxa)
	var dados := PackedByteArray()
	dados.resize(n * 2)
	var fase := 0.0
	for i in n:
		var t := float(i) / taxa
		var f := 975.0 - 325.0 * cos(TAU * t / dur)
		fase += TAU * f / taxa
		var v := 0.55 * sin(fase) + 0.25 * sin(fase * 2.0) + 0.1 * sin(fase * 3.0)
		dados.encode_s16(i * 2, int(clampf(v * 0.7, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = taxa
	w.data = dados
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w


func _gerar_tiro() -> AudioStreamWAV:
	var taxa := 22050
	var n := int(0.3 * taxa)
	var dados := PackedByteArray()
	dados.resize(n * 2)
	var f := 0.0
	for i in n:
		var t := float(i) / taxa
		f = lerpf(_rng.randf_range(-1.0, 1.0), f, 0.2)
		var v := f * exp(-18.0 * t) * (1.0 + 2.0 * exp(-300.0 * t))
		dados.encode_s16(i * 2, int(clampf(v * 0.6, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = taxa
	w.data = dados
	return w
