extends Node
## Multijogador: salas locais (mesmo Wi-Fi, ENet) e online (servidor/server.js no Render, scripts/rede_online.gd).
## Toda sala tem nome, ID curto (atalho pra achar), senha opcional, máximo de 2 a 10 e a cidade onde todos começam.
## Quem cria é o dono (id 1) e manda na partida; quem entra manda a senha pro dono (_login) e ele responde com a
## cidade (_bem_vindo) ou recusa. Locais: o dono anuncia a sala por broadcast UDP (porta 24681) a cada segundo.
## Online: a lista vem de GET /salas; o servidor também tem as salas oficiais, que são do jogo (sem dono: o próprio
## servidor dá o número e passa o apelido; a corrida é organizada por quem tem o menor número, ver quem_manda()).
## O número de cada um (1 a 10) é a ordem de entrada: o dono dá o menor número livre.
## No jogo, cada moto manda o próprio estado 20x por segundo pra todos (scripts/jogo.gd desenha as motos dos outros).

signal numeros_mudaram
signal conectado
signal caiu(motivo: String)
signal estado_recebido(id: int, estado: Array)
signal lista_online(salas: Array, erro: String)
signal chat(de: String, texto: String) # mensagem do chat da partida (não fica guardada em lugar nenhum)

const PORTA := 24680
const PORTA_ANUNCIO := 24681
const MAXIMO := 10
const ASSINATURA := "ROLEJAN2"
const VERSAO := 2 # a mesma de servidor/server.js
## endereço do servidor online (Render). Pra testar no PC: variável RJ_SERVIDOR=127.0.0.1:8080 (sem https)
const SERVIDOR := "rolejanuaria.onrender.com"
const CIDADES := {januaria = "Januária", bonito = "Bonito de Minas", maria = "Maria da Cruz"}
const CONTA := "user://conta.cfg" # apelido e chave secreta (a chave é o código de recuperação da conta)
const Perfil := preload("res://scripts/perfil.gd")

var ativo := false
var numeros := {} # id do peer -> número na partida (1 a 10)
var nomes := {} # id do peer -> apelido (vazio: sem conta)
var partidas := {} # salas locais achadas: ip -> {nome, id, senha (bool), jogadores, max, cidade, visto (ms)}
var sala := {} # a sala em que estou: {nome, id, senha (texto, só o dono sabe), max, cidade, online, oficial}
var cidade := "januaria"
var _anuncio := PacketPeerUDP.new()
var _escuta := PacketPeerUDP.new()
var _proximo_anuncio := 0.0
var _senha_entrada := ""
var _http: HTTPRequest
var _online: MultiplayerPeerExtension # scripts/rede_online.gd, quando a sala é online
var _enviado := {} # o último progresso mandado pro servidor (só manda de novo se mudou)
var _n_enviado := 0 # número desse envio: quando o servidor confirma esse número, ele está no banco
var _voltar_para := "" # servidor online em que estou: se a conexão cair, volta sozinho (nunca fecha)
var _host := "" # "" = o servidor do jogo; senão, o endereço do servidor de um jogador
var _tentativas := 0
const CONFIRMADO := "confirmado.txt" # na pasta do servidor: marca do último progresso que o banco confirmou
var _proximo_envio := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # continua conversando na tela de carregamento e no mapa grande
	multiplayer.peer_disconnected.connect(_saiu)
	multiplayer.connected_to_server.connect(func() -> void: _login.rpc_id(1, _senha_entrada, apelido()))
	multiplayer.connection_failed.connect(_falhou.bind("Não deu pra conectar nesse servidor."))
	multiplayer.server_disconnected.connect(_dono_caiu)
	get_tree().auto_accept_quit = false # fechando o jogo: manda o progresso antes
	_http = HTTPRequest.new()
	_http.timeout = 75.0 # o Render grátis leva até ~1 min pra acordar
	add_child(_http)
	_http.request_completed.connect(_lista_chegou)


