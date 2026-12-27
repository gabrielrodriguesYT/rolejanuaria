extends Node3D
## Cena do jogo: liga a moto no mapa de Januária (scripts/mapa.gd) e os semáforos (scripts/sinais.gd), escolhe os
## controles da tela pelas opções (scripts/opcoes.gd) e mostra o velocímetro em 3ª pessoa (pontos em scripts/pontos.gd).

const Estilo := preload("res://scripts/estilo.gd")

@onready var moto: Node3D = $Moto
@onready var mapa: Node3D = $Mapa
@onready var velocimetro: Label = $HUD/Velocimetro

var _mobile := false
var _resolucao_alvo := 1.0
var _resolucao_min := 0.5
var _resolucao_atual := 1.0
var _amostra_tempo := 0.0
var _amostra_quadros := 0


func _ready() -> void:
	printerr("JRD start")
	_mobile = OS.has_feature("mobile")
	var graficos := preload("res://scripts/opcoes.gd") # Opções > Gráficos
	var vista := get_viewport()
	var resolucao := float(graficos.valor("resolucao")) / 100.0
	_resolucao_alvo = resolucao
	_resolucao_atual = resolucao
	_resolucao_min = [0.50, 0.60, 0.75, 0.75][graficos.graficos()] if _mobile else resolucao
	vista.scaling_3d_scale = resolucao # 3D em menos pixels: a GPU do celular desenha bem menos...
	if resolucao < 1.0 and RenderingServer.get_current_rendering_method() != "gl_compatibility": # o OpenGL não tem FSR (estica simples)
		vista.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR # ...e o FSR amplia com nitidez (sem o borrado de esticar)
		vista.fsr_sharpness = 0.3
	vista.mesh_lod_threshold = [8.0, 4.0, 1.0, 1.0][graficos.graficos()] # baixo/médio: o LOD automático simplifica cedo (a moto do jogador tem ~60 mil triângulos)
	if graficos.graficos() < 3 or _mobile:
		vista.msaa_3d = Viewport.MSAA_DISABLED
	if graficos.graficos() < 3 or RenderingServer.get_current_rendering_method() == "gl_compatibility":
		$WorldEnvironment.environment.glow_enabled = false # brilho em várias passadas pesa na GPU do celular
	# Clima mais quente/saturado (referência Projeto Grau 2): só Environment e luz, sem tocar em modelos/texturas
	# e sem ligar efeitos pesados (SSAO/SSR/SDFGI/volumetric fog continuam fora no celular).
	var env: Environment = $WorldEnvironment.environment
	var sol: DirectionalLight3D = $Sol
	sol.light_color = Color(1.0, 0.85, 0.68)
	sol.light_energy = 2.2
	sol.rotation_degrees = Vector3(-45.0, -35.0, 0.0)
	env.ambient_light_energy = 0.4
	env.fog_light_color = Color(0.86, 0.82, 0.72)
	env.fog_light_energy = 0.85
	env.fog_sun_scatter = 0.25
	env.fog_aerial_perspective = 0.3
	env.fog_sky_affect = 0.15
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 0.94
	env.tonemap_agx_contrast = 1.6
	env.background_energy_multiplier = 0.98
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.15
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": # celular (OpenGL): sem isso sai escuro e com
		env.tonemap_exposure *= 1.6 # o céu azul carregado; medido contra o Vulkan do PC
		env.background_energy_multiplier *= 1.25
	# a neblina esconde a borda do que está montado (scripts/mapa.gd)
	env.fog_density = {perto = 0.0035, media = 0.0022, longe = 0.0010}[graficos.valor("distancia")]
	if graficos.graficos() >= 1: # chuva só em médio/alto/ultra; no baixo economiza GPU do celular
		var chuva := preload("res://scripts/chuva.gd").new() # chuva passageira, barata e automática (scripts/chuva.gd)
		chuva.name = "Chuva"
		chuva.montar(self, env, sol, mapa, _mobile)
		add_child(chuva)
	var sombras: String = graficos.valor("sombras")
	$Sol.shadow_enabled = sombras != "nenhuma"
	if sombras == "perto":
		$Sol.directional_shadow_max_distance = 45.0 # só a das motos, carros e casas em volta
		$Sol.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL # uma passada só, em vez de 2
		for mi: GeometryInstance3D in moto.visual.find_children("*", "GeometryInstance3D", true, false):
			if not moto.piloto.is_ancestor_of(mi): # a moto da garagem (~60 mil triângulos) desenhada de novo só pra sombra: metade do custo dela
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Engine.max_fps = int(graficos.valor("fps"))
	moto.mundo = mapa
	moto.transform = mapa.inicio()
	if get_node("/root/Rede").ativo and not get_node("/root/Rede").sala.get("online", false): # Wi-Fi: todo mundo junto, um do lado do outro
		var n: int = get_node("/root/Rede").meu_numero()
		moto.transform = moto.transform.translated_local(Vector3((n % 4) * 1.6 - 2.4, 0, (n / 4) * 3.0))
	elif get_node("/root/Rede").ativo: # servidor online: todo mundo nasce na rodoviária e escolhe a moto lá (_menu_motos)
		if not Moto.tem(moto.moto_nome):
			moto.trocar_moto("cg160")
		moto.global_transform = _rodoviaria().translated_local(Vector3(0, 0, (get_node("/root/Rede").meu_numero() % 10) * 3.5))
		_nasci_em = moto.global_position
	elif mapa.casa:
		mapa.casa.jogo_moto = moto
		if not Moto.tem(moto.moto_nome): # a do save não é dele (do tempo que era tudo grátis): volta pra CG
			moto.trocar_moto("cg160")
		moto.global_transform = mapa.casa.vaga(moto.moto_nome) # na garagem de casa (o jogador nasce lá dentro)
	else:
		_voltar_onde_parou()
	mapa.alvo = moto
	$HUD/Minimapa.mapa = mapa
	$HUD/Minimapa.moto = moto
	$HUD/Minimapa.tela_grande = $HUD/MapaGrande
	$HUD/MapaGrande.mapa = mapa
	$HUD/MapaGrande.moto = moto
	$HUD/Minimapa.outros = _outros
	$HUD/MapaGrande.outros = _outros
	$Sinais.montar(mapa, moto, $Carteira)
	var transito := preload("res://scripts/transito.gd").new()
	transito.name = "Transito"
	add_child(transito)
	_policia.name = "Policia"
	add_child(_policia)
	transito.policia = _policia # antes de montar: as viaturas já nascem no trânsito (vestir não depende do resto)
	transito.montar(mapa, moto, $Sinais, _outros)
	var corrida := preload("res://scripts/corrida.gd").new()
	corrida.name = "Corrida" # mesmo caminho em todos os jogadores: as mensagens da corrida vão por ele
	add_child(corrida)
	corrida.montar(mapa, moto, _outros)
	var opcoes := ConfigFile.new()
	opcoes.load(moto.OPCOES)
	if opcoes.get_value("controle", "direcao", "joystick") == "setas":
		_setas = $HUD/Setas # na moto as setas; a pé o analógico pra andar (_mostrar_hud_a_pe)
		_joystick = $HUD/Joystick
	else:
		$HUD/Setas.queue_free()
	$HUD/Marchas.visible = moto.cambio_manual
	$HUD/CantoDireito/Superman.visible = moto._tem_superman # moto acima de 400 cc não tem superman
	var rede := get_node("/root/Rede")
	if rede.ativo:
		rede.estado_recebido.connect(_estado_de_outro)
		rede.numeros_mudaram.connect(_atualizar_jogadores)
		rede.caiu.connect(_rede_caiu)
		_atualizar_jogadores()
		_montar_chat(rede)
	_a_pe.mapa = mapa
	add_child(_a_pe)
	_pedestres.name = "Pedestres"
	add_child(_pedestres)
	_pedestres.montar(mapa, $Sinais, transito, moto)
	_pedestres.motos = [moto]
	_pedestres.outros = _outros
	_a_pe.pedestres = _pedestres
	_a_pe.transito = transito
	_transito = transito
	_montar_hud_a_pe()
	celular.carteira = $Carteira
	celular.mapa_grande = $HUD/MapaGrande
	$HUD.add_child(celular)
	$HUD/Grau.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE) # abaixo dos botões e das estrelas
	$HUD/Grau.offset_top = 270.0
	$HUD/Grau.offset_bottom = 330.0
	$HUD/Grau.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	$HUD/Dinheiro.set_anchors_preset(Control.PRESET_TOP_LEFT) # do lado do minimapa (em cima ficava atrás dos botões)
	$HUD/Dinheiro.position = Vector2(262, 124)
	$HUD/Dinheiro.add_theme_font_size_override("font_size", 22)
	$HUD/CantoDireito.add_child(_botao("ligar", "ligar_moto", Vector2.ZERO, 0.43))
	$HUD/CantoSuperior.add_child(_botao("celular", "celular", Vector2.ZERO, 0.5))
	# Todos os botões num tamanho só (grande: acelerar e soco; médio: freio; o resto pequeno) e em volta do polegar:
	# [nó, meio (a partir do canto dele), escala na cena]. HudLayout encolhe tudo (x0,85) e aplica o que o jogador mudou.
	const G := 0.85
	const M := 0.62
	const P := 0.48
	for b: Array in [
			["CantoSuperior/celular", Vector2(-301, 55), P], ["CantoSuperior/descer_montar", Vector2(-219, 55), P],
			["CantoSuperior/Menu", Vector2(-137, 55), P], ["CantoSuperior/Camera", Vector2(-55, 55), P],
			["Armas/arma_1", Vector2(-41, 55), P], ["Armas/arma_2", Vector2(41, 55), P],
			["CantoDireito/Acelerar", Vector2(-130, -130), G], ["CantoDireito/Freio", Vector2(-272, -92), M],
			["CantoDireito/CorteGiro", Vector2(-250, -228), P], ["CantoDireito/Superman", Vector2(-132, -272), P],
			["CantoDireito/ligar_moto", Vector2(-44, -268), P],
			["Marchas/Sobe", Vector2(-382, -218), P], ["Marchas/Desce", Vector2(-392, -92), P],
			["CantoAPe/atacar", Vector2(-130, -130), G], ["CantoAPe/correr", Vector2(-268, -88), P],
			["CantoAPe/pular", Vector2(-240, -222), P], ["CantoAPe/agachar", Vector2(-112, -270), P]]:
		var n: TouchScreenButton = $HUD.get_node(b[0])
		n.scale = Vector2.ONE * b[2]
		n.position = b[1] - n.texture_normal.get_size() * b[2] * 0.5
	# Analógico maior pro polegar no Redmi: base 280 px (x0,85 = 238 lógicos), raio 119 e polegar 46 lógicos,
	# no canto de baixo à esquerda e livre do minimapa (que termina em y=365). Firme no lugar: STATIC (0) e sem a
	# região ativa (só pega quando o dedo encosta nele; antes o toque em qualquer lugar puxava o analógico pra lá).
	var joy: Control = $HUD/Joystick
	joy.set("joystick_radius", 140.0)
	joy.set("thumb_radius", 54.0)
	joy.set("joystick_mode", 0)
	joy.set("use_active_region", false)
	joy.size = Vector2(280, 280)
	joy.position = Vector2(0, 350)
	HudLayout.aplicar($HUD) # botões no tamanho padrão (x0,85) e no lugar que o jogador escolheu (Opções > Personalizar controles)
	if HudLayout.editar:
		var editor := HudLayout.new()
		add_child(editor)
		editor.montar($HUD)
	$HUD/Dinheiro.size = Vector2(200, 30)
	$HUD/Dinheiro.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_estilo_hud()
	_policia.montar(mapa, transito, moto, _a_pe, $Carteira, $HUD)
	_a_pe.policia = _policia
	Dinheiro.policia = _policia
	Dinheiro.carteira = $Carteira
	var gasolina := preload("res://scripts/gasolina.gd").new()
	gasolina.name = "Gasolina"
	gasolina.a_pe = _a_pe
	add_child(gasolina)
	gasolina.montar(mapa, moto, $Carteira, $HUD)
	var portal := preload("res://scripts/portal.gd").new()
	portal.name = "Portal"
	portal.a_pe = _a_pe
	add_child(portal)
	portal.montar(mapa, moto, $HUD)
	var caminhao := preload("res://scripts/caminhao.gd").new()
	caminhao.name = "Caminhao"
	add_child(caminhao)
	caminhao.montar(mapa, moto)
	var trabalhos := preload("res://scripts/trabalhos.gd").new()
	trabalhos.name = "Trabalhos"
	add_child(trabalhos)
	portal.trabalhos = trabalhos
	trabalhos.portal = portal
	trabalhos.caminhao = caminhao
	trabalhos.montar(mapa, moto, _a_pe, $Carteira, _policia, transito, celular, $HUD, _outros)
	_a_pe.tem_pistola = _tem_pistola
	_a_pe.pediu_pistola.connect(_oferecer_pistola)
	if get_node("/root/Rede").sala.get("online", false):
		_menu_motos.call_deferred()
	elif mapa.casa and not get_node("/root/Rede").ativo: # offline: nasce a pé, em 1ª pessoa, no quarto; a moto desligada na garagem
		moto.estacionar(true)
		_a_pe.primeira_pessoa = true
		_a_pe.ativar(true, mapa.casa.nascer())
		_mostrar_hud_a_pe(true)
		if not _anotado("viu_historia"):
			_conversa.call_deferred()
	printerr("JRD antes montar_em_volta")
	mapa.montar_em_volta(moto.position, minf(mapa._raio, 500.0)) # atrás da tela de carregamento
	printerr("JRD apos montar_em_volta")
	_hud_toque_pc() # no PC, sem controles de toque na tela (teclado + mouse)
	printerr("JRD apos hud_toque_pc")
	_atualizar_mouse()
	printerr("JRD apos atualizar_mouse")


