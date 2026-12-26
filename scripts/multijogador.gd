extends Control
## Servidores (scripts/rede.gd): uma lista só com os oficiais (servidor/server.js no Render: guardam o progresso),
## os de jogadores que eu adicionei (servidor/server.js na hospedagem deles, como servidor de Minecraft) e os do
## mesmo Wi-Fi. Cada linha mostra nome, ID, online ou local, cidade, quantos estão jogando / máximo e se tem senha.
## CRIAR SERVIDOR: Local (este aparelho, no Wi-Fi) ou Online (a configuração pra rodar na hospedagem do jogador);
## público ou privado (com senha). Os oficiais pedem um apelido (conta).

const E := preload("res://scripts/estilo.gd")
const MENU := "res://cenas/main_menu.tscn"
const JOGO := "res://cenas/jogo.scn"

var _rede: Node
var _lista: VBoxContainer
var _aviso: Label
var _busca: LineEdit
var _conta_rotulo: Label
var _online: Array = [] # salas que o servidor mandou
var _erro_online := ""
var _proxima_lista := 0.0
var _desenhado := ""
var _janela: Control # ficha aberta por cima (criar, senha, conta)
var _depois_da_conta: Callable # o que fazer quando o apelido ficar pronto
const PAGINA_SERVIDOR := "https://github.com/gabrielrodriguesYT/rolejanuaria-servidor-publico" # servidor/ (público, sem o progresso)
const SALVOS := "user://servidores_ip.cfg" # servidores online de jogadores (endereço -> nome, senha), como a lista do Minecraft
var _info := {} # endereço -> o que o servidor dele respondeu em /salas ({} = fora do ar)
var _pings := {} # endereço -> HTTPRequest em andamento


func _ready() -> void:
	_rede = get_node("/root/Rede")
	_rede.conectado.connect(func() -> void: get_node("/root/Carregamento").ir(JOGO, 1.5))
	_rede.caiu.connect(func(motivo: String) -> void: _aviso.text = motivo)
	_rede.lista_online.connect(_chegou_lista)
	var fundo := ColorRect.new()
	fundo.color = E.FUNDO
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fundo)
	var caixa := VBoxContainer.new()
	caixa.set_anchors_preset(Control.PRESET_FULL_RECT)
	caixa.offset_left = 40
	caixa.offset_right = -40
	caixa.offset_top = 20
	caixa.offset_bottom = -20
	caixa.add_theme_constant_override("separation", 10)
	add_child(caixa)
	var topo := HBoxContainer.new()
	caixa.add_child(topo)
	var titulo := _rotulo("Servidores", 46)
	titulo.theme_type_variation = "Titulo"
	titulo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	topo.add_child(titulo)
	_conta_rotulo = _rotulo("", 20, E.SUAVE)
	topo.add_child(_conta_rotulo)
	var conta := _botao("Conta", 22)
	conta.pressed.connect(_abrir_conta.bind(Callable()))
	topo.add_child(conta)
	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 10)
	caixa.add_child(linha)
	_busca = LineEdit.new()
	_busca.placeholder_text = "Pesquisar por nome ou ID"
	_busca.custom_minimum_size = Vector2(0, 60)
	_busca.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_busca.add_theme_font_size_override("font_size", 22)
	_busca.text_changed.connect(func(_t: String) -> void: _desenhar(true))
	linha.add_child(_busca)
	var atualizar := _botao("Atualizar", 22)
	atualizar.pressed.connect(func() -> void: _proxima_lista = 0.0)
	linha.add_child(atualizar)
	var por_ip := _botao("Adicionar servidor", 22)
	por_ip.pressed.connect(_abrir_ip)
	linha.add_child(por_ip)
	var criar := _botao("CRIAR SERVIDOR", 24)
	criar.pressed.connect(_abrir_criar)
	linha.add_child(criar)
	_aviso = _rotulo("", 20, E.TEXTO)
	_aviso.autowrap_mode = TextServer.AUTOWRAP_WORD
	caixa.add_child(_aviso)
	var rolar := ScrollContainer.new()
	rolar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rolar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	caixa.add_child(rolar)
	_lista = VBoxContainer.new()
	_lista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lista.add_theme_constant_override("separation", 8)
	rolar.add_child(_lista)
	var voltar := _botao("Voltar", 24)
	voltar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	voltar.pressed.connect(_voltar)
	caixa.add_child(voltar)
	_rede.procurar_locais()
	_mostrar_conta()
	_aviso.text = "Procurando servidores... (o online pode levar até 1 minuto pra acordar)"


