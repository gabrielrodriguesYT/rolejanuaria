extends RefCounted
## Ícones e categorias dos estabelecimentos nos mapas (scripts/minimapa.gd e scripts/mapa_tela.gd), no jeito do Google
## Maps: bolinha na cor da categoria com o desenho branco dentro. Desenhos do Material Design Icons (Pictogrammers,
## Apache 2.0) em dados/icones_mapa.png, gerado por tools/icones_mapa.py.

const ATLAS := preload("res://dados/icones_mapa.png")
const CEL := 64
const COLUNAS := 8
# mesma ordem de NOMES em tools/icones_mapa.py
enum {GARFO, SORVETE, PIZZA, PAO, CAFE, CHOPP, LANCHE, FRANGO, BOLO, CARRINHO, SACOLA, CAMISA, CELULAR, SAPATO,
	FERRAMENTAS, OCULOS, PATA, CHAVE, POSTO, REMEDIO, HOSPITAL, DENTE, ESCOLA, IGREJA, BANCO, TREVO, CAMA, HALTER,
	TESOURA, MOTO, ONIBUS, BANDEIRA, PONTE, LUPA, FECHAR, VOLTAR, MIRA, MAIS, MENOS, ROTA, MARCADOR, RUA}

# ramo: [cor, nome da categoria, ícone, importância (quanto maior, aparece mais de longe)]
const RAMOS := {
	mercado = [Color("#1a73e8"), "Mercados", CARRINHO, 5], posto = [Color("#1a73e8"), "Postos", POSTO, 5],
	saude = [Color("#d93025"), "Saúde", HOSPITAL, 5], escola = [Color("#8d6e63"), "Escolas", ESCOLA, 4],
	banco = [Color("#5f6f80"), "Bancos", BANCO, 4], motos = [Color("#3949ab"), "Motos", MOTO, 3],
	farmacia = [Color("#d93025"), "Farmácias", REMEDIO, 3], loterica = [Color("#5f6f80"), "Lotéricas", TREVO, 3],
	hotel = [Color("#d01884"), "Hotéis", CAMA, 3], igreja = [Color("#70757a"), "Igrejas", IGREJA, 3],
	comida = [Color("#e8710a"), "Comida", GARFO, 2], academia = [Color("#129eaf"), "Academias", HALTER, 2],
	beleza = [Color("#a142f4"), "Beleza", TESOURA, 1], loja = [Color("#1a73e8"), "Lojas", SACOLA, 1],
}
# ícone mais certo pelo nome (começo de palavra), conferido em ordem dentro do ramo
const PALAVRAS := {
	comida = [[["acai", "sorvet", "picol", "gelat"], SORVETE], [["pizz"], PIZZA], [["padaria", "panific", "pao "], PAO],
		[["cafe", "cafeteria"], CAFE], [["bar ", "chop", "cervej", "bebida", "espetinho", "boteco", "adega"], CHOPP],
		[["lanch", "burg", "hamb", "hot dog", "pastel", "salgad"], LANCHE], [["churrasc", "frango", "galeto", "assado"], FRANGO],
		[["doce", "bolo", "confeit", "brigadeir"], BOLO]],
	loja = [[["roupa", "moda", "confec", "boutique", "jeans", "vest"], CAMISA],
		[["celular", "cell", "informatica", "tecno", "eletro", "games"], CELULAR], [["calcad", "sapat"], SAPATO],
		[["material de constr", "constru", "ferrag", "madeir", "tintas", "vidra"], FERRAMENTAS], [["otica"], OCULOS],
		[["pet", "agropec", "veterin", "racao"], PATA], [["auto", "pecas", "mecanic", "oficina", "pneu", "lava"], CHAVE]],
	saude = [[["odonto", "dent", "sorriso"], DENTE]],
}
# marcas conhecidas aparecem antes (de mais longe) que as outras do mesmo ramo
const MARCAS := ["supermercados bh", "bh atacado", "bom preco", "amora", "elite", "academia barra", "caixa", "banco do brasil",
	"bradesco", "itau", "sicoob", "hospital", "petrobras", "shell", "ipiranga", "pague menos", "zema"]
const ACENTOS := {"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a", "é": "e", "ê": "e", "è": "e", "í": "i", "ì": "i",
	"ó": "o", "ô": "o", "õ": "o", "ö": "o", "ú": "u", "ü": "u", "ç": "c"}


## Minúsculas e sem acento, pra busca e pras palavras-chave ("Açaí" acha "acai").
static func normalizar(texto: String) -> String:
	var t := texto.to_lower()
	for a in ACENTOS:
		t = t.replace(a, ACENTOS[a])
	return t


## [ícone, cor, importância, nome da categoria] de um estabelecimento.
static func classificar(nome: String, ramo: String) -> Array:
	var r: Array = RAMOS.get(ramo, RAMOS.loja)
	var n := " " + normalizar(nome) + " "
	var icone: int = r[2]
	for regra: Array in PALAVRAS.get(ramo, []):
		if regra[0].any(func(p: String) -> bool: return n.contains(" " + p)):
			icone = regra[1]
			break
	var importancia: int = r[3] + (2 if MARCAS.any(func(m: String) -> bool: return n.contains(m)) else 0)
	return [icone, r[0], importancia, r[1]]


## Desenho branco (ou na cor dada) do ícone, num quadrado de `lado` px centrado em `centro`.
static func glifo(ci: CanvasItem, centro: Vector2, lado: float, icone: int, cor := Color.WHITE) -> void:
	var origem := Rect2((icone % COLUNAS) * CEL, (icone / COLUNAS) * CEL, CEL, CEL)
	ci.draw_texture_rect_region(ATLAS, Rect2(centro - Vector2(lado, lado) * 0.5, Vector2(lado, lado)), origem, cor)


## Bolinha do Google: sombra, borda branca, círculo na cor da categoria e o desenho branco.
static func bolinha(ci: CanvasItem, centro: Vector2, raio: float, icone: int, cor: Color) -> void:
	ci.draw_circle(centro + Vector2(0, 1.5), raio + 2.0, Color(0, 0, 0, 0.22), true, -1.0, true)
	ci.draw_circle(centro, raio + 1.5, Color.WHITE, true, -1.0, true)
	ci.draw_circle(centro, raio, cor, true, -1.0, true)
	glifo(ci, centro, raio * 1.3, icone)


## Alfinete vermelho do lugar escolhido, com a ponta em `ponta`.
static func alfinete(ci: CanvasItem, ponta: Vector2, icone: int) -> void:
	var c := ponta - Vector2(0, 30)
	var vermelho := Color("#ea4335")
	ci.draw_circle(ponta, 5.0, Color(0, 0, 0, 0.25), true, -1.0, true)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-13, 8), c + Vector2(13, 8), ponta]), Color("#b31412"))
	ci.draw_circle(c, 17.0, Color("#b31412"), true, -1.0, true)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-11.5, 8), c + Vector2(11.5, 8), ponta + Vector2(0, -2)]), vermelho)
	ci.draw_circle(c, 15.5, vermelho, true, -1.0, true)
	glifo(ci, c, 20.0, icone)


## O mesmo desenho como textura (pra TextureRect e botões).
static func textura(icone: int) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = ATLAS
	t.region = Rect2((icone % COLUNAS) * CEL, (icone / COLUNAS) * CEL, CEL, CEL)
	return t