## Endereço do servidor online: o do jogo, ou `host` = o de um jogador (hospedagem dele). Domínio (meurole.onrender.com)
## vai com https/wss; IP ou com porta (150.1.2.3:8080) vai sem; "http://" ou "https://" na frente decide na mão.
static func _base(ws: bool, host := "") -> String:
	if host == "":
		host = OS.get_environment("RJ_SERVIDOR")
		if host == "":
			return ("wss://" if ws else "https://") + SERVIDOR
		host = "http://" + host
	var seguro := not (":" in host or host.is_valid_ip_address() or host.begins_with("localhost"))
	if host.begins_with("https://") or host.begins_with("http://"):
		seguro = host.begins_with("https://")
		host = host.get_slice("://", 1)
	return ("wss://" if seguro else "ws://") + host if ws else ("https://" if seguro else "http://") + host


static func novo_id() -> String:
	const LETRAS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var id := ""
	for i in 4:
		id += LETRAS[randi() % LETRAS.length()]
	return id


# ---------- criar e entrar ----------

func criar_local(nome: String, senha: String, maximo: int, a_cidade: String) -> Error:
	sair()
	var peer := ENetMultiplayerPeer.new()
	var erro := peer.create_server(PORTA, MAXIMO - 1)
	if erro != OK:
		return erro
	multiplayer.multiplayer_peer = peer
	sala = {nome = nome, id = novo_id(), senha = senha, max = clampi(maximo, 2, MAXIMO), cidade = a_cidade, online = false, oficial = false}
	cidade = a_cidade
	numeros = {1: 1}
	nomes = {1: apelido()}
	ativo = true
	_anuncio.set_broadcast_enabled(true)
	_anuncio.set_dest_address("255.255.255.255", PORTA_ANUNCIO)
	return OK


## `ip` pode ter a porta ("189.1.2.3:25000") e pode ser um nome ("meurole.ddns.net"): servidor de jogador pela internet.
func entrar_local(ip: String, senha: String) -> Error:
	sair()
	var peer := ENetMultiplayerPeer.new()
	var porta := PORTA
	if ip.count(":") == 1:
		porta = int(ip.get_slice(":", 1))
		ip = ip.get_slice(":", 0)
	var erro := peer.create_client(ip, porta)
	if erro != OK:
		return erro
	multiplayer.multiplayer_peer = peer
	_senha_entrada = senha
	ativo = true
	return OK


func entrar_online(id: String, senha: String, host := "") -> void:
	_host = host
	_abrir_online({t = "entrar", versao = VERSAO, id = id, senha = senha, apelido = apelido(), chave = _chave()}, senha)


# ---------- conta (só pros servidores oficiais) ----------

static func apelido() -> String:
	var cfg := ConfigFile.new()
	cfg.load(CONTA)
	return cfg.get_value("conta", "apelido", "")


## A chave secreta: 32 letras hexadecimais, criada no primeiro apelido. É também o código de recuperação.
static func _chave() -> String:
	var cfg := ConfigFile.new()
	cfg.load(CONTA)
	return cfg.get_value("conta", "chave", "")


static func codigo() -> String:
	return _chave().to_upper()


static func definir_conta(novo_apelido: String, codigo_recuperacao := "") -> String:
	var chave := codigo_recuperacao.strip_edges().to_lower().replace(" ", "").replace("-", "")
	if codigo_recuperacao != "" and not (chave.length() == 32 and chave.is_valid_hex_number()):
		return "Código inválido: são 32 letras e números."
	var cfg := ConfigFile.new()
	cfg.load(CONTA)
	if chave == "":
		chave = cfg.get_value("conta", "chave", "")
	if chave == "":
		chave = Crypto.new().generate_random_bytes(16).hex_encode()
	cfg.set_value("conta", "apelido", novo_apelido.strip_edges().left(16))
	cfg.set_value("conta", "chave", chave)
	cfg.save(CONTA)
	return ""