const HudLayout := preload("res://scripts/hud_layout.gd")
const Dinheiro := preload("res://scripts/dinheiro.gd")
static var POSICAO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor · onde o jogador estava quando saiu (volta pra lá na próxima partida)
	get: return preload("res://scripts/perfil.gd").pasta + "posicao.cfg"
var _entrar_loja: Button
var _outros := {} # id do peer -> moto do outro jogador
var _envio := 0.0
var _gravar := 5.0
var _moto_cena: PackedScene = preload("res://cenas/moto.scn")
const Pessoa := preload("res://scripts/pessoa.gd")
const APe := preload("res://scripts/a_pe.gd")
const Moto := preload("res://scripts/moto.gd")
var _a_pe := APe.new() # o jogador quando desce da moto
var _vento: ColorRect # borrão nas bordas com a velocidade (shaders/vento.gdshader)
var _pedestres := preload("res://scripts/pedestres.gd").new()
var _transito: Node
var _policia := preload("res://scripts/policia.gd").new()
var celular := preload("res://scripts/celular.gd").new() # os apps de trabalho se registram nele
var _garupa_de := 0 # id do jogador em cuja moto vou na garupa
var _pessoas := {} # id -> scripts/pessoa.gd dos outros jogadores a pé (ou na garupa)
var _pe_de := {} # id -> o que veio na rede: [] montado, ou o estado a pé
var _botao_moto: TouchScreenButton # descer / subir
var _slots: Array[TouchScreenButton] = []
var _atacar: TouchScreenButton
var _canto_a_pe: Control
var _mira: TextureRect
var _setas: Control # só com o controle de setas
var _joystick: Control