func _process(delta: float) -> void:
	_proxima_lista -= delta
	if _proxima_lista <= 0.0:
		_proxima_lista = 8.0
		_rede.atualizar_online()
		_pingar_salvos()
	_desenhar(false)


func _chegou_lista(salas: Array, erro: String) -> void:
	_online = salas
	_erro_online = erro
	_desenhar(true)


## Todas as salas (online + locais) em fichas iguais: {nome, id, senha, jogadores, max, cidade, oficial, online, ip}.
func _salas() -> Array:
	var todas: Array = []
	for s: Dictionary in _online:
		var d := s.duplicate()
		d.online = true
		todas.append(d)
	for ip: String in _rede.partidas:
		var d: Dictionary = _rede.partidas[ip].duplicate()
		d.online = false
		d.oficial = false
		d.ip = ip
		todas.append(d)
	var cfg := ConfigFile.new()
	cfg.load(SALVOS)
	for host: String in cfg.get_sections():
		var i: Dictionary = _info.get(host, {})
		todas.append({nome = i.get("nome", cfg.get_value(host, "nome", host)), id = host, senha = i.get("senha", cfg.get_value(host, "senha", "") != ""),
			jogadores = int(i.get("jogadores", 0)), max = int(i.get("max", 10)), cidade = i.get("cidade", ""), oficial = false, online = true,
			host = host, salvo = true, fora = i.is_empty(), guardada = cfg.get_value(host, "senha", "")})
	var busca := _busca.text.strip_edges().to_lower()
	if busca != "":
		todas = todas.filter(func(s: Dictionary) -> bool: return busca in str(s.nome).to_lower() or busca in str(s.id).to_lower())
	todas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: # oficiais primeiro, depois os mais cheios
		return [a.oficial, a.jogadores] > [b.oficial, b.jogadores])
	return todas


func _desenhar(forcar: bool) -> void:
	var salas := _salas()
	var chave := str(salas)
	if chave == _desenhado and not forcar:
		return
	_desenhado = chave
	for filho in _lista.get_children():
		filho.queue_free()
	for s: Dictionary in salas:
		var tags: Array[String] = ["ONLINE · de jogador" if s.get("salvo") else ("ONLINE" if s.online else "LOCAL (Wi-Fi)")]
		if s.oficial:
			tags.append("OFICIAL · salva o progresso")
		if s.get("fora"): # não respondeu: desligado, ou dormindo (Render grátis acorda quando alguém entra)
			tags.append("sem resposta (pode estar dormindo: toque pra tentar)")
		else:
			tags.append(_rede.CIDADES.get(s.cidade, str(s.cidade)))
			tags.append("%d/%d jogando" % [s.jogadores, s.max])
			tags.append("privado" if s.senha else "público")
		var b := _botao("%s      %s %s\n%s" % [s.nome, "" if s.get("salvo") else "ID", s.id, "  ·  ".join(tags)], 21)
		b.theme_type_variation = "Escolha"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = s.jogadores >= s.max
		b.pressed.connect(_escolher.bind(s))
		if not s.get("salvo"):
			_lista.add_child(b)
			continue
		var linha := HBoxContainer.new() # adicionado por mim: dá pra tirar da lista
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		linha.add_child(b)
		var tirar := _botao("Remover", 20)
		tirar.pressed.connect(func() -> void:
			var cfg := ConfigFile.new()
			cfg.load(SALVOS)
			cfg.erase_section(s.host)
			cfg.save(SALVOS)
			_info.erase(s.host)
			_desenhar(true))
		linha.add_child(tirar)
		_lista.add_child(linha)
	if salas.is_empty():
		_aviso.text = _erro_online if _erro_online != "" else ("Nenhum servidor com esse nome ou ID." if _busca.text != "" else "Procurando servidores...")
	else:
		_aviso.text = _erro_online + ("  ·  " if _erro_online != "" else "") + "Toque num servidor pra entrar."


