extends SceneTree
## Gera a moto 160 detalhada, o piloto articulado e a cena da pista reta.
## Rodar: godot --path . --script res://tools/gerar_modelos.gd
## (sem --headless: no modo headless o Godot não guarda as instâncias das MultiMesh, e a vegetação some)
## O mapa (terreno, estrada e vegetação) vem de tools/mundo.gd.
## Aviso: sobrescreve cenas/moto.scn e cenas/jogo.scn (edições feitas nelas no editor se perdem).
## Medidas da 160 real (referência: example/visao*.jpg): entre-eixos 1,31 m, rodas aro 18, garfo com 27° de cáster.

const M := preload("res://tools/malhas.gd")
const Mundo := preload("res://tools/mundo.gd")
const PILOTO := "res://modelos/piloto/piloto.glb" # "Casual Man -RIGGED-" (Sketchfab, CC BY): scripts/piloto.gd posa
const MODELO := "res://modelos/cg160.glb" # gerado por tools/cg160_blender.py (mesmos eixos e medidas de scripts/moto.gd)
const JOYSTICK := "res://addons/virtual_joystick_DX/vjdx_core_script.gd"


func _init() -> void:
	var moto := _gerar_moto()
	_mesclar(moto)
	_salvar(moto, "res://cenas/moto.scn")
	var jogo := _gerar_jogo()
	_salvar(jogo, "res://cenas/jogo.scn")
	moto.free()
	jogo.free()
	quit()


# ---------- moto ----------

func _gerar_moto() -> Node3D:
	var raiz := Node3D.new()
	raiz.name = "Moto"
	raiz.set_script(load("res://scripts/moto.gd"))
	var v := Node3D.new()
	v.name = "Visual"
	raiz.add_child(v)
	var direcao := Node3D.new() # garfo, guidão, farol, painel e roda da frente: gira no eixo da direção
	direcao.name = "Direcao"
	v.add_child(direcao)

	# a moto vem do Blender (tools/cg160_blender.py): corpo, Direcao (com a roda da frente) e RodaTras
	var modelo: Node = load(MODELO).instantiate()
	for parte in modelo.get_children():
		modelo.remove_child(parte)
		if parte.name == &"Direcao":
			for peca in parte.get_children():
				parte.remove_child(peca)
				direcao.add_child(peca)
			parte.free()
		else:
			v.add_child(parte)
	modelo.free()
	_materiais_moto(v)
	# peças miúdas não fazem sombra que apareça no chão: a passada de sombra fica bem mais leve no celular
	for peca in v.find_children("*", "MeshInstance3D", true, false):
		var material := String(peca.name).get_slice("_", 1)
		if material in ["cromado", "aluminio", "aco", "corrente", "adesivo", "led", "pisca", "lanterna", "placa", "refletor", "tela", "plastico", "prata"]:
			peca.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gerar_piloto(v, direcao)

	var camera_tp := Camera3D.new()
	camera_tp.name = "CameraTP"
	camera_tp.position = Vector3(0.8, 1.7, 3.8) # um pouco de lado: dá pra ver o grau
	camera_tp.basis = Basis.looking_at(Vector3(0, 0.8, -1.0) - camera_tp.position)
	camera_tp.fov = 65
	camera_tp.far = 1200
	raiz.add_child(camera_tp)

	var motor := AudioStreamPlayer.new() # o som é gerado em scripts/moto.gd
	motor.name = "Motor"
	motor.volume_db = -2
	raiz.add_child(motor)
	var ronco := AudioStreamPlayer.new() # gravação do escape no giro alto (scripts/moto.gd escolhe)
	ronco.name = "Ronco"
	raiz.add_child(ronco)
	return raiz


# ---------- piloto ----------

