extends Node3D
## Passagens entre as cidades: pórticos nas rodovias (marcos portal_<cidade> de tools/osm/preparar_regiao.py):
## Januária tem portal_bonito (LMG-604, ~2 km antes de Bonito) e portal_maria (BR-135, saindo da ponte do São Francisco);
## Bonito e Pedras de Maria da Cruz têm portal_janu. Depois deles a estrada tem parede invisível (FLAG_FORA em
## scripts/mapa.gd); parado perto, o botão troca de mapa pela tela de carregamento.

const E := preload("res://scripts/estilo.gd")
const Mapa := preload("res://scripts/mapa.gd")
const PERTO := 30.0
const JOGO := "res://cenas/jogo.scn"

var mapa: Node3D
var moto: Node3D
var a_pe: Node3D
const CIDADES := {bonito = "Bonito de Minas", januaria = "Januária", maria = "Pedras de Maria da Cruz"}
const DESTINO := {portal_bonito = "bonito", portal_janu = "januaria", portal_maria = "maria"}

var _portais := {} # destino -> ponto
var _destino := ""
var _botao: Button
var trabalhos: Node # o trabalho em andamento vai junto pra outra cidade


func montar(m: Node3D, a_moto: Node3D, hud: CanvasLayer) -> void:
	mapa = m
	moto = a_moto
	for nome: String in DESTINO:
		if mapa.marcos.has(nome):
			var p: Array = mapa.marcos[nome]
			_portais[DESTINO[nome]] = Vector2(p[0], p[1])
			var arco := Node3D.new()
			add_child(arco)
			_porticao(arco, p, CIDADES[DESTINO[nome]].to_upper())
	if _portais.is_empty():
		return
	_botao = Button.new()
	_botao.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_botao.offset_left = -210
	_botao.offset_right = 210
	_botao.offset_top = -250
	_botao.offset_bottom = -184
	_botao.add_theme_font_size_override("font_size", 22)
	_botao.pressed.connect(_ir)
	_botao.visible = false
	hud.add_child(_botao)


## Pórtico de concreto atravessando a pista, com o nome do outro lado.
func _porticao(no: Node3D, p: Array, texto: String) -> void:
	var y: float = mapa.altura(p[0], p[1])
	no.position = Vector3(p[0], y, p[1])
	no.rotation.y = p[3]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.83, 0.78)
	for s in [-1.0, 1.0]:
		var pilar := MeshInstance3D.new()
		var caixa := BoxMesh.new()
		caixa.size = Vector3(0.8, 6.0, 0.8)
		pilar.mesh = caixa
		pilar.material_override = mat
		pilar.position = Vector3(s * 7.0, 3.0, 0.0)
		no.add_child(pilar)
		mapa.parede(p[0] + cos(p[3]) * s * 7.0, p[1] - sin(p[3]) * s * 7.0, p[3], 0.4, 0.4)
	var viga := MeshInstance3D.new()
	var v := BoxMesh.new()
	v.size = Vector3(15.0, 1.4, 0.6)
	viga.mesh = v
	viga.material_override = mat
	viga.position = Vector3(0.0, 6.4, 0.0)
	no.add_child(viga)
	for lado in [0.31, -0.31]: # o nome nas duas faces
		var l := Label3D.new()
		l.text = texto
		l.font_size = 96
		l.pixel_size = 0.01
		l.modulate = Color(0.1, 0.35, 0.15)
		l.outline_size = 0
		l.position = Vector3(0.0, 6.4, lado)
		l.rotation.y = 0.0 if lado > 0.0 else PI
		no.add_child(l)


func _process(_delta: float) -> void:
	if _botao == null:
		return
	var aqui := Vector2(moto.global_position.x, moto.global_position.z)
	_destino = ""
	for d: String in _portais:
		if aqui.distance_to(_portais[d]) < PERTO:
			_destino = d
	_botao.visible = _destino != "" and not get_node("/root/Rede").ativo and not (a_pe and a_pe.ativo)
	if _botao.visible:
		_botao.text = ("Ir para " if _destino == "januaria" else "Entrar em ") + CIDADES[_destino]


## Ponto do pórtico que leva (direto ou passando por Januária) até `cidade`.
func caminho_pra(cidade: String) -> Vector2:
	return _portais.get(cidade, _portais.get("januaria", Vector2.INF))


func _ir() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("moto", "regiao", _destino) # sem posição: o mapa novo começa no portal dele (Mapa.inicio)
	cfg.save(Mapa.POSICAO)
	Mapa.veio_de = Mapa.regiao
	Mapa.regiao = _destino
	if trabalhos:
		trabalhos.levar()
	get_node("/root/Carregamento").ir(JOGO)