## Onde se nasce nos servidores oficiais: na rua da rodoviária (Januária); Bonito e Maria da Cruz não têm, então na
## entrada da cidade.
func _rodoviaria() -> Transform3D:
	if not mapa.marcos.has("rodoviaria"):
		return mapa.inicio()
	var r: Array = mapa.marcos.rodoviaria
	return mapa.voltar_pra_pista(Vector3(r[0], 0, r[1]), Vector3.FORWARD)


var _menu: Control
var _nasci_em := Vector3.ZERO # oficial: o ponto da rodoviária (perto dele aparece "Escolher moto")
var _escolher: Button

## Servidor oficial: escolher entre as motos que tenho nesse servidor (as do offline não valem aqui).
const Carteira := preload("res://scripts/carteira.gd")
const PRECO_PISTOLA := 9000.0
const Teste := preload("res://teste.gd")

## Marca guardada junto do dinheiro (vai pro servidor oficial com o progresso).
func _anotado(chave: String, marcar := false) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(Carteira.ARQUIVO)
	if marcar:
		cfg.set_value("itens", chave, true)
		cfg.save(Carteira.ARQUIVO)
	return cfg.get_value("itens", chave, false)


func _tem_pistola() -> bool:
	return Teste.PISTOLA_GRATIS or _anotado("pistola")


## Apertou a pistola sem ter: oferece por R$ 9.000.
func _oferecer_pistola() -> void:
	if _menu:
		return
	var falta: float = PRECO_PISTOLA - $Carteira.saldo
	_janela("Pistola", "Você ainda não tem uma pistola.\nPreço: %s" % Carteira.reais(PRECO_PISTOLA),
		["Comprar" if falta <= 0.0 else "Faltam " + Carteira.reais(falta), "Agora não"],
		func(i: int) -> void:
			if i == 0 and falta <= 0.0:
				_anotado("pistola", true)
				$Carteira.pagar(PRECO_PISTOLA)
				$Carteira._avisar("Comprou a pistola\n-" + Carteira.reais(PRECO_PISTOLA), Color(1.0, 0.8, 0.3))
				_a_pe.trocar_arma(1))


## Primeira vez no jogo: a conversa com a vizinha da vó.
func _conversa() -> void:
	var falas := [
		["Dona Cida", "Ô, meu filho! Você é o neto da Dona Lurdes, né? Chegou de São Paulo?"],
		["Você", "Sou eu sim. Quando a vó se foi, larguei tudo lá e vim pra cá."],
		["Dona Cida", "Ela falava de você todo santo dia. Sabe que ela deixou tudo pra você, né?"],
		["Dona Cida", "As três casas: essa aqui em Januária, uma em Bonito de Minas e outra em Maria da Cruz."],
		["Dona Cida", "E a CG 160 dela tá lá embaixo na garagem. Cuidava daquela moto como se fosse filha!"],
		["Você", "Vou cuidar bem dela. Vim pra ficar, começar uma vida nova aqui."],
		["Dona Cida", "Então desce, pega a moto e vai conhecer a cidade. Tem bico no celular pra ganhar um dinheirinho. E juízo, viu?"],
	]
	var passo := [0]
	var mostrar := func(proprio: Callable) -> void:
		var f: Array = falas[passo[0]]
		var ultima: bool = passo[0] == falas.size() - 1
		_janela(f[0], f[1], ["Bora!" if ultima else "Continuar ▸"], func(_i: int) -> void:
			passo[0] += 1
			if ultima:
				_anotado("viu_historia", true)
			else:
				proprio.call(proprio), true)
	mostrar.call(mostrar)


