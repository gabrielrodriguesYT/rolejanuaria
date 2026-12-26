extends SceneTree
## Tema do jogo inteiro (project.godot: gui/theme/custom): cinza e preto, limpo, cantos arredondados, Noto Sans.
## Cores em scripts/estilo.gd. Rodar: flatpak run org.godotengine.Godot --headless --path . --script res://tools/gerar_tema.gd

const E := preload("res://scripts/estilo.gd")
const SAIDA := "res://identidade/tema.tres"


func _init() -> void:
	var t := Theme.new()
	var forte: FontFile = load("res://identidade/fontes/NotoSans-Bold.ttf")
	var media: FontFile = load("res://identidade/fontes/NotoSans-Medium.ttf")
	var normal: FontFile = load("res://identidade/fontes/NotoSans-Regular.ttf")
	t.default_font = media
	t.default_font_size = 24

	# botão: cinza escuro com fio; escolhido/apertado fica branco com letra preta
	t.set_font("font", "Button", forte)
	t.set_font_size("font_size", "Button", 26)
	for estado in ["font_color", "font_focus_color", "font_hover_color"]:
		t.set_color(estado, "Button", E.TEXTO)
	for estado in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(estado, "Button", Color.BLACK)
	t.set_color("font_disabled_color", "Button", Color(E.SUAVE, 0.5))
	t.set_stylebox("normal", "Button", E.caixa(E.PAINEL_2, 14, E.BORDA, 1))
	t.set_stylebox("hover", "Button", E.caixa(E.PAINEL_2.lightened(0.08), 14, E.SUAVE, 1))
	t.set_stylebox("pressed", "Button", E.caixa(E.DESTAQUE, 14))
	t.set_stylebox("hover_pressed", "Button", E.caixa(E.DESTAQUE, 14))
	t.set_stylebox("disabled", "Button", E.caixa(E.PAINEL, 14, E.BORDA, 1))
	var foco := E.caixa(Color.TRANSPARENT, 16, E.TEXTO, 2)
	foco.draw_center = false
	foco.set_expand_margin_all(3)
	t.set_stylebox("focus", "Button", foco)

	# "Escolha": botão de ficha (moto, escape, item do app) com letra de texto
	t.set_type_variation("Escolha", "Button")
	t.set_font("font", "Escolha", media)
	t.set_font_size("font_size", "Escolha", 21)

	t.set_stylebox("panel", "PanelContainer", E.caixa(Color(E.PAINEL, 0.94), 18, E.BORDA, 1))
	t.set_type_variation("Faixa", "PanelContainer")
	t.set_stylebox("panel", "Faixa", E.caixa(Color(E.PAINEL, 0.9), 12))

	t.set_color("font_color", "Label", E.TEXTO)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	t.set_type_variation("Titulo", "Label")
	t.set_font("font", "Titulo", forte)
	t.set_font_size("font_size", "Titulo", 44)
	t.set_color("font_color", "Titulo", E.TEXTO)
	t.set_type_variation("Suave", "Label")
	t.set_color("font_color", "Suave", E.SUAVE)
	t.set_font("font", "Suave", normal)

	t.set_color("default_color", "RichTextLabel", E.TEXTO)
	t.set_font("normal_font", "RichTextLabel", normal)
	t.set_font("bold_font", "RichTextLabel", forte)

	var trilho := E.caixa(E.PAINEL_2, 6)
	trilho.set_content_margin_all(0)
	var cheio := E.caixa(E.TEXTO, 6)
	cheio.set_content_margin_all(0)
	t.set_stylebox("background", "ProgressBar", trilho)
	t.set_stylebox("fill", "ProgressBar", cheio)

	# barra de rolagem fina (no celular rola arrastando o dedo na lista)
	var trilho_rolar := StyleBoxFlat.new()
	trilho_rolar.bg_color = Color(1, 1, 1, 0.04)
	trilho_rolar.set_corner_radius_all(4)
	trilho_rolar.content_margin_left = 6
	var pegador := StyleBoxFlat.new()
	pegador.bg_color = Color(1, 1, 1, 0.35)
	pegador.set_corner_radius_all(4)
	for tipo in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", tipo, trilho_rolar)
		for parte in ["grabber", "grabber_highlight", "grabber_pressed"]:
			t.set_stylebox(parte, tipo, pegador)

	var erro := ResourceSaver.save(t, SAIDA)
	print("tema salvo: ", SAIDA, " erro ", erro)
	quit()
