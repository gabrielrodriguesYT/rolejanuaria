extends Control
## Créditos (menu > Créditos): dados do mapa, modelos 3D, pessoas, fontes e ícones, com as licenças.
## Lista que rola no dedo; Voltar (ou o voltar do Android) volta pro menu.

const E := preload("res://scripts/estilo.gd")
const MENU := "res://cenas/main_menu.tscn"
const SECOES := [
	["Mapa e cidade", [
		"Mapa de Januária: © colaboradores do OpenStreetMap (ODbL)",
		"Prédios: Microsoft Building Footprints (ODbL)",
		"Relevo: Copernicus DEM GLO-30 (© DLR / Airbus, UE / ESA)",
		"Vegetação: © ESA WorldCover 2021 (CC BY 4.0)",
		"Lugares: Overture Maps, Google Maps"]],
	["Motos (Sketchfab, CC BY 4.0)", [
		"CG 160 de rafaazx1000 · Titan 160 de Crimson · Bros de andersonfo",
		"Motos de ROH3D e matisosanimation · scooter de supakorn.pim",
		"YZF-R15 de Nieve5677 · CBR 600RR de dragos12_ · Honda Concept Adventure de sahilsayed1991",
		"Ducati MotoGP de salvav2 · ZX-6R de valvetin · GSX 750 de Res1n · Z1000 de e-restrepo1114",
		"CBR 1000RR-R de Carlito · Ninja H2R de Hyp3rDayZz",
		"Twister 300 de DevanirGrau (Free Standard)",
		"Africa Twin, MT-09, XJ6F e S 1000 RR de VTX",
		"Streetfighter V4 S, Bentley, R 1200 GS Adventure e ZX-10R de OUTPISTON"]],
	["Carros (Sketchfab)", [
		"Uno de ARDmation · Gol de playmode280513 · Strada de Philipp Busse · Celta de RATODDY",
		"Kwid de rmihir560 · Corolla e Hilux de BHP3D (CC BY 4.0)",
		"M4 GT3 EVO de Ddiaz Design (CC BY-NC-SA 4.0)",
		"Viatura: Police car de SpatialNeglect (CC BY 4.0)",
		"Caminhão: Caminhão Volvo FH12 e semirreboque do Caminhão Genérico Iveco Stralis, de LuizZed36 (CC BY 4.0)"]],
	["Pessoas e armas", [
		"Piloto: Casual Man -RIGGED- de NABEEL619 (CC BY 4.0)",
		"Pessoas e animações: Adobe Mixamo",
		"Pistola 9mm de TORI106 (CC BY 4.0)"]],
	["Sons (trechos de vídeos do YouTube)", [
		"S 1000 RR em lenta: PRO RIDER 1000 · XJ6F: SBK BR",
		"ZX-10R e CBR 1000RR: Speedvex · Z900 acelerando: Apex Rider · Z900 andando: Aadil Kaisar",
		"Caminhão (ronco, marcha, turbo e freio a ar): canal Sound Effect",
		"Ronco base das motos e motores do trânsito: sintetizados no próprio jogo"]],
	["Fontes e ícones", [
		"Noto Sans (SIL Open Font License)",
		"Ícones: Material Design Icons (Apache 2.0)"]],
]


func _ready() -> void:
	var fundo := ColorRect.new()
	fundo.color = E.FUNDO
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fundo)
	var rolar := ScrollContainer.new()
	rolar.set_anchors_preset(Control.PRESET_FULL_RECT)
	rolar.offset_left = 64
	rolar.offset_right = -64
	rolar.offset_top = 32
	rolar.offset_bottom = -110
	rolar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(rolar)
	var lista := VBoxContainer.new()
	lista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lista.add_theme_constant_override("separation", 6)
	rolar.add_child(lista)
	var cabeca := HBoxContainer.new()
	cabeca.add_theme_constant_override("separation", 16)
	lista.add_child(cabeca)
	var brasao := TextureRect.new()
	brasao.texture = E.BRASAO
	brasao.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	brasao.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brasao.custom_minimum_size = Vector2(64, 64)
	cabeca.add_child(brasao)
	var titulo := Label.new()
	titulo.theme_type_variation = "Titulo"
	titulo.text = "Créditos"
	cabeca.add_child(titulo)
	for s: Array in SECOES:
		var nome := Label.new()
		nome.theme_type_variation = "Titulo"
		nome.text = s[0]
		nome.add_theme_font_size_override("font_size", 24)
		var espaco := Control.new()
		espaco.custom_minimum_size = Vector2(0, 10)
		lista.add_child(espaco)
		lista.add_child(nome)
		for linha: String in s[1]:
			var l := Label.new()
			l.theme_type_variation = "Suave"
			l.text = linha
			l.autowrap_mode = TextServer.AUTOWRAP_WORD
			l.add_theme_font_size_override("font_size", 19)
			lista.add_child(l)
	var voltar := Button.new()
	voltar.text = "Voltar"
	voltar.anchor_top = 1.0
	voltar.anchor_bottom = 1.0
	voltar.offset_left = 64
	voltar.offset_right = 344
	voltar.offset_top = -92
	voltar.offset_bottom = -24
	voltar.pressed.connect(func() -> void: Carregamento.ir(MENU, 0.2))
	add_child(voltar)
	voltar.grab_focus()


func _unhandled_input(evento: InputEvent) -> void:
	if evento.is_action_pressed("ui_cancel"):
		Carregamento.ir(MENU, 0.2)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		Carregamento.ir(MENU, 0.2)