## Caixa embaixo no meio: título, texto e botões (cada um chama ao_tocar com o índice e fecha).
func _janela(titulo: String, texto: String, botoes: Array, ao_tocar: Callable, conversa := false) -> void:
	if _menu:
		_menu.queue_free()
	_menu = PanelContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_menu.custom_minimum_size = Vector2(640, 0)
	_menu.position = Vector2(-320, -300 if conversa else -360)
	$HUD.add_child(_menu)
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 10)
	_menu.add_child(c)
	var t := Label.new()
	t.text = titulo
	t.add_theme_font_size_override("font_size", 28)
	t.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
	c.add_child(t)
	var l := Label.new()
	l.text = texto
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_font_size_override("font_size", 24)
	c.add_child(l)
	var linha := HBoxContainer.new()
	linha.alignment = BoxContainer.ALIGNMENT_END
	c.add_child(linha)
	for i in botoes.size():
		var b := Button.new()
		b.text = botoes[i]
		b.add_theme_font_size_override("font_size", 24)
		b.custom_minimum_size = Vector2(170, 56)
		b.pressed.connect(func() -> void:
			_menu.queue_free()
			_menu = null
			ao_tocar.call(i))
		linha.add_child(b)


func _menu_motos() -> void:
	if _menu:
		_menu.queue_free()
	_menu = PanelContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER)
	_menu.custom_minimum_size = Vector2(560, 0)
	_menu.position = Vector2(-280, -260)
	$HUD.add_child(_menu)
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 8)
	_menu.add_child(c)
	var titulo := Label.new()
	titulo.text = "Escolha sua moto"
	titulo.add_theme_font_size_override("font_size", 32)
	titulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_child(titulo)
	var rolar := ScrollContainer.new()
	rolar.custom_minimum_size = Vector2(0, 330)
	rolar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c.add_child(rolar)
	var lista := VBoxContainer.new()
	lista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rolar.add_child(lista)
	for nome: String in Moto.MOTOS:
		if not Moto.tem(nome):
			continue
		var b := Button.new()
		b.text = Moto.MOTOS[nome].nome + ("   (agora)" if nome == moto.moto_nome else "")
		b.add_theme_font_size_override("font_size", 24)
		b.custom_minimum_size = Vector2(0, 58)
		b.pressed.connect(func() -> void:
			if nome != moto.moto_nome:
				var cfg := ConfigFile.new()
				cfg.load(Moto.GARAGEM)
				cfg.set_value("moto", "modelo", nome)
				cfg.save(Moto.GARAGEM)
				var onde := moto.global_transform
				moto.trocar_moto(nome)
				moto.trocar_escape(cfg.get_value("moto", "escape_" + nome, 0))
				moto.global_transform = onde
				moto.velocidade = 0.0
			_menu.queue_free())
		lista.add_child(b)
	var dica := Label.new()
	dica.text = "Mais motos: compre na loja (Honda Jamesmoto ou Star Motos). Pra trocar depois, volte aqui na rodoviária."
	dica.autowrap_mode = TextServer.AUTOWRAP_WORD
	dica.add_theme_font_size_override("font_size", 18)
	c.add_child(dica)


var _loja: CanvasLayer

## A loja abre por cima do jogo (no seu próprio mundo 3D), sem recarregar a cidade: no online os outros continuam
## vendo você parado na porta. Enquanto isso a moto e o boneco ficam parados.
func _abrir_loja() -> void:
	preload("res://scripts/garagem.gd").loja = true
	_loja = CanvasLayer.new()
	_loja.layer = 20
	var tela := SubViewportContainer.new()
	tela.stretch = true
	tela.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loja.add_child(tela)
	var vista := SubViewport.new()
	vista.own_world_3d = true
	tela.add_child(vista)
	var garagem: Node = load("res://cenas/garagem.tscn").instantiate()
	vista.add_child(garagem)
	add_child(_loja)
	for no: Node in [moto, _a_pe]:
		no.process_mode = Node.PROCESS_MODE_DISABLED
	$HUD.visible = false
	garagem.fechou.connect(func() -> void:
		_loja.queue_free()
		_loja = null
		for no: Node in [moto, _a_pe]:
			no.process_mode = Node.PROCESS_MODE_INHERIT
		$HUD.visible = true
		$Carteira.saldo = $Carteira.ler()) # comprou/vendeu: o saldo mudou no arquivo


## Perto da Honda Jamesmoto ou da Star Motos (Januária), a pé ou parado na moto: aparece "Entrar na loja" (compra e venda).
func _porta_da_loja() -> void:
	if _entrar_loja == null:
		_entrar_loja = Button.new()
		_entrar_loja.text = "ENTRAR NA LOJA"
		_entrar_loja.add_theme_font_size_override("font_size", 28)
		_entrar_loja.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_entrar_loja.position = Vector2(-150, -190)
		_entrar_loja.custom_minimum_size = Vector2(300, 70)
		_entrar_loja.pressed.connect(_abrir_loja)
		$HUD.add_child(_entrar_loja)
	var quem: Node3D = _a_pe if _a_pe.ativo else moto
	var perto := false
	if _a_pe.ativo or absf(moto.velocidade) < 1.0:
		for nome: String in ["honda", "yamaha"]:
			if mapa.marcos.has(nome):
				var m: Array = mapa.marcos[nome]
				perto = perto or Vector2(quem.global_position.x - m[0], quem.global_position.z - m[1]).length() < 18.0
	_entrar_loja.visible = perto
	if get_node("/root/Rede").sala.get("online", false): # online: parado na rodoviária, dá pra trocar de moto
		if _escolher == null:
			_escolher = Button.new()
			_escolher.text = "ESCOLHER MOTO"
			_escolher.add_theme_font_size_override("font_size", 28)
			_escolher.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
			_escolher.position = Vector2(-150, -190)
			_escolher.custom_minimum_size = Vector2(300, 70)
			_escolher.pressed.connect(_menu_motos)
			$HUD.add_child(_escolher)
		var r := _nasci_em
		_escolher.visible = not _a_pe.ativo and absf(moto.velocidade) < 1.0 and not is_instance_valid(_menu) \
			and Vector2(moto.global_position.x - r.x, moto.global_position.z - r.z).length() < 40.0


