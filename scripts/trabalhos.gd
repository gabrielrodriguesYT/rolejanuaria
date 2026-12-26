extends Node3D
## Os trabalhos do celular (scripts/celular.gd): cada app vira um trabalho com GPS (mapa.tracar_rota) e uma coluna
## de luz no lugar. Começa ganhando pouco (entregas, mototáxi) e paga mais conforme a moto (a cavalaria, Moto.cv):
## - Entregas: busca o pedido num lugar de comida de verdade (dados/januaria/estabelecimentos.json) e leva numa casa.
## - Mototáxi: passageiro na garupa (caiu, perdeu a corrida).
## - Expressa: encomenda com prazo; as faixas que pagam mais pedem moto mais rápida.
## - Frete: só com a Hilux (a carga vai na caçamba, dá pra ver). Paga bem pra compensar o carro; cada batida forte
##   avaria a carga e tira 20% (perdeu mais da metade, acabou o frete). Vale em qualquer cidade.
## - Carreta: só com o caminhão, só viagem longa (40 km ou mais: de uma cidade pra outra). Vai buscar o semirreboque
##   no lugar da carga, engata e leva; tombou 4 vezes, a carga estragou (scripts/caminhao.gd).
## - Racha: aposta contra uma moto pelas ruas até a chegada; ganha o dobro.
## - Contatos: encomenda suspeita (a polícia pode desconfiar) e o carro-forte (R$ 6 a 7 mil, 4 estrelas; com moto de
##   menos de 45 cv não tem fuga, scripts/policia.gd impossivel_fugir).
## Trocando de cidade pelo pórtico (scripts/portal.gd), entregas, expressa, encomenda e frete vão junto (levar());
## com o destino em outra cidade, o GPS leva até o pórtico. O frete pode ser de uma cidade pra outra.
## A missão (as de LEVA) fica salva em user://trabalho.cfg: fechou o jogo, continua de onde parou. O botão Cancelar
## missão fica no HUD; trocar de veículo cancela qualquer missão.
## Multijogador: terminar com outro jogador a até 40 m paga 30% a mais (cada um faz o seu; juntos rende mais).

const E := preload("res://scripts/estilo.gd")
const Moto := preload("res://scripts/moto.gd")
const Pessoa := preload("res://scripts/pessoa.gd")
const Condutor := preload("res://scripts/condutor.gd")
const Icones := preload("res://scripts/icones_mapa.gd")
const Mapa := preload("res://scripts/mapa.gd")
const Portal := preload("res://scripts/portal.gd")
const CHEGOU := 14.0 # m do ponto na rua
const JUNTOS := 40.0
const BONUS_JUNTOS := 1.3
const EXPRESSA := [[14.0, 50.0, 40.0, 12.0], [45.0, 70.0, 80.0, 20.0], [115.0, 95.0, 150.0, 35.0]] # cv mín., km/h média, base, por km
const RACHA := [[14.0, 100.0, 115.0, 15], [18.0, 500.0, 160.0, 25], [70.0, 2000.0, 215.0, 90], [118.0, 6000.0, 280.0, 165]] # cv mín., aposta, final e cv do rival
const CV_FUGA := 45.0 # carro-forte: moto mais fraca que isso não escapa
const SUSPEITA := [800.0, 1600.0, 2800.0]
const ESPERA_CARRO_FORTE := 600.0
## carga, onde busca (ramos de loja; vazio = numa casa), cor das caixas, quanto paga a mais
const FRETE := [["Sacos de cimento", ["loja"], Color(0.62, 0.62, 0.6), 1.0], ["Engradados de bebida", ["mercado", "comida"], Color(0.85, 0.55, 0.1), 1.2],
	["Ração e adubo", ["loja", "mercado"], Color(0.25, 0.45, 0.25), 1.3], ["Mudança", [], Color(0.55, 0.4, 0.26), 1.6]]
## carga da carreta, quanto paga a mais (a base vai de R$ 1.000 a 40 km a R$ 4.300 a 62 km; teto R$ 7.300)
const CARRETA := [["Grãos (soja e milho)", 1.0], ["Cimento ensacado", 1.1], ["Bebidas", 1.25], ["Eletrodomésticos", 1.45], ["Mudança completa", 1.7]]
const TOMBOS := 4
const CACAMBA := Vector3(0.0, 0.98, 1.65) # meio do piso da caçamba da Hilux (modelos/carros/hilux.json: eixo traseiro em z 1,54)
const LEVA := ["entrega", "expressa", "suspeita", "frete", "carreta"] # sobrevivem à troca de cidade (só pontos no mapa, sem gente junto)
const KM_ATE_JANUARIA := {januaria = 0.0, bonito = 48.0, maria = 14.0} # pela estrada, de centro a centro (aprox.)
static var SALVO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "trabalho.cfg"
const DUPLA := ["entrega", "expressa", "suspeita"] # trabalhos que o parceiro pode pegar junto (mesmo lugar, mesmo pagamento)

var mapa: Node3D
var moto: Node3D
var a_pe: Node3D
var carteira: Node
var policia: Node3D
var transito: Node3D
var celular: Control
var outros := {}
var _job := {} # trabalho em andamento
var _rng := RandomNumberGenerator.new()
var _marca: MeshInstance3D
var _rotulo: Label
var _acao: Button
var _proximo_carro_forte := 0.0
var portal: Node3D
var caminhao: Node3D
var _cancelar: Button
var _salvar_em := 0.0
var _convites := {} # id do jogador -> trabalho que ele pegou (o app Dupla mostra)


