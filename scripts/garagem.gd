extends Node3D
## Garagem: escolhe a moto no carrossel de baixo (◀ ▶, arrastar o dedo pro lado ou a roda do mouse) e o escape dela
## (direita; as esportivas já vêm com o delas, sem troca).
## Do menu é só o catálogo (ver motos e preços); comprar e vender só entrando na loja no jogo (Honda/Star Motos, Januária).
## Só anda na moto que comprou (a CG 160 vem de fábrica): Comprar desconta do saldo (scripts/carteira.gd);
## Vender devolve 70% do preço. Os escapes são grátis. A moto fica girando com o motor ligado, e segurar "Cortar giro" deixa ouvir o ronco no
## limite. A escolha fica em user://garagem.cfg (lida por scripts/moto.gd): moto/modelo e moto/escape_<moto>.

const Moto := preload("res://scripts/moto.gd")
const MENU := "res://cenas/main_menu.tscn"
const E := preload("res://scripts/estilo.gd")
const ARRASTO := 90.0 # px arrastando pro lado pra trocar de moto
const Carteira := preload("res://scripts/carteira.gd")
const REVENDA := 0.7
const JOGO := "res://cenas/jogo.scn"
const ONDE_COMPRAR := "Compre na loja: Honda Jamesmoto ou Star Motos, em Januária (no mapa)"
## true = entrou pela porta da loja no jogo (compra e venda; volta pro jogo); false = catálogo do menu: só olha
static var loja := false
signal fechou # loja aberta por cima do jogo (scripts/jogo.gd): saiu dela

var moto: Node3D
var camera: Camera3D


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = E.FUNDO
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var ambiente := WorldEnvironment.new()
	ambiente.environment = env
	add_child(ambiente)

	var luz := DirectionalLight3D.new()
	luz.rotation_degrees = Vector3(-50, 30, 0)
	luz.light_energy = 1.3
	luz.shadow_enabled = true
	add_child(luz)
	var lampada := OmniLight3D.new() # luz de oficina por cima
	lampada.position = Vector3(-1.0, 2.6, 1.2)
	lampada.omni_range = 6.0
	lampada.light_energy = 1.5
	add_child(lampada)

	var chao := MeshInstance3D.new()
	var plano := PlaneMesh.new()
	plano.size = Vector2(30, 30)
	chao.mesh = plano
	var cimento := StandardMaterial3D.new()
	cimento.albedo_color = Color(0.16, 0.16, 0.17)
	cimento.roughness = 0.85
	chao.material_override = cimento
	add_child(chao)

	moto = $Moto # vem na cena (cenas/garagem.tscn): carrega junto, na tela de carregamento
	moto.get_node("Visual/Piloto").visible = false # só a moto na garagem
	for mao in moto.maos:
		mao.visible = false

	camera = Camera3D.new()
	add_child(camera)
	_enquadrar()
	camera.h_offset = 0.35 # a moto fica à esquerda do painel de escapes
	camera.v_offset = -0.12 # e acima do carrossel
	camera.make_current()

	_montar_tela()


## O carro (5 m) precisa da câmera mais longe que a moto.
func _enquadrar() -> void:
	var longe := 2.4 if moto.carro else 1.0
	camera.position = Vector3(1.9, 1.15, 2.0) * longe
	camera.look_at(Vector3(0, 0.55 * (1.3 if moto.carro else 1.0), 0))


func _process(delta: float) -> void:
	if _editor:
		moto.piloto.posar(0.0, 0.0) # sentado com as mãos nas manoplas: dá pra ver o encaixe enquanto acerta
	else:
		moto.rotation.y += 0.35 * delta


var _editor: CanvasLayer
var _tela: CanvasLayer # listas de motos e escapes (somem enquanto ajusta)


## AJUSTAR MÃOS: a moto para, o piloto sobe e a câmera vai pro guidão; o editor (scripts/ajuste_editor.gd) move
## mãos, vista e painel e salva em user://ajuste.cfg.
func _ajustar() -> void:
	if _editor:
		_editor.queue_free()
		_editor = null
		moto.get_node("Visual/Piloto").visible = false
		for mao in moto.maos:
			mao.visible = false
		camera.make_current()
		_tela.visible = true
		return
	_tela.visible = false
	moto.rotation.y = 0.0
	moto.get_node("Visual/Piloto").visible = not moto.carro
	for mao in moto.maos:
		mao.visible = not moto.carro
	_editor = preload("res://scripts/ajuste_editor.gd").new()
	add_child(_editor)
	_editor.montar(moto, _ajustar)
	_editor.camera_perto = Camera3D.new()
	add_child(_editor.camera_perto)
	var guidao: Vector3 = (moto.maos[0].global_position + moto.maos[1].global_position) * 0.5
	_editor.camera_perto.position = guidao + Vector3(0.75, 0.45, 0.35)
	_editor.camera_perto.look_at(guidao)
	_editor.camera_perto.fov = 45.0
	_editor.camera_perto.make_current()