## No PC os controles de toque (joystick, setas e botões da tela) ficam escondidos: usa o teclado e o mouse. No editor
## de Personalizar controles eles continuam visíveis pra arrastar do mesmo jeito que no celular.
func _hud_toque_pc() -> void:
	if _mobile or HudLayout.editar:
		return
	for n: Node in $HUD.find_children("*", "TouchScreenButton", true, false):
		(n as CanvasItem).visible = false
	for caminho in ["Joystick", "Setas"]:
		var n := $HUD.get_node_or_null(caminho) as CanvasItem
		if n:
			n.visible = false


## PC: o mouse fica preso e escondido no jogo (o movimento gira a câmera em scripts/moto.gd / scripts/a_pe.gd); nas
## janelas e telas de interface (celular, mapa, loja, conversas, chat, editor de controles, pausa) o cursor volta.
func _atualizar_mouse() -> void:
	if _mobile:
		return
	var livre: bool = get_tree().paused or HudLayout.editar or celular.aberto or $HUD/MapaGrande.visible \
		or _loja != null or _menu != null
	if not livre and _escolher != null and _escolher.visible:
		livre = true
	if not livre and _entrar_loja != null and _entrar_loja.visible:
		livre = true
	if not livre and _chat_campo != null and _chat_campo.visible:
		livre = true
	var modo := Input.MOUSE_MODE_VISIBLE if livre else Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != modo:
		Input.mouse_mode = modo


## No celular, se a GPU não segurar o FPS escolhido, baixa o 3D em passos de 10% (até o mínimo do preset);
## quando sobrar folga, sobe de volta aos poucos. No PC fica sempre na resolução escolhida.
func _adaptar_resolucao(delta: float) -> void:
	if not _mobile:
		return
	_amostra_tempo += minf(delta, 0.2)
	_amostra_quadros += 1
	if _amostra_tempo < 1.5:
		return
	var media := _amostra_tempo / _amostra_quadros
	_amostra_tempo = 0.0
	_amostra_quadros = 0
	var alvo := 1.0 / float(maxi(Engine.max_fps, 1))
	if media > alvo * 1.25 and _resolucao_atual > _resolucao_min:
		_resolucao_atual = maxf(_resolucao_min, _resolucao_atual - 0.1)
		get_viewport().scaling_3d_scale = _resolucao_atual
	elif media < alvo * 1.15 and _resolucao_atual < _resolucao_alvo:
		_resolucao_atual = minf(_resolucao_alvo, _resolucao_atual + 0.05)
		get_viewport().scaling_3d_scale = _resolucao_atual


func _process(delta: float) -> void:
	_adaptar_resolucao(delta)
	_atualizar_mouse()
	_suavizar_camera(delta)
	if _vento == null:
		_vento = ColorRect.new()
		_vento.material = ShaderMaterial.new()
		_vento.material.shader = load("res://shaders/vento.gdshader")
		_vento.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vento.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var camada := CanvasLayer.new()
		camada.layer = -1 # embaixo do HUD: o borrão pega só o 3D
		add_child(camada)
		camada.add_child(_vento)
	var vento := 0.0 if _a_pe.ativo else smoothstep(0.45, 1.0, absf(moto.velocidade) / moto.vel_max) * (1.0 if moto._moto.cc <= 300 and not moto.carro else 0.6)
	_vento.visible = vento > 0.02 # parado não custa nada (o shader lê a tela)
	_vento.material.set_shader_parameter("forca", vento)
	_porta_da_loja()
	var rede := get_node("/root/Rede")
	if rede.ativo:
		_envio -= delta
		if _envio <= 0.0:
			_envio = 0.05 # 20x por segundo
			var e: Array = moto.estado()
			e.append(_a_pe.estado() if _a_pe.ativo else [])
			e.append(_garupa_de)
			rede.enviar_estado(e)
	_gravar -= delta
	if _gravar <= 0.0: # de tempos em tempos também: no celular o jogo pode ser fechado sem aviso
		_gravar = 5.0
		_guardar_posicao()
	if OS.is_debug_build() and Engine.get_process_frames() % 300 == 0:
		print("FPS: ", Engine.get_frames_per_second()) # só na versão de teste: medir no celular via logcat
	_atualizar_a_pe()
	velocimetro.visible = not _a_pe.ativo
	velocimetro.text = "%d km/h   %s" % [roundi(absf(moto.velocidade) * 3.6), "R" if moto.velocidade < -0.05 else "%dª" % moto.marcha]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _loja == null: # Esc ou o botão MENU do HUD (na loja, ela que fecha)
		_voltar_pro_menu()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED]:
		_guardar_posicao()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: # voltar do Android: fecha o celular ou o mapa, se estiver aberto
		if _loja:
			pass # a loja trata o voltar dela
		elif celular.aberto:
			celular.alternar()
		elif $HUD/MapaGrande.visible:
			$HUD/MapaGrande.fechar()
		else:
			_voltar_pro_menu()


func _estado_de_outro(id: int, estado: Array) -> void:
	if not _outros.has(id):
		if not get_node("/root/Rede").numeros.has(id):
			return
		var outra: Node3D = _moto_cena.instantiate()
		outra.remoto = true
		outra.position = estado[0]
		add_child(outra)
		var nome := Label3D.new() # o apelido do jogador em cima do capacete
		nome.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		nome.font_size = 56
		nome.outline_size = 18
		nome.position = Vector3(0, 2.3, 0)
		nome.no_depth_test = true
		nome.fixed_size = false
		outra.add_child(nome)
		outra.set_meta("rotulo", nome)
		_outros[id] = outra
		_atualizar_jogadores()
	_outros[id]._alvo = estado
	_pe_de[id] = [estado[-2] if estado.size() > 12 else [], estado[-1] if estado.size() > 12 else 0] # a pé e garupa vão sempre por último


func _atualizar_jogadores() -> void:
	var rede := get_node("/root/Rede")
	for id in _outros.keys():
		if not rede.numeros.has(id):
			_outros[id].queue_free()
			_outros.erase(id)
			_pe_de.erase(id)
			if _pessoas.has(id):
				_pessoas[id].queue_free()
				_pessoas.erase(id)
		else:
			_outros[id].get_meta("rotulo").text = rede.nome_de(id)