func montar(m: Node3D, a_moto: Node3D, o_a_pe: Node3D, a_carteira: Node, a_policia: Node3D, t: Node3D, cel: Control, hud: CanvasLayer, os_outros: Dictionary) -> void:
	mapa = m
	moto = a_moto
	a_pe = o_a_pe
	carteira = a_carteira
	policia = a_policia
	transito = t
	celular = cel
	outros = os_outros
	_rng.randomize()
	policia.fugiu.connect(_fugiu)
	caminhao.tombou.connect(_tombou)
	if Mapa.trabalho_levado.is_empty() and not get_node("/root/Rede").ativo: # abriu o jogo: a missão que estava fazendo
		var cfg := ConfigFile.new()
		if cfg.load(SALVO) == OK and (cfg.get_value("missao", "job", {}) as Dictionary).get("tipo", "") in LEVA:
			Mapa.trabalho_levado = cfg.get_value("missao", "job")
	if not Mapa.trabalho_levado.is_empty():
		_job = Mapa.trabalho_levado
		Mapa.trabalho_levado = {}
		_seguir.call_deferred()
	policia.preso.connect(_preso)
	_marca = MeshInstance3D.new()
	var cil := CylinderMesh.new()
	cil.top_radius = 1.6
	cil.bottom_radius = 1.6
	cil.height = 40.0
	cil.cap_top = false
	cil.cap_bottom = false
	_marca.mesh = cil
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(E.VERDE, 0.35)
	_marca.material_override = mat
	_marca.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marca.visible = false
	add_child(_marca)
	_rotulo = Label.new()
	_rotulo.position = Vector2(262, 196)
	_rotulo.add_theme_font_size_override("font_size", 18)
	_rotulo.add_theme_constant_override("outline_size", 6)
	hud.add_child(_rotulo)
	_cancelar = Button.new()
	_cancelar.position = Vector2(262, 226)
	_cancelar.text = "Cancelar missão"
	_cancelar.add_theme_font_size_override("font_size", 16)
	_cancelar.visible = false
	_cancelar.pressed.connect(cancelar)
	hud.add_child(_cancelar)
	_acao = Button.new()
	_acao.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_acao.offset_left = -190
	_acao.offset_right = 190
	_acao.offset_top = -250
	_acao.offset_bottom = -184
	_acao.add_theme_font_size_override("font_size", 22)
	_acao.visible = false
	_acao.button_down.connect(_segurar.bind(true))
	_acao.button_up.connect(_segurar.bind(false))
	hud.add_child(_acao)
	celular.registrar("entregas", "Entregas", Icones.GARFO, _app_entregas)
	celular.registrar("mototaxi", "Mototáxi", Icones.MOTO, _app_mototaxi)
	celular.registrar("expressa", "Expressa", Icones.SACOLA, _app_expressa)
	celular.registrar("frete", "Frete", Icones.FERRAMENTAS, _app_frete)
	celular.registrar("carreta", "Carreta", Icones.ONIBUS, _app_carreta)
	celular.registrar("racha", "Racha", Icones.BANDEIRA, _app_racha)
	celular.registrar("contatos", "Contatos", Icones.CHAVE, _app_contatos)
	if get_node("/root/Rede").ativo:
		celular.registrar("dupla", "Dupla", Icones.MAIS, _app_dupla)


func _segurar(sim: bool) -> void:
	if not _job.is_empty():
		_job.segurando = sim


# ---------- lugares ----------

func _eu() -> Vector2:
	var p: Vector3 = policia.jogador()
	return Vector2(p.x, p.z)


## O ponto da rua mais perto (o GPS chega nele; casa e loja ficam do lado).
func _na_rua(q: Vector2) -> Vector2:
	var g: AStar2D = mapa._grafo
	return g.get_point_position(g.get_closest_point(q))


## Comprimento (m) pelas ruas.
func _pelas_ruas(a: Vector2, b: Vector2) -> float:
	var g: AStar2D = mapa._grafo
	var pts := g.get_point_path(g.get_closest_point(a), g.get_closest_point(b))
	var d := 0.0
	for i in range(1, pts.size()):
		d += pts[i - 1].distance_to(pts[i])
	return d


func _loja(ramos: Array, perto_de: Vector2, raio: float) -> Array:
	var boas: Array = mapa.lojas.filter(func(l: Array) -> bool: return l[2] in ramos and (l[0] as Vector2).distance_to(perto_de) < raio)
	if boas.is_empty():
		boas = mapa.lojas.filter(func(l: Array) -> bool: return l[2] in ramos)
	if boas.is_empty(): # Bonito e Maria da Cruz: pouco comércio de cada ramo; vale uma casa do centro
		return [_casa(perto_de, 50.0, minf(raio, 800.0)), "Comércio de " + Portal.CIDADES[Mapa.regiao], ramos[0]]
	return boas[_rng.randi() % boas.size()]


## Uma casa (não posto) entre `de` e `ate` m de `q`.
func _casa(q: Vector2, de: float, ate: float) -> Vector2:
	var n: int = mapa.casas.size() / mapa.CC
	var melhor := q + Vector2.from_angle(_rng.randf() * TAU) * ate
	for t in 60:
		var i := _rng.randi() % n
		if int(mapa.casas[i * mapa.CC + 7]) == 6:
			continue
		var c := Vector2(mapa.casas[i * mapa.CC], mapa.casas[i * mapa.CC + 1])
		var d := c.distance_to(q)
		if d > de and d < ate:
			return c
	return melhor


func _tier() -> float:
	return Moto.cv(moto.moto_nome)


# ---------- andamento ----------

## Guarda o trabalho pra continuar na cidade nova (o pórtico chama antes de recarregar a cena).
func levar() -> void:
	if _job.get("tipo", "") in LEVA:
		Mapa.trabalho_levado = _guardavel()
		_salvar()


## O trabalho sem os nós (caixas na caçamba), pra levar pra outra cena ou gravar.
func _guardavel() -> Dictionary:
	var j := _job.duplicate()
	j.erase("caixas")
	j.vel = 0.0 # o mapa novo começa parado: não é batida
	return j


func _salvar() -> void:
	var cfg := ConfigFile.new()
	if _job.get("tipo", "") in LEVA:
		cfg.set_value("missao", "job", _guardavel())
	cfg.save(SALVO)