## Piloto: o modelo com esqueleto (PILOTO), posado por scripts/piloto.gd: quadril no banco, tronco e cabeça pela pose,
## braços e pernas por IK com as medidas do modelo; as mãos ficam presas no guidão (Direcao/MaoE e MaoD).
func _gerar_piloto(v: Node3D, direcao: Node3D) -> void:
	var p := Node3D.new()
	p.name = "Piloto"
	p.set_script(load("res://scripts/piloto.gd"))
	v.add_child(p)
	var modelo: Node3D = load(PILOTO).instantiate() # o corpo: modelo com esqueleto, posado por scripts/piloto.gd
	modelo.name = "Modelo"
	modelo.rotation.y = PI # o modelo olha pra +Z; a moto anda pra -Z
	p.add_child(modelo)
	for mi: MeshInstance3D in modelo.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name) in ["EyeLeft", "EyeRight", "Wolf3D_Teeth", "Wolf3D_Glasses"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # miúdos: sombra que não aparece
	var quadril := Node3D.new() # quadril, tronco e cabeça só levam a câmera de 1ª pessoa (a pose vem de scripts/piloto.gd)
	quadril.name = "Quadril"
	quadril.position = Vector3(0, 0.86, 0.2)
	p.add_child(quadril)
	var tronco := Node3D.new()
	tronco.name = "Tronco"
	quadril.add_child(tronco)
	var cabeca := Node3D.new()
	cabeca.name = "Cabeca"
	cabeca.position = Vector3(0, 0.53, 0)
	tronco.add_child(cabeca)
	_faisca(p, "FaiscaE")
	_faisca(p, "FaiscaD")
	var olho := Camera3D.new() # 1ª pessoa: na altura dos olhos
	olho.name = "CameraFP"
	olho.position = Vector3(0, 0.2, -0.075)
	olho.fov = 75
	olho.near = 0.02
	olho.far = 600
	cabeca.add_child(olho)

	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var mao := Node3D.new() # onde a mão segura (no meio da manopla), vira junto com o guidão
		mao.name = "Mao" + ("E" if i == 0 else "D")
		mao.position = Vector3(0.322 * s, 1.04, -0.218)
		direcao.add_child(mao)
		var pulso := Node3D.new()
		pulso.name = "Pulso"
		pulso.position = Vector3(-0.05 * s, 0.025, 0.05)
		mao.add_child(pulso)


## Faíscas do joelho raspando no asfalto (scripts/moto.gd liga e põe no joelho de dentro da curva).
func _faisca(pai: Node3D, nome: String) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.3)
	var faisca := BoxMesh.new()
	faisca.size = Vector3(0.008, 0.008, 0.05)
	faisca.material = mat
	var p := CPUParticles3D.new()
	p.name = nome
	p.emitting = false
	p.amount = 40
	p.lifetime = 0.3
	p.local_coords = false
	p.mesh = faisca
	p.direction = Vector3(0, 0.4, 1) # pra trás e um pouco pra cima
	p.spread = 30.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	pai.add_child(p)


# ---------- pista ----------