var _chat_campo: LineEdit

## Digitando no chat (PC): as letras não pilotam. O Input já marcou a ação antes de chegar aqui; solta de novo.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and _chat_campo and _chat_campo.has_focus():
		for acao: StringName in InputMap.get_actions():
			if not String(acao).begins_with("ui_") and event.is_action(acao):
				Input.action_release(acao)


var _cam_antes: Camera3D
var _cam_onde := Transform3D()
var _cam_voo: Camera3D # câmera que desliza da vista antiga pra nova (subir/descer da moto, 1ª/3ª pessoa, queda)
var _cam_para: Camera3D
var _cam_t := 1.0

## Trocou a câmera (qualquer motivo): em vez de pular, desliza 0,35 s da vista antiga pra nova. Mais de 5 m (voltou
## pra pista, nasceu) pula como antes.
func _suavizar_camera(delta: float) -> void:
	var atual := get_viewport().get_camera_3d()
	if _cam_voo and atual == _cam_voo:
		_cam_t += delta / 0.35
		var t := smoothstep(0.0, 1.0, _cam_t)
		if not is_instance_valid(_cam_para) or _cam_t >= 1.0:
			if is_instance_valid(_cam_para):
				_cam_para.make_current()
			_cam_antes = _cam_para
			return
		_cam_voo.global_transform = _cam_onde.interpolate_with(_cam_para.global_transform, t)
		_cam_voo.fov = lerpf(_cam_voo.fov, _cam_para.fov, t)
		return
	if atual and _cam_antes and atual != _cam_antes and is_instance_valid(_cam_antes) and _loja == null \
			and _cam_onde.origin.distance_to(atual.global_position) < 5.0: # mais longe passaria por dentro de parede
		if _cam_voo == null:
			_cam_voo = Camera3D.new()
			add_child(_cam_voo)
		_cam_voo.near = 0.03
		_cam_voo.fov = _cam_antes.fov
		_cam_voo.global_transform = _cam_onde
		_cam_para = atual
		_cam_t = 0.0
		_cam_voo.make_current()
		return
	_cam_antes = atual
	if atual:
		_cam_onde = atual.global_transform


## Chat da partida: botão "Chat" no canto de cima à esquerda; as mensagens aparecem embaixo dele e somem depois de
## 12 s (abrindo o chat, mostra as últimas de novo). Fica só na memória: saiu do jogo, acabou.
func _montar_chat(rede: Node) -> void:
	var caixa := Control.new()
	caixa.position = Vector2(25, 402) # embaixo do minimapa
	caixa.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HUD.add_child(caixa)
	var linha := HBoxContainer.new()
	caixa.add_child(linha)
	var botao := Button.new()
	botao.text = "Chat"
	botao.add_theme_font_size_override("font_size", 22)
	botao.custom_minimum_size = Vector2(90, 46)
	linha.add_child(botao)
	var campo := LineEdit.new()
	campo.placeholder_text = "Mensagem..."
	campo.max_length = 120
	campo.custom_minimum_size = Vector2(420, 46)
	campo.add_theme_font_size_override("font_size", 22)
	campo.visible = false
	linha.add_child(campo)
	_chat_campo = campo
	var msgs := VBoxContainer.new() # ao lado do botão (entre o mapa e o analógico); digitando, desce pra baixo do campo
	msgs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msgs.position = Vector2(100, -2)
	msgs.custom_minimum_size = Vector2(520, 0)
	msgs.add_theme_constant_override("separation", 0)
	caixa.add_child(msgs)
	botao.pressed.connect(func() -> void:
		campo.visible = not campo.visible
		msgs.position = Vector2(0, 52) if campo.visible else Vector2(100, -2)
		for m: Label in msgs.get_children():
			m.modulate.a = 1.0 if campo.visible else m.modulate.a
		if campo.visible:
			campo.grab_focus())
	campo.text_submitted.connect(func(t: String) -> void:
		rede.falar(t)
		campo.text = ""
		campo.visible = false
		msgs.position = Vector2(100, -2)
		campo.release_focus())
	rede.chat.connect(func(de: String, texto: String) -> void:
		var m := Label.new()
		m.text = "%s: %s" % [de, texto]
		m.autowrap_mode = TextServer.AUTOWRAP_WORD
		m.add_theme_font_size_override("font_size", 19)
		m.add_theme_color_override("font_outline_color", Color.BLACK)
		m.add_theme_constant_override("outline_size", 6)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		msgs.add_child(m)
		while msgs.get_child_count() > 3:
			msgs.get_child(0).free()
		create_tween().tween_property(m, "modulate:a", 0.0, 1.0).set_delay(12.0))


func _rede_caiu(motivo: String) -> void:
	$HUD/Jogadores.text = motivo # embaixo da tela só aparece isso (o nome do servidor e tal poluíam)
	$HUD/Jogadores.visible = true
	await get_tree().create_timer(2.5).timeout
	_voltar_pro_menu()


## Pelo caminho do nó (não pelo nome do autoload): tools/gerar_modelos.gd carrega este script sem os autoloads.
func _voltar_pro_menu() -> void:
	_guardar_posicao()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE # saiu do jogo: o cursor volta no menu
	get_node("/root/Rede").sair()
	get_node("/root/Carregamento").ir("res://cenas/main_menu.tscn")


func _exit_tree() -> void:
	if not _mobile:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Caído ou no ar não grava: volta do último ponto em que estava andando normal.
func _guardar_posicao() -> void:
	if moto.caido or not is_inside_tree():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("moto", "posicao", moto.position)
	cfg.set_value("moto", "rumo", moto.rotation.y)
	cfg.set_value("moto", "regiao", mapa.regiao)
	cfg.save(POSICAO)


## Começa onde parou da última vez; se ali agora tem parede (ou o mapa mudou), na pista mais perto.
func _voltar_onde_parou() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(POSICAO) != OK:
		return
	var p: Vector3 = cfg.get_value("moto", "posicao", Vector3.INF)
	var rumo: float = cfg.get_value("moto", "rumo", 0.0)
	if not p.is_finite() or mapa.limitar(p) != p:
		return
	if mapa.bateu(p.x, p.z):
		moto.transform = mapa.voltar_pra_pista(p, Vector3.FORWARD.rotated(Vector3.UP, rumo))
	else:
		moto.transform = Transform3D(Basis(Vector3.UP, rumo), Vector3(p.x, mapa.altura(p.x, p.z), p.z))


