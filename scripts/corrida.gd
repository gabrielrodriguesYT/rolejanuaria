extends Node
## Corrida no Autódromo do Sertão. Um círculo aceso no grid, logo antes da linha de largada:
## - sozinho: parado nele, "Contra o relógio": volta livre, cronômetro da volta (começa ao cruzar a linha), última e
##   melhor volta (a melhor fica em user://autodromo.cfg, por moto/carro);
## - no multijogador: quem para nele aperta "Participar" (até 10); o primeiro que entrou organiza e larga quando tiver
##   pelo menos 2 e escolhe quantas voltas (1 a 25); todos vão pro grid, contagem 3-2-1, ganha quem completar primeiro.
## Nas duas: mais de 2 s fora do traçado (pista + zebras vermelhas) volta pra pista parado, virado no sentido da corrida.
## O servidor (scripts/rede.gd) guarda a fila de quem vai correr; cada um conta as próprias voltas e avisa os outros.

const E := preload("res://scripts/estilo.gd")

const VOLTAS_MIN := 1
const VOLTAS_MAX := 25
const FORA_MAX := 2.0 # s fora do traçado até voltar pra pista
const ZEBRA := 1.2 # largura da zebra pra fora da pista (scripts/mapa.gd desenha a meia + 0,6, com 1,2)
const RAIO := 7.0 # círculo de largada
const CONTAGEM := 3.0
static var ARQUIVO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "autodromo.cfg"
const AUTODROMO := 5 # Via.AUTODROMO em scripts/mapa.gd
const Marcos := preload("res://scripts/marcos.gd")

enum Modo {LIVRE, CONTAGEM, CORRENDO, FIM}

var mapa: Node3D
var moto: Node3D
var outros: Dictionary # id -> moto do outro jogador (scripts/jogo.gd)
var modo := Modo.LIVRE

var _pts := PackedVector2Array() # traçado em ordem, no sentido da corrida; _pts[0] é a linha de largada
var _acum := PackedFloat32Array() # distância percorrida até cada ponto
var _total := 0.0
var _meia := 6.5
var _zona := Vector3.ZERO

var _solo := true
var _relogio := 0.0 # desde a largada (o "GO")
var _volta_ini := -1.0 # quando a volta atual começou (-1: ainda não cruzou a linha)
var _voltas := 0
var _melhor := INF
var _ultima := INF
var _fora := 0.0
var _passou_meio := false
var _s_antes := 0.0
var _contagem := 0.0
var _participantes: Array = [] # ids na ordem em que entraram (o servidor manda)
var _no_grid: Array = [] # ids correndo
var _chegada: Array = [] # [id, tempo]
var _avanco := {} # id -> quanto andou na corrida (voltas x comprimento + onde está), mandado por cada um
var _envio := 0.0
var _participando := false
var _voltas_alvo := 3 # o dono da corrida escolhe

var _tela: CanvasLayer
var _painel: PanelContainer
var _titulo: Label
var _info: Label
var _botao: Button
var _botao2: Button
var _escolha: HBoxContainer # − voltas +, só pro dono
var _rotulo_voltas: Label
var _cronometro: Label
var _aviso: Label


func montar(m: Node3D, mt: Node3D, o: Dictionary) -> void:
	mapa = m
	moto = mt
	outros = o
	_tracado()
	_marcador()
	_interface()
	var rede := get_node("/root/Rede")
	rede.numeros_mudaram.connect(_alguem_saiu)


## Encadeia os trechos do autódromo (um circuito fechado) a partir do que chega na linha de largada.
func _tracado() -> void:
	if not mapa.marcos.has("autodromo"): # Bonito de Minas não tem autódromo
		return
	var largada: Vector2 = Marcos.linha_autodromo(mapa)[0] # pórtico na frente da arquibancada
	var trechos := []
	for k in mapa.vias.size() / mapa.CV:
		var o: int = k * mapa.CV
		if int(mapa.vias[o + 7]) == AUTODROMO:
			trechos.append([Vector2(mapa.vias[o], mapa.vias[o + 1]), Vector2(mapa.vias[o + 3], mapa.vias[o + 4])])
			_meia = mapa.vias[o + 6]
	if trechos.is_empty():
		return
	var atual := 0 # o trecho cujo fim fica mais perto da largada: o circuito começa ali
	for i in trechos.size():
		if (trechos[i][1] as Vector2).distance_to(largada) < (trechos[atual][1] as Vector2).distance_to(largada):
			atual = i
	var ponta: Vector2 = trechos[atual][1]
	var usado := {atual: true}
	_pts.append(ponta)
	while usado.size() < trechos.size():
		var achou := -1
		for i in trechos.size():
			if not usado.has(i) and (trechos[i][0] as Vector2).distance_to(ponta) < 0.5:
				achou = i
				break
		if achou < 0:
			break
		usado[achou] = true
		ponta = trechos[achou][1]
		_pts.append(ponta)
	_pts.append(_pts[0]) # fecha a volta
	_acum.resize(_pts.size())
	_acum[0] = 0.0
	for i in range(1, _pts.size()):
		_acum[i] = _acum[i - 1] + _pts[i].distance_to(_pts[i - 1])
	_total = _acum[_pts.size() - 1]