func _gerar_jogo() -> Node3D:
	var raiz := Node3D.new()
	raiz.name = "Jogo"
	raiz.set_script(load("res://scripts/jogo.gd"))

	var env := Environment.new()
	# céu de foto (HDRI CC0 do Poly Haven): dá a luz ambiente e os reflexos (vidros, moto) de um dia de sol de verdade
	var ceu := PanoramaSkyMaterial.new()
	ceu.panorama = load("res://texturas/ceu.hdr")
	ceu.energy_multiplier = 1.0
	var horizonte := Color(0.78, 0.82, 0.86)
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ceu
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5 # céu fraco perto do sol: sombra com contraste de dia de sol, não luz chapada
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.adjustment_enabled = true # um pouco mais de contraste e cor, como foto de celular
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.0
	env.glow_enabled = true # farol e lanterna de LED brilhando
	env.glow_intensity = 0.35
	env.fog_enabled = true
	env.fog_light_color = horizonte
	env.fog_density = 0.0013
	env.fog_aerial_perspective = 0.5 # longe fica azulado, como nas fotos de referência
	env.fog_sky_affect = 0.2
	var ambiente := WorldEnvironment.new()
	ambiente.name = "WorldEnvironment"
	ambiente.environment = env
	raiz.add_child(ambiente)

	var sol := DirectionalLight3D.new()
	sol.name = "Sol"
	sol.rotation_degrees = Vector3(-50, -35, 0)
	sol.light_color = Color(1.0, 0.93, 0.82)
	sol.light_energy = 2.5
	sol.shadow_enabled = true
	sol.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS # perto nítida, longe até 160 m: as casas fazem sombra na rua
	sol.directional_shadow_max_distance = 160.0
	sol.directional_shadow_split_1 = 0.15
	sol.shadow_blur = 1.5
	sol.light_angular_distance = 0.5 # tamanho do sol no céu: sombra com borda macia, como a de verdade
	raiz.add_child(sol)

	# Januária em escala real: scripts/mapa.gd monta os blocos em volta da moto com os dados de tools/osm/preparar.py;
	# daqui só vão as malhas das plantas (tools/plantas.gd, com textura de foto)
	var mapa := Node3D.new()
	mapa.name = "Mapa"
	mapa.set_script(load("res://scripts/mapa.gd"))
	mapa.set("plantas", load("res://tools/plantas.gd").new().todas())
	raiz.add_child(mapa)

	var moto: Node3D = load("res://cenas/moto.scn").instantiate() # scripts/jogo.gd põe no começo do mapa
	raiz.add_child(moto)
	raiz.add_child(_gerar_hud())
	var pontos := Node.new()
	pontos.name = "Pontos"
	pontos.set_script(load("res://scripts/pontos.gd"))
	raiz.add_child(pontos)
	var carteira := Node.new() # dinheiro (multas)
	carteira.name = "Carteira"
	carteira.set_script(load("res://scripts/carteira.gd"))
	raiz.add_child(carteira)
	var sinais := Node3D.new() # semáforos; scripts/jogo.gd liga no mapa
	sinais.name = "Sinais"
	sinais.set_script(load("res://scripts/sinais.gd"))
	raiz.add_child(sinais)
	return raiz