## Entrou num servidor oficial: os saves passam a ser os dele (o offline fica intacto em user://).
func _usar_progresso(id: String, progresso: Dictionary) -> void:
	var pasta := "user://servidores/%s/" % id
	DirAccess.make_dir_recursive_absolute(pasta)
	var do_servidor := _arquivos(progresso)
	var confirmado := FileAccess.get_file_as_string(pasta + CONFIRMADO)
	var local := _arquivos_em(pasta)
	if _marca(local) != confirmado and _marca(do_servidor) == confirmado and not local.is_empty():
		# jogou e não deu tempo de chegar no banco (caiu a internet, fechou o jogo, o servidor reiniciou):
		# o deste aparelho é o mais novo; manda de novo
		Perfil.pasta = pasta
		_enviado = {}
		_enviar_progresso()
		return
	for nome: String in Perfil.ARQUIVOS:
		DirAccess.remove_absolute(pasta + nome) # o que vale é o do servidor (sem nada = começa do zero)
		if progresso.get(nome) is String:
			var f := FileAccess.open(pasta + nome, FileAccess.WRITE)
			f.store_string(progresso[nome])
	Perfil.pasta = pasta
	_enviado = do_servidor
	_gravar_confirmado(do_servidor)


## Os saves conhecidos, sempre na mesma ordem (a marca de dois iguais dá igual).
func _arquivos(d: Dictionary) -> Dictionary:
	var r := {}
	for nome: String in Perfil.ARQUIVOS:
		if d.get(nome) is String:
			r[nome] = d[nome]
	return r


func _arquivos_em(pasta: String) -> Dictionary:
	var r := {}
	for nome: String in Perfil.ARQUIVOS:
		if FileAccess.file_exists(pasta + nome):
			r[nome] = FileAccess.get_file_as_string(pasta + nome)
	return r


func _marca(d: Dictionary) -> String:
	return JSON.stringify(d).md5_text()


func _gravar_confirmado(d: Dictionary) -> void:
	var f := FileAccess.open(Perfil.pasta + CONFIRMADO, FileAccess.WRITE)
	if f:
		f.store_string(_marca(d))


## Manda pro servidor os saves que mudaram desde a última vez.
func _enviar_progresso() -> void:
	if _online == null or not sala.get("oficial", false) or Perfil.pasta == "user://":
		return
	var arquivos := _arquivos_em(Perfil.pasta)
	if arquivos != _enviado:
		_n_enviado += 1
		_online.enviar_texto({t = "salvar", arquivos = arquivos, n = _n_enviado})
		_enviado = arquivos


func _abrir_online(pedido: Dictionary, senha: String) -> void:
	if _voltar_para != "" and pedido.get("id", "") == _voltar_para:
		_fechar() # reconectando: continua nos saves do servidor
	else:
		sair()
	_online = preload("res://scripts/rede_online.gd").new()
	_online.salvo.connect(func(n: int) -> void:
		if n == _n_enviado and Perfil.pasta != "user://":
			_gravar_confirmado(_enviado))
	_online.pronto.connect(_online_pronto.bind(senha))
	_online.recusado.connect(_falhou)
	_online.gente.connect(func(n: Dictionary, a: Dictionary) -> void:
		numeros = n
		nomes = a
		numeros_mudaram.emit())
	if _online.abrir(_base(true, _host), pedido) != OK:
		_falhou("Não deu pra falar com o servidor online.")
		return
	_senha_entrada = senha
	multiplayer.multiplayer_peer = _online
	ativo = true


func _online_pronto(info: Dictionary, senha: String) -> void:
	if info.oficial and info.progresso is Dictionary:
		_usar_progresso(info.id, info.progresso)
	var voltando: bool = _voltar_para == info.id
	_voltar_para = info.id
	_tentativas = 0
	sala = {nome = info.nome, id = info.id, senha = senha if not info.oficial else "", max = int(info.max), cidade = info.cidade,
		online = true, oficial = info.oficial}
	cidade = info.cidade # online ninguém é dono: o servidor já deixou entrar
	if not voltando: # voltando, o jogo nem saiu do lugar
		conectado.emit()


