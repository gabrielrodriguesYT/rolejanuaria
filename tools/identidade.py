# Identidade visual tirada da bandeira de Januária (icons/bandeira januária.jpeg): azul, amarelo e a flâmula vermelha
# com o corte em "V" (rabo de andorinha). Gera em identidade/ as texturas que tools/gerar_tema.gd usa nos botões e
# cards, e as versões "_apertado" dos ícones do HUD (o disco fica amarelo ao tocar). Rodar: python3 tools/identidade.py
import os
import numpy as np
from PIL import Image, ImageDraw

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SAIDA = os.path.join(RAIZ, "identidade")
AZUL, AMARELO, VERMELHO = (3, 30, 159), (252, 221, 71), (249, 35, 7)  # medidas na bandeira
NOITE = (11, 15, 58)  # sombra e contorno: o azul da bandeira quase preto
CINZA = (120, 126, 160)  # botão desligado
APERTADO = (215, 217, 220)  # o disco do ícone ao tocar: cinza claro (o jogo é preto e cinza)
W, H, V, SOMBRA, X = 120, 72, 20, 7, 4  # tamanho, fundo do "V", sombra sólida, superamostragem


def flamula(nome, cor, contorno, apertado=False):
    """Retângulo com o "V" da flâmula na esquerda e sombra sólida (sem desfoque) embaixo à direita.
    Apertado: sem sombra e a flâmula desce pro lugar da sombra (afunda)."""
    img = Image.new("RGBA", (W * X, H * X), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    w, h, s = (W - SOMBRA) * X, (H - SOMBRA) * X, SOMBRA * X

    def forma(dx, dy):
        return [(dx, dy), (dx + w - 1, dy), (dx + w - 1, dy + h - 1), (dx, dy + h - 1), (dx + V * X, dy + h / 2)]

    if apertado:
        d.polygon(forma(s, s), fill=cor, outline=contorno, width=3 * X)
    else:
        d.polygon(forma(s, s), fill=NOITE)
        d.polygon(forma(0, 0), fill=cor, outline=contorno, width=3 * X)
    img.resize((W, H), Image.LANCZOS).save(os.path.join(SAIDA, nome + ".png"))


def icone_apertado(nome):
    """O disco escuro do ícone vira amarelo (o desenho de metal e o contorno ficam)."""
    caminho = os.path.join(RAIZ, "icons", nome + ".png")
    a = np.array(Image.open(caminho).convert("RGBA")).astype(float)
    dist = np.linalg.norm(a[:, :, :3] - (51, 47, 46), axis=2)  # cor do disco (tools/icones_hud.py)
    # só o fundo do disco: o pedaço escuro ligado à borda (as sombras do desenho de metal ficam escuras)
    perto = Image.fromarray(np.where(dist < 70, 255, 0).astype(np.uint8)).copy()  # copy: a imagem do numpy não aceita floodfill
    n = perto.width
    for k in range(36):
        ang = k * np.pi / 18
        semente = (int(n / 2 + 0.43 * n * np.cos(ang)), int(n / 2 + 0.43 * n * np.sin(ang)))
        if perto.getpixel(semente) == 255:
            ImageDraw.floodfill(perto, semente, 128)
    fundo = np.array(perto) == 128
    peso = (np.clip(1.0 - dist / 70.0, 0.0, 1.0) * fundo)[:, :, None]
    a[:, :, :3] = a[:, :, :3] * (1 - peso) + np.array(APERTADO) * peso
    Image.fromarray(a.astype(np.uint8), "RGBA").save(caminho.replace(".png", "_apertado.png"))


os.makedirs(SAIDA, exist_ok=True)
flamula("botao", AMARELO, NOITE)
flamula("botao_aceso", VERMELHO, NOITE)
flamula("botao_apertado", VERMELHO, NOITE, True)
flamula("botao_desligado", CINZA, NOITE)
flamula("card", AZUL, AMARELO)
flamula("faixa", VERMELHO, NOITE)
for n in ["acelerar", "freio", "marcha_sobe", "marcha_desce", "menu", "camera", "seta_esquerda", "seta_direita", "superman", "cortar_giro", "descer", "montar", "soco", "pistola", "atirar", "celular", "correr", "pular", "agachar", "ligar"]:
    icone_apertado(n)
# o botão do analógico (cinza, sem disco escuro) fica todo amarelado ao tocar
b = np.array(Image.open(os.path.join(RAIZ, "icons", "analogico_botao.png")).convert("RGBA")).astype(float)
b[:, :, :3] = b[:, :, :3] / 255.0 * np.array(AMARELO)
Image.fromarray(b.astype(np.uint8), "RGBA").save(os.path.join(RAIZ, "icons", "analogico_botao_apertado.png"))