## Onde o ponto está no traçado: [distância percorrida desde a largada, distância de lado até o eixo, índice do trecho].
func _projetar(p: Vector2) -> Array:
	var melhor := [0.0, INF, 0]
	for i in _pts.size() - 1:
		var a := _pts[i]
		var ab := _pts[i + 1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d := (a + ab * t).distance_to(p)
		if d < melhor[1]:
			melhor = [_acum[i] + ab.length() * t, d, i]
	return melhor


## Ponto e rumo do traçado a `s` metros da largada (negativo: antes da linha), `lado` metros pra direita.
func _no_tracado(s: float, lado := 0.0) -> Transform3D:
	s = fposmod(s, _total)
	var i := 0
	while i < _pts.size() - 2 and _acum[i + 1] < s:
		i += 1
	var dir := (_pts[i + 1] - _pts[i]).normalized()
	var p := _pts[i] + dir * (s - _acum[i]) + Vector2(-dir.y, dir.x) * lado
	var rumo := atan2(-dir.x, -dir.y)
	return Transform3D(Basis(Vector3.UP, rumo), Vector3(p.x, mapa.altura(p.x, p.y), p.y))


func _grid(i: int) -> Transform3D:
	return _no_tracado(-8.0 - 7.0 * (i / 2), 3.0 if i % 2 == 0 else -3.0)


func _marcador() -> void:
	if _pts.is_empty():
		return
	_zona = _no_tracado(-14.0).origin
	var anel := MeshInstance3D.new()
	var toro := TorusMesh.new()
	toro.inner_radius = RAIO - 0.35
	toro.outer_radius = RAIO
	toro.rings = 48
	anel.mesh = toro
	anel.scale = Vector3(1.0, 0.15, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.8, 0.1)
	anel.material_override = mat
	anel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anel.position = _zona + Vector3.UP * 0.08
	add_child(anel)
	var placa := Label3D.new()
	placa.text = "CORRIDA"
	placa.font_size = 160
	placa.pixel_size = 0.012
	placa.outline_size = 24
	placa.modulate = E.TEXTO
	placa.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	placa.position = _zona + Vector3.UP * 3.2
	add_child(placa)


func _interface() -> void:
	_tela = CanvasLayer.new()
	_tela.layer = 5
	add_child(_tela)
	# no canto de cima à direita, embaixo dos botões de menu e câmera: nada de botão na frente da vista do piloto
	_painel = PanelContainer.new()
	_painel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_painel.offset_top = 112
	_painel.offset_right = -16
	_painel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_painel.custom_minimum_size = Vector2(230, 0)
	_tela.add_child(_painel)
	var coluna := VBoxContainer.new()
	coluna.add_theme_constant_override("separation", 6)
	_painel.add_child(coluna)
	_titulo = _rotulo(18, E.TEXTO)
	_titulo.theme_type_variation = "Titulo"
	coluna.add_child(_titulo)
	_info = _rotulo(13, Color("#fff6dc"))
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_info.custom_minimum_size.x = 210
	coluna.add_child(_info)
	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 6)
	coluna.add_child(linha)
	_botao = _criar_botao(linha)
	_botao.pressed.connect(_apertou)
	_botao2 = _criar_botao(linha)
	_botao2.pressed.connect(_apertou2)
	_escolha = HBoxContainer.new()
	_escolha.alignment = BoxContainer.ALIGNMENT_CENTER
	_escolha.add_theme_constant_override("separation", 6)
	coluna.add_child(_escolha)
	var menos := _criar_botao(_escolha)
	menos.text = "−"
	menos.custom_minimum_size = Vector2(46, 38)
	menos.pressed.connect(_mudar_voltas.bind(-1))
	_rotulo_voltas = _rotulo(17, Color("#fff6dc"))
	_rotulo_voltas.custom_minimum_size = Vector2(90, 0)
	_escolha.add_child(_rotulo_voltas)
	var mais := _criar_botao(_escolha)
	mais.text = "+"
	mais.custom_minimum_size = Vector2(46, 38)
	mais.pressed.connect(_mudar_voltas.bind(1))
	_painel.visible = false
	_cronometro = _rotulo(18, E.TEXTO) # embaixo do GPS, à esquerda (no meio de cima batia no dinheiro)
	_cronometro.theme_type_variation = "Titulo"
	_cronometro.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_cronometro.position = Vector2(24, 372)
	_tela.add_child(_cronometro)
	_aviso = _rotulo(110, E.TEXTO)
	_aviso.theme_type_variation = "Titulo"
	_aviso.set_anchors_preset(Control.PRESET_CENTER)
	_aviso.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_aviso.grow_vertical = Control.GROW_DIRECTION_BOTH
	_aviso.add_theme_constant_override("outline_size", 16)
	_tela.add_child(_aviso)