var _escapes: VBoxContainer
var _nomes: Array = [] # motos do carrossel, da mais barata pra mais cara
var _ficha: Label
var _saldo: Label
var _compra: Button
var _arrastado := 0.0 # px arrastados pro lado desde que o dedo encostou
var _cfg := ConfigFile.new()


func _montar_tela() -> void:
	_cfg.load(Moto.GARAGEM)
	var tela := CanvasLayer.new()
	_tela = tela
	add_child(tela)
	var titulo := Label.new()
	titulo.text = "Loja de motos" if loja else "Catálogo"
	titulo.theme_type_variation = "Titulo"
	titulo.position = Vector2(32, 20)
	titulo.add_theme_font_size_override("font_size", 56)
	tela.add_child(titulo)

	# carrossel de motos, embaixo: uma por vez
	_nomes = Moto.MOTOS.keys()
	_nomes.sort_custom(func(a: String, b: String) -> bool: return Moto.MOTOS[a].preco < Moto.MOTOS[b].preco) # da mais barata pra mais cara
	var carrossel := HBoxContainer.new()
	carrossel.anchor_top = 1.0
	carrossel.anchor_bottom = 1.0
	carrossel.offset_left = 24
	carrossel.offset_right = 640
	carrossel.offset_top = -170
	carrossel.offset_bottom = -20
	carrossel.add_theme_constant_override("separation", 12)
	tela.add_child(carrossel)
	var antes := _botao("◀", 40)
	antes.custom_minimum_size = Vector2(96, 0)
	antes.pressed.connect(_passar.bind(-1))
	carrossel.add_child(antes)
	var ficha := PanelContainer.new()
	ficha.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	carrossel.add_child(ficha)
	_ficha = Label.new()
	_ficha.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ficha.add_theme_font_size_override("font_size", 18)
	_ficha.autowrap_mode = TextServer.AUTOWRAP_WORD
	_ficha.custom_minimum_size = Vector2(300, 0)
	ficha.add_child(_ficha)
	var depois := _botao("▶", 40)
	depois.custom_minimum_size = Vector2(96, 0)
	depois.pressed.connect(_passar.bind(1))
	carrossel.add_child(depois)

	# escapes da moto escolhida, à direita
	var lado := VBoxContainer.new()
	lado.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	lado.offset_left = -470
	lado.offset_right = -20
	lado.offset_top = 16
	lado.offset_bottom = -16
	lado.add_theme_constant_override("separation", 8)
	tela.add_child(lado)
	var sub := Label.new()
	sub.text = "Escape"
	sub.theme_type_variation = "Titulo"
	sub.add_theme_font_size_override("font_size", 28)
	lado.add_child(sub)
	_escapes = VBoxContainer.new()
	_escapes.add_theme_constant_override("separation", 8)
	lado.add_child(_escapes)
	_listar_escapes()

	var espaco := Control.new()
	espaco.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lado.add_child(espaco)
	_saldo = Label.new()
	_saldo.add_theme_font_size_override("font_size", 22)
	lado.add_child(_saldo)
	_compra = _botao("Comprar", 24)
	_compra.custom_minimum_size = Vector2(0, 64)
	_compra.autowrap_mode = TextServer.AUTOWRAP_WORD # o "onde comprar" é comprido
	_compra.pressed.connect(_comprar_ou_vender)
	lado.add_child(_compra)
	var ajustar := _botao("AJUSTAR MÃOS / VISTA / PAINEL", 22)
	ajustar.pressed.connect(_ajustar)
	ajustar.visible = Moto.EDITOR_AJUSTE
	lado.add_child(ajustar)
	var corte := _botao("SEGURA PRA CORTAR GIRO", 24)
	corte.button_down.connect(Input.action_press.bind("cortar_giro"))
	corte.button_up.connect(Input.action_release.bind("cortar_giro"))
	lado.add_child(corte)
	var voltar := _botao("Voltar", 24)
	voltar.pressed.connect(_sair)
	lado.add_child(voltar)
	_mostrar_ficha()


func _atualizar_compra() -> void:
	var nome: String = moto.moto_nome
	var saldo := Carteira.ler()
	_saldo.text = "Saldo: " + Carteira.reais(saldo)
	var preco: int = Moto.MOTOS[nome].preco
	if nome == "cg160" or Moto.GRATIS:
		_compra.text = "Sua moto" if nome == "cg160" else "Grátis por enquanto"
		_compra.disabled = true
	elif not loja: # catálogo: só mostra; compra só na loja do jogo
		_compra.text = "Está na sua garagem" if Moto.tem(nome) else ONDE_COMPRAR
		_compra.disabled = true
	elif Moto.tem(nome):
		_compra.text = "Vender por " + _reais(int(preco * REVENDA))
		_compra.disabled = false
	else:
		_compra.text = "Comprar por " + _reais(preco) if saldo >= preco else "Faltam " + Carteira.reais(preco - saldo)
		_compra.disabled = saldo < preco