## Trabalho que veio de outra cidade: refaz a carga e o GPS (destino daqui: sorteia a casa agora).
func _seguir() -> void:
	_job.vel = 0.0
	_job.veiculo = _job.get("veiculo", moto.moto_nome)
	if _job.get("suspeita", false):
		policia.carga_suspeita = true
	if _job.tipo == "frete" and _job.etapa == "levar":
		_job.caixas = _caixas(_job.cor)
	if _job.tipo == "carreta":
		if _job.etapa == "levar":
			caminhao.engatar()
		elif _job.cidade == Mapa.regiao:
			caminhao.estacionar(_job.alvo, _job.rumo)
	if _job.cidade != Mapa.regiao:
		_ir_cidade(_job.cidade, _job.nome_alvo)
	elif _job.get("sortear", false):
		_job.erase("sortear")
		_job.destino = _casa(_eu(), 500.0, 2500.0)
		_ir(_job.destino, _job.nome_alvo)
	else:
		_ir(_job.alvo, _job.nome_alvo)


## Destino em outra cidade: o GPS vai até o pórtico do caminho.
func _ir_cidade(cidade: String, nome: String) -> void:
	_job.cidade = cidade
	_job.nome_alvo = nome
	_job.alvo = portal.caminho_pra(cidade)
	var p: String = "Pórtico pra " + Portal.CIDADES[cidade]
	mapa.tracar_rota(policia.jogador(), _job.alvo, p)
	_marca.position = Vector3(_job.alvo.x, mapa.altura(_job.alvo.x, _job.alvo.y) + 20.0, _job.alvo.y)
	_marca.visible = true


func _ir(para: Vector2, nome: String) -> void:
	_job.cidade = Mapa.regiao
	_job.alvo = _na_rua(para)
	_job.nome_alvo = nome
	mapa.tracar_rota(policia.jogador(), _job.alvo, nome)
	_marca.position = Vector3(_job.alvo.x, mapa.altura(_job.alvo.x, _job.alvo.y) + 20.0, _job.alvo.y)
	_marca.visible = true


func _comecar(job: Dictionary, primeiro: Vector2, nome: String, convidar := true) -> void:
	_job = job
	if convidar and get_node("/root/Rede").ativo and job.tipo in DUPLA: # os outros podem ir junto no mesmo trabalho
		_convite.rpc({tipo = job.tipo, etapa = job.etapa, titulo = job.titulo, destino = job.destino, pagamento = job.pagamento,
			prazo = job.get("prazo", 0.0), primeiro = primeiro, nome = nome})
	_job.tempo = 0.0
	_job.segurando = false
	_job.veiculo = moto.moto_nome
	_ir(primeiro, nome)
	if celular.aberto:
		celular.alternar()


func _acabar() -> void:
	if _job.has("passageiro"):
		_job.passageiro.queue_free()
	if _job.has("rival"):
		_job.condutor.sair()
		_job.rival.queue_free()
	if _job.has("carro_forte"):
		_job.carro_forte.queue_free()
	if _job.has("caixas"):
		_job.caixas.queue_free()
	if _job.get("tipo", "") == "carreta":
		caminhao.soltar()
	if _job.get("suspeita", false):
		policia.carga_suspeita = false
	if get_node("/root/Rede").ativo and _job.get("tipo", "") in DUPLA:
		_fim_convite.rpc()
	_job = {}
	_salvar() # grava vazio: não volta ao abrir o jogo
	_marca.visible = false
	_acao.visible = false
	mapa.limpar_rota()


func _pagar(valor: float, motivo: String) -> void:
	for id in outros:
		var m: Node3D = outros[id]
		if m.global_position.distance_to(policia.jogador()) < JUNTOS:
			valor *= BONUS_JUNTOS
			motivo += " (em dupla +30%)"
			break
	carteira.ganhar(valor, motivo)


func _falhar(motivo: String) -> void:
	carteira._avisar(motivo, E.ALERTA)
	_acabar()


func cancelar() -> void:
	if _job.is_empty():
		return
	if _job.tipo == "racha" and _job.etapa != "contagem":
		_falhar("Desistiu do racha: perdeu a aposta")
		return
	_falhar("Trabalho cancelado")


func _chegou() -> bool:
	var parado: bool = a_pe.ativo or absf(moto.velocidade) < 3.0
	return _eu().distance_to(_job.alvo) < CHEGOU and parado


func _process(delta: float) -> void:
	if mapa == null:
		return
	_proximo_carro_forte -= delta
	_rotulo.visible = not _job.is_empty()
	_cancelar.visible = not _job.is_empty() and not (_job.tipo == "carro_forte" and _job.etapa == "fugir")
	if _job.is_empty():
		return
	if _job.get("veiculo", moto.moto_nome) != moto.moto_nome:
		_falhar("Trocou de veículo: missão cancelada")
		return
	_salvar_em -= delta
	if _salvar_em <= 0.0:
		_salvar_em = 3.0
		_salvar()
	_job.tempo += delta
	var falta := _eu().distance_to(_job.alvo)
	var linha := "%s · %s" % [_job.titulo, "%d m" % roundi(falta) if falta < 1000.0 else "%.1f km" % (falta / 1000.0)]
	if _job.cidade != Mapa.regiao: # entrega em outra cidade: até lá, só seguir pro pórtico
		_rotulo.text = linha + " · vá pra " + Portal.CIDADES[_job.cidade]
		if _job.tipo == "frete" and moto.moto_nome != "hilux" or _job.tipo == "carreta" and moto.moto_nome != "caminhao":
			_falhar("Trocou de veículo: a carga ficou pra trás")
		return
	match _job.tipo:
		"entrega", "suspeita":
			if _chegou():
				if _job.etapa == "buscar":
					_job.etapa = "levar"
					_job.titulo = "Leve até o cliente" if _job.tipo == "entrega" else "Leve a encomenda (discreto)"
					if _job.tipo == "suspeita":
						_job.suspeita = true
						policia.carga_suspeita = true
					carteira._avisar("Pegou a encomenda", E.TEXTO)
					_ir(_job.destino, "Cliente")
				else:
					var v: float = _job.pagamento
					var nome: String = "Entrega feita" if _job.tipo == "entrega" else "Encomenda entregue"
					_cliente_recebe(_job.destino)
					_acabar()
					_pagar(v, nome)
		"expressa":
			var resta: float = _job.prazo - _job.tempo if _job.etapa == "levar" else 0.0
			if _job.etapa == "levar":
				linha += " · %d s" % ceili(resta)
				if resta <= 0.0:
					_falhar("Expressa: passou do prazo")
					return
			if _chegou():
				if _job.etapa == "buscar":
					_job.etapa = "levar"
					_job.tempo = 0.0
					_job.titulo = "Entregue no prazo"
					_ir(_job.destino, "Entrega expressa")
				else:
					var v: float = _job.pagamento
					_cliente_recebe(_job.destino)
					_acabar()
					_pagar(v, "Expressa no prazo")
		"mototaxi":
			_mototaxi(delta)
		"frete":
			linha = _frete(linha)
		"carreta":
			linha = _carreta(linha)
		"racha":
			linha = _racha(delta, linha)
		"carro_forte":
			linha = _carro_forte(delta, linha)
	if not _job.is_empty():
		_rotulo.text = linha