func _rotulo(tamanho: int, cor: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", tamanho)
	l.add_theme_color_override("font_color", cor)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _criar_botao(pai: Control) -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 16)
	b.custom_minimum_size = Vector2(100, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	pai.add_child(b)
	return b


static func _tempo(t: float) -> String:
	if t == INF:
		return "—"
	return "%d:%04.1f" % [int(t / 60.0), fmod(t, 60.0)]


func _meu_id() -> int:
	return multiplayer.get_unique_id()


func _quem_manda() -> int:
	return get_node("/root/Rede").quem_manda()


func _rede_ativa() -> bool:
	return get_node("/root/Rede").ativo


func _numero(id: int) -> int:
	return get_node("/root/Rede").numeros.get(id, 0)


# ---------- a cada quadro ----------

func _process(delta: float) -> void:
	if _pts.is_empty():
		return
	_solo = not _rede_ativa()
	var p := Vector2(moto.position.x, moto.position.z)
	match modo:
		Modo.LIVRE:
			var perto: bool = moto.position.distance_to(_zona) < RAIO and not moto.caido
			if not perto and _participando: # saiu do círculo antes da largada: deixa a fila
				_participando = false
				_pedir.rpc_id(_quem_manda(), false)
			_mostrar_largada(perto)
		Modo.CONTAGEM:
			_contagem -= delta
			_aviso.text = str(ceili(_contagem)) if _contagem > 0.0 else "VAI!"
			if _contagem <= 0.0:
				moto.travada = false
				modo = Modo.CORRENDO
				_relogio = 0.0
				_s_antes = _projetar(p)[0]
				get_tree().create_timer(0.8).timeout.connect(func() -> void: _aviso.text = "")
		Modo.CORRENDO:
			_relogio += delta
			_correndo(p, delta)
		Modo.FIM:
			_relogio += delta
			_mostrar_fim()


func _correndo(p: Vector2, delta: float) -> void:
	var proj := _projetar(p)
	var s: float = proj[0]
	if absf(s - _total * 0.5) < _total * 0.15:
		_passou_meio = true
	# cruzou a linha de largada pra frente (do fim da volta pro começo)
	if _s_antes > _total * 0.85 and s < _total * 0.15:
		if _volta_ini >= 0.0 and _passou_meio:
			_ultima = _relogio - _volta_ini
			_voltas += 1
			if _ultima < _melhor:
				_melhor = _ultima
				if _solo:
					_guardar_melhor()
		_volta_ini = _relogio
		_passou_meio = false
		if not _solo and _voltas >= _voltas_alvo:
			_chegou.rpc(_relogio)
			modo = Modo.FIM
	_s_antes = s
	if not _solo:
		_envio -= delta
		if _envio <= 0.0:
			_envio = 0.25
			_prog.rpc(_meu_avanco(s))
	# fora do traçado (pista + zebra) por mais de 2 s: volta pra pista, parado
	if proj[1] > _meia + ZEBRA + 0.3 and not moto.caido:
		_fora += delta
		_aviso.text = "VOLTE PRA PISTA  %.1f" % maxf(FORA_MAX - _fora, 0.0)
		if _fora > FORA_MAX:
			moto.por_em(_no_tracado(s))
			_fora = 0.0
			_aviso.text = ""
	elif _fora > 0.0:
		_fora = 0.0
		_aviso.text = ""
	if _solo:
		_cronometro.text = "Volta %s\nÚltima %s\nMelhor %s" % [
			_tempo(_relogio - _volta_ini) if _volta_ini >= 0.0 else "cruze a linha", _tempo(_ultima), _tempo(_melhor)]
		_mostrar_painel("", "", "ENCERRAR", "")
	else:
		_cronometro.text = "%dº de %d\nVolta %d/%d\n%s" % [_posicao(), _no_grid.size(), mini(_voltas + 1, _voltas_alvo), _voltas_alvo, _tempo(_relogio)]
		_painel.visible = false


## Posição na corrida: quem já chegou vai na frente; dos outros, quem andou mais.
func _posicao() -> int:
	var eu := _meu_avanco(_s_antes)
	var pos := 1
	for id: int in _no_grid:
		if id == _meu_id():
			continue
		var chegou := _chegada.any(func(c: Array) -> bool: return c[0] == id)
		if chegou or _avanco.get(id, -INF) > eu:
			pos += 1
	return pos


## Antes de cruzar a linha pela primeira vez (no grid), o avanço é negativo.
func _meu_avanco(s: float) -> float:
	if _volta_ini < 0.0:
		return s - _total if s > _total * 0.5 else s
	return _voltas * _total + s


# ---------- painéis ----------

func _mostrar_painel(titulo: String, info: String, b1: String, b2: String, escolher := false) -> void:
	_painel.visible = true
	_escolha.visible = escolher
	_rotulo_voltas.text = "%d volta%s" % [_voltas_alvo, "" if _voltas_alvo == 1 else "s"]
	_titulo.text = titulo
	_titulo.visible = titulo != ""
	_info.text = info
	_info.visible = info != ""
	_botao.text = b1
	_botao.visible = b1 != ""
	_botao2.text = b2
	_botao2.visible = b2 != ""


func _mostrar_largada(perto: bool) -> void:
	_cronometro.text = ""
	if not perto:
		_painel.visible = false
		return
	if _solo:
		_melhor = _ler_melhor()
		_mostrar_painel("Autódromo do Sertão", "Contra o relógio: faça a melhor volta.\nMelhor volta com essa: %s\nMais de 2 s fora da pista: volta parado." % _tempo(_melhor),
			"COMEÇAR", "")
		return
	var nomes := []
	for id: int in _participantes:
		nomes.append("%d%s" % [_numero(id), " (organiza)" if id == _participantes[0] else ""])
	var lista := "Na largada: %s" % (", ".join(nomes) if not nomes.is_empty() else "ninguém ainda")
	var regra := "%d volta%s (quem organiza escolhe) · até 10 pilotos · 2 s fora da pista: volta parado" % [_voltas_alvo, "" if _voltas_alvo == 1 else "s"]
	if not _participando:
		_mostrar_painel("Corrida no autódromo", "%s\n%s" % [lista, regra], "PARTICIPAR" if _participantes.size() < 10 else "", "")
	elif _participantes.is_empty() or _participantes[0] != _meu_id():
		var dono: int = _numero(_participantes[0]) if not _participantes.is_empty() else 0
		_mostrar_painel("Corrida no autódromo", "%s\nEsperando o jogador %d largar." % [lista, dono], "", "SAIR")
	else:
		var pode := _participantes.size() >= 2
		_mostrar_painel("Você organiza a corrida", "%s\n%s" % [lista, "Escolha as voltas e largue quando quiser." if pode else "Esperando mais um piloto chegar e aceitar."],
			"LARGAR (%d)" % _participantes.size() if pode else "", "SAIR", true)


func _mostrar_fim() -> void:
	var linhas := []
	for i in _chegada.size():
		linhas.append("%dº  jogador %d  ·  %s" % [i + 1, _numero(_chegada[i][0]), _tempo(_chegada[i][1])])
	var faltam := _no_grid.size() - _chegada.size()
	if faltam > 0:
		linhas.append("Faltam %d chegar..." % faltam)
	_cronometro.text = ""
	_mostrar_painel("Chegada", "\n".join(linhas), "FECHAR", "")


func _apertou() -> void:
	match modo:
		Modo.LIVRE:
			if _solo:
				_largar_aqui(0)
			elif not _participando:
				_participando = true
				_pedir.rpc_id(_quem_manda(), true)
			elif not _participantes.is_empty() and _participantes[0] == _meu_id():
				_pedir_largada.rpc_id(_quem_manda())
		Modo.CORRENDO: # ENCERRAR (contra o relógio)
			_encerrar()
		Modo.FIM:
			_encerrar()


func _apertou2() -> void: # SAIR da fila
	if modo == Modo.LIVRE and _participando:
		_participando = false
		_pedir.rpc_id(_quem_manda(), false)


func _mudar_voltas(passo: int) -> void:
	if _participantes.is_empty() or _participantes[0] != _meu_id():
		return
	_definir_voltas.rpc(clampi(_voltas_alvo + passo, VOLTAS_MIN, VOLTAS_MAX))


func _largar_aqui(vaga: int) -> void:
	moto.por_em(_grid(vaga))
	moto.travada = true
	modo = Modo.CONTAGEM
	_contagem = CONTAGEM
	_voltas = 0
	_volta_ini = -1.0
	_ultima = INF
	_passou_meio = false
	_fora = 0.0
	_painel.visible = false
	if _solo:
		_melhor = _ler_melhor()
	else:
		_melhor = INF


func _encerrar() -> void:
	modo = Modo.LIVRE
	moto.travada = false
	_participando = false
	_no_grid.clear()
	_cronometro.text = ""
	_aviso.text = ""
	_painel.visible = false


func _ler_melhor() -> float:
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO)
	return cfg.get_value("melhor", moto.moto_nome, INF)


