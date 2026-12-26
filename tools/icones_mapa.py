#!/usr/bin/env python3
# Gera dados/icones_mapa.png: os ícones dos mapas (scripts/icones_mapa.gd), brancos em fundo transparente,
# 64 px cada, em grade de 8 colunas, na ordem de NOMES (a mesma de ICONES em scripts/icones_mapa.gd).
# Os desenhos são do Material Design Icons (Pictogrammers, licença Apache 2.0), lidos de uma Nerd Font instalada.
# Rodar: python3 tools/icones_mapa.py
import os
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

FONTE = "/usr/share/fonts/TTF/MesloLGMDZNerdFont-Regular.ttf"
NOMES = ["silverware_fork_knife", "ice_cream", "pizza", "baguette", "coffee", "glass_mug_variant", "hamburger",
         "food_drumstick", "cake_variant", "cart", "shopping", "tshirt_crew", "cellphone", "shoe_heel", "hammer_wrench",
         "glasses", "paw", "wrench", "gas_station", "pill", "hospital_box", "tooth", "school", "church", "bank", "clover",
         "bed", "dumbbell", "content_cut", "motorbike", "bus", "flag_checkered", "bridge", "magnify", "close",
         "arrow_left", "crosshairs_gps", "plus", "minus", "directions", "map_marker", "road_variant"]
CEL, COLUNAS = 64, 8

cmap = {nome: cod for cod, nome in TTFont(FONTE).getBestCmap().items()}
fonte = ImageFont.truetype(FONTE, 52)
linhas = (len(NOMES) + COLUNAS - 1) // COLUNAS
atlas = Image.new("RGBA", (CEL * COLUNAS, CEL * linhas), (255, 255, 255, 0))
for i, nome in enumerate(NOMES):
    letra = chr(cmap["md-" + nome])
    x0, y0, x1, y1 = fonte.getbbox(letra)
    escala = min(1.0, 50.0 / max(x1 - x0, y1 - y0))  # cabe em 50 px, centrado na célula
    cel = Image.new("RGBA", (CEL * 2, CEL * 2), (255, 255, 255, 0))
    ImageDraw.Draw(cel).text((CEL - (x0 + x1) / 2, CEL - (y0 + y1) / 2), letra, font=fonte, fill=(255, 255, 255, 255))
    if escala < 1.0:
        cel = cel.resize((int(CEL * 2 * escala), int(CEL * 2 * escala)), Image.LANCZOS)
    cel = cel.crop((cel.width // 2 - CEL // 2, cel.height // 2 - CEL // 2, cel.width // 2 + CEL // 2, cel.height // 2 + CEL // 2))
    atlas.alpha_composite(cel, ((i % COLUNAS) * CEL, (i // COLUNAS) * CEL))
saida = os.path.join(os.path.dirname(__file__), "..", "dados", "icones_mapa.png")
atlas.save(saida)
print("ok:", os.path.abspath(saida), atlas.size, len(NOMES), "ícones")
