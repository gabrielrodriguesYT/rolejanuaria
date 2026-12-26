extends CanvasLayer
## Tela de carregamento de todas as trocas de tela (autoload "Carregamento"): Carregamento.ir("res://...").
## Pausa a tela atual, carrega a próxima em segundo plano mostrando dicas e o brasão de Januária se acendendo,
## troca e só some depois que a nova tela já desenhou alguns quadros (esconde o engasgo do começo).

const TROCA_DICA := 3.5
const DEPOIS := 0.35 # s com a tela nova já aberta por baixo, antes de sumir
const SUMIR := 0.25
const BRASAO := preload("res://identidade/brasao.png")
const E := preload("res://scripts/estilo.gd")
const DICAS := [
	"Capacete na cabeça: é ele que te leva de volta pra casa.",
	"Joystick pra trás: grau! Pra frente: grau de frente.",
	"Botão SUPERMAN: deita na moto, corta o vento e ganha velocidade.",
	"Quanto mais rápido, mais o piloto se abaixa pra fugir do vento.",
	"Na garagem dá pra trocar o escape: cada um tem seu ronco e sua final.",
	"Segura CORTAR GIRO: com o módulo no escape, a moto pipoca!",
	"A IA pode errar. Na dúvida, pergunta pra quem conhece Januária.",
	"O Velho Chico passa por Januária a caminho do Nordeste.",
	"Pequi se rói, não se morde!",
	"O GPS no canto mostra o IF, as lojas de moto, a rodoviária e o autódromo.",
	"Pega a BR-135 pro sul: a ponte do São Francisco tem 1 km de reta.",
	"Sinal vermelho na Cônego Ramiro Leite? Para! A multa é de R$ 293,47.",
	"Em OPÇÕES dá pra usar câmbio manual e trocar o joystick por setas.",
	"Câmbio manual: troca no corte de giro que a moto puxa mais.",
	"Toca no GPS pra abrir o mapa grande e traçar a rota até qualquer lugar.",
	"Celular (botão lá em cima ou tecla P): entregas, mototáxi, racha e mais pra ganhar dinheiro.",
	"Começa com entrega e mototáxi; moto mais rápida libera trabalho que paga mais.",
	"Racha apostado: ganhou, leva o dobro. Perdeu, a aposta fica com o rival.",
	"Gasolina acaba! Para em qualquer posto e aperta ABASTECER.",
	"Acelerar forte e andar rápido gasta mais gasolina. A R15 faz 37 km/l.",
	"A polícia só te procura se VIR: cortar giro, dar grau, passar voando ou dar tiro perto dela.",
	"Fora da vista da polícia por uns segundos e as estrelas somem.",
	"Pego pela polícia? Multa de R$ 250 e perde o que estava levando.",
	"Placa de FISCALIZAÇÃO na estrada: tem blitz na frente. Para, ou são 3 estrelas.",
	"Carro-forte só dá pra fugir com moto de pelo menos 45 cv.",
	"No multijogador, terminem o trabalho juntos: +30% pra cada um.",
]

var _cena := ""
var _tempo_minimo := 1.0
var _tempo := 0.0
var _mostrado := 0.0
var _dica := 0
var _trocou_em := -1.0 # tempo em que a cena nova entrou (-1 = ainda carregando)

@onready var tela: Control = $Tela


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS # roda com o jogo pausado
	visible = false
	set_process(false)
	tela.draw.connect(_desenhar)


## Vai pra outra tela passando pela tela de carregamento. `tempo_minimo`: tempo mínimo na tela (pra ler a dica).
func ir(cena: String, tempo_minimo := 1.0) -> void:
	if _cena != "":
		return # já está trocando
	if ResourceLoader.load_threaded_request(cena) != OK:
		push_error("não deu pra começar a carregar " + cena)
		return
	_cena = cena
	_tempo_minimo = tempo_minimo
	_tempo = 0.0
	_mostrado = 0.0
	_trocou_em = -1.0
	_dica = randi() % DICAS.size()
	tela.modulate.a = 1.0
	visible = true
	get_tree().paused = true # a tela velha para (motor, pontos) enquanto carrega
	set_process(true)


func _process(delta: float) -> void:
	_tempo += delta
	if floorf(_tempo / TROCA_DICA) != floorf((_tempo - delta) / TROCA_DICA):
		_dica = (_dica + 1) % DICAS.size()
	tela.queue_redraw()
	if _trocou_em >= 0.0:
		tela.modulate.a = 1.0 - clampf((_tempo - _trocou_em - DEPOIS) / SUMIR, 0.0, 1.0)
		if tela.modulate.a <= 0.0:
			visible = false
			_cena = ""
			set_process(false)
		return
	var progresso := []
	var estado := ResourceLoader.load_threaded_get_status(_cena, progresso)
	if estado == ResourceLoader.THREAD_LOAD_FAILED or estado == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_error("falha ao carregar " + _cena)
		get_tree().paused = false
		visible = false
		_cena = ""
		set_process(false)
		return
	var real: float = 1.0 if estado == ResourceLoader.THREAD_LOAD_LOADED else (progresso[0] if not progresso.is_empty() else 0.0)
	_mostrado = move_toward(_mostrado, minf(real, _tempo / _tempo_minimo), delta * 2.0)
	if estado == ResourceLoader.THREAD_LOAD_LOADED and _mostrado >= 1.0:
		get_tree().paused = false
		get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(_cena))
		_trocou_em = _tempo


## Fundo preto, o brasão no meio se acendendo de baixo pra cima com o carregamento (o resto em cinza apagado),
## o nome do jogo, uma barra fina com a porcentagem e a dica embaixo. Os créditos ficam na tela Créditos do menu.
func _desenhar() -> void:
	var t := tela.size
	tela.draw_rect(Rect2(Vector2.ZERO, t), E.FUNDO)
	var lado := t.y * 0.3
	var caixa := Rect2(Vector2(t.x * 0.5 - lado * 0.5, t.y * 0.14), Vector2(lado, lado))
	tela.draw_texture_rect(E.BRASAO, caixa, false, Color(1, 1, 1, 0.12)) # a parte que falta, apagada
	var img := Vector2(E.BRASAO.get_size())
	var feito := img.y * _mostrado
	tela.draw_texture_rect_region(E.BRASAO, Rect2(caixa.position + Vector2(0, lado * (1.0 - _mostrado)), Vector2(lado, lado * _mostrado)),
		Rect2(0, img.y - feito, img.x, feito))
	var y := caixa.end.y + t.y * 0.1
	tela.draw_string(E.FONTE_FORTE, Vector2(0, y), "Rolê Januária", HORIZONTAL_ALIGNMENT_CENTER, t.x, 52, E.TEXTO)
	var barra := Rect2(t.x * 0.5 - 180, y + 30, 360, 4)
	tela.draw_rect(barra, E.PAINEL_2)
	tela.draw_rect(Rect2(barra.position, Vector2(barra.size.x * _mostrado, barra.size.y)), E.TEXTO)
	tela.draw_string(E.FONTE, Vector2(0, y + 66), "%d%%" % roundi(_mostrado * 100), HORIZONTAL_ALIGNMENT_CENTER, t.x, 20, E.SUAVE)
	tela.draw_multiline_string(E.FONTE, Vector2(t.x * 0.2, t.y - 70), DICAS[_dica], HORIZONTAL_ALIGNMENT_CENTER, t.x * 0.6, 22, 2, E.SUAVE)