func sair() -> void:
	_voltar_para = ""
	_fechar()
	Perfil.pasta = "user://" # de volta pro offline


func _fechar() -> void:
	_enviar_progresso()
	if _online:
		_online.ws.poll() # empurra o último progresso antes de fechar
	_escuta.close()
	_anuncio.close()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_online = null
	ativo = false
	numeros.clear()
	sala = {}


func meu_numero() -> int:
	return numeros.get(multiplayer.get_unique_id(), 0)


## IPs desta máquina na rede local (pra quem for entrar digitar, se o anúncio não chegar).
func ips_locais() -> Array:
	return Array(IP.get_local_addresses()).filter(func(a: String) -> bool:
		return a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."))


# ---------- listas ----------

func procurar_locais() -> void:
	_escuta.close()
	partidas.clear()
	_escuta.bind(PORTA_ANUNCIO)


func atualizar_online() -> void:
	if _http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		_http.request(_base(false) + "/salas")


func _lista_chegou(resultado: int, codigo: int, _cab: PackedStringArray, corpo: PackedByteArray) -> void:
	if resultado != HTTPRequest.RESULT_SUCCESS or codigo != 200:
		lista_online.emit([], "Servidor online fora do ar (sem internet?).")
		return
	var d: Variant = JSON.parse_string(corpo.get_string_from_utf8())
	if not d is Dictionary or not d.has("salas"):
		lista_online.emit([], "Resposta estranha do servidor online.")
	elif int(d.versao) != VERSAO:
		lista_online.emit([], "Versão do jogo diferente do servidor: atualize o jogo.")
	else:
		lista_online.emit(d.salas, "")


## Manda uma mensagem pro chat de todo mundo (e mostra pra mim também).
func falar(texto: String) -> void:
	texto = texto.strip_edges().left(120)
	if texto == "" or not ativo:
		return
	_mensagem.rpc(texto)
	chat.emit(nome_de(multiplayer.get_unique_id()), texto)


@rpc("any_peer", "reliable")
func _mensagem(texto: String) -> void:
	chat.emit(nome_de(multiplayer.get_remote_sender_id()), texto.strip_edges().left(120)) # vem de outro aparelho: corta


func enviar_estado(estado: Array) -> void:
	if ativo and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_estado.rpc(estado)


func _process(delta: float) -> void:
	if ativo and multiplayer.is_server() and not sala.get("online", true):
		_proximo_anuncio -= delta
		if _proximo_anuncio <= 0.0:
			_proximo_anuncio = 1.0
			var info := {n = sala.nome, i = sala.id, s = sala.senha != "", j = numeros.size(), m = sala.max, c = sala.cidade}
			_anuncio.put_packet((ASSINATURA + "|" + JSON.stringify(info)).to_utf8_buffer())
	if _escuta.is_bound():
		while _escuta.get_available_packet_count() > 0:
			var texto := _escuta.get_packet().get_string_from_utf8()
			if texto.begins_with(ASSINATURA + "|"):
				var d: Variant = JSON.parse_string(texto.substr(ASSINATURA.length() + 1))
				if d is Dictionary and d.has_all(["n", "i", "s", "j", "m", "c"]):
					partidas[_escuta.get_packet_ip()] = {nome = str(d.n), id = str(d.i), senha = bool(d.s), jogadores = int(d.j),
						max = int(d.m), cidade = str(d.c), visto = Time.get_ticks_msec()}
		for ip: String in partidas.keys():
			if Time.get_ticks_msec() - partidas[ip].visto > 4000: # sumiu
				partidas.erase(ip)
	_proximo_envio -= delta
	if _proximo_envio <= 0.0:
		_proximo_envio = 10.0
		_enviar_progresso()
	# dono online que perdeu a internet: ninguém avisa (não tem "servidor" acima dele)
	if ativo and _online and _online.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_falhou("Caiu a conexão com o servidor online.")


# ---------- entrada na sala (o dono decide) ----------

@rpc("any_peer", "reliable")
func _login(senha: String, quem := "") -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if sala.senha != "" and senha != sala.senha:
		_recusar.rpc_id(id, "Senha errada.")
	elif numeros.size() >= sala.max:
		_recusar.rpc_id(id, "O servidor está cheio.")
	else:
		var n := 1
		while n in numeros.values():
			n += 1
		numeros[id] = n
		nomes[id] = quem.strip_edges().left(16) # vem de outro aparelho: corta o tamanho
		_bem_vindo.rpc_id(id, sala.cidade, sala.nome, sala.id, sala.max)
		_definir_numeros.rpc(numeros, nomes)
		return
	if not sala.online: # shortcut: no online quem foi recusado já é barrado pelo servidor antes de chegar aqui
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
				multiplayer.multiplayer_peer.disconnect_peer(id))