# ---------- mototáxi ----------

func _mototaxi(_delta: float) -> void:
	var p: Node3D = _job.passageiro
	if _job.etapa == "buscar":
		var rel := Vector3(policia.jogador() - p.global_position)
		p.rotation.y = atan2(-rel.x, -rel.z)
		p.tocar("parado")
		if _chegou() and not a_pe.ativo:
			_job.etapa = "levar"
			_job.titulo = "Leve o passageiro"
			_ir(_job.destino, "Passageiro")
		return
	p.global_transform = moto.banco_garupa()
	p.tocar("sentado")
	if moto.caido:
		_falhar("O passageiro caiu: corrida perdida")
	elif a_pe.ativo and _eu().distance_to(_job.alvo) > CHEGOU:
		_falhar("Largou o passageiro no meio do caminho")
	elif _chegou():
		var v: float = _job.pagamento
		_acabar()
		_pagar(v, "Corrida de mototáxi")


# ---------- racha ----------

func _racha(dt: float, linha: String) -> String:
	if _job.etapa == "contagem":
		var n := 3 - int(_job.tempo)
		if n <= 0:
			_job.etapa = "correndo"
			carteira._avisar("VAI!", E.VERDE)
		return "Racha · %s" % (str(n) if n > 0 else "VAI!")
	# rival pelas ruas, freando nas curvas
	var piloto: RefCounted = _job.condutor
	piloto.dirigir(dt, _job.vmax, 6.5)
	if piloto.bateu or piloto.preso > 3.0: # bateu: retoma a rota de onde está
		piloto.preso = 0.0
		var g: AStar2D = mapa._grafo
		piloto.seguir(g.get_point_path(g.get_closest_point(piloto.p), g.get_closest_point(_job.alvo)))
	var p: Vector2 = piloto.p
	var meu := _eu().distance_to(_job.alvo)
	var dele := p.distance_to(_job.alvo)
	if dele < 12.0:
		_falhar("Perdeu o racha (-%s)" % carteira.reais(_job.aposta))
		return linha
	if meu < CHEGOU + 4.0 and not a_pe.ativo:
		var premio: float = _job.aposta * 2.0
		_acabar()
		_pagar(premio, "Ganhou o racha")
		return linha
	return "Racha · %s · %s" % ["na frente" if meu < dele else "atrás", "%.1f km" % (meu / 1000.0)]


# ---------- carro-forte ----------

func _carro_forte(dt: float, linha: String) -> String:
	if _job.etapa == "ir":
		var perto: bool = a_pe.ativo and a_pe.global_position.distance_to(_job.carro_forte.global_position) < 7.0
		_acao.visible = perto
		_acao.text = "Segure para assaltar (%d%%)" % roundi(_job.assalto / 3.0 * 100.0)
		if perto and _job.segurando:
			_job.assalto += dt
			if _job.assalto >= 3.0:
				_job.etapa = "fugir"
				_job.saque = roundf(_rng.randf_range(6000.0, 7000.0))
				_acao.visible = false
				_marca.visible = false
				mapa.limpar_rota()
				policia.subir(4, "Assalto ao carro-forte!")
				policia.impossivel_fugir = _tier() < CV_FUGA
				_job.titulo = "Fuja da polícia com %s" % carteira.reais(_job.saque)
		elif not perto:
			_job.assalto = 0.0
		return "Carro-forte · %s" % ("desça da moto e assalte" if _eu().distance_to(_job.alvo) < 40.0 else linha.get_slice("· ", 1))
	return _job.titulo + (" · sem chance com essa moto" if policia.impossivel_fugir else "")


func _fugiu() -> void:
	if _job.get("tipo", "") == "carro_forte" and _job.etapa == "fugir":
		var v: float = _job.saque
		_acabar()
		_proximo_carro_forte = ESPERA_CARRO_FORTE
		_pagar(v, "Assalto ao carro-forte")


func _preso() -> void:
	if not _job.is_empty():
		_job_perdido()


func _job_perdido() -> void:
	var t: String = _job.tipo
	if t == "carro_forte":
		_proximo_carro_forte = ESPERA_CARRO_FORTE
	_acabar()
	if t in ["carro_forte", "suspeita"]:
		carteira._avisar("A polícia ficou com tudo", E.ALERTA)


