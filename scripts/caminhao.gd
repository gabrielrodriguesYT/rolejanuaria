extends Node3D
## O caminhão (MOTOS.caminhao em scripts/moto.gd, modelos de tools/caminhao.py): o semirreboque com baú que fica
## esperando no lugar da carga (scripts/trabalhos.gd, app Carreta), engata na quinta roda e vem articulado atrás;
## e o tombo: curva forte demais (aceleração de lado acima do limite por um instante) deita o caminhão, que se
## levanta sozinho depois de uns segundos. É bem difícil: só carregado (o baú alto), perto da final e virando sem
## parar por 8 a 12 s seguidos. Carregado anda menos (176 km/h; vazio, 189).

signal tombou

const VAZIO := 189.0 # km/h
const CARREGADO := 176.0
const LADO := 2.5 # m/s² de lado: qualquer curva de verdade na final já passa disso
const DEITADO := 3.5 # s caído até levantar
const PINO := Vector3(0.0, 1.18, 1.55) # onde o pino-rei do reboque encaixa no cavalo (quinta roda, pouco antes do eixo)

var mapa: Node3D
var moto: Node3D
var reboque: Node3D
var engatado := false
var _dados: Dictionary
var _rumo := 0.0 # rumo do reboque (rotation.y)
var _yaw_antes := 0.0
var _excesso := 0.0 # s seguidos virando na final
var _prazo := 10.0 # s até tombar (sorteado de 8 a 12 a cada vez que começa)
var _deitado := 0.0
var _sons := {} # nome -> AudioStreamPlayer (sons/caminhao_*.ogg, turbo, freio_ar: tools/sons_caminhao.py)
var _carga_antes := 0.0
var _v_antes := 0.0
var _marcha_antes := 0
var _cabine: Node3D # volante, painel e colunas, montados no caminhão (o modelo não tem cabine por dentro)


func montar(m: Node3D, a_moto: Node3D) -> void:
	mapa = m
	moto = a_moto
	_dados = JSON.parse_string(FileAccess.get_file_as_string("res://modelos/carros/reboque.json"))