func _comprar_ou_vender() -> void:
	var nome: String = moto.moto_nome
	var preco: int = Moto.MOTOS[nome].preco
	var saldo := Carteira.ler()
	if Moto.tem(nome):
		Carteira.gravar(saldo + preco * REVENDA)
		_cfg.set_value("dono", nome, false)
		if _cfg.get_value("moto", "modelo", "cg160") == nome:
			_cfg.set_value("moto", "modelo", "cg160")
	elif saldo >= preco:
		Carteira.gravar(saldo - preco)
		_cfg.set_value("dono", nome, true) # vai pra garagem de casa: lá sobe nela pra usar
	_cfg.save(Moto.GARAGEM)
	_atualizar_compra()


## ◀ ▶: a moto de antes/depois no carrossel (dá a volta).
func _passar(passo: int) -> void:
	var i := wrapi(_nomes.find(moto.moto_nome) + passo, 0, _nomes.size())
	_escolher_moto(_nomes[i])


func _mostrar_ficha() -> void:
	var nome: String = moto.moto_nome
	var m: Dictionary = Moto.MOTOS[nome]
	var tipo := "carro" if m.get("carro", false) else ("com superman" if m.cc <= 400 else "sem superman")
	_atualizar_compra()
	_ficha.text = "%s\n%s  ·  %d cc  ·  %d cv  ·  %s\n%d de %d  ·  arraste pro lado pra trocar" % [m.nome, _reais(m.preco), m.cc, Moto.cv(nome, moto.escape), tipo,
		_nomes.find(nome) + 1, _nomes.size()]


func _listar_escapes() -> void:
	for filho in _escapes.get_children():
		filho.queue_free()
	var m: Dictionary = Moto.MOTOS[moto.moto_nome]
	if m.get("fixo", false):
		var e: Dictionary = m.escapes[0]
		var aviso := Label.new()
		aviso.text = "%s   ·   %d cv\n%s.\nJá vem com ele de fábrica: não dá pra trocar o ronco." % [e.nome, Moto.cv(moto.moto_nome), e.info]
		aviso.add_theme_font_size_override("font_size", 21)
		aviso.autowrap_mode = TextServer.AUTOWRAP_WORD
		_escapes.add_child(aviso)
		return
	var grupo := ButtonGroup.new()
	for i in m.escapes.size():
		var e: Dictionary = m.escapes[i]
		var b := _botao("%d. %s   ·   %d cv\n%s   ·   GRÁTIS" % [i + 1, e.nome, Moto.cv(moto.moto_nome, i), e.info], 21)
		b.toggle_mode = true
		b.button_group = grupo
		b.button_pressed = i == moto.escape
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_escolher.bind(i))
		_escapes.add_child(b)


## 16222 -> "R$ 16.222" (só mostra: ainda não tem dinheiro pra comprar).
static func _reais(valor: int) -> String:
	var t := str(valor)
	var r := ""
	while t.length() > 3:
		r = "." + t.right(3) + r
		t = t.left(t.length() - 3)
	return "R$ " + t + r


func _botao(texto: String, tamanho: int) -> Button:
	var b := Button.new() # flâmula do tema (identidade/tema.tres): escolhida = vermelha afundada
	b.text = texto
	if "\n" in texto:
		b.theme_type_variation = "Escolha" # ficha da moto/escape: letra de texto, mais fácil de ler
	b.add_theme_font_size_override("font_size", tamanho)
	return b


func _escolher_moto(nome: String) -> void:
	if _editor: # trocou de moto: sai do ajuste (as manoplas mudam de lugar)
		_ajustar()
	moto.trocar_moto(nome)
	moto.trocar_escape(_cfg.get_value("moto", "escape_" + nome, 0))
	moto.get_node("Visual/Piloto").visible = false
	for mao in moto.maos:
		mao.visible = false
	_enquadrar()
	_listar_escapes()
	_mostrar_ficha()


func _escolher(i: int) -> void:
	moto.trocar_escape(i)
	_cfg.set_value("moto", "escape_" + moto.moto_nome, i)
	_cfg.set_value("moto", "escape", i) # versões antigas liam só esta
	_cfg.save(Moto.GARAGEM)


func _exit_tree() -> void:
	Input.action_release("cortar_giro") # não deixa o giro preso se sair segurando


func _unhandled_input(event: InputEvent) -> void:
	# arrastar o dedo (ou o mouse) pro lado troca de moto; a roda do mouse também
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		_arrastado = 0.0
	elif event is InputEventScreenDrag or (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_arrastado += event.relative.x
		if absf(_arrastado) > ARRASTO:
			_passar(-1 if _arrastado > 0.0 else 1)
			_arrastado = 0.0
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_passar(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
	if event.is_action_pressed("ui_cancel"):
		_sair()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: # voltar do Android
		_sair()


func _sair() -> void:
	if loja and get_viewport() != get_tree().root: # aberta por cima do jogo: só fecha (o jogo nem parou)
		loja = false
		fechou.emit()
		return
	get_node("/root/Carregamento").ir(JOGO if loja else MENU)
	loja = false
