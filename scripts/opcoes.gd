extends Control
## Opções (menu principal): câmbio automático ou manual, joystick ou setas (com botões de GRAU e RL) e gráficos.
## Fica em user://opcoes.cfg; scripts/moto.gd lê o câmbio e scripts/jogo.gd monta os controles da tela.

const E := preload("res://scripts/estilo.gd")
const HudLayout := preload("res://scripts/hud_layout.gd")

const ARQUIVO := "user://opcoes.cfg"
const MENU := "res://cenas/main_menu.tscn"
const ITENS := [
	["cambio", "Câmbio", [["auto", "Automático", "A moto troca as marchas sozinha."],
		["manual", "Manual", "Botões MARCHA + e MARCHA − na tela (no teclado: F sobe, Q desce).\nTrocar no corte de giro puxa mais; marcha alta em giro baixo quase não anda."]]],
	["direcao", "Controle", [["joystick", "Joystick", "Lados viram; puxar pra trás dá grau, empurrar dá RL."],
		["setas", "Setas", "Setas ◄ ► pra virar, e botões de GRAU e RL separados."]]],
	["graficos", "Gráficos (pronto)", [["baixo", "Baixo", "Qualquer celular: 75% de resolução (o jogo reduz sozinho se precisar), sem sombra, modelos simplificados, 30 FPS."],
		["medio", "Médio", "Celular intermediário: 75% de resolução, sem sombra, modelos simplificados, 30 FPS."],
		["alto", "Alto", "Celular forte: visão média, resolução 90%, sombra perto."],
		["ultra", "Ultra", "Tudo no máximo, sem simplificar nada (PC)."]]],
	["distancia", "Distância de visão", [["perto", "Perto", "Monta só ~400 m da cidade em volta, neblina fecha antes. O mais leve."],
		["media", "Média", "~650 m em volta."], ["longe", "Longe", "~950 m em volta (pesado no celular)."]]],
	["resolucao", "Resolução 3D", [["60", "60%", "Bem mais leve, meio borrado."], ["75", "75%", "Leve, com FSR pra ficar nítido."],
		["90", "90%", "Quase nativa."], ["100", "100%", "Nativa (pesado)."]]],
	["sombras", "Sombras", [["nenhuma", "Sem", "Sem sombra nenhuma: o que mais alivia a GPU depois da resolução."],
		["perto", "Perto", "Só em volta da moto."], ["longe", "Longe", "Até 160 m."]]],
	["transito", "Trânsito", [["pouco", "Pouco", "Poucos carros e motos, nascem só perto."], ["normal", "Normal", "Trânsito médio."],
		["muito", "Muito", "Rua cheia (pesa no processador)."]]],
	["vegetacao", "Árvores e mato", [["pouca", "Pouca", "40% das plantas."], ["normal", "Normal", "Todas."]]],
	["fps", "Limite de FPS", [["30", "30", "Estável e esquenta menos o celular."], ["60", "60", "Mais liso, se o celular aguentar."]]],
]
## o que cada Gráficos (pronto) escolhe; mexer numa opção de baixo vale só pra ela
const PRONTOS := {distancia = ["perto", "perto", "media", "longe"], resolucao = ["60", "75", "90", "100"], sombras = ["nenhuma", "nenhuma", "perto", "longe"],
	transito = ["pouco", "pouco", "normal", "muito"], vegetacao = ["pouca", "pouca", "normal", "normal"], fps = ["30", "30", "60", "60"]}
const NIVEIS := ["baixo", "medio", "alto", "ultra"]

# as teclas do project.godot ([input]); mudou lá, muda aqui
const TECLAS_1 := "W  acelerar (a pé: andar / correr)\nS  frear (moto parada: ré; a pé: andar pra trás)\nA / D  virar\nSeta ↓  grau (empinar)\nSeta ↑  RL (grau de frente)"
const TECLAS_2 := "E  superman (só motos até 400 cc)\nR  cortar giro\nC  câmera (1ª / 3ª pessoa)\nF / Q  sobe / desce marcha (câmbio manual)\nG  descer / subir na moto (ou na garupa)   ·   1 / 2  soco / pistola   ·   espaço  atacar   ·   X pula / Ctrl agacha\nEsc  menu (solta o cursor)   ·   mouse: gira a câmera (fica preso no jogo)   ·   P: celular / mapa"

var _cfg := ConfigFile.new()
var _botoes := {} # chave -> {valor: [Button, Label da explicação, texto]}