## Pergunta pra cada servidor adicionado como ele está (nome, quantos jogando, senha), como o Minecraft faz.
func _pingar_salvos() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SALVOS)
	for host: String in cfg.get_sections():
		if _pings.has(host):
			continue
		var h := HTTPRequest.new()
		h.timeout = 60.0
		add_child(h)
		_pings[host] = h
		h.request_completed.connect(func(res: int, cod: int, _c: PackedStringArray, corpo: PackedByteArray) -> void:
			var d: Variant = JSON.parse_string(corpo.get_string_from_utf8()) if res == HTTPRequest.RESULT_SUCCESS and cod == 200 else null
			_info[host] = d.salas[0] if d is Dictionary and d.get("salas") is Array and not d.salas.is_empty() else {}
			_pings.erase(host)
			h.queue_free()
			_desenhar(true))
		if h.request(_rede._base(false, host) + "/salas") != OK:
			_pings.erase(host)
			h.queue_free()


func _escolher(s: Dictionary) -> void:
	if s.oficial and _rede.apelido() == "":
		_abrir_conta(_escolher.bind(s)) # os oficiais guardam o progresso: precisa da conta antes
		return
	if s.get("salvo"): # adicionado por mim: a senha já está guardada
		_entrar(s, s.guardada)
	elif s.senha:
		_abrir_senha(s)
	else:
		_entrar(s, "")


func _entrar(s: Dictionary, senha: String) -> void:
	_fechar_janela()
	_aviso.text = "Entrando em %s..." % s.nome
	if s.get("salvo"):
		_rede.entrar_online("SERV", senha, s.host) # servidor de jogador: um só, com id fixo (servidor/server.js)
	elif s.online:
		_rede.entrar_online(s.id, senha)
	elif _rede.entrar_local(s.ip, senha) != OK:
		_aviso.text = "Não deu pra conectar em %s." % s.nome


# ---------- fichas por cima da lista ----------

func _abrir_janela(titulo: String) -> VBoxContainer:
	_fechar_janela()
	_janela = ColorRect.new()
	(_janela as ColorRect).color = Color(0, 0, 0, 0.6)
	_janela.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_janela)
	var painel := PanelContainer.new()
	painel.set_anchors_preset(Control.PRESET_CENTER)
	painel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	painel.grow_vertical = Control.GROW_DIRECTION_BOTH
	painel.custom_minimum_size = Vector2(620, 0)
	_janela.add_child(painel)
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 10)
	painel.add_child(c)
	var t := _rotulo(titulo, 34)
	t.theme_type_variation = "Titulo"
	c.add_child(t)
	return c


func _fechar_janela() -> void:
	if _janela:
		_janela.queue_free()
		_janela = null


func _campo(c: VBoxContainer, dica: String, segredo := false) -> LineEdit:
	var l := LineEdit.new()
	l.placeholder_text = dica
	l.secret = segredo
	l.custom_minimum_size = Vector2(0, 58)
	l.add_theme_font_size_override("font_size", 22)
	c.add_child(l)
	return l


func _rodape(c: VBoxContainer, texto: String, acao: Callable) -> void:
	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 10)
	c.add_child(linha)
	var cancelar := _botao("Cancelar", 22)
	cancelar.pressed.connect(_fechar_janela)
	linha.add_child(cancelar)
	var ok := _botao(texto, 24)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(acao)
	linha.add_child(ok)


func _abrir_senha(s: Dictionary) -> void:
	var c := _abrir_janela(s.nome)
	c.add_child(_rotulo("Esse servidor tem senha.", 20, E.SUAVE))
	var senha := _campo(c, "Senha", true)
	_rodape(c, "ENTRAR", func() -> void: _entrar(s, senha.text))
	senha.grab_focus()