# ---------- a pé: descer da moto, armas, garupa ----------

func _montar_hud_a_pe() -> void:
	APe.registrar_teclas()
	celular.registrar_tecla() # a ação existe antes do botão do HUD usar
	_botao_moto = _botao("descer", "descer_montar", Vector2(-336, 14), 0.390625)
	$HUD/CantoSuperior.add_child(_botao_moto)
	var topo := Control.new() # os 2 slots de arma, no meio em cima
	topo.name = "Armas"
	topo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	$HUD.add_child(topo)
	for i in 2:
		var b := _botao(["soco", "pistola"][i], "arma_%d" % (i + 1), Vector2(-104 + i * 112, 56), 0.375)
		topo.add_child(b)
		_slots.append(b)
	_canto_a_pe = Control.new()
	_canto_a_pe.name = "CantoAPe"
	_canto_a_pe.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	$HUD.add_child(_canto_a_pe)
	_atacar = _botao("soco", "atacar", Vector2(-250, -250), 0.820312)
	_canto_a_pe.add_child(_atacar)
	for b: Array in [["correr", Vector2(-430, -170)], ["pular", Vector2(-430, -330)], ["agachar", Vector2(-250, -420)]]:
		_canto_a_pe.add_child(_botao(b[0], b[0], b[1], 0.5))
	_mira = TextureRect.new()
	_mira.texture = _desenhar_mira()
	_mira.set_anchors_preset(Control.PRESET_CENTER)
	_mira.position = -_mira.texture.get_size() * 0.5
	_mira.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HUD.add_child(_mira)
	_mostrar_hud_a_pe(false)


## HUD com a identidade de rua do jogo: números em amarelo quente, contorno escuro pra ler contra o céu claro
## e mensagens que mudam de cor conforme o estado (combo, aviso, queda). Só tema de Label: custo zero de GPU.
func _estilo_hud() -> void:
	var contorno := Color(0.05, 0.05, 0.06, 0.72)
	for dados: Array in [[$HUD/Velocimetro, Estilo.AMARELO, 5], [$HUD/Pontos, Estilo.TEXTO, 4],
			[$HUD/Grau, Estilo.AMARELO, 8], [$HUD/Dinheiro, Estilo.TEXTO, 4]]:
		var l: Label = dados[0]
		l.add_theme_color_override("font_color", dados[1])
		l.add_theme_color_override("font_outline_color", contorno)
		l.add_theme_constant_override("outline_size", dados[2])
	$HUD/Velocimetro.add_theme_font_override("font", Estilo.FONTE_FORTE)
	$HUD/Pontos.add_theme_font_size_override("font_size", 21)
	$HUD/Grau.add_theme_font_override("font", Estilo.FONTE_FORTE)


func _botao(icone: String, acao: String, onde: Vector2, escala: float) -> TouchScreenButton:
	var b := TouchScreenButton.new() # como os do HUD (icons/, tools/icones_hud.py): amarelo ao tocar
	b.texture_normal = load("res://icons/%s.png" % icone)
	b.texture_pressed = load("res://icons/%s_apertado.png" % icone)
	b.action = acao
	b.name = acao # nome fixo: o lugar escolhido em Personalizar controles é salvo por ele (scripts/hud_layout.gd)
	b.position = onde
	b.scale = Vector2(escala, escala)
	return b


## Mira branca no meio da tela (com a pistola): cruz com o meio aberto e contorno escuro fino.
func _desenhar_mira() -> ImageTexture:
	var img := Image.create_empty(40, 40, false, Image.FORMAT_RGBA8)
	for contorno in [true, false]:
		var cor := Color(0, 0, 0, 0.6) if contorno else Color.WHITE
		var g := 1 if contorno else 0
		for i in range(5, 16):
			for k in range(-1 - g, 2 + g):
				for p: Vector2i in [Vector2i(20 + k, i), Vector2i(20 + k, 39 - i), Vector2i(i, 20 + k), Vector2i(39 - i, 20 + k)]:
					img.set_pixelv(p, cor)
	return ImageTexture.create_from_image(img)


func _mostrar_hud_a_pe(a_pe: bool) -> void:
	$HUD/CantoDireito.visible = not a_pe
	$HUD/Marchas.visible = moto.cambio_manual and not a_pe
	_canto_a_pe.visible = a_pe and _a_pe.na_garupa == null
	if _setas: # controle de setas: a pé troca pelo analógico; montou, voltam as setas
		for n: Control in [_setas, _joystick]:
			var ligado := (n == _joystick) == (a_pe and _a_pe.na_garupa == null)
			n.visible = ligado
			n.process_mode = Node.PROCESS_MODE_INHERIT if ligado else Node.PROCESS_MODE_DISABLED
		for acao in ["esquerda", "direita", "grau_frente", "grau_tras", "acelerar", "frear"]:
			Input.action_release(acao) # dedo que estava no controle que sumiu não fica apertando
	for b in _slots:
		b.visible = a_pe and _a_pe.na_garupa == null
	_mira.visible = false # na moto nunca; a pé, só com a pistola (_atualizar_a_pe)
	_botao_moto.texture_normal = load("res://icons/%s.png" % ("montar" if a_pe else "descer"))
	_botao_moto.texture_pressed = load("res://icons/%s_apertado.png" % ("montar" if a_pe else "descer"))
	_hud_toque_pc()
	_trocar_alvo(_a_pe if a_pe else moto)


## Quem o mapa, o minimapa, o trânsito e os pedestres acompanham.
func _trocar_alvo(quem: Node3D) -> void:
	mapa.alvo = quem
	$HUD/Minimapa.moto = quem
	$HUD/MapaGrande.moto = quem
	_transito.moto = quem
	_pedestres.jogador = quem


