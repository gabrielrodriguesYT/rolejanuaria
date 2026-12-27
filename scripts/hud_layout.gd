extends CanvasLayer
## Tamanho e lugar dos controles na tela. Por padrão bem menores que antes (como nos jogos de grau de celular: os
## botões não tampam a rua) e um pouco transparentes. Em Opções > Personalizar controles abre o jogo pausado com este
## editor: arrasta qualquer botão, - / + muda o tamanho do escolhido, "Todos" muda o de todos. Fica em user://hud.cfg.

const ARQUIVO := "user://hud.cfg"
const ESCALA_PADRAO := 0.85 # do tamanho antigo (botões maiores pra celular fraco: analógico e o resto fácil de tocar)
const TRANSPARENCIA := 0.8
const OPCOES := "res://cenas/opcoes.tscn"
static var editar := false # Opções pediu o editor: jogo.gd monta ele ao entrar

var _hud: Node
var _itens: Array[CanvasItem] = []
var _escolhido: CanvasItem
var _arrastando := false
var _painel: Control
var _aviso: Label


## O que dá pra mover: cada botão de toque solto e os controles em grupo (joystick, setas).
static func itens(hud: Node) -> Array[CanvasItem]:
	var lista: Array[CanvasItem] = []
	for n in hud.find_children("*", "", true, false):
		if n.is_queued_for_deletion() or n.get_parent().is_queued_for_deletion():
			continue # as setas, quando o controle é o joystick
		if n.name in ["Joystick", "Setas"]:
			lista.append(n)
		elif n is TouchScreenButton and not (n.get_parent().name in ["Setas"]):
			lista.append(n)
	return lista


static func _tamanho(n: CanvasItem) -> Vector2:
	if n is TouchScreenButton:
		return n.texture_normal.get_size() if n.texture_normal else Vector2.ZERO
	return (n as Control).size


static func _pos(n: CanvasItem) -> Vector2:
	return n.position


static func _por(n: CanvasItem, p: Vector2, escala: float) -> void:
	n.position = p
	n.scale = Vector2.ONE * escala


## Aplica o padrão e o que o jogador salvou. O tamanho muda em volta do meio do botão (ele não "foge" pro canto).
static func aplicar(hud: Node) -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO)
	var todos: float = cfg.get_value("geral", "todos", 1.0)
	for n in itens(hud):
		if not n.has_meta("base"):
			n.set_meta("base", [n.position, n.scale.x]) # como está na cena
		var base: Array = n.get_meta("base")
		var tam := _tamanho(n)
		var meio: Vector2 = base[0] + tam * base[1] * 0.5
		var chave := str(hud.get_path_to(n))
		var f: float = cfg.get_value(chave, "escala", ESCALA_PADRAO) * todos
		meio = cfg.get_value(chave, "meio", meio)
		var e: float = base[1] * f
		_por(n, meio - tam * e * 0.5, e)
		n.modulate.a = TRANSPARENCIA


## ---------- editor ----------

func montar(hud: Node) -> void:
	_hud = hud
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	_itens = itens(hud)
	_painel = PanelContainer.new()
	_painel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_painel.position = Vector2(-330, 8)
	add_child(_painel)
	var coluna := VBoxContainer.new()
	_painel.add_child(coluna)
	_aviso = Label.new()
	_aviso.text = "Arraste os botões pra onde quiser. Toque num e use − / + pro tamanho."
	_aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coluna.add_child(_aviso)
	var linha := HBoxContainer.new()
	linha.alignment = BoxContainer.ALIGNMENT_CENTER
	coluna.add_child(linha)
	for b: Array in [["− este", func() -> void: _mudar(_escolhido, 0.9)], ["+ este", func() -> void: _mudar(_escolhido, 1.1)],
			["− todos", func() -> void: _mudar_todos(0.9)], ["+ todos", func() -> void: _mudar_todos(1.1)],
			["Padrão", _padrao], ["Salvar e sair", _salvar]]:
		var botao := Button.new()
		botao.text = b[0]
		botao.add_theme_font_size_override("font_size", 22)
		botao.custom_minimum_size = Vector2(100, 52)
		botao.pressed.connect(b[1])
		linha.add_child(botao)


func _mudar(n: CanvasItem, f: float) -> void:
	if n == null:
		_aviso.text = "Toque primeiro no botão que quer mudar."
		return
	var tam := _tamanho(n)
	var meio: Vector2 = n.position + tam * n.scale.x * 0.5
	var base: Array = n.get_meta("base")
	var e := clampf(n.scale.x * f, base[1] * 0.25, base[1] * 2.0)
	_por(n, meio - tam * e * 0.5, e)
	queue_redraw_destaque()


func _mudar_todos(f: float) -> void:
	for n in _itens:
		_mudar(n, f)


func _padrao() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ARQUIVO))
	aplicar(_hud)
	_aviso.text = "Voltou pro tamanho e lugar de fábrica."


func _salvar() -> void:
	var cfg := ConfigFile.new()
	for n in _itens:
		var base: Array = n.get_meta("base")
		var chave := str(_hud.get_path_to(n))
		cfg.set_value(chave, "escala", n.scale.x / base[1])
		cfg.set_value(chave, "meio", n.position + _tamanho(n) * n.scale.x * 0.5)
	cfg.save(ARQUIVO)
	editar = false
	get_tree().paused = false
	get_node("/root/Carregamento").ir(OPCOES, 0.3)


func _debaixo(p: Vector2) -> CanvasItem:
	for i in range(_itens.size() - 1, -1, -1):
		var n := _itens[i]
		if not n.is_visible_in_tree():
			continue
		var t: Transform2D = n.get_global_transform_with_canvas()
		if Rect2(t.origin, _tamanho(n) * t.get_scale()).has_point(p):
			return n
	return null


func _input(evento: InputEvent) -> void:
	if evento is InputEventMouse and evento.device == InputEvent.DEVICE_ID_EMULATION:
		return # o celular manda o toque e um clique imitado: sem isso o botão andava em dobro
	var toque: bool = evento is InputEventScreenTouch or (evento is InputEventMouseButton and evento.button_index == MOUSE_BUTTON_LEFT)
	if toque and evento.pressed:
		if _painel.get_global_rect().has_point(evento.position):
			return # os botões do editor
		_escolhido = _debaixo(evento.position)
		_arrastando = _escolhido != null
		queue_redraw_destaque()
		get_viewport().set_input_as_handled()
	elif toque:
		_arrastando = false
	elif _arrastando and (evento is InputEventScreenDrag or evento is InputEventMouseMotion):
		var pai := _escolhido.get_parent() as CanvasItem
		_escolhido.position += evento.relative / pai.get_global_transform_with_canvas().get_scale()
		queue_redraw_destaque()
		get_viewport().set_input_as_handled()


var _destaque: ColorRect


func queue_redraw_destaque() -> void:
	if _destaque == null:
		_destaque = ColorRect.new()
		_destaque.color = Color(1, 0.85, 0.1, 0.35)
		_destaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_destaque)
	_destaque.visible = _escolhido != null
	if _escolhido:
		var t: Transform2D = _escolhido.get_global_transform_with_canvas()
		_destaque.position = t.origin
		_destaque.size = _tamanho(_escolhido) * t.get_scale()
