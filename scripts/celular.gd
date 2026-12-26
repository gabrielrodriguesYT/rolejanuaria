extends Control
## O celular do jogador (botão no canto de cima ou a tecla P): tela inicial com a hora, o saldo e os apps; cada app abre
## dentro do celular, com voltar em cima. O jogo continua rodando por trás (dá pra olhar andando devagar).
## Os apps de trabalho (entregas, mototáxi, ...) se registram com registrar(): cada um monta a própria tela.

const E := preload("res://scripts/estilo.gd")
const Icones := preload("res://scripts/icones_mapa.gd")
const TECLA := KEY_P
const TAMANHO := Vector2(380, 0) # largura; a altura vai de cima a baixo da tela

var carteira: Node # scripts/carteira.gd (saldo)
var mapa_grande: Control # scripts/mapa_tela.gd
var aberto := false
var _apps := [] # [{id, nome, icone, montar: Callable(conteudo: VBoxContainer)}]
var _corpo: PanelContainer
var _hora: Label
var _saldo: Label
var _titulo: Label
var _voltar: Button
var _conteudo: VBoxContainer
var _app := "" # app aberto ("" = tela inicial)


static func registrar_tecla() -> void:
	if InputMap.has_action("celular"):
		return
	InputMap.add_action("celular")
	var e := InputEventKey.new()
	e.physical_keycode = TECLA
	InputMap.action_add_event("celular", e)


func _ready() -> void:
	registrar_tecla()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_corpo = PanelContainer.new()
	_corpo.anchor_left = 1.0
	_corpo.anchor_right = 1.0
	_corpo.anchor_top = 0.03 # a altura acompanha a tela (a HUD é 1184 x ~650 no celular deitado)
	_corpo.anchor_bottom = 0.97
	_corpo.offset_left = -TAMANHO.x - 40
	_corpo.offset_right = -40
	var casca := E.caixa(Color("#0a0b0c"), 34, E.BORDA, 2)
	casca.set_content_margin_all(14)
	casca.shadow_color = Color(0, 0, 0, 0.5)
	casca.shadow_size = 18
	_corpo.add_theme_stylebox_override("panel", casca)
	add_child(_corpo)
	var tela := VBoxContainer.new()
	tela.add_theme_constant_override("separation", 10)
	_corpo.add_child(tela)

	var barra := HBoxContainer.new() # hora e saldo, como a barra de status
	tela.add_child(barra)
	_hora = _rotulo(18, E.TEXTO)
	_hora.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	barra.add_child(_hora)
	_saldo = _rotulo(18, E.VERDE)
	barra.add_child(_saldo)

	var cabeca := HBoxContainer.new()
	cabeca.add_theme_constant_override("separation", 8)
	tela.add_child(cabeca)
	_voltar = Button.new()
	_voltar.text = "‹"
	_voltar.custom_minimum_size = Vector2(52, 48)
	_voltar.add_theme_font_size_override("font_size", 30)
	_voltar.pressed.connect(_inicio)
	cabeca.add_child(_voltar)
	_titulo = _rotulo(26, E.TEXTO)
	_titulo.add_theme_font_override("font", E.FONTE_FORTE)
	_titulo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cabeca.add_child(_titulo)
	var fechar := Button.new()
	fechar.text = "✕"
	fechar.custom_minimum_size = Vector2(52, 48)
	fechar.pressed.connect(alternar)
	cabeca.add_child(fechar)

	var rolar := ScrollContainer.new()
	rolar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rolar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tela.add_child(rolar)
	_conteudo = VBoxContainer.new()
	_conteudo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conteudo.add_theme_constant_override("separation", 10)
	rolar.add_child(_conteudo)

	registrar("mapa", "Mapa", Icones.ROTA, func(_c: VBoxContainer) -> void:
		alternar()
		mapa_grande.abrir())
	registrar("banco", "Banco", Icones.BANCO, _app_banco)
	for a: Array in [["entregas", "Entregas", Icones.GARFO, "Pegue pedidos nos restaurantes e açaís de Januária e leve até o cliente."],
			["mototaxi", "Mototáxi", Icones.MOTO, "Leve passageiros na garupa pela cidade."],
			["expressa", "Expressa", Icones.SACOLA, "Encomendas com prazo apertado: quanto mais forte a moto, mais paga."],
			["racha", "Racha", Icones.BANDEIRA, "Corridas de rua apostadas. As grandes só com moto forte."],
			["contatos", "Contatos", Icones.CHAVE, "Serviços por fora. Paga bem, mas a polícia não perdoa."]]:
		registrar(a[0], a[1], a[2], _em_breve.bind(a[3]))
	visible = false


