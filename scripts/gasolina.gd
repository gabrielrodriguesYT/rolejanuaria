extends Node
## Gasolina: cada moto tem o tanque de verdade vezes 2 e gasta pelos km rodados no consumo de verdade (km/l), mais
## acelerando forte e em alta velocidade. Vazio, o motor morre (scripts/moto.gd sem_gasolina) e só anda no embalo.
## Abastece parado em qualquer posto da cidade (os postos de dados/januaria/estabelecimentos.json): o botão
## Abastecer enche o tanque (ou o que o dinheiro der). O que tem em cada tanque fica em user://gasolina.cfg.

const E := preload("res://scripts/estilo.gd")
static var ARQUIVO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "gasolina.cfg"
const PRECO := {gasolina = 6.37, diesel = 7.19} # R$/litro: gasolina média ANP em MG e diesel S10 média Brasil (semana 29/11-05/12/2026)
const PERTO_DO_POSTO := 22.0 # m do meio do posto
# tanque de verdade (litros) e consumo médio de verdade (km/l); no jogo o tanque é o dobro
const DADOS := {
	cg160 = [14.0, 40.0], bros = [12.0, 35.0], twister = [14.1, 30.0], r15 = [11.0, 37.0], concept = [17.7, 25.0],
	xj6 = [17.3, 19.0], gsx = [16.0, 18.0], z900 = [17.0, 17.0], mt09 = [14.0, 18.0], africa = [18.8, 20.0],
	gs = [30.0, 19.0], s1000rr = [16.5, 15.0], zx10r = [17.0, 15.0], zx6r = [17.0, 17.0], cbr600 = [18.1, 17.0],
	cbr1000 = [16.1, 14.0], ducati = [16.0, 14.0], h2r = [17.0, 9.0], motogp = [22.0, 5.0],
	hilux = [80.0, 10.0], m4 = [120.0, 3.0],
}

var moto: Node3D
var a_pe: Node3D # scripts/a_pe.gd: a pé não abastece
var mapa: Node3D
var carteira: Node
var litros := 0.0
var _nome := ""
var _postos: Array[Vector2] = []
var _cfg := ConfigFile.new()
var _barra: ProgressBar
var _rotulo: Label
var _abastecer: Button
var _gravar := 0.0


func montar(m: Node3D, a_moto: Node3D, a_carteira: Node, hud: CanvasLayer) -> void:
	mapa = m
	moto = a_moto
	carteira = a_carteira
	_cfg.load(ARQUIVO)
	for l: Array in mapa.lojas:
		if l[2] == "posto":
			_postos.append(l[0])
	var caixa := VBoxContainer.new()
	caixa.position = Vector2(262, 160) # do lado do minimapa (embaixo fica o analógico)
	caixa.add_theme_constant_override("separation", 2)
	hud.add_child(caixa)
	_rotulo = Label.new()
	_rotulo.add_theme_font_size_override("font_size", 16)
	_rotulo.add_theme_constant_override("outline_size", 6)
	caixa.add_child(_rotulo)
	_barra = ProgressBar.new()
	_barra.custom_minimum_size = Vector2(150, 8)
	_barra.show_percentage = false
	_barra.max_value = 1.0
	caixa.add_child(_barra)
	_abastecer = Button.new()
	_abastecer.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_abastecer.offset_left = -190
	_abastecer.offset_right = 190
	_abastecer.offset_top = -170
	_abastecer.offset_bottom = -104
	_abastecer.add_theme_font_size_override("font_size", 22)
	_abastecer.pressed.connect(_encher)
	_abastecer.visible = false
	hud.add_child(_abastecer)


func tanque() -> float:
	return DADOS.get(moto.moto_nome, [14.0, 30.0])[0] * 2.0


func km_por_litro() -> float:
	return DADOS.get(moto.moto_nome, [14.0, 30.0])[1]


func preco() -> float:
	return PRECO.diesel if moto.moto_nome == "hilux" else PRECO.gasolina


func _process(delta: float) -> void:
	if moto == null:
		return
	if moto.moto_nome != _nome: # trocou de moto: cada uma tem o seu tanque (moto nova vem cheia)
		_guardar()
		_nome = moto.moto_nome
		litros = _cfg.get_value("tanque", _nome, tanque())
	var v: float = absf(moto.velocidade)
	var fator: float = 0.75 + 0.45 * moto.acelerador + 0.6 * pow(v / maxf(moto.vel_max, 1.0), 2.0)
	litros = maxf(litros - v * delta / 1000.0 / km_por_litro() * fator, 0.0)
	moto.sem_gasolina = litros <= 0.0
	_gravar -= delta
	if _gravar <= 0.0:
		_gravar = 10.0
		_guardar()
	var cheio := litros / tanque()
	_barra.value = cheio
	_barra.modulate = E.ALERTA if cheio < 0.1 else Color.WHITE
	_rotulo.text = ("SEM GASOLINA" if litros <= 0.0 else ("Reserva · " if cheio < 0.1 else "") + "%.1f L · %d km" % [litros, roundi(litros * km_por_litro())])
	var falta := tanque() - litros
	_abastecer.visible = not (a_pe and a_pe.ativo) and v < 2.0 and falta > 0.3 and no_posto()
	if _abastecer.visible:
		var pode := minf(falta, maxf(carteira.saldo, 0.0) / preco())
		_abastecer.text = "Abastecer %.1f L · %s" % [pode, carteira.reais(pode * preco())] if pode > 0.1 else "Sem dinheiro pra gasolina"
		_abastecer.disabled = pode <= 0.1


func no_posto() -> bool:
	var p := Vector2(moto.global_position.x, moto.global_position.z)
	for q in _postos:
		if q.distance_to(p) < PERTO_DO_POSTO:
			return true
	return false


## O posto mais perto (pro GPS quando está na reserva).
func posto_mais_perto() -> Vector2:
	var p := Vector2(moto.global_position.x, moto.global_position.z)
	var melhor := Vector2.INF
	for q in _postos:
		if q.distance_to(p) < melhor.distance_to(p):
			melhor = q
	return melhor


func _encher() -> void:
	var pode := minf(tanque() - litros, maxf(carteira.saldo, 0.0) / preco())
	if pode <= 0.1:
		return
	litros += pode
	carteira.pagar(pode * preco())
	carteira._avisar("Abasteceu %.1f L\n-%s" % [pode, carteira.reais(pode * preco())], E.TEXTO)
	_guardar()


func _guardar() -> void:
	if _nome == "":
		return
	_cfg.set_value("tanque", _nome, litros)
	_cfg.save(ARQUIVO)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PREDELETE]:
		_guardar()
