extends MultiplayerPeerExtension
## Conexão do multijogador online (servidor/server.js no Render): o mesmo jeito de mandar mensagens do Wi-Fi (ENet),
## só que tudo passa por um WebSocket e o servidor repassa pra quem está na mesma sala. Quem criou a sala é o id 1 e
## manda na partida, como o servidor no Wi-Fi; as oficiais não têm dono (o servidor manda o número e o apelido de cada
## um: sinal `gente`). Tudo chega em ordem (é TCP).

signal pronto(sala: Dictionary) # o servidor aceitou: dados da sala
signal recusado(motivo: String)
signal gente(numeros: Dictionary, nomes: Dictionary) # oficial: id -> número e id -> apelido
signal salvo(n: int) # o servidor gravou o progresso número n no banco

var ws := WebSocketPeer.new()
var _pedido := {} # o que mandar quando o WebSocket abrir (criar ou entrar)
var _eu := 0
var _status := CONNECTION_DISCONNECTED
var _alvo := 0
var _canal := 0
var _modo := TRANSFER_MODE_RELIABLE
var _chegando: Array = [] # [de, canal, modo, dados]
var _outros := {} # id -> true
var _recusou := false


func abrir(url: String, pedido: Dictionary) -> Error:
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	ws.max_queued_packets = 4096
	_pedido = pedido
	_status = CONNECTION_CONNECTING
	return ws.connect_to_url(url)


func _poll() -> void:
	ws.poll()
	var estado := ws.get_ready_state()
	if estado == WebSocketPeer.STATE_OPEN and not _pedido.is_empty():
		ws.send_text(JSON.stringify(_pedido))
		_pedido = {}
	while ws.get_available_packet_count() > 0: # lê até depois de fechar: o "erro" chega junto com o fim
		var p := ws.get_packet()
		if ws.was_string_packet():
			_controle(p.get_string_from_utf8())
		elif p.size() >= 6:
			_chegando.append([p.decode_s32(0), p[4], p[5], p.slice(6)])
	if estado == WebSocketPeer.STATE_CLOSED and _status != CONNECTION_DISCONNECTED:
		if _status == CONNECTION_CONNECTING and not _recusou:
			recusado.emit("Não deu pra falar com o servidor online.")
		_cair()


func _controle(texto: String) -> void:
	var m: Variant = JSON.parse_string(texto)
	if not m is Dictionary:
		return
	match m.get("t", ""):
		"ok":
			_eu = int(m.eu)
			_status = CONNECTION_CONNECTED
			for id: Variant in m.outros:
				_outros[int(id)] = true
				peer_connected.emit(int(id))
			var sala: Dictionary = m.sala
			sala.progresso = m.get("progresso") if m.get("progresso") is Dictionary else null
			pronto.emit(sala)
		"erro":
			_recusou = true
			recusado.emit(str(m.msg))
		"entrou":
			_outros[int(m.id)] = true
			peer_connected.emit(int(m.id))
		"saiu":
			_outros.erase(int(m.id))
			peer_disconnected.emit(int(m.id))
		"salvo":
			salvo.emit(int(m.get("n", 0)))
		"gente":
			var n := {}
			var a := {}
			for id: String in m.numeros:
				n[int(id)] = int(m.numeros[id])
				a[int(id)] = str(m.nomes.get(id, ""))
			gente.emit(n, a)


func enviar_texto(d: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(d))


func _cair() -> void:
	for id: int in _outros.keys():
		peer_disconnected.emit(id)
	_outros.clear()
	_status = CONNECTION_DISCONNECTED


func _put_packet_script(dados: PackedByteArray) -> Error:
	if _status != CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	var p := PackedByteArray()
	p.resize(6)
	p.encode_s32(0, _alvo)
	p[4] = _canal
	p[5] = _modo
	p.append_array(dados)
	return ws.send(p)


func _get_packet_script() -> PackedByteArray:
	return _chegando.pop_front()[3]


func _get_available_packet_count() -> int:
	return _chegando.size()


func _get_packet_peer() -> int:
	return _chegando[0][0]


func _get_packet_channel() -> int:
	return _chegando[0][1]


func _get_packet_mode() -> TransferMode:
	return _chegando[0][2]


func _get_max_packet_size() -> int:
	return 1 << 20


func _set_target_peer(peer: int) -> void:
	_alvo = peer


func _set_transfer_channel(canal: int) -> void:
	_canal = canal


func _get_transfer_channel() -> int:
	return _canal


func _set_transfer_mode(modo: TransferMode) -> void:
	_modo = modo


func _get_transfer_mode() -> TransferMode:
	return _modo


func _get_unique_id() -> int:
	return _eu


func _is_server() -> bool:
	return _eu == 1


func _is_server_relay_supported() -> bool:
	return false # cada um fala direto com todos (o servidor online repassa): como no WebRTC


func _get_connection_status() -> ConnectionStatus:
	return _status


func _close() -> void:
	ws.close()
	_cair()


func _disconnect_peer(_peer: int, _force: bool) -> void:
	pass # shortcut: o dono não expulsa ninguém no online (o servidor já barra senha errada e sala cheia)


func _is_refusing_new_connections() -> bool:
	return false


func _set_refuse_new_connections(_sim: bool) -> void:
	pass