## Põe um app na tela inicial; `montar` recebe a área do app (vazia) e preenche.
func registrar(id: String, nome: String, icone: int, montar: Callable) -> void:
	for a: Dictionary in _apps:
		if a.id == id:
			a.nome = nome
			a.icone = icone
			a.montar = montar
			return
	_apps.append({id = id, nome = nome, icone = icone, montar = montar})


func alternar() -> void:
	aberto = not aberto
	visible = aberto
	if aberto:
		_inicio()


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("celular"):
		alternar()
	if not aberto:
		return
	_hora.text = Time.get_time_string_from_system().left(5)
	if carteira:
		_saldo.text = carteira.reais(carteira.saldo)
		_saldo.add_theme_color_override("font_color", E.ALERTA if carteira.saldo < 0.0 else E.VERDE)


func _inicio() -> void:
	_app = ""
	_titulo.text = "Rolê"
	_voltar.visible = false
	_limpar()
	var grade := GridContainer.new()
	grade.columns = 3
	grade.add_theme_constant_override("h_separation", 12)
	grade.add_theme_constant_override("v_separation", 14)
	_conteudo.add_child(grade)
	for a: Dictionary in _apps:
		grade.add_child(_icone_app(a))


func abrir_app(id: String) -> void:
	for a: Dictionary in _apps:
		if a.id == id:
			if not aberto:
				alternar()
			_app = id
			_titulo.text = a.nome
			_voltar.visible = true
			_limpar()
			a.montar.call(_conteudo)
			return


func _limpar() -> void:
	for f in _conteudo.get_children():
		f.queue_free()


func _icone_app(a: Dictionary) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(104, 112)
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("pressed", E.caixa(Color(1, 1, 1, 0.08), 18))
	b.pressed.connect(abrir_app.bind(a.id))
	var desenho := Control.new()
	desenho.set_anchors_preset(Control.PRESET_FULL_RECT)
	desenho.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desenho.draw.connect(func() -> void:
		var c := Vector2(desenho.size.x * 0.5, 38)
		desenho.draw_style_box(E.caixa(E.PAINEL_2, 20, E.BORDA, 1), Rect2(c - Vector2(34, 34), Vector2(68, 68)))
		Icones.glifo(desenho, c, 40, a.icone, E.TEXTO)
		desenho.draw_string(E.FONTE, Vector2(0, 100), a.nome, HORIZONTAL_ALIGNMENT_CENTER, desenho.size.x, 16, E.TEXTO))
	b.add_child(desenho)
	return b


func _rotulo(tam: int, cor: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", tam)
	l.add_theme_color_override("font_color", cor)
	return l


## Texto de app (para os apps montarem as telas deles com a mesma cara).
func texto(c: VBoxContainer, t: String, tam := 19, cor := E.TEXTO) -> Label:
	var l := _rotulo(tam, cor)
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	c.add_child(l)
	return l


func botao(c: VBoxContainer, t: String, acao: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 56)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(acao)
	c.add_child(b)
	return b


func _app_banco(c: VBoxContainer) -> void:
	texto(c, "Saldo", 18, E.SUAVE)
	var s := texto(c, carteira.reais(carteira.saldo) if carteira else "-", 40)
	s.add_theme_font_override("font", E.FONTE_FORTE)
	texto(c, "Multas e pagamentos saem daqui. Os trabalhos do celular pagam direto na conta.", 17, E.SUAVE)


func _em_breve(c: VBoxContainer, sobre: String) -> void:
	texto(c, sobre)
	texto(c, "Chega numa das próximas atualizações.", 17, E.SUAVE)


func _unhandled_input(evento: InputEvent) -> void:
	if aberto and evento.is_action_pressed("ui_cancel"): # Esc / voltar: volta pro início, depois fecha
		if _app != "":
			_inicio()
		else:
			alternar()
		get_viewport().set_input_as_handled()