## Cabine por dentro, na 1ª pessoa: a carcaça de fora some só pra câmera do motorista (camada 2) e no lugar entram
## painel, colunas, teto e o volante (a malha do da Hilux, 30% maior e mais deitado, como em caminhão).
func _montar_cabine() -> void:
	_cabine = Node3D.new()
	moto.visual.add_child(_cabine)
	moto._pecas_modelo.append(_cabine) # sai junto quando trocar de veículo
	for mi: MeshInstance3D in moto.visual.find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() == moto.visual.get_node_or_null("Corpo") or mi.name == "Corpo":
			mi.layers = 2
	moto._cam_fp.cull_mask &= ~2
	var escuro := StandardMaterial3D.new()
	escuro.albedo_color = Color(0.13, 0.13, 0.14)
	escuro.roughness = 0.8
	var claro := StandardMaterial3D.new()
	claro.albedo_color = Color(0.45, 0.45, 0.47)
	# [tamanho, meio, material]: painel, colunas do para-brisa, teto, portas, colunas do meio, parede de trás, chão
	for p: Array in [[Vector3(2.4, 0.4, 0.7), Vector3(0, 1.88, -3.25), escuro], [Vector3(0.14, 1.45, 0.16), Vector3(-1.18, 2.78, -3.45), claro],
			[Vector3(0.14, 1.45, 0.16), Vector3(1.18, 2.78, -3.45), claro], [Vector3(2.5, 0.25, 0.2), Vector3(0, 3.4, -3.45), claro],
			[Vector3(2.5, 0.08, 2.0), Vector3(0, 3.55, -2.45), claro], [Vector3(0.08, 0.95, 1.9), Vector3(-1.22, 1.85, -2.4), claro],
			[Vector3(0.08, 0.95, 1.9), Vector3(1.22, 1.85, -2.4), claro], [Vector3(0.14, 2.1, 0.16), Vector3(-1.2, 2.5, -1.45), claro],
			[Vector3(0.14, 2.1, 0.16), Vector3(1.2, 2.5, -1.45), claro], [Vector3(2.4, 2.2, 0.08), Vector3(0, 2.45, -1.4), claro],
			[Vector3(2.4, 0.05, 2.0), Vector3(0, 1.4, -2.4), escuro]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = p[0]
		mi.mesh = b
		mi.material_override = p[2]
		mi.position = p[1]
		_cabine.add_child(mi)
	var coluna := Node3D.new() # a inclinação e o tamanho; o volante dentro gira (moto.gd põe a base dele todo quadro)
	coluna.position = Vector3(-0.55, 2.2, -2.88)
	coluna.rotation.x = -0.42
	coluna.scale = Vector3.ONE * 1.3
	_cabine.add_child(coluna)
	var hilux: Node3D = load("res://modelos/carros/hilux.glb").instantiate()
	var volante: Node3D = hilux.get_node("Volante")
	hilux.remove_child(volante)
	hilux.free()
	volante.position = Vector3.ZERO
	coluna.add_child(volante)
	var dh: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://modelos/carros/hilux.json"))
	moto._volante = volante
	moto._eixo_volante = Vector3(dh.eixo_volante[0], dh.eixo_volante[1], dh.eixo_volante[2]).normalized()
	var tampa := MeshInstance3D.new() # cobre o logo da Toyota no miolo do volante
	var cil := CylinderMesh.new()
	cil.top_radius = 0.085
	cil.bottom_radius = 0.085
	cil.height = 0.012
	tampa.mesh = cil
	tampa.material_override = escuro
	tampa.basis = Basis(Quaternion(Vector3.UP, moto._eixo_volante))
	tampa.position = moto._eixo_volante * 0.045
	volante.add_child(tampa)


func _novo_reboque() -> void:
	soltar()
	reboque = load("res://modelos/carros/reboque.glb").instantiate()
	add_child(reboque)
	var bau := MeshInstance3D.new() # baú fechado em cima da prancha (a carga vai dentro)
	var caixa := BoxMesh.new()
	caixa.size = Vector3(2.5, 2.7, float(_dados.comprimento) - 0.4)
	bau.mesh = caixa
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.92, 0.9)
	mat.roughness = 0.6
	bau.material_override = mat
	bau.position = Vector3(0.0, float(_dados.deck) + 1.37, float(_dados.comprimento) * 0.5 - 1.2 + 0.05)
	reboque.add_child(bau)
	var faixa := MeshInstance3D.new() # faixa refletiva embaixo do baú, como nos de verdade
	var f := BoxMesh.new()
	f.size = Vector3(2.52, 0.12, caixa.size.z)
	faixa.mesh = f
	var mf := StandardMaterial3D.new()
	mf.albedo_color = Color(0.85, 0.15, 0.1)
	faixa.material_override = mf
	faixa.position = bau.position + Vector3(0.0, -1.2, 0.0)
	reboque.add_child(faixa)


## Reboque parado esperando a carga, com o pino em `onde` e virado pra `rumo`.
func estacionar(onde: Vector2, rumo: float) -> void:
	_novo_reboque()
	engatado = false
	_rumo = rumo
	_pousar(Vector3(onde.x, mapa.altura(onde.x, onde.y) + float(_dados.altura_pino), onde.y))


func engatar() -> void:
	if reboque == null:
		_novo_reboque()
	engatado = true
	_rumo = moto.global_rotation.y


func soltar() -> void:
	if reboque:
		reboque.queue_free()
	reboque = null
	engatado = false


## Põe o reboque com o pino em `pino`, no rumo atual, inclinado pra as rodas de trás ficarem no chão.
func _pousar(pino: Vector3) -> void:
	var b := Basis(Vector3.UP, _rumo)
	var eixo: float = (_dados.eixos[0] + _dados.eixos[1]) * 0.5
	var atras := pino + b * Vector3(0.0, 0.0, eixo)
	var chao: float = mapa.altura(atras.x, atras.z) + float(_dados.altura_pino)
	reboque.global_transform = Transform3D(b * Basis(Vector3.RIGHT, atan2(pino.y - chao, eixo)), pino)