func _abrir_criar() -> void:
	var c := _abrir_janela("Criar servidor")
	var nome := _campo(c, "Nome do servidor")
	nome.max_length = 28
	nome.text = ("Rolê do " + _rede.apelido()) if _rede.apelido() != "" else ""
	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 10)
	c.add_child(linha)
	linha.add_child(_rotulo("Máximo", 22))
	var maximo := SpinBox.new()
	maximo.min_value = 2
	maximo.max_value = 10
	maximo.value = 10
	maximo.custom_minimum_size = Vector2(130, 58)
	linha.add_child(maximo)
	var cidade := OptionButton.new()
	for k: String in _rede.CIDADES:
		cidade.add_item(_rede.CIDADES[k])
	cidade.custom_minimum_size = Vector2(0, 58)
	cidade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	linha.add_child(cidade)
	var tipo := OptionButton.new()
	tipo.add_item("Local (este aparelho, quem está no mesmo Wi-Fi)")
	tipo.add_item("Online (na sua hospedagem: Render, Oracle, Hostinger...)")
	tipo.custom_minimum_size = Vector2(0, 58)
	c.add_child(tipo)
	var privado := CheckButton.new()
	privado.text = "Privado (só entra quem tiver a senha)"
	privado.add_theme_font_size_override("font_size", 22)
	c.add_child(privado)
	var senha := _campo(c, "Senha", true)
	senha.max_length = 20
	senha.visible = false
	privado.toggled.connect(func(sim: bool) -> void: senha.visible = sim)
	var explica := _rotulo("", 18, E.SUAVE)
	explica.autowrap_mode = TextServer.AUTOWRAP_WORD
	c.add_child(explica)
	var explicar := func(i: int) -> void:
		explica.text = ("Este aparelho vira o servidor (precisa ficar com o jogo aberto). Quem está no mesmo Wi-Fi já vê ele na lista."
			if i == 0 else "Igual servidor de Minecraft: o servidor fica ligado na sua hospedagem, sem precisar do seu celular. No próximo passo aparece a configuração pra colocar lá.") \
			+ "\nServidor criado não salva progresso: pra jogar todo dia, use os oficiais."
	tipo.item_selected.connect(explicar)
	explicar.call(0)
	_rodape(c, "CRIAR", func() -> void:
		var n := nome.text.strip_edges()
		if n == "":
			_aviso.text = "Dê um nome pro servidor."
			return
		if privado.button_pressed and senha.text.strip_edges() == "":
			_aviso.text = "Servidor privado: crie uma senha."
			return
		var s := senha.text.strip_edges() if privado.button_pressed else ""
		var cid: String = _rede.CIDADES.keys()[cidade.selected]
		if tipo.selected == 1:
			_abrir_hospedagem(n, s, int(maximo.value), cid)
			return
		_fechar_janela()
		var erro: Error = _rede.criar_local(n, s, int(maximo.value), cid)
		if erro != OK:
			_aviso.text = "Não deu pra criar (erro %d). Já tem outro aberto neste aparelho?" % erro
			return
		get_node("/root/Carregamento").ir(JOGO, 1.5))


## Online: o servidor roda na hospedagem do jogador (servidor/server.js) configurado por variáveis de ambiente; aqui
## mostra a configuração pra copiar e pede o endereço que a hospedagem deu, que vai pra lista.
func _abrir_hospedagem(nome: String, senha: String, maximo: int, cidade: String) -> void:
	var c := _abrir_janela("Seu servidor online")
	var config := "NOME=%s\nSENHA=%s\nMAX=%d\nCIDADE=%s" % [nome, senha, maximo, cidade]
	var passos := _rotulo("1. Baixe o servidor do jogo e coloque na sua hospedagem (Render, Oracle, Hostinger...): Node.js, comando node server.js.", 18, E.SUAVE)
	passos.autowrap_mode = TextServer.AUTOWRAP_WORD
	c.add_child(passos)
	var baixar := _botao("Abrir a página do servidor (instruções)", 20)
	baixar.pressed.connect(OS.shell_open.bind(PAGINA_SERVIDOR))
	c.add_child(baixar)
	c.add_child(_rotulo("2. Coloque estas variáveis de ambiente nele:", 18, E.SUAVE))
	var texto := _rotulo(config, 22, E.TEXTO)
	c.add_child(texto)
	var copiar := _botao("Copiar configuração", 20)
	copiar.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(config)
		copiar.text = "Copiado!")
	c.add_child(copiar)
	c.add_child(_rotulo("3. Coloque aqui o endereço que a hospedagem deu:", 18, E.SUAVE))
	var host := _campo(c, "ex.: meurole.onrender.com ou 150.1.2.3:8080")
	_rodape(c, "ADICIONAR À LISTA", func() -> void:
		var e := host.text.strip_edges().trim_suffix("/")
		if e == "" or " " in e:
			_aviso.text = "Coloque o endereço do servidor."
			return
		_salvar_servidor(e, nome, senha)
		_aviso.text = "Pronto: o seu servidor está na lista. Passe o endereço (e a senha, se for privado) pros amigos.")


