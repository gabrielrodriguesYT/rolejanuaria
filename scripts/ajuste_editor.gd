extends CanvasLayer
## Editor de ajuste (garagem > AJUSTAR): acerta onde ficam as mãos do piloto nas manoplas, a câmera de 1ª pessoa (vista)
## e os números do painel da moto atual, vendo de perto ou pela vista do piloto. Salvar grava em user://ajuste.cfg (scripts/moto.gd usa isso no lugar do AJUSTE do
## código); os números aparecem na tela pra passar pro código (moto.gd AJUSTE) e ficar fixo pra todo mundo.

const ARQUIVO := "user://ajuste.cfg"
const PARTES := [["mao", "Mãos"], ["banco", "Vista"], ["painel", "Painel"]]

var moto: Node3D
var _parte := "mao"
var _passo := 0.01
var _info: Label
var camera_perto: Camera3D # a de perto do guidão (a garagem cria)


func montar(m: Node3D, fechar: Callable) -> void:
	moto = m
	layer = 6
	var caixa := PanelContainer.new()
	caixa.position = Vector2(16, 16)
	var fundo := StyleBoxFlat.new()
	fundo.bg_color = Color(0, 0, 0, 0.7)
	fundo.set_corner_radius_all(12)
	fundo.set_content_margin_all(10)
	caixa.add_theme_stylebox_override("panel", fundo)
	add_child(caixa)
	var col := VBoxContainer.new()
	caixa.add_child(col)
	var linha := HBoxContainer.new()
	col.add_child(linha)
	var grupo := ButtonGroup.new()
	for p: Array in PARTES:
		var b := _botao(p[1], linha)
		b.toggle_mode = true
		b.button_group = grupo
		b.button_pressed = p[0] == _parte
		b.pressed.connect(func() -> void: _parte = p[0]; _mostrar())
	var passo := _botao("1 cm", linha)
	passo.pressed.connect(func() -> void:
		_passo = 0.005 if _passo > 0.006 else 0.01
		passo.text = "5 mm" if _passo < 0.006 else "1 cm")
	for eixo: Array in [["←", "→", Vector3.LEFT], ["↓", "↑", Vector3.DOWN], ["frente", "trás", Vector3.FORWARD]]:
		var l := HBoxContainer.new()
		col.add_child(l)
		_botao(eixo[0], l).pressed.connect(_mover.bind(eixo[2]))
		_botao(eixo[1], l).pressed.connect(_mover.bind(-eixo[2]))
	var fim := HBoxContainer.new()
	col.add_child(fim)
	_botao("Salvar", fim).pressed.connect(_salvar)
	_botao("Fechar", fim).pressed.connect(fechar)
	_botao("Zerar", fim).pressed.connect(func() -> void: _mover(-moto.ajuste[_parte]))
	_botao("Câmera", fim).pressed.connect(func() -> void: # de perto do guidão <-> vista do piloto
		var piloto: Camera3D = moto._cam_fp
		if piloto.current and camera_perto:
			camera_perto.make_current()
		else:
			piloto.make_current())
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 16)
	col.add_child(_info)
	_mostrar()


func _botao(texto: String, pai: Control) -> Button:
	var b := Button.new()
	b.text = texto
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(92, 52)
	b.add_theme_font_size_override("font_size", 20)
	pai.add_child(b)
	return b


func _mover(d: Vector3) -> void:
	if d.length() < 1.0001 and d.length() > 0.9999:
		d *= _passo
	moto.ajuste[_parte] += d
	if _parte == "mao":
		moto._por_manoplas()
	elif _parte == "painel" and moto._visor:
		moto._visor.position += d
	_mostrar()


func _mostrar() -> void:
	var a: Dictionary = moto.ajuste
	_info.text = "%s\nmão %s\nvista %s\npainel %s" % [moto.moto_nome, _v(a.mao), _v(a.banco), _v(a.painel)]


static func _v(v: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [v.x, v.y, v.z]


func _salvar() -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO)
	for k: String in moto.ajuste:
		cfg.set_value(moto.moto_nome, k, moto.ajuste[k])
	cfg.save(ARQUIVO)
	_info.text += "\nsalvo!"
