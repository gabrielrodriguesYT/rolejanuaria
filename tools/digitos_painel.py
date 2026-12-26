# Dígitos pra redesenhar km/h e marcha na própria imagem da tela do painel, no estilo dos que vêm nela:
# - Streetfighter V4 S (modelos/motos/ducati_Image_4.jpg): pretos, grossos e estreitos (a marcha em itálico, como o "N");
# - BMW M4 GT3 (modelos/carros/m4_Image_35.jpg): brancos (o "000" apagado da tela) e a marcha verde (o "8").
# scripts/moto.gd recorta daqui e cola na imagem da tela. Linha 1: 0-9 da velocidade; linha 2: R N 1-6 da marcha.
# Rodar: python3 tools/digitos_painel.py
import os
from PIL import Image, ImageDraw, ImageFont

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTE = "/usr/share/fonts/noto/NotoSans-Bold.ttf"
X = 4  # superamostragem


def glifo(c, tam, italico, tinta):
    w, h = tam[0] * X, tam[1] * X
    f = ImageFont.truetype(FONTE, int(h * 1.18))
    img = Image.new("RGBA", (w * 2, h), (0, 0, 0, 0))
    ImageDraw.Draw(img).text((w, h * 0.5), c, font=f, fill=tinta, anchor="mm")
    caixa = img.getbbox()
    img = img.crop((caixa[0], 0, caixa[2], h))
    img = img.resize((int(w * 0.92), h), Image.LANCZOS)  # mais estreito, como o da tela
    if italico:
        img = img.transform(img.size, Image.AFFINE, (1, 0.2, -0.1 * h, 0, 1, 0), Image.BICUBIC)
    cel = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cel.alpha_composite(img, ((w - img.width) // 2, 0))
    return cel.resize(tam, Image.LANCZOS)


PAINEIS = [  # arquivo, células da velocidade e da marcha, tinta delas, marcha em itálico
    ("motos/ducati_digitos.png", (17, 24), (26, 31), (22, 22, 22, 255), (22, 22, 22, 255), True),
    ("carros/m4_digitos.png", (12, 16), (12, 16), (235, 235, 225, 255), (70, 210, 90, 255), False),
    # ZX-6R (modelos/motos/zx6r_lcd.png, recorte da textura de adesivos): LCD azul-acinzentado, espelhado como na textura
    ("motos/zx6r_digitos.png", (120, 115), (42, 58), (72, 98, 120, 255), (72, 98, 120, 255), True, True),
]
for arquivo, VEL, MARCHA, tinta_vel, tinta_marcha, italico, *resto in PAINEIS:
    espelho = bool(resto and resto[0])
    atlas = Image.new("RGBA", (max(10 * VEL[0], 8 * MARCHA[0]), VEL[1] + MARCHA[1]), (0, 0, 0, 0))
    for i, c in enumerate("0123456789"):
        g = glifo(c, VEL, italico and espelho, tinta_vel)
        atlas.alpha_composite(g.transpose(Image.FLIP_LEFT_RIGHT) if espelho else g, (i * VEL[0], 0))
    for i, c in enumerate("RN123456"):
        g = glifo(c, MARCHA, italico, tinta_marcha)
        atlas.alpha_composite(g.transpose(Image.FLIP_LEFT_RIGHT) if espelho else g, (i * MARCHA[0], VEL[1]))
    atlas.save(os.path.join(RAIZ, "modelos", arquivo))
# recorte do LCD da ZX-6R em resolução cheia (a textura de 4096 vai pro jogo reduzida a 1024): sai de prints/_decal4k.png,
# a Image_12 tirada do example/3d/veiculos/zx6r.glb pelo Blender
DECAL = os.path.join(RAIZ, "prints", "_decal4k.png")
if os.path.exists(DECAL):
    Image.open(DECAL).convert("RGB").crop((3300, 3050, 4096, 3800)).save(os.path.join(RAIZ, "modelos", "motos", "zx6r_lcd.png"))