func _salvar_servidor(host: String, nome: String, senha: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SALVOS)
	cfg.set_value(host, "nome", nome if nome != "" else host)
	cfg.set_value(host, "senha", senha)
	cfg.save(SALVOS)
	_fechar_janela()
	_proxima_lista = 0.0 # já pergunta pra ele como está
	_desenhar(true)


## Adicionar servidor (como no Minecraft): o servidor online de um jogador, pelo endereço da hospedagem dele. Fica na
## lista com o nome, se é privado e a senha (guardada só neste aparelho); tocando nele, entra.
func _abrir_ip() -> void:
	var c := _abrir_janela("Adicionar servidor")
	var nome := _campo(c, "Nome do servidor")
	nome.max_length = 28
	var ip := _campo(c, "Endereço (ex.: meurole.onrender.com ou 150.1.2.3:8080)")
	var privado := CheckButton.new()
	privado.text = "Privado (tem senha)"
	privado.add_theme_font_size_override("font_size", 22)
	c.add_child(privado)
	var senha := _campo(c, "Senha", true)
	senha.max_length = 20
	senha.visible = false
	privado.toggled.connect(func(sim: bool) -> void: senha.visible = sim)
	_rodape(c, "ADICIONAR", func() -> void:
		var e := ip.text.strip_edges().trim_suffix("/")
		if e == "" or " " in e:
			_aviso.text = "Digite o endereço do servidor."
			return
		if privado.button_pressed and senha.text == "":
			_aviso.text = "Servidor privado: digite a senha."
			return
		_salvar_servidor(e, nome.text.strip_edges(), senha.text if privado.button_pressed else "")
		_aviso.text = "Adicionado. Toque nele pra entrar.")


## Conta dos oficiais: o apelido e o código de recuperação (pra levar o progresso pra outro celular).
func _abrir_conta(depois: Callable) -> void:
	_depois_da_conta = depois
	var c := _abrir_janela("Sua conta")
	c.add_child(_rotulo("Os servidores oficiais guardam o seu progresso por esta conta.", 19, E.SUAVE))
	var apelido := _campo(c, "Apelido (aparece pros outros)")
	apelido.max_length = 16
	apelido.text = _rede.apelido()
	if _rede.codigo() != "":
		var codigo := _rotulo("Código de recuperação (guarde! troca de celular, entra com ele):\n" + _rede.codigo(), 18, E.TEXTO)
		codigo.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		c.add_child(codigo)
		var copiar := _botao("Copiar código", 20)
		copiar.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(_rede.codigo())
			copiar.text = "Copiado!")
		c.add_child(copiar)
	var outro := _campo(c, "Tem conta em outro celular? Cole o código aqui")
	_rodape(c, "SALVAR", func() -> void:
		if apelido.text.strip_edges().length() < 2:
			_aviso.text = "O apelido precisa de pelo menos 2 letras."
			return
		var erro: String = _rede.definir_conta(apelido.text, outro.text)
		if erro != "":
			_aviso.text = erro
			return
		_fechar_janela()
		_mostrar_conta()
		if _depois_da_conta.is_valid():
			_depois_da_conta.call())


func _mostrar_conta() -> void:
	var a: String = _rede.apelido()
	_conta_rotulo.text = ("Jogando como " + a + "   ") if a != "" else "Sem conta   "


func _rotulo(texto: String, tamanho: int, cor := Color("#fff6dc")) -> Label:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", tamanho)
	l.add_theme_color_override("font_color", cor)
	return l


func _botao(texto: String, tamanho: int) -> Button:
	var b := Button.new()
	b.text = texto
	b.custom_minimum_size = Vector2(0, 62)
	b.add_theme_font_size_override("font_size", tamanho) # flâmula do tema (identidade/tema.tres)
	return b


func _voltar() -> void:
	if _janela:
		_fechar_janela()
		return
	_rede.sair()
	get_node("/root/Carregamento").ir(MENU, 0.3)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_voltar()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_voltar()
