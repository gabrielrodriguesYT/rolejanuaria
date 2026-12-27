extends RefCounted
## Cores e fontes do jogo (tons de cinza e preto, limpo): o tema (tools/gerar_tema.gd) e as telas desenhadas à mão
## (carregamento, menu, celular, HUD) usam daqui. Da identidade de Januária só fica o brasão.

const FUNDO := Color("#0d0e10") # fundo das telas
const PAINEL := Color("#17191c") # cards, celular, listas
const PAINEL_2 := Color("#22252a") # botão normal
const BORDA := Color("#33373d")
const TEXTO := Color("#f2f3f5")
const SUAVE := Color("#9aa0a8") # texto secundário
const DESTAQUE := Color("#ffffff") # escolhido / apertado: fundo branco, letra preta
const VERDE := Color("#4cd38a") # dinheiro entrando, ok
const ALERTA := Color("#ff5a52") # multa, dinheiro negativo, polícia
const AMARELO := Color("#ffd23f") # destaque de rua: velocímetro, pontos e avisos
const LARANJA := Color("#ff9f1c") # combo ativo e mensagens quentes
const BRASAO := preload("res://identidade/brasao.png")
const FONTE := preload("res://identidade/fontes/NotoSans-Medium.ttf")
const FONTE_FORTE := preload("res://identidade/fontes/NotoSans-Bold.ttf")


## Caixa lisa de canto arredondado (painéis e botões desenhados no código).
static func caixa(cor: Color, raio := 14, borda := Color.TRANSPARENT, largura := 0) -> StyleBoxFlat:
	var c := StyleBoxFlat.new()
	c.bg_color = cor
	c.set_corner_radius_all(raio)
	c.border_color = borda
	c.set_border_width_all(largura)
	c.content_margin_left = 18
	c.content_margin_right = 18
	c.content_margin_top = 10
	c.content_margin_bottom = 10
	c.anti_aliasing = true
	return c
