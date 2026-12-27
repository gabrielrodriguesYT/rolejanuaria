extends RefCounted
## Logos das placas (dados/logos/, origem em dados/logos/LEIA.txt): qual logo vai em cada loja pelo nome, e a cor
## do fundo da placa atrás dele. scripts/mapa.gd põe o logo como Sprite3D na frente da placa.

const PASTA := "res://dados/logos/"
# [pedaços do nome (minúsculo), arquivo, cor do fundo da placa]; o primeiro que bater vale
const LOGOS := [
	[["supermercados bh", "bh atacado", "posto bh"], "bh", Color(1, 1, 1)],
	[["bom preço"], "bompreco", Color(0.15, 0.16, 0.18)],
	[["mart minas"], "martminas", Color(0.0, 0.55, 0.27)],
	[["amora"], "amora", Color(0.24, 0.15, 0.09)],
	[["academia barra", "barra ct"], "barra", Color(0.05, 0.05, 0.06)],
	[["elite sports"], "elite", Color(0.04, 0.05, 0.04)],
	[["petrobras", "br mania"], "petrobras", Color(1, 1, 1)],
	[["shell"], "shell", Color(1.0, 0.83, 0.0)],
	[["ipiranga"], "ipiranga", Color(1.0, 0.87, 0.0)],
	[["/ale", " ale ", "posto ale"], "ale", Color(1, 1, 1)],
	[["loter"], "loterias", Color(1, 1, 1)],
	[["caixa econ", "caixa aqui", "correspondente caixa"], "caixa", Color(1, 1, 1)],
	[["banco do brasil"], "bb", Color(0.99, 0.87, 0.0)],
	[["bradesco"], "bradesco", Color(1, 1, 1)],
	[["itaú", "itau"], "itau", Color(0.93, 0.44, 0.0)],
	[["sicoob"], "sicoob", Color(1, 1, 1)],
	[["pague menos"], "paguemenos", Color(1, 1, 1)],
	[["ultra popular"], "ultrapopular", Color(0.0, 0.27, 0.63)],
	[["boticário", "boticario"], "boticario", Color(1, 1, 1)],
	[["cacau show"], "cacaushow", Color(0.95, 0.9, 0.84)],
	[["americanas"], "americanas", Color(0.89, 0.07, 0.18)],
	[["zema"], "zema", Color(0.0, 0.3, 0.59)],
	[["vivo"], "vivo", Color(1, 1, 1)],
]

static var _texturas := {}


## [arquivo, cor do fundo] do logo da loja, ou [] se não tiver.
static func achar(nome: String) -> Array:
	var n := " " + nome.to_lower() + " "
	for l in LOGOS:
		for chave: String in l[0]:
			if n.contains(chave):
				return [l[1], l[2]]
	return []


static func textura(arquivo: String) -> Texture2D:
	if not _texturas.has(arquivo):
		_texturas[arquivo] = load(PASTA + arquivo + ".png")
	return _texturas[arquivo]


## Sprite do logo encaixado numa placa de `largura` x `altura` m (mantém a proporção), virado pra `giro`.
static func sprite(arquivo: String, pos: Vector3, giro: float, largura: float, altura: float) -> Sprite3D:
	var t := textura(arquivo)
	var s := Sprite3D.new()
	s.texture = t
	s.pixel_size = minf(largura / t.get_width(), altura / t.get_height())
	s.position = pos
	s.rotation.y = giro
	s.double_sided = false
	s.shaded = true
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if OS.has_feature("mobile") else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	s.visibility_range_end = 220.0
	return s
