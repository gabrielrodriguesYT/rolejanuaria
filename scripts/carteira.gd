extends Node
## Dinheiro do jogador, salvo no aparelho: entra pelos trabalhos do celular e sai em multas (sinal, polícia),
## gasolina e motos (garagem). Começa com R$ 300 e a CG 160.

const E := preload("res://scripts/estilo.gd")

static var ARQUIVO: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "carteira.cfg"
const INICIAL := 300.0

var saldo := INICIAL
var _tempo_aviso := 0.0

@onready var rotulo: Label = $"../HUD/Dinheiro"
@onready var aviso: Label = $"../HUD/Multa"


func _ready() -> void:
	assert(reais(1293.47) == "R$ 1.293,47" and reais(-293.47) == "-R$ 293,47" and reais(0.5) == "R$ 0,50")
	saldo = ler()
	aviso.visible = false
	rotulo.visible = true


## O saldo salvo (a garagem lê sem estar no jogo).
static func ler() -> float:
	var cfg := ConfigFile.new()
	if cfg.load(ARQUIVO) != OK:
		return INICIAL
	return cfg.get_value("carteira", "saldo", INICIAL)


static func gravar(valor: float) -> void:
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO) # mantém o resto (pistola, conversa vista)
	cfg.set_value("carteira", "saldo", valor)
	cfg.save(ARQUIVO)


func multar(valor: float, motivo: String) -> void:
	saldo -= valor
	gravar(saldo)
	_avisar("MULTA! %s\n-%s" % [motivo, reais(valor)], E.ALERTA)


## Paga (gasolina): sem aviso grande, só desconta.
func pagar(valor: float) -> void:
	saldo -= valor
	gravar(saldo)


func ganhar(valor: float, motivo: String) -> void:
	saldo += valor
	gravar(saldo)
	_avisar("%s\n+%s" % [motivo, reais(valor)], E.VERDE)


func _avisar(texto: String, cor: Color) -> void:
	aviso.text = texto
	aviso.add_theme_color_override("font_color", cor)
	_tempo_aviso = 4.0


func _process(delta: float) -> void:
	rotulo.text = reais(saldo)
	rotulo.add_theme_color_override("font_color", E.ALERTA if saldo < 0.0 else E.TEXTO)
	_tempo_aviso -= delta
	aviso.visible = _tempo_aviso > 0.0
	aviso.modulate.a = clampf(_tempo_aviso, 0.0, 1.0)


## 1293.47 -> "R$ 1.293,47" (jeito brasileiro).
static func reais(v: float) -> String:
	var centavos := roundi(absf(v) * 100.0)
	var inteiro := str(centavos / 100)
	var milhares := ""
	while inteiro.length() > 3:
		milhares = "." + inteiro.right(3) + milhares
		inteiro = inteiro.left(inteiro.length() - 3)
	return "%sR$ %s%s,%02d" % ["-" if v < 0.0 and centavos > 0 else "", inteiro, milhares, centavos % 100]
