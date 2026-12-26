#!/usr/bin/env python3
# Redesenha as placas das lojas de Januária que não têm logo publicado (dados/logos/<id>.png), copiando cor, letra e
# arrumação das fachadas nas fotos do Google Maps (2023-2024). As redes grandes vêm do Wikimedia Commons (domínio
# público, ver dados/logos/LEIA.txt). Rodar: python3 tools/logos_locais.py
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

PASTA = os.path.join(os.path.dirname(__file__), "..", "dados", "logos")
F = os.path.expanduser("~/.local/share/fonts/")
PESADA = F + "SF-Pro-Display-Heavy.otf"
PRETA = F + "SF-Pro-Display-Black.otf"
NEGRITO = F + "SF-Pro-Display-Bold.otf"
ITALICA = "/usr/share/fonts/TTF/FiraSansCompressed-HeavyItalic.ttf"
CONDENSADA = F + "BebasNeue-Regular.ttf"


def placa(w, h, fundo):
    return Image.new("RGBA", (w, h), fundo)


def texto(im, xy, t, fonte, tam, cor, ancora="mm", contorno=0, cor_contorno=None):
    d = ImageDraw.Draw(im)
    d.text(xy, t, font=ImageFont.truetype(fonte, tam), fill=cor, anchor=ancora, stroke_width=contorno, stroke_fill=cor_contorno)


def bompreco():  # faixa grafite, emblema verde redondo, BOM PREÇO branco e "supermercado" verde
    im = placa(1024, 256, (38, 41, 45, 255))
    d = ImageDraw.Draw(im)
    d.ellipse((60, 38, 240, 218), fill=(18, 112, 64))
    d.ellipse((84, 62, 216, 194), outline=(240, 240, 240), width=10)
    d.arc((104, 82, 196, 174), 200, 340, fill=(240, 240, 240), width=14)
    d.line((112, 150, 190, 150), fill=(240, 240, 240), width=12)
    texto(im, (620, 112), "BOM PREÇO", PRETA, 128, (245, 245, 245))
    texto(im, (620, 205), "supermercado", NEGRITO, 54, (40, 170, 90))
    return im


def amora():  # letreiro roxo em letra cursiva gorda, folhinha verde, sobre a madeira escura
    im = placa(1024, 384, (60, 38, 24, 255))
    texto(im, (512, 92), "Açaiteria e Sorveteria", NEGRITO, 64, (200, 120, 230), contorno=4, cor_contorno=(255, 255, 255))
    texto(im, (512, 250), "Amora", ITALICA, 230, (176, 70, 210), contorno=10, cor_contorno=(255, 255, 255))
    d = ImageDraw.Draw(im)
    d.ellipse((820, 150, 890, 200), fill=(90, 180, 60))
    d.ellipse((860, 130, 920, 180), fill=(120, 200, 70))
    return im


def barra():  # fachada preta, BARRA amarelo em itálico grosso, "CENTRO DE TREINAMENTO" embaixo
    im = placa(1024, 300, (14, 14, 16, 255))
    texto(im, (512, 130), "BARRA", ITALICA, 230, (250, 200, 20), contorno=6, cor_contorno=(120, 80, 0))
    texto(im, (512, 255), "CENTRO DE TREINAMENTO", PESADA, 54, (250, 200, 20))
    return im


def elite():  # preto e verde, como o banner da academia
    im = placa(1024, 300, (10, 12, 10, 255))
    d = ImageDraw.Draw(im)
    d.ellipse((40, 40, 260, 260), fill=(20, 150, 60))
    d.polygon([(150, 70), (225, 150), (150, 230), (75, 150)], fill=(10, 12, 10))
    texto(im, (640, 125), "ELITE", PRETA, 170, (30, 190, 80))
    texto(im, (640, 245), "SPORTS FITNESS", PESADA, 64, (240, 240, 240))
    return im


def martminas():  # verde com a letra branca, "atacado & varejo" em amarelo
    im = placa(1024, 300, (0, 140, 70, 255))
    texto(im, (512, 125), "mart minas", PRETA, 170, (255, 255, 255))
    texto(im, (512, 245), "ATACADO & VAREJO", PESADA, 64, (255, 215, 0))
    return im


def ultrapopular():
    im = placa(1024, 280, (0, 70, 160, 255))
    texto(im, (512, 115), "Ultra Popular", PRETA, 150, (255, 210, 0))
    texto(im, (512, 225), "DROGARIAS", PESADA, 60, (255, 255, 255))
    return im


def zema():
    im = placa(1024, 256, (0, 76, 150, 255))
    texto(im, (512, 128), "Zema", PRETA, 190, (255, 255, 255))
    return im


def americanas():
    im = placa(1024, 256, (226, 19, 46, 255))
    texto(im, (512, 120), "americanas", PRETA, 170, (255, 255, 255))
    return im


if __name__ == "__main__":
    for nome, f in [("bompreco", bompreco), ("amora", amora), ("barra", barra), ("elite", elite), ("martminas", martminas),
                    ("ultrapopular", ultrapopular), ("zema", zema), ("americanas", americanas)]:
        f().save(os.path.join(PASTA, nome + ".png"))
        print("ok:", nome)