func _montar_carro_forte(onde: Vector2, dir: Vector2) -> Node3D:
	var no := Node3D.new()
	var cinza := StandardMaterial3D.new()
	cinza.albedo_color = Color(0.78, 0.8, 0.82)
	var escuro := StandardMaterial3D.new()
	escuro.albedo_color = Color(0.08, 0.09, 0.1)
	for parte: Array in [[Vector3(2.4, 2.4, 4.6), Vector3(0, 1.6, 0.9), cinza], [Vector3(2.3, 1.7, 1.8), Vector3(0, 1.25, -2.3), cinza],
			[Vector3(2.2, 0.7, 0.05), Vector3(0, 1.75, -3.2), escuro]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = parte[0]
		mi.mesh = b
		mi.position = parte[1]
		mi.material_override = parte[2]
		no.add_child(mi)
	for z in [-2.2, 0.0, 2.2]:
		for x in [-1.1, 1.1]:
			var roda := MeshInstance3D.new()
			var c := CylinderMesh.new()
			c.top_radius = 0.48
			c.bottom_radius = 0.48
			c.height = 0.35
			roda.mesh = c
			roda.rotation.z = PI / 2
			roda.position = Vector3(x, 0.48, z)
			roda.material_override = escuro
			no.add_child(roda)
	for lado in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = "CARRO-FORTE"
		l.font_size = 64
		l.pixel_size = 0.006
		l.modulate = Color(0.1, 0.12, 0.2)
		l.outline_size = 0
		l.position = Vector3(1.22 * lado, 1.9, 0.9)
		l.rotation.y = PI * 0.5 * lado
		no.add_child(l)
	add_child(no)
	var em := onde + Vector2(-dir.y, dir.x) * 4.0
	no.position = Vector3(em.x, mapa.altura(em.x, em.y), em.y)
	no.rotation.y = atan2(-dir.x, -dir.y)
	return no


# ---------- telas dos apps ----------

## Com trabalho em andamento, todo app mostra ele e o botão de cancelar.
func _ocupado(c: VBoxContainer) -> bool:
	if _job.is_empty():
		return false
	celular.texto(c, "Em andamento", 17, E.SUAVE)
	celular.texto(c, _job.titulo, 22)
	celular.botao(c, "Mostrar no mapa", func() -> void:
		celular.abrir_app("mapa"))
	if _job.tipo != "carro_forte" or _job.etapa != "fugir":
		celular.botao(c, "Cancelar", func() -> void:
			cancelar()
			celular.alternar())
	return true


func _oferta(c: VBoxContainer, titulo: String, detalhe: String, acao: Callable, pode := true) -> void:
	var b: Button = celular.botao(c, titulo, acao)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not pode
	celular.texto(c, detalhe, 16, E.SUAVE)


func _km(m: float) -> String:
	return "%.1f km" % (m / 1000.0)


func _app_entregas(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	celular.texto(c, "Pedidos perto de você", 17, E.SUAVE)
	for i in 3:
		var loja: Array = _loja(["comida"], _eu(), 1500.0)
		var destino := _casa(loja[0], 500.0, 2600.0)
		var km := (_pelas_ruas(_eu(), loja[0]) * 0.3 + _pelas_ruas(loja[0], destino)) / 1000.0
		var valor := roundf((6.0 + 2.2 * km) * 2.0) / 2.0
		_oferta(c, "%s · %s" % [loja[1], carteira.reais(valor)], "Até o cliente: %s" % _km(_pelas_ruas(loja[0], destino)),
			_comecar.bind({tipo = "entrega", etapa = "buscar", titulo = "Busque em " + loja[1], destino = destino, pagamento = valor}, loja[0], loja[1]))


func _app_mototaxi(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	if not moto.tem_garupa():
		celular.texto(c, "Essa moto não leva garupa.", 19, E.ALERTA)
		return
	celular.texto(c, "Chamadas perto de você", 17, E.SUAVE)
	for i in 3:
		var de := _casa(_eu(), 150.0, 700.0)
		var para := _casa(de, 800.0, 3200.0)
		var km := _pelas_ruas(de, para) / 1000.0
		var valor := roundf((5.0 + 2.5 * km) * 2.0) / 2.0
		_oferta(c, "Passageiro · %s" % carteira.reais(valor), "Corrida de %s, busca a %s" % [_km(km * 1000.0), _km(_eu().distance_to(de))],
			_aceitar_mototaxi.bind(de, para, valor))


func _aceitar_mototaxi(de: Vector2, para: Vector2, valor: float) -> void:
	var gente := Pessoa.new()
	add_child(gente)
	gente.montar(Pessoa.MODELOS[_rng.randi() % Pessoa.MODELOS.size()])
	var q := _na_rua(de)
	var lado := q + Vector2(2.5, 0).rotated(_rng.randf() * TAU)
	gente.global_position = Vector3(lado.x, mapa.altura(lado.x, lado.y), lado.y)
	_comecar({tipo = "mototaxi", etapa = "buscar", titulo = "Busque o passageiro", destino = para, pagamento = valor, passageiro = gente}, de, "Passageiro")


## O cliente sai de casa, vem até o jogador, pega a sacola com as duas mãos e volta (só enfeite: o pagamento já caiu).
func _cliente_recebe(casa: Vector2) -> void:
	var eu := _eu()
	var dir := casa - eu
	dir = dir.normalized() if dir.length() > 1.0 else Vector2.RIGHT.rotated(-moto.rotation.y)
	var de := eu + dir * 5.0
	var ate := eu + dir * 1.1
	var chao := func(q: Vector2) -> Vector3: return Vector3(q.x, mapa.altura(q.x, q.y), q.y)
	var gente := Pessoa.new()
	add_child(gente)
	gente.montar(Pessoa.MODELOS[_rng.randi() % Pessoa.MODELOS.size()])
	gente.global_position = chao.call(de)
	gente.look_at(chao.call(eu), Vector3.UP) # a frente da pessoa é o -Z, como o look_at
	gente.tocar("andar")
	var mao := -1
	for i in gente.esqueleto.get_bone_count():
		if gente.esqueleto.get_bone_name(i).ends_with("RightHand"):
			mao = i
	var na_mao := func() -> Vector3: return (gente.esqueleto.global_transform * gente.esqueleto.get_bone_global_pose(mao)).origin + Vector3.DOWN * 0.16
	var sacola := MeshInstance3D.new() # sacola de papel pardo com a faixa vermelha do app
	var caixa := BoxMesh.new()
	caixa.size = Vector3(0.28, 0.32, 0.18)
	sacola.mesh = caixa
	var papel := StandardMaterial3D.new()
	papel.albedo_color = Color(0.72, 0.55, 0.36)
	sacola.material_override = papel
	var faixa := MeshInstance3D.new()
	var fx := BoxMesh.new()
	fx.size = Vector3(0.285, 0.07, 0.185)
	faixa.mesh = fx
	var vermelho := StandardMaterial3D.new()
	vermelho.albedo_color = Color(0.8, 0.08, 0.06)
	faixa.material_override = vermelho
	sacola.add_child(faixa)
	sacola.visible = false
	add_child(sacola)
	var quem: Node3D = a_pe if a_pe.ativo else moto
	var t := create_tween()
	t.tween_property(gente, "global_position", chao.call(ate), 2.4) # ~1,6 m/s, o passo da animação
	t.tween_callback(func() -> void:
		gente.tocar("pistola_parado", 0.25) # braços esticados pra frente: recebe com as duas mãos
		sacola.global_position = quem.global_position + Vector3.UP * 1.05
		sacola.visible = true)
	t.tween_interval(0.3)
	var inicio := quem.global_position + Vector3.UP * 1.05
	t.tween_method(func(k: float) -> void: sacola.global_position = inicio.lerp(na_mao.call(), k), 0.0, 1.0, 0.45)
	t.tween_callback(func() -> void:
		gente.tocar("andar", 0.3)
		gente.look_at(chao.call(de + dir * 3.0), Vector3.UP)) # vira e volta pra casa
	t.tween_property(gente, "global_position", chao.call(de + dir * 3.0), 4.4)
	t.parallel().tween_method(func(_k: float) -> void: sacola.global_position = na_mao.call(), 0.0, 1.0, 4.4) # a sacola vai na mão
	t.tween_callback(gente.queue_free)
	t.tween_callback(sacola.queue_free)


func _app_expressa(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	celular.texto(c, "Quanto mais forte a moto, maiores as encomendas. Prazo começa quando pega.", 16, E.SUAVE)
	for f: Array in EXPRESSA:
		var pode: bool = _tier() >= f[0]
		var loja: Array = _loja(["loja", "farmacia", "mercado"], _eu(), 1500.0)
		var destino := _casa(loja[0], 1500.0, 4500.0)
		var m := _pelas_ruas(loja[0], destino)
		var valor := roundf(f[2] + f[3] * m / 1000.0)
		var prazo: float = m / (f[1] / 3.6) + 15.0
		_oferta(c, ("%s · %s" % [loja[1], carteira.reais(valor)]) if pode else "Precisa de moto de %d cv" % f[0],
			"%s em %d s" % [_km(m), roundi(prazo)],
			_comecar.bind({tipo = "expressa", etapa = "buscar", titulo = "Pegue em " + loja[1], destino = destino, pagamento = valor, prazo = prazo}, loja[0], loja[1]), pode)


func _app_frete(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	if moto.moto_nome != "hilux":
		celular.texto(c, "Frete só com a Hilux: a carga vai na caçamba.", 19, E.ALERTA)
		return
	celular.texto(c, "Cargas pra levar na caçamba. Bater forte avaria a carga.", 16, E.SUAVE)
	var outras: Array = [] if get_node("/root/Rede").ativo else Portal.CIDADES.keys().filter(func(k: String) -> bool:
		return k != Mapa.regiao and DirAccess.dir_exists_absolute("res://dados/" + k))
	for i in 3 + outras.size():
		var f: Array = FRETE[_rng.randi() % FRETE.size()]
		var de: Vector2
		var nome: String
		if f[1].is_empty():
			de = _casa(_eu(), 200.0, 1500.0)
			nome = "Casa da mudança"
		else:
			var loja: Array = _loja(f[1], _eu(), 1500.0)
			var obras: Array = mapa.lojas.filter(func(l: Array) -> bool: return "constru" in String(l[1]).to_lower() or "materia" in String(l[1]).to_lower())
			if f[0] == "Sacos de cimento" and not obras.is_empty(): # cimento sai da loja de material de construção
				loja = obras[_rng.randi() % obras.size()]
			de = loja[0]
			nome = loja[1]
		var para := _casa(de, 1500.0, 5000.0)
		var km := _pelas_ruas(de, para) / 1000.0
		var cidade: String = Mapa.regiao
		if i >= 3: # pra outra cidade: o km da estrada entre os centros (passando por Januária)
			cidade = outras[i - 3]
			km = KM_ATE_JANUARIA[cidade] + KM_ATE_JANUARIA.get(Mapa.regiao, 0.0) if cidade != "januaria" else KM_ATE_JANUARIA[Mapa.regiao]
		var valor := minf(roundf((1200.0 + 450.0 * km) * f[3] / 10.0) * 10.0, 4900.0) # teto da Hilux
		var leva := _km(km * 1000.0) if cidade == Mapa.regiao else "pra %s (~%d km)" % [Portal.CIDADES[cidade], roundi(km)]
		_oferta(c, "%s · %s" % [f[0], carteira.reais(valor)], "Busca em %s, leva %s" % [nome, leva],
			_comecar.bind({tipo = "frete", etapa = "buscar", titulo = "Carregue: " + f[0], destino = para, pagamento = valor, carga = f[0],
				cor = f[2], inteira = 1.0, vel = 0.0, destino_cidade = cidade}, de, nome))


func _frete(linha: String) -> String:
	if moto.moto_nome != "hilux":
		_falhar("Trocou de carro: o frete ficou pra trás")
		return linha
	var v: float = absf(moto.velocidade)
	if _job.etapa == "levar" and not a_pe.ativo and _job.vel - v > 7.0: # parou de uma vez: bateu
		_job.inteira -= 0.2
		if _job.inteira < 0.45:
			_falhar("A carga se perdeu na batida")
			return linha
		carteira._avisar("Batida! Carga avariada (-20%)", E.ALERTA)
	_job.vel = v
	if not _chegou():
		return linha + (" · carga %d%%" % roundi(_job.inteira * 100.0) if _job.etapa == "levar" else "")
	if _job.etapa == "buscar":
		_job.etapa = "levar"
		_job.titulo = "Leve: " + _job.carga
		_job.caixas = _caixas(_job.cor)
		carteira._avisar("Carga na caçamba", E.TEXTO)
		if _job.destino_cidade == Mapa.regiao:
			_ir(_job.destino, "Entrega do frete")
		else:
			_job.sortear = true # a casa de lá é sorteada quando chegar na cidade
			_ir_cidade(_job.destino_cidade, "Entrega do frete")
	else:
		var valor: float = roundf(_job.pagamento * _job.inteira)
		var carga: String = _job.carga
		_acabar()
		_pagar(valor, "Frete: " + carga)
	return linha


## Caixas empilhadas na caçamba (presas na carroceria: balançam com ela).
func _caixas(cor: Color) -> Node3D:
	var no := Node3D.new()
	moto.visual.add_child(no)
	no.position = CACAMBA
	var mat := StandardMaterial3D.new()
	mat.albedo_color = cor
	mat.roughness = 0.9
	for i in 6:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.62, 0.42, 0.5) * _rng.randf_range(0.85, 1.0)
		mi.mesh = b
		mi.material_override = mat
		mi.position = Vector3((i % 2 - 0.5) * 0.66, 0.21 + (i / 4) * 0.42, (i / 2 % 2 - 0.5) * 0.55)
		mi.rotation.y = _rng.randf_range(-0.08, 0.08)
		no.add_child(mi)
	return no


## km pela estrada entre o centro daqui e o de `cidade` (passando por Januária).
func _km_ate(cidade: String) -> float:
	return 0.0 if cidade == Mapa.regiao else KM_ATE_JANUARIA[cidade] + KM_ATE_JANUARIA[Mapa.regiao]


static func valor_carreta(km: float, mult: float) -> float:
	return minf(roundf(lerpf(1000.0, 4300.0, clampf((km - 40.0) / 22.0, 0.0, 1.0)) * mult / 10.0) * 10.0, 7300.0)


func _app_carreta(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	if moto.moto_nome != "caminhao":
		celular.texto(c, "Carreta só com o caminhão.", 19, E.ALERTA)
		return
	var longe: Array = [] if get_node("/root/Rede").ativo else Portal.CIDADES.keys().filter(func(k: String) -> bool:
		return DirAccess.dir_exists_absolute("res://dados/" + k) and _km_ate(k) >= 40.0)
	if longe.is_empty():
		celular.texto(c, "Daqui não sai carga pra longe (40 km ou mais).", 19, E.SUAVE)
		return
	celular.texto(c, "Busque o semirreboque e leve pra outra cidade. Tombou 4 vezes, perdeu a carga.", 16, E.SUAVE)
	for cidade: String in longe:
		for i in 2:
			var f: Array = CARRETA[_rng.randi() % CARRETA.size()]
			var loja: Array = _loja(["loja", "mercado", "posto"], _eu(), 2500.0)
			var km := _km_ate(cidade)
			var valor := valor_carreta(km, f[1])
			_oferta(c, "%s · %s" % [f[0], carteira.reais(valor)], "Pega em %s, leva pra %s (~%d km)" % [loja[1], Portal.CIDADES[cidade], roundi(km)],
				_aceitar_carreta.bind(loja, cidade, f[0], valor))


func _aceitar_carreta(loja: Array, cidade: String, carga: String, valor: float) -> void:
	var g: AStar2D = mapa._grafo
	var k := g.get_closest_point(loja[0])
	var q := g.get_point_position(k)
	var viz := g.get_point_connections(k)
	var d := (g.get_point_position(viz[0]) - q).normalized() if viz.size() > 0 else Vector2.UP
	var rumo := atan2(-d.x, -d.y)
	caminhao.estacionar(q + Vector2(-d.y, d.x) * 2.5, rumo) # na beira da rua, virado pra ela
	_comecar({tipo = "carreta", etapa = "buscar", titulo = "Busque a carreta: " + carga, destino_cidade = cidade, pagamento = valor,
		carga = carga, tombos = 0, rumo = rumo}, q, loja[1])


func _carreta(linha: String) -> String:
	if moto.moto_nome != "caminhao":
		_falhar("Trocou de veículo: a carga ficou pra trás")
		return linha
	if _job.etapa == "levar":
		linha += " · tombos %d/%d" % [_job.tombos, TOMBOS]
	if not _chegou():
		return linha
	if _job.etapa == "buscar":
		_job.etapa = "levar"
		_job.titulo = "Leve: " + _job.carga
		caminhao.engatar()
		carteira._avisar("Carreta engatada", E.TEXTO)
		_job.sortear = true
		_ir_cidade(_job.destino_cidade, "Entrega da carreta")
	else:
		var valor: float = _job.pagamento
		var carga: String = _job.carga
		_acabar()
		_pagar(valor, "Carreta: " + carga)
	return linha


func _tombou() -> void:
	if _job.get("tipo", "") != "carreta" or _job.etapa != "levar":
		return
	_job.tombos += 1
	if _job.tombos >= TOMBOS:
		_falhar("Tombou %d vezes: a carga estragou" % TOMBOS)
	else:
		carteira._avisar("Tombou! (%d/%d) Mais devagar nas curvas" % [_job.tombos, TOMBOS], E.ALERTA)


func _app_racha(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	celular.texto(c, "Corrida pelas ruas daqui até a chegada. Ganhou, leva o dobro da aposta.", 16, E.SUAVE)
	for f: Array in RACHA:
		var pode: bool = _tier() >= f[0] and carteira.saldo >= f[1]
		var motivo := "" if _tier() >= f[0] else " · precisa de %d cv" % f[0]
		_oferta(c, "Apostar %s" % carteira.reais(f[1]), "Rival de %d cv%s" % [f[3], motivo], _aceitar_racha.bind(f[1], f[2]), pode)


func _aceitar_racha(aposta: float, kmh: float) -> void:
	if a_pe.ativo:
		carteira._avisar("Suba na moto pro racha", E.ALERTA)
		return
	var eu := _eu()
	var g: AStar2D = mapa._grafo
	var fim := Vector2.INF
	for t in 40:
		var q := g.get_point_position(g.get_closest_point(eu + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(1500.0, 2800.0)))
		if _pelas_ruas(eu, q) > 1400.0:
			fim = q
			break
	if fim == Vector2.INF:
		carteira._avisar("Nenhum percurso daqui", E.ALERTA)
		return
	var caminho := g.get_point_path(g.get_closest_point(eu), g.get_closest_point(fim))
	carteira.pagar(aposta)
	var r: Node3D = transito.criar_moto(["z900", "ducati", "titan", "cg160"][0 if kmh > 200.0 else (1 if kmh > 150.0 else 2)])
	r.reparent(self)
	var fr := Vector2(-sin(moto.rotation.y), -cos(moto.rotation.y))
	var ao_lado := eu + Vector2(-fr.y, fr.x) * 2.2
	var condutor := Condutor.new(r, mapa, transito, true, ao_lado, moto.rotation.y)
	condutor.seguir(caminho)
	_comecar({tipo = "racha", etapa = "contagem", titulo = "Racha", aposta = aposta, rival = r, condutor = condutor, vmax = kmh / 3.6}, fim, "Chegada do racha")


func _app_contatos(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	var faixa := 0 if _tier() < 24.0 else (1 if _tier() < 90.0 else 2)
	var de := _casa(_eu(), 400.0, 1500.0)
	var para := _casa(de, 1500.0, 4000.0)
	celular.texto(c, "Encomenda suspeita", 22)
	celular.texto(c, "Busca num endereço e entrega noutro. Se a polícia desconfiar, sobe estrela; se pegar, perde tudo.", 16, E.SUAVE)
	celular.botao(c, "Aceitar · %s" % carteira.reais(SUSPEITA[faixa]), _comecar.bind(
		{tipo = "suspeita", etapa = "buscar", titulo = "Busque a encomenda", destino = para, pagamento = SUSPEITA[faixa]}, de, "Encomenda"))
	celular.texto(c, " ", 8)
	celular.texto(c, "Carro-forte", 22)
	celular.texto(c, "R$ 6 a 7 mil. Desça da moto e segure o botão perto do carro. Polícia com 4 estrelas na hora: "
		+ "sem moto de pelo menos 45 cv não tem como fugir.", 16, E.SUAVE)
	if _proximo_carro_forte > 0.0:
		celular.texto(c, "Muito quente agora. Volte em %d min." % ceili(_proximo_carro_forte / 60.0), 17, E.ALERTA)
	else:
		celular.botao(c, "Ver onde está", _aceitar_carro_forte)
	if _tier() < CV_FUGA:
		celular.texto(c, "Sua moto (%d cv) não escapa." % roundi(_tier()), 16, E.ALERTA)


func _aceitar_carro_forte() -> void:
	var banco: Array = _loja(["banco"], _eu(), 3000.0)
	var q := _na_rua(banco[0])
	var g: AStar2D = mapa._grafo
	var id := g.get_closest_point(q)
	var viz := g.get_point_connections(id)
	var dir := Vector2(0, 1)
	if not viz.is_empty():
		dir = (g.get_point_position(viz[0]) - q).normalized()
	var cf := _montar_carro_forte(q, dir)
	_comecar({tipo = "carro_forte", etapa = "ir", titulo = "Carro-forte em " + banco[1], carro_forte = cf, assalto = 0.0}, banco[0], "Carro-forte")


# ---------- em dupla (multijogador) ----------

@rpc("any_peer", "call_remote", "reliable")
func _convite(d: Dictionary) -> void:
	_convites[multiplayer.get_remote_sender_id()] = d
	carteira._avisar("Parceiro pegou um trabalho:\nCelular > Dupla pra ir junto (+30%)", E.TEXTO)


@rpc("any_peer", "call_remote", "reliable")
func _fim_convite() -> void:
	_convites.erase(multiplayer.get_remote_sender_id())


func _app_dupla(c: VBoxContainer) -> void:
	if _ocupado(c):
		return
	celular.texto(c, "Trabalhos que seus parceiros pegaram. Indo junto, o lugar e o pagamento são os mesmos e "
		+ "terminando perto um do outro cada um ganha 30% a mais.", 16, E.SUAVE)
	if _convites.is_empty():
		celular.texto(c, "Nenhum agora.", 19)
	for id: int in _convites:
		var d: Dictionary = _convites[id]
		var n: int = get_node("/root/Rede").numeros.get(id, 0)
		_oferta(c, "Jogador %d · %s" % [n, carteira.reais(d.pagamento)], d.titulo, func() -> void:
			var job := d.duplicate()
			job.erase("primeiro")
			job.erase("nome")
			_comecar(job, d.primeiro, d.nome, false))


# ---------- autoteste ----------

func _ready() -> void:
	assert(_km(1500.0) == "1.5 km")
	assert(valor_carreta(40.0, 1.0) == 1000.0 and valor_carreta(62.0, 1.0) == 4300.0 and valor_carreta(62.0, 1.7) == 7300.0)