func _guardar_melhor() -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO)
	cfg.set_value("melhor", moto.moto_nome, _melhor)
	cfg.save(ARQUIVO)


# ---------- rede ----------

## Cliente -> servidor: entrar/sair da fila da largada.
@rpc("any_peer", "call_local", "reliable")
func _pedir(entrar: bool) -> void:
	if _quem_manda() != _meu_id():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = _meu_id()
	if entrar and not id in _participantes and _participantes.size() < 10:
		_participantes.append(id)
	elif not entrar:
		_participantes.erase(id)
	_lista.rpc(_participantes)


## Servidor -> todos: a fila (o primeiro organiza).
@rpc("any_peer", "call_local", "reliable")
func _lista(ids: Array) -> void:
	if multiplayer.get_remote_sender_id() not in [0, _quem_manda()]:
		return # só vale de quem organiza
	_participantes = ids.duplicate()
	if _participando and not _meu_id() in _participantes:
		_participando = false


## Organizador -> servidor: larga.
@rpc("any_peer", "call_local", "reliable")
func _pedir_largada() -> void:
	if _quem_manda() != _meu_id():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = _meu_id()
	if _participantes.size() >= 2 and _participantes[0] == id:
		_largar.rpc(_participantes, _voltas_alvo)
		_participantes.clear()
		_lista.rpc(_participantes)