func _gerar_hud() -> CanvasLayer:
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	var vel := Label.new() # velocidade e marcha (o painel da moto é só o do modelo)
	vel.name = "Velocimetro"
	vel.position = Vector2(24, 16)
	_estilo_texto(vel, 44)
	hud.add_child(vel)
	var pontos := Label.new() # scripts/pontos.gd
	pontos.name = "Pontos"
	pontos.position = Vector2(24, 68)
	_estilo_texto(pontos, 22) # pontos e recorde em 2 linhas: cabem em cima do GPS
	pontos.add_theme_constant_override("line_spacing", -6)
	hud.add_child(pontos)
	var gps := Control.new() # minimapa (scripts/minimapa.gd); scripts/jogo.gd liga no mapa e na moto
	gps.name = "Minimapa"
	gps.set_script(load("res://scripts/minimapa.gd"))
	gps.position = Vector2(24, 155)
	gps.size = Vector2(210, 210)
	hud.add_child(gps)
	var grau := Label.new() # avisos e combo (scripts/pontos.gd)
	grau.name = "Grau"
	grau.set_anchors_preset(Control.PRESET_CENTER_TOP)
	grau.offset_left = -300
	grau.offset_right = 300
	grau.offset_top = 20
	grau.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_estilo_texto(grau, 40)
	hud.add_child(grau)

	# joystick (addon Virtual Joystick DX): lados viram, puxar pra trás dá grau, empurrar dá grau de frente
	var js := Control.new()
	js.name = "Joystick"
	js.set_script(load(JOYSTICK))
	js.set("joystick_radius", 100.0)
	js.set("thumb_radius", 40.0)
	js.set("joystick_mode", 1) # DYNAMIC: aparece onde o dedo tocar na metade esquerda
	js.set("action_left", &"esquerda")
	js.set("action_right", &"direita")
	js.set("action_up", &"grau_frente")
	js.set("action_down", &"grau_tras")
	js.set("tex_joystick_base", load("res://icons/analogico_base.png")) # tools/icones_hud.py: mesma identidade dos botões
	js.set("tex_joystick_thumb", load("res://icons/analogico_botao.png"))
	js.set("tex_joystick_thumb_pressed", load("res://icons/analogico_botao_apertado.png"))
	js.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	js.offset_left = 70
	js.offset_top = -280
	js.offset_right = 270
	js.offset_bottom = -80
	hud.add_child(js)

	var direita := Control.new()
	direita.name = "CantoDireito"
	direita.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	direita.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(direita)
	# polegar direito: arco em volta do acelerador (freio ao lado, marchas logo acima, em "Marchas")
	_botao(direita, "Acelerar", "acelerar", Vector2(-250, -250), 210, "ACELERAR", "res://icons/acelerar.png")
	_botao(direita, "Freio", "frear", Vector2(-410, -170), 140, "FREIO", "res://icons/freio.png")
	_botao(direita, "Superman", "superman", Vector2(-125, -380), 110, "SUPER\nMAN", "res://icons/superman.png") # tools/icones_hud.py
	_botao(direita, "CorteGiro", "cortar_giro", Vector2(-540, -150), 110, "CORTAR\nGIRO", "res://icons/cortar_giro.png")

	# setas (opção do menu, scripts/opcoes.gd): no lugar do joystick, só as setas pra virar (grau e RL só no analógico);
	# scripts/jogo.gd deixa só um dos dois
	var setas := Control.new()
	setas.name = "Setas"
	setas.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	setas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(setas)
	_botao(setas, "Esquerda", "esquerda", Vector2(30, -195), 160, "<", "res://icons/seta_esquerda.png")
	_botao(setas, "Direita", "direita", Vector2(200, -195), 160, ">", "res://icons/seta_direita.png")
	# câmbio manual (opção do menu)
	var marchas := Control.new()
	marchas.name = "Marchas"
	marchas.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	marchas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(marchas)
	_botao(marchas, "Sobe", "marcha_cima", Vector2(-255, -385), 110, "MARCHA\n+", "res://icons/marcha_sobe.png") # tools/icones_hud.py
	_botao(marchas, "Desce", "marcha_baixo", Vector2(-395, -320), 110, "MARCHA\n−", "res://icons/marcha_desce.png")
	# dinheiro (scripts/carteira.gd) e aviso de multa
	var dinheiro := Label.new()
	dinheiro.name = "Dinheiro"
	dinheiro.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	dinheiro.offset_left = -600
	dinheiro.offset_right = -250
	dinheiro.offset_top = 36
	dinheiro.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_estilo_texto(dinheiro, 36)
	hud.add_child(dinheiro)
	var multa := Label.new()
	multa.name = "Multa"
	multa.set_anchors_preset(Control.PRESET_CENTER_TOP)
	multa.offset_left = -360
	multa.offset_right = 360
	multa.offset_top = 90
	multa.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	multa.add_theme_color_override("font_color", Color("#f92307")) # vermelho da bandeira
	_estilo_texto(multa, 40)
	hud.add_child(multa)

	var jogadores := Label.new() # multijogador: seu número, quantos na partida e o IP pra quem for entrar
	jogadores.name = "Jogadores"
	jogadores.visible = false
	jogadores.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	jogadores.offset_left = -400
	jogadores.offset_right = 400
	jogadores.offset_top = -44
	jogadores.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_estilo_texto(jogadores, 24)
	hud.add_child(jogadores)

	var grande := Control.new() # mapa grande com rota (scripts/mapa_tela.gd), por cima de tudo
	grande.name = "MapaGrande"
	grande.set_script(load("res://scripts/mapa_tela.gd"))

	var topo := Control.new()
	topo.name = "CantoSuperior"
	topo.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	topo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(topo)
	_botao(topo, "Camera", "camera", Vector2(-116, 14), 100, "CÂMERA", "res://icons/camera.png")
	_botao(topo, "Menu", "ui_cancel", Vector2(-226, 14), 100, "MENU", "res://icons/menu.png") # scripts/jogo.gd volta pro menu
	hud.add_child(grande)
	return hud