func _atualizar_a_pe() -> void:
	if Input.is_action_just_pressed("descer_montar"):
		_descer_ou_subir()
	# o botão fica apagado quando não dá (moto andando, ou nenhuma moto perto)
	_botao_moto.modulate.a = 1.0 if (_a_pe.na_garupa != null or (_a_pe.ativo and (_moto_perto() != null or not _transito.largado(_a_pe.global_position, Moto.MOTOS, false).is_empty()
			or (mapa.casa != null and mapa.casa.parado_perto(_a_pe.global_position) != ""))) or
		(not _a_pe.ativo and _pode_descer())) else 0.35
	# outros jogadores a pé ou na garupa
	var eu := multiplayer.get_unique_id() if get_node("/root/Rede").ativo else 0
	for id in _pe_de:
		_pessoa_de_outro(id, _pe_de[id][0], _pe_de[id][1], eu)
	if _garupa_de != 0 and (not _outros.has(_garupa_de) or not _pe_de.get(_garupa_de, [[]])[0].is_empty()):
		_sair_da_garupa() # o piloto desceu ou saiu da partida
	if not _a_pe.ativo:
		return
	_atacar.texture_normal = load("res://icons/%s.png" % ("atirar" if _a_pe.arma == 1 else "soco"))
	_atacar.texture_pressed = load("res://icons/%s_apertado.png" % ("atirar" if _a_pe.arma == 1 else "soco"))
	for i in 2: # o slot da arma na mão fica amarelo
		_slots[i].texture_normal = load("res://icons/%s%s.png" % [["soco", "pistola"][i], "_apertado" if _a_pe.arma == i else ""])
	_mira.visible = _a_pe.arma == 1 and _a_pe.na_garupa == null


func _pode_descer() -> bool:
	return absf(moto.velocidade) < 2.0 and not moto.caido and not moto.travada


## A moto em que dá pra subir: a minha, ou a de outro jogador com banco de garupa, parada e com piloto.
func _moto_perto() -> Node3D:
	if _a_pe.global_position.distance_to(moto.global_position) < 2.6:
		return moto
	for id in _outros:
		var m: Node3D = _outros[id]
		if m.tem_garupa() and absf(m.velocidade) < 1.5 and _pe_de.get(id, [[], 0])[0].is_empty() \
				and _a_pe.global_position.distance_to(m.global_position) < 2.6:
			return m
	return null


func _descer_ou_subir() -> void:
	if _a_pe.na_garupa != null:
		_sair_da_garupa()
	elif not _a_pe.ativo:
		if _pode_descer():
			moto.estacionar(true)
			var lado := Basis(Vector3.UP, moto.rotation.y)
			_a_pe.primeira_pessoa = moto.primeira_pessoa # a mesma vista que estava na moto
			_a_pe.ativar(true, Transform3D(lado, moto.global_position - lado.x * 0.9))
			_mostrar_hud_a_pe(true)
	else:
		var m := _moto_perto()
		var parado: String = mapa.casa.parado_perto(_a_pe.global_position) if m == null and mapa.casa else ""
		if parado != "": # outra das minhas, parada na garagem de casa: passa a ser a que eu uso
			var cfg := ConfigFile.new()
			cfg.load(Moto.GARAGEM)
			cfg.set_value("moto", "modelo", parado)
			cfg.save(Moto.GARAGEM)
			moto.trocar_moto(parado)
			moto.trocar_escape(cfg.get_value("moto", "escape_" + parado, 0))
			moto.global_transform = mapa.casa.vaga(parado)
			moto.velocidade = 0.0
			m = moto
		var largado: Dictionary = _transito.largado(_a_pe.global_position, Moto.MOTOS, true) if m == null else {}
		if not largado.is_empty(): # test drive: não entra na garagem; ao passar por ela (ou reabrir o jogo) volta a dele
			moto.trocar_moto(largado.modelo)
			moto.trocar_escape(0)
			moto.global_transform = largado.lugar
			moto.velocidade = 0.0
			m = moto
		if m == moto:
			_a_pe.ativar(false)
			moto.primeira_pessoa = _a_pe.primeira_pessoa
			moto.estacionar(false)
			_mostrar_hud_a_pe(false)
		elif m != null:
			_a_pe.na_garupa = m
			_garupa_de = _outros.find_key(m)
			_a_pe.trocar_arma(0)
			_mostrar_hud_a_pe(true)


func _sair_da_garupa() -> void:
	var m := _a_pe.na_garupa
	_a_pe.na_garupa = null
	_garupa_de = 0
	if m != null and is_instance_valid(m):
		var lado := Basis(Vector3.UP, m.rotation.y)
		_a_pe.global_transform = Transform3D(lado, m.global_position + lado.x * 0.9)
	_mostrar_hud_a_pe(true)


## Outro jogador a pé (ou na garupa de alguém, inclusive na minha): a pessoa dele no lugar, e a moto dele sem piloto.
func _pessoa_de_outro(id: int, pe: Array, garupa: int, eu: int) -> void:
	if _outros.has(id):
		_outros[id].mostrar_piloto(pe.is_empty() and garupa == 0)
	var p: Node3D = _pessoas.get(id)
	if _outros.has(id): # o apelido vai com a pessoa: em cima da cabeça a pé, em cima do capacete pilotando
		var rotulo: Label3D = _outros[id].get_meta("rotulo")
		var dono: Node3D = p if p and not (pe.is_empty() and garupa == 0) else _outros[id]
		if rotulo.get_parent() != dono:
			rotulo.reparent(dono, false)
	if pe.is_empty() and garupa == 0:
		if p:
			p.queue_free()
			_pessoas.erase(id)
		return
	if p == null:
		p = Pessoa.new()
		add_child(p)
		p.montar(Pessoa.MODELOS[id % Pessoa.MODELOS.size()])
		p.set_meta("arma", 0)
		_pessoas[id] = p
	if garupa != 0:
		var m: Node3D = moto if garupa == eu else _outros.get(garupa)
		p.visible = m != null
		if m:
			p.global_transform = m.banco_garupa()
			p.tocar("sentado")
		return
	p.visible = true
	var k := 1.0 - exp(-12.0 * get_process_delta_time())
	p.global_position = pe[0] if p.global_position.distance_to(pe[0]) > 10.0 else p.global_position.lerp(pe[0], k)
	p.rotation.y = lerp_angle(p.rotation.y, pe[1], k)
	if int(pe[3]) != p.get_meta("arma"):
		p.set_meta("arma", int(pe[3]))
		p.segurar(int(pe[3]) == 1)
	if p.anim.has_animation(pe[2]):
		p.tocar(pe[2], 0.2, pe[4] if pe.size() > 4 else 1.0) # mesma velocidade da animação: o pé não escorrega