@rpc("authority", "reliable")
func _bem_vindo(a_cidade: String, nome: String, id: String, maximo: int) -> void:
	cidade = a_cidade if CIDADES.has(a_cidade) else "januaria"
	if not sala.get("online", false):
		sala = {nome = nome, id = id, senha = "", max = maximo, cidade = cidade, online = false, oficial = false}
	conectado.emit()


@rpc("authority", "reliable")
func _recusar(motivo: String) -> void:
	_falhou(motivo)


func _saiu(id: int) -> void:
	numeros.erase(id)
	nomes.erase(id)
	if multiplayer.is_server():
		_definir_numeros.rpc(numeros, nomes)
	numeros_mudaram.emit()


## Como esse jogador aparece pros outros: o apelido, ou "Jogador N" sem conta.
func nome_de(id: int) -> String:
	var a: String = nomes.get(id, "")
	return a if a != "" else "Jogador %d" % numeros.get(id, 0)


## O dono caiu: a sala acabou (só acontece em sala de jogador; as oficiais não têm dono).
func _dono_caiu() -> void:
	_falhou("Quem criou o servidor saiu.")


## Quem organiza a fila da corrida: o dono (Wi-Fi); online, quem tem o menor número.
func quem_manda() -> int:
	if not sala.get("online", false):
		return 1
	var menor := multiplayer.get_unique_id()
	for id: int in numeros:
		if numeros[id] < numeros.get(menor, 99):
			menor = id
	return menor


func _falhou(motivo: String) -> void:
	var recusou: bool = _online != null and _online._recusou # o servidor disse não (versão, cheio...): não adianta insistir
	if _voltar_para != "" and not recusou and _tentativas < 40:
		# servidor oficial nunca fecha: caiu a internet ou o servidor reiniciou -> tenta de novo sozinho (~2 min);
		# enquanto isso o jogo continua, salvando aqui (sobe quando voltar)
		_tentativas += 1
		var id := _voltar_para
		_fechar()
		numeros.clear()
		numeros_mudaram.emit()
		await get_tree().create_timer(3.0).timeout
		if _voltar_para == id and not ativo:
			entrar_online(id, _senha_entrada, _host)
		return
	sair()
	caiu.emit(motivo)


@rpc("authority", "call_local", "reliable")
func _definir_numeros(n: Dictionary, quem := {}) -> void:
	numeros = n
	nomes = quem
	numeros_mudaram.emit()


@rpc("any_peer", "unreliable_ordered")
func _estado(estado: Array) -> void:
	estado_recebido.emit(multiplayer.get_remote_sender_id(), estado)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST: # celular foi pro fundo / fechou
		_enviar_progresso()
		if _online:
			_online.ws.poll()
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()