# ---------- ajudantes ----------

func _mat(cor: Color, metal := 0.0, rugosidade := 0.8, brilho := 0.0, verniz := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = cor
	mat.metallic = metal
	mat.roughness = rugosidade
	if brilho > 0.0:
		mat.emission_enabled = true
		mat.emission = cor
		mat.emission_energy_multiplier = brilho
	if verniz: # pintura automotiva
		mat.clearcoat_enabled = true
		mat.clearcoat = 1.0
		mat.clearcoat_roughness = 0.05
	return mat


## Material de textura de foto (texturas/<nome>/) sem precisar de UV: projeção nos 3 eixos da própria peça.
func _foto_mat(nome: String, tom: Color, escala: float, metal := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tom
	mat.albedo_texture = load("res://texturas/%s/cor.jpg" % nome)
	mat.normal_enabled = true
	mat.normal_texture = load("res://texturas/%s/normal.jpg" % nome)
	if ResourceLoader.exists("res://texturas/%s/rugosidade.jpg" % nome):
		mat.roughness_texture = load("res://texturas/%s/rugosidade.jpg" % nome)
	mat.metallic = metal
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(escala, escala, escala)
	return mat


## Troca os materiais lisos da moto do Blender por materiais de foto e pintura com verniz (pelo nome do material).
func _materiais_moto(v: Node3D) -> void:
	var trocas := {
		borracha = _foto_mat("borracha", Color(0.55, 0.55, 0.55), 9.0),
		banco = _foto_mat("couro", Color(0.55, 0.55, 0.55), 6.0),
		plastico = _foto_mat("plastico", Color(0.7, 0.7, 0.7), 7.0),
		preto_fosco = _foto_mat("plastico", Color(0.55, 0.55, 0.55), 7.0),
		motor_preto = _foto_mat("metal_escovado", Color(0.13, 0.13, 0.14), 6.0, 0.7),
		aluminio = _foto_mat("metal_escovado", Color(0.95, 0.95, 0.97), 6.0, 1.0),
		aco = _foto_mat("metal_escovado", Color(0.8, 0.8, 0.82), 8.0, 1.0),
		vinho = _mat(Color(0.6, 0.012, 0.018), 0.2, 0.2, 0.0, true), # vermelho Maceió sólido com verniz (reflete o céu)
		prata = _mat(Color(0.72, 0.73, 0.75), 0.8, 0.25, 0.0, true),
		preto_brilho = _mat(Color(0.015, 0.015, 0.017), 0.0, 0.12, 0.0, true),
		cromado = _mat(Color(0.97, 0.97, 0.98), 1.0, 0.04),
	}
	for mi in v.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var atual: Material = mi.mesh.surface_get_material(i)
			if atual and trocas.has(atual.resource_name):
				mi.set_surface_override_material(i, trocas[atual.resource_name])


func _peca(pai: Node, nome: String, mesh: Mesh, mat: Material, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nome
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	pai.add_child(mi, true)
	return mi


## Junta as peças irmãs de mesmo material numa malha só: bem menos chamadas de desenho no celular.
## Peças com filhos, sem ArrayMesh (barras do giro, que piscam), com sombra diferente ou do modelo importado ficam separadas.
func _mesclar(no: Node) -> void:
	for filho in no.get_children():
		_mesclar(filho)
	var grupos := {}
	for filho in no.get_children():
		if filho is MeshInstance3D and filho.get_child_count() == 0 and filho.mesh is ArrayMesh \
				and filho.material_override != null and filho.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			grupos.get_or_add(filho.material_override, []).append(filho)
	for mat in grupos:
		var pecas: Array = grupos[mat]
		if pecas.size() < 2:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in pecas:
			st.append_from(p.mesh, 0, p.transform)
		var junto := MeshInstance3D.new()
		junto.name = "Pecas"
		junto.mesh = st.commit()
		junto.material_override = mat
		no.add_child(junto, true)
		for p in pecas:
			no.remove_child(p)
			p.free()


## Contorno (z, y) a partir de números em sequência: z0, y0, z1, y1, ...
func _c(numeros: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(0, numeros.size(), 2):
		pts.append(Vector2(numeros[i], numeros[i + 1]))
	return pts


func _texto(pai: Node, nome: String, texto: String, tamanho: int, pixel: float, cor: Color) -> Label3D:
	var l := Label3D.new()
	l.name = nome
	l.text = texto
	l.font_size = tamanho
	l.pixel_size = pixel
	l.modulate = cor
	l.outline_size = 0
	l.double_sided = false
	pai.add_child(l, true)
	return l


## Letreiro do HUD: Shrikhand amarela com contorno azul-noite (variação "Titulo" de identidade/tema.tres).
func _estilo_texto(l: Label, tamanho: int) -> void:
	l.theme_type_variation = "Titulo"
	l.add_theme_font_size_override("font_size", tamanho)


## Botão de toque redondo de `tamanho` px: com `icone` (PNG redondo, sem fundo, de icons/) a imagem é o botão;
## sem ícone, círculo claro com o texto no meio.
func _botao(pai: Node, nome: String, acao: String, pos: Vector2, tamanho: int, texto: String, icone := "") -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.92, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	var circulo := GradientTexture2D.new()
	circulo.gradient = grad
	circulo.width = tamanho
	circulo.height = tamanho
	circulo.fill = GradientTexture2D.FILL_RADIAL
	circulo.fill_from = Vector2(0.5, 0.5)
	circulo.fill_to = Vector2(0.5, 0.0)
	var b := TouchScreenButton.new()
	b.name = nome
	b.action = acao
	b.texture_normal = circulo
	b.position = pos
	b.passby_press = true # dá pra arrastar o dedo de um botão pro outro
	if icone != "":
		var imagem: Texture2D = load(icone)
		b.texture_normal = imagem
		b.texture_pressed = load(icone.replace(".png", "_apertado.png")) # disco amarelo ao tocar (tools/identidade.py)
		b.scale = Vector2.ONE * tamanho / imagem.get_width()
		pai.add_child(b)
		return
	if texto in ["<", ">"]: # seta desenhada (a fonte padrão não tem o caractere)
		var s := 1.0 if texto == ">" else -1.0
		var seta := Polygon2D.new()
		var m := tamanho * 0.5
		seta.polygon = PackedVector2Array([Vector2(m + s * m * 0.42, m), Vector2(m - s * m * 0.3, m - m * 0.42), Vector2(m - s * m * 0.3, m + m * 0.42)])
		seta.color = Color(1, 1, 1, 0.9)
		b.add_child(seta)
		pai.add_child(b)
		return
	var l := Label.new()
	l.text = texto
	l.size = Vector2(tamanho, tamanho)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_estilo_texto(l, 24 if tamanho < 150 else 28)
	b.add_child(l)
	pai.add_child(b)


func _salvar(raiz: Node, caminho: String) -> void:
	_dar_dono(raiz, raiz)
	var cena := PackedScene.new()
	var erro := cena.pack(raiz)
	assert(erro == OK, "falha ao empacotar %s" % caminho)
	erro = ResourceSaver.save(cena, caminho)
	assert(erro == OK, "falha ao salvar %s" % caminho)
	print("salvo: ", caminho)


func _dar_dono(no: Node, raiz: Node) -> void:
	for filho in no.get_children():
		filho.owner = raiz
		if filho.scene_file_path.is_empty(): # cena instanciada (moto) guarda os próprios filhos
			_dar_dono(filho, raiz)