func _process(delta: float) -> void:
	if moto.moto_nome != "caminhao":
		if engatado:
			soltar()
		for s: AudioStreamPlayer in _sons.values():
			s.stop()
		return
	_motor()
	moto.vel_max = (CARREGADO if engatado else VAZIO) / 3.6
	if not is_instance_valid(_cabine):
		_montar_cabine()
	_cabine.visible = moto._cam_fp.current # por fora a cabine montada não aparece (ela não bate com a carcaça)
	if _deitado > 0.0:
		_deitado -= delta
		if _deitado <= 0.0:
			_levantar()
		return
	var v: float = moto.velocidade
	if engatado and reboque:
		var pino: Vector3 = moto.visual.global_transform * PINO
		var eixo: float = (_dados.eixos[0] + _dados.eixos[1]) * 0.5
		# o reboque vira em direção ao caminho do pino (modelo de bicicleta do semirreboque)
		var dif := clampf(wrapf(moto.global_rotation.y - _rumo, -PI, PI), -1.4, 1.4)
		_rumo = wrapf(moto.global_rotation.y - dif + v / eixo * sin(dif) * delta, -PI, PI)
		_pousar(pino)
	# tombo: aceleração de lado = velocidade x quanto ele está virando
	var giro := wrapf(moto.global_rotation.y - _yaw_antes, -PI, PI) / maxf(delta, 0.001)
	_yaw_antes = moto.global_rotation.y
	if engatado and absf(v) > moto.vel_max * 0.92 and absf(v * giro) > LADO:
		if _excesso == 0.0:
			_prazo = randf_range(8.0, 12.0)
		_excesso += delta
		if _excesso > _prazo:
			_tombar(signf(v * giro))
	else:
		_excesso = 0.0 # soltou a direção ou tirou o pé: zera


## Ronco gravado (um loop só, o tom sobe com o giro), a troca de marcha (giro caindo + ar do câmbio), o apito só dando ré, o alívio do
## turbo ao tirar o pé e o "psssh" do freio a ar quando para.
func _motor() -> void:
	var carga: float = moto._carga
	var r := maxf(moto.rpm, 600.0 + 500.0 * carga) # arrancando, a embreagem patina: o motor sobe antes das rodas
	_tocar("caminhao_ronco", 0.75 + 0.25 * carga, lerpf(0.8, 1.35, (r - 600.0) / 1700.0))
	var v: float = moto.velocidade
	_tocar("turbo", 0.3 if v < -0.5 else 0.0, 1.0)
	if moto.marcha > _marcha_antes and _marcha_antes > 0:
		var s := _player("caminhao_marcha")
		s.volume_db = 0.0
		s.play()
		_psss(0.55, 1.5) # o câmbio pneumático solta ar a cada troca
	if _carga_antes > 0.7 and carga < 0.3 and absf(v) > 8.0:
		_psss(0.3, 1.7) # válvula de alívio do turbo
	if _v_antes > 2.0 and absf(v) < 0.3:
		_psss(0.9, 1.0) # freio a ar
	_carga_antes = carga
	_v_antes = absf(v)
	_marcha_antes = moto.marcha


func _player(nome: String) -> AudioStreamPlayer:
	if not _sons.has(nome):
		var s := AudioStreamPlayer.new()
		s.stream = load("res://sons/%s.ogg" % nome)
		s.stream.loop = nome not in ["freio_ar", "caminhao_marcha"]
		add_child(s)
		_sons[nome] = s
	return _sons[nome]


func _tocar(nome: String, volume: float, tom: float) -> void:
	var s := _player(nome)
	s.volume_db = linear_to_db(maxf(volume, 0.0001))
	s.pitch_scale = clampf(tom, 0.3, 3.0)
	if not s.playing:
		s.play()


func _psss(volume: float, tom: float) -> void:
	var s := _player("freio_ar")
	s.volume_db = linear_to_db(volume)
	s.pitch_scale = tom
	s.play()


func _tombar(lado: float) -> void:
	_excesso = 0.0
	_deitado = DEITADO
	moto.velocidade = 0.0
	moto.set_physics_process(false)
	var t := create_tween().set_parallel()
	var deitado: Transform3D = moto.global_transform.rotated_local(Vector3.FORWARD, lado * PI * 0.48)
	deitado.origin += Vector3.UP * 1.2
	t.tween_property(moto, "global_transform", deitado, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	if engatado and reboque:
		var r: Transform3D = reboque.global_transform.rotated_local(Vector3.FORWARD, lado * PI * 0.48)
		t.tween_property(reboque, "global_transform", r, 0.9).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tombou.emit()


func _levantar() -> void:
	var p: Vector3 = moto.global_position
	moto.global_transform = Transform3D(Basis(Vector3.UP, moto.global_rotation.y), Vector3(p.x, mapa.altura(p.x, p.z) + 0.3, p.z))
	moto.velocidade = 0.0
	moto.set_physics_process(true)
	_rumo = moto.global_rotation.y
	_yaw_antes = _rumo