## Servidor -> todos: quem está na corrida vai pro grid, na ordem de entrada.
@rpc("any_peer", "call_local", "reliable")
func _largar(ids: Array, voltas: int) -> void:
	if multiplayer.get_remote_sender_id() not in [0, _quem_manda()]:
		return # só vale de quem organiza
	_voltas_alvo = clampi(voltas, VOLTAS_MIN, VOLTAS_MAX)
	_no_grid = ids.duplicate()
	_chegada.clear()
	_avanco.clear()
	_participando = false
	var vaga := _no_grid.find(_meu_id())
	if vaga >= 0:
		_largar_aqui(vaga)


## Dono da corrida -> todos: quantas voltas (só vale de quem organiza).
@rpc("any_peer", "call_local", "reliable")
func _definir_voltas(voltas: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	id = id if id != 0 else _meu_id()
	if not _participantes.is_empty() and _participantes[0] == id:
		_voltas_alvo = clampi(voltas, VOLTAS_MIN, VOLTAS_MAX)


@rpc("any_peer", "unreliable_ordered")
func _prog(avanco: float) -> void:
	_avanco[multiplayer.get_remote_sender_id()] = avanco


@rpc("any_peer", "call_local", "reliable")
func _chegou(tempo: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	id = id if id != 0 else _meu_id()
	if _chegada.any(func(c: Array) -> bool: return c[0] == id):
		return
	_chegada.append([id, tempo])


## Alguém saiu da partida: sai da fila e da corrida.
func _alguem_saiu() -> void:
	var rede := get_node("/root/Rede")
	for id: int in _participantes.duplicate():
		if not rede.numeros.has(id):
			_participantes.erase(id)
	for id: int in _no_grid.duplicate():
		if not rede.numeros.has(id):
			_no_grid.erase(id)