func _ready() -> void:
	_cfg.load(ARQUIVO)
	var fundo := ColorRect.new()
	fundo.color = E.FUNDO
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fundo)
	var caixa := VBoxContainer.new()
	caixa.set_anchors_preset(Control.PRESET_FULL_RECT)
	caixa.offset_left = 48
	caixa.offset_right = -48
	caixa.offset_top = 24
	caixa.offset_bottom = -24
	caixa.add_theme_constant_override("separation", 6)
	caixa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rolar := ScrollContainer.new() # a lista ficou maior que a tela
	rolar.set_anchors_preset(Control.PRESET_FULL_RECT)
	rolar.offset_left = 48
	rolar.offset_right = -440
	rolar.offset_top = 24
	rolar.offset_bottom = -24
	rolar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(rolar)
	rolar.add_child(caixa)
	var titulo := Label.new()
	titulo.text = "Opções"
	titulo.theme_type_variation = "Titulo"
	titulo.add_theme_font_size_override("font_size", 44)
	caixa.add_child(titulo)
	for item in ITENS:
		var nome := Label.new()
		nome.text = item[1]
		nome.theme_type_variation = "Titulo"
		nome.add_theme_font_size_override("font_size", 26)
		caixa.add_child(nome)
		var linha := HBoxContainer.new()
		linha.add_theme_constant_override("separation", 12)
		caixa.add_child(linha)
		var explica := Label.new()
		explica.add_theme_font_size_override("font_size", 20)
		var grupo := ButtonGroup.new()
		var atual := valor(item[0], _cfg)
		_botoes[item[0]] = {}
		for escolha in item[2]:
			var b := _botao(escolha[1], 26)
			b.toggle_mode = true
			b.button_group = grupo
			b.custom_minimum_size = Vector2(170, 64)
			_botoes[item[0]][escolha[0]] = [b, explica, escolha[2]]
			b.button_pressed = escolha[0] == atual
			b.pressed.connect(_escolher.bind(item[0], escolha[0], explica, escolha[2]))
			linha.add_child(b)
			if escolha[0] == atual:
				explica.text = escolha[2]
		caixa.add_child(explica)
	if OS.has_feature("mobile"):
		var ultra: Button = _botoes["graficos"]["ultra"][0]
		ultra.disabled = true
		ultra.tooltip_text = "Só no PC: no celular o Ultra cai no Baixo."
	var personalizar := _botao("Personalizar controles (tamanho e lugar dos botões)", 26)
	personalizar.custom_minimum_size = Vector2(0, 64)
	personalizar.pressed.connect(func() -> void:
		HudLayout.editar = true
		get_node("/root/Carregamento").ir("res://cenas/jogo.scn"))
	caixa.add_child(personalizar)
	var teclado := Label.new()
	teclado.text = "Teclado (PC)"
	teclado.theme_type_variation = "Titulo"
	teclado.add_theme_font_size_override("font_size", 26)
	var colunas := VBoxContainer.new() # na direita, embaixo do Voltar (a esquerda é das opções)
	colunas.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	colunas.offset_left = -420
	colunas.offset_right = -48
	colunas.offset_top = 250
	add_child(colunas)
	colunas.add_child(teclado)
	for texto in [TECLAS_1, TECLAS_2]:
		var l := Label.new()
		l.text = texto
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.add_theme_font_size_override("font_size", 17)
		colunas.add_child(l)
	var voltar := _botao("Voltar", 28) # no canto de cima: a ajuda do teclado ocupa a direita
	voltar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	voltar.offset_left = -300
	voltar.offset_right = -48
	voltar.offset_top = 24
	voltar.offset_bottom = 88
	voltar.pressed.connect(_voltar)
	add_child(voltar)


## Nível dos gráficos: 0 baixo, 1 médio, 2 alto, 3 ultra. Sem escolha salva: celular começa no baixo, PC no alto.
static func graficos() -> int:
	return maxi(NIVEIS.find(valor("graficos")), 0)


## Uma opção já resolvida: a escolhida, ou a do Gráficos (pronto), ou a primeira.
static func valor(chave: String, cfg: ConfigFile = null) -> String:
	if cfg == null:
		cfg = ConfigFile.new()
		cfg.load(ARQUIVO)
	var def: String = NIVEIS[nivel_padrao()]
	var graf: String = cfg.get_value("controle", "graficos", def)
	var forcar_prontos := false
	if graf == "ultra": # não é pra celular nem pra save antigo no PC: evita carregar tudo no máximo e travar
		forcar_prontos = true
		graf = "baixo" if OS.has_feature("mobile") else "alto"
	var nivel := maxi(NIVEIS.find(graf), 0)
	if chave == "graficos":
		return NIVEIS[nivel]
	if PRONTOS.has(chave):
		if forcar_prontos:
			return PRONTOS[chave][nivel] # ignora distância/sombra/trânsito pesados salvos junto com o Ultra antigo
		return cfg.get_value("controle", chave, PRONTOS[chave][nivel])
	for item in ITENS:
		if item[0] == chave:
			return cfg.get_value("controle", chave, item[2][0][0])
	return ""


static func nivel_padrao() -> int:
	if not OS.has_feature("mobile"):
		return 2 # Alto por padrão no PC/notebook para evitar travar em hardwares intermediários/fracos
	return 0 # todo celular começa no baixo: RAM não diz nada da GPU


func _escolher(chave: String, escolha: String, explica: Label, texto: String) -> void:
	var efetiva := escolha
	if chave == "graficos" and escolha == "ultra" and OS.has_feature("mobile"):
		efetiva = "baixo" # no celular o pronto Ultra cai no Baixo (o botão fica desativado na tela)
	_cfg.set_value("controle", chave, efetiva)
	if chave == "graficos": # o pronto escolhe todas as de baixo
		var nivel := NIVEIS.find(efetiva)
		for k: String in PRONTOS:
			var v: String = PRONTOS[k][nivel]
			_cfg.set_value("controle", k, v)
			for opcao: String in _botoes[k]:
				_botoes[k][opcao][0].set_pressed_no_signal(opcao == v)
			_botoes[k][v][1].text = _botoes[k][v][2]
	_cfg.save(ARQUIVO)
	explica.text = texto


func _botao(texto: String, tamanho: int) -> Button:
	var b := Button.new() # flâmula do tema (identidade/tema.tres): escolhida = vermelha afundada
	b.text = texto
	b.add_theme_font_size_override("font_size", tamanho)
	return b


func _voltar() -> void:
	get_node("/root/Carregamento").ir(MENU, 0.3)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_voltar()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: # voltar do Android
		_voltar()
