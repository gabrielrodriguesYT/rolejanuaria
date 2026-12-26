extends Control
## Menu principal: Jogar (sozinho), Multijogador, Garagem, Opções, Créditos e Sair.
## Cidade ao fundo em preto e branco, escurecida; na esquerda o brasão de Januária, o nome e os botões, num degradê
## escuro. Cores e fontes: scripts/estilo.gd e identidade/tema.tres (tools/gerar_tema.gd).

const E := preload("res://scripts/estilo.gd")
const JOGO := "res://cenas/jogo.scn"
const CREDITOS := "res://cenas/creditos.tscn"


func _ready() -> void:
	var fundo := TextureRect.new()
	fundo.texture = load("res://identidade/menu_fundo.jpg") # render da cidade
	fundo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fundo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	fundo.material = _cinza()
	add_child(fundo)

	var sombra := Control.new() # degradê preto da esquerda: o texto lê bem por cima da cidade
	sombra.set_anchors_preset(Control.PRESET_FULL_RECT)
	sombra.draw.connect(func() -> void:
		var s := sombra.size
		var cores := PackedColorArray([Color(E.FUNDO, 0.97), Color(E.FUNDO, 0.0), Color(E.FUNDO, 0.0), Color(E.FUNDO, 0.97)])
		sombra.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x * 0.75, 0), Vector2(s.x * 0.75, s.y), Vector2(0, s.y)]), cores)
		sombra.draw_rect(Rect2(0, 0, s.x * 0.42, s.y), Color(E.FUNDO, 0.6)))
	add_child(sombra)

	var coluna := VBoxContainer.new()
	coluna.anchor_bottom = 1.0
	coluna.offset_left = 64
	coluna.offset_right = 520
	coluna.offset_top = 40
	coluna.offset_bottom = -30
	coluna.alignment = BoxContainer.ALIGNMENT_CENTER
	coluna.add_theme_constant_override("separation", 12)
	add_child(coluna)

	var cabeca := HBoxContainer.new()
	cabeca.add_theme_constant_override("separation", 18)
	coluna.add_child(cabeca)
	var brasao := TextureRect.new()
	brasao.texture = E.BRASAO
	brasao.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	brasao.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brasao.custom_minimum_size = Vector2(96, 96)
	cabeca.add_child(brasao)
	var nomes := VBoxContainer.new()
	nomes.alignment = BoxContainer.ALIGNMENT_CENTER
	nomes.add_theme_constant_override("separation", -6)
	cabeca.add_child(nomes)
	var titulo := Label.new()
	titulo.theme_type_variation = "Titulo"
	titulo.text = "Rolê Januária"
	titulo.add_theme_font_size_override("font_size", 56)
	nomes.add_child(titulo)
	var sub := Label.new()
	sub.theme_type_variation = "Suave"
	sub.text = "Versão de teste · o jogo está em desenvolvimento"
	sub.add_theme_font_size_override("font_size", 17)
	nomes.add_child(sub)

	var espaco := Control.new()
	espaco.custom_minimum_size = Vector2(0, 18)
	coluna.add_child(espaco)
	var jogar := _botao(coluna, "Jogar", func() -> void:
		Rede.sair() # jogar sozinho
		Carregamento.ir(JOGO, 3.0)) # tempo de ler uma dica
	jogar.add_theme_stylebox_override("normal", E.caixa(E.DESTAQUE, 14))
	jogar.add_theme_stylebox_override("hover", E.caixa(E.DESTAQUE.darkened(0.1), 14))
	jogar.add_theme_color_override("font_color", Color.BLACK)
	jogar.add_theme_color_override("font_hover_color", Color.BLACK)
	jogar.add_theme_color_override("font_focus_color", Color.BLACK)
	_botao(coluna, "Multijogador", func() -> void: Carregamento.ir("res://cenas/multijogador.tscn", 0.3))
	_botao(coluna, "Garagem", func() -> void: Carregamento.ir("res://cenas/garagem.tscn"))
	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 12)
	coluna.add_child(linha)
	_botao(linha, "Opções", func() -> void: Carregamento.ir("res://cenas/opcoes.tscn", 0.3))
	_botao(linha, "Créditos", func() -> void: Carregamento.ir(CREDITOS, 0.3))
	_botao(coluna, "Sair", func() -> void: get_tree().quit())
	jogar.grab_focus()


## A cidade em tons de cinza (o jogo é preto e cinza; o render tem as cores da cidade).
static func _cinza() -> ShaderMaterial:
	var s := Shader.new()
	s.code = "shader_type canvas_item;\nvoid fragment() { vec4 c = texture(TEXTURE, UV); float l = dot(c.rgb, vec3(0.3, 0.59, 0.11)); COLOR = vec4(vec3(l * 0.55), c.a); }"
	var m := ShaderMaterial.new()
	m.shader = s
	return m


func _botao(pai: Control, texto: String, acao: Callable) -> Button:
	var b := Button.new()
	b.text = texto
	b.custom_minimum_size = Vector2(0, 68)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(acao)
	pai.add_child(b)
	return b


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: # voltar do Android no menu: sai do jogo
		get_tree().quit()
