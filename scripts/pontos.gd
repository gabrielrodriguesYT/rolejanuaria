extends Node
## Pontos com combo: cada manobra (joelho no chão, grau, RL, superman rápido) soma por segundo; emendar
## manobras diferentes multiplica (até x8). O combo fecha 2,5 s depois da última manobra e os pontos entram
## no total. Cair antes disso perde tudo o que estava em jogo. Andar acima de 110 km/h dá pontos garantidos.
## O recorde fica salvo no aparelho.

const Estilo := preload("res://scripts/estilo.gd")

const JANELA := 2.5
const COMBO_MAX := 8
const VALORES := {joelho = 40.0, grau = 50.0, rl = 70.0, superman = 25.0}
const NOMES := {joelho = "JOELHO NO CHÃO", grau = "GRAU", rl = "RL", superman = "SUPERMAN"}
const AVISO_LIGAR := "Você deve ligar a moto antes"
static var ARQUIVO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "recorde.cfg"

var total := 0.0
var recorde := 0
var _em_jogo := 0.0
var _combo := 1
var _feitas := {} # manobras que já entraram neste combo
var _sem_manobra := 0.0
var _aviso := ""
var _tempo_aviso := 0.0
var _cor_placar := Color.TRANSPARENT
var _cor_mensagem := Color.TRANSPARENT

@onready var moto: Node3D = $"../Moto"
@onready var placar: Label = $"../HUD/Pontos"
@onready var mensagem: Label = $"../HUD/Grau"


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(ARQUIVO) == OK:
		recorde = cfg.get_value("pontos", "recorde", 0)


func _process(delta: float) -> void:
	_tempo_aviso -= delta
	var ativas := []
	if moto.caido:
		if _em_jogo > 0.0:
			_avisar("CAIU! Perdeu +%d" % _em_jogo)
		_zerar_combo()
	else:
		if moto.raspando != 0:
			ativas.append("joelho")
		if moto.grau > 0.17:
			ativas.append("grau")
		if moto.grau < -0.12:
			ativas.append("rl")
		if moto.deitado() > 0.9 and moto.velocidade > 27.0:
			ativas.append("superman")
		for a in ativas:
			if not _feitas.has(a):
				_feitas[a] = true
				if _feitas.size() > 1:
					_combo = mini(_combo + 1, COMBO_MAX)
			_em_jogo += VALORES[a] * _combo * delta
		if moto.velocidade > 30.5: # acima de ~110 km/h
			total += 10.0 * delta
		_sem_manobra = 0.0 if not ativas.is_empty() else _sem_manobra + delta
		if _em_jogo > 0.0 and _sem_manobra > JANELA:
			total += _em_jogo
			_avisar("+%d  (x%d)" % [_em_jogo, _combo])
			_zerar_combo()
			_salvar_recorde()
	recorde = maxi(recorde, int(total))

	placar.text = "%d pts\nRecorde: %d" % [total, recorde]
	var cor_msg := Estilo.TEXTO
	if moto.caido:
		mensagem.text = _aviso if _tempo_aviso > 0.0 else "CAIU! Voltando pra estrada..."
		cor_msg = Estilo.ALERTA
	elif moto.aviso_ligar > 0.0:
		mensagem.text = AVISO_LIGAR
		cor_msg = Estilo.AMARELO
	elif _em_jogo > 0.0:
		var nomes := []
		for a in ativas:
			nomes.append(NOMES[a] + (" %d m" % moto.grau_metros if a == "grau" else ""))
		mensagem.text = "%s  x%d  +%d" % [" + ".join(nomes) if not nomes.is_empty() else "...", _combo, _em_jogo]
		cor_msg = Estilo.LARANJA if _combo > 1 else Estilo.AMARELO
	elif moto.risco > 0.3:
		mensagem.text = "CUIDADO!"
		cor_msg = Estilo.ALERTA
	elif _tempo_aviso > 0.0:
		mensagem.text = _aviso
		cor_msg = Estilo.AMARELO
	else:
		mensagem.text = ""
	var cor_placar := Estilo.AMARELO if _combo > 1 else Estilo.TEXTO
	if cor_placar != _cor_placar:
		_cor_placar = cor_placar
		placar.add_theme_color_override("font_color", cor_placar)
	if cor_msg != _cor_mensagem:
		_cor_mensagem = cor_msg
		mensagem.add_theme_color_override("font_color", cor_msg)


func _zerar_combo() -> void:
	_em_jogo = 0.0
	_combo = 1
	_feitas.clear()
	_sem_manobra = 0.0


func _avisar(texto: String) -> void:
	_aviso = texto
	_tempo_aviso = 2.0


## Salva ao fechar combo, ao sair da cena e quando o celular põe o jogo em segundo plano.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		_salvar_recorde()


func _salvar_recorde() -> void:
	recorde = maxi(recorde, int(total))
	var cfg := ConfigFile.new()
	cfg.set_value("pontos", "recorde", recorde)
	cfg.save(ARQUIVO)
