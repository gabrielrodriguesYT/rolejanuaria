# Ícones do HUD (marcha sobe / desce, menu, câmera, setas e o analógico) na mesma identidade de icons/acelerar.png e icons/freio.png:
# disco escuro, anel cinza e desenho metálico (degradê branco -> cinza na diagonal) com contorno preto fino.
# Desenha em 1600 px (como os originais) e reduz pra 256 px, sem fundo. Rodar: python3 tools/icones_hud.py
import math
import os
from PIL import Image, ImageDraw, ImageFont

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
T = 1600
C = (800, 800)
DISCO = (51, 47, 46, 255)  # cores medidas em icons/1.jpeg
ANEL = (131, 131, 131, 255)
CONTORNO = (0, 0, 0, 255)


def metal(claro, escuro):
    """Degradê diagonal (claro em cima à esquerda), como o metal das manetes do acelerar e do freio."""
    g = Image.new("RGBA", (T, T))
    px = g.load()
    for y in range(0, T, 4):
        for x in range(0, T, 4):
            t = min(max((x + y - 700) / 1700.0, 0.0), 1.0)
            c = tuple(int(claro[k] + (escuro[k] - claro[k]) * t) for k in range(3)) + (255,)
            for dy in range(4):
                for dx in range(4):
                    px[x + dx, y + dy] = c
    return g


def pintar(base, pontos, claro, escuro, largura=7):
    mascara = Image.new("L", (T, T), 0)
    ImageDraw.Draw(mascara).polygon(pontos, fill=255)
    base.paste(metal(claro, escuro), (0, 0), mascara)
    ImageDraw.Draw(base).line(pontos + [pontos[0]], fill=CONTORNO, width=largura, joint="curve")


def engrenagem(dentes=10, r_fora=470, r_dentro=380, cx=800, cy=800):
    pts = []
    for i in range(dentes * 4):
        a = math.tau * i / (dentes * 4) - math.pi / 2
        r = r_fora if i % 4 in (1, 2) else r_dentro
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def seta(para_cima):
    s = 1 if para_cima else -1
    y0 = 800 - s * 330  # ponta
    pts = [(800, y0), (1090, y0 - s * -300), (930, y0 - s * -300), (930, 800 + s * 330),
           (670, 800 + s * 330), (670, y0 - s * -300), (510, y0 - s * -300)]
    return pts


def disco(transparencia=255):
    img = Image.new("RGBA", (T, T), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse((37, 37, T - 37, T - 37), fill=ANEL[:3] + (transparencia,))
    d.ellipse((80, 80, T - 80, T - 80), fill=DISCO[:3] + (transparencia,))
    return img


def girar(pts, graus):
    a = math.radians(graus)
    return [(800 + (x - 800) * math.cos(a) - (y - 800) * math.sin(a), 800 + (x - 800) * math.sin(a) + (y - 800) * math.cos(a)) for x, y in pts]


def seta_lado(direita):
    """Setas de virar (◄ ►): a mesma seta das marchas, deitada, sem a engrenagem."""
    img = disco()
    pintar(img, girar(seta(True), 90 if direita else -90), (255, 255, 255), (165, 165, 165), 9)
    return img.resize((256, 256), Image.LANCZOS)


def analogico_base():
    """Base do analógico: o disco um pouco transparente (dá pra ver a rua) e 4 setinhas cinza nas direções."""
    img = disco(200)
    ponta = [(800, 150), (910, 300), (690, 300)]
    for g in (0, 90, 180, 270):
        pintar(img, girar(ponta, g), (190, 190, 190), (110, 110, 110))
    return img.resize((256, 256), Image.LANCZOS)


def analogico_botao(apertado):
    """Botão do analógico: anel cinza e o miolo de metal; apertado, o anel acende (claro)."""
    img = Image.new("RGBA", (T, T), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse((30, 30, T - 30, T - 30), fill=(225, 225, 225, 255) if apertado else ANEL)
    pintar(img, [(800 + 640 * math.cos(math.tau * i / 90), 800 + 640 * math.sin(math.tau * i / 90)) for i in range(90)],
           (255, 255, 255), (140, 140, 140), 12)
    d.ellipse((800 - 260, 800 - 260, 800 + 260, 800 + 260), outline=(120, 120, 120, 255), width=26)  # cavidade do dedo
    d.ellipse((800 - 290, 800 - 290, 800 + 290, 800 + 290), outline=CONTORNO, width=7)
    return img.resize((256, 256), Image.LANCZOS)


def icone(para_cima):
    img = disco()
    d = ImageDraw.Draw(img)
    # engrenagem do câmbio, mais apagada (cinza), com o furo do eixo
    pintar(img, engrenagem(), (150, 150, 150), (90, 90, 90))
    d.ellipse((800 - 150, 800 - 150, 800 + 150, 800 + 150), fill=DISCO, outline=CONTORNO, width=7)
    # a seta, clara e grande: é ela que se lê no botão pequeno
    pintar(img, seta(para_cima), (255, 255, 255), (165, 165, 165), 9)
    return img.resize((256, 256), Image.LANCZOS)


def casinha():
    """Menu: casinha (volta pro menu)."""
    img = disco()
    d = ImageDraw.Draw(img)
    pintar(img, [(470, 720), (1130, 720), (1130, 1180), (470, 1180)], (255, 255, 255), (165, 165, 165), 9)  # paredes
    pintar(img, [(990, 430), (1080, 430), (1080, 700), (990, 700)], (200, 200, 200), (120, 120, 120))  # chaminé (o telhado cobre o pé)
    pintar(img, [(800, 330), (1260, 780), (340, 780)], (255, 255, 255), (150, 150, 150), 9)  # telhado
    d.rectangle((715, 900, 885, 1180), fill=DISCO, outline=CONTORNO, width=7)  # porta
    return img.resize((256, 256), Image.LANCZOS)


def camera():
    """Câmera: troca a vista entre 1ª e 3ª pessoa."""
    img = disco()
    d = ImageDraw.Draw(img)
    pintar(img, [(610, 330), (990, 330), (1050, 420), (550, 420)], (220, 220, 220), (130, 130, 130))  # visor de cima
    pintar(img, [(360, 410), (1240, 410), (1240, 920), (360, 920)], (255, 255, 255), (150, 150, 150), 9)  # corpo
    for r, cor in [(220, CONTORNO), (205, (120, 120, 120, 255)), (150, CONTORNO), (138, DISCO)]:  # lente
        d.ellipse((800 - r, 665 - r, 800 + r, 665 + r), fill=cor)
    fonte = os.path.join("/usr/share/fonts/noto", "NotoSans-Bold.ttf")
    if os.path.exists(fonte):  # sem a fonte, fica só a câmera
        d.text((800, 1145), "1ª / 3ª", font=ImageFont.truetype(fonte, 250), fill=(255, 255, 255, 255), anchor="mm",
               stroke_width=12, stroke_fill=CONTORNO)
    return img.resize((256, 256), Image.LANCZOS)


def superman():
    """Superman: o piloto deitado e esticado em cima da moto (de lado), com traços de velocidade atrás."""
    img = disco()
    d = ImageDraw.Draw(img)
    for y, x0 in [(560, 230), (700, 170), (840, 230)]:  # traços de velocidade
        d.line([(x0, y), (x0 + 200, y)], fill=(150, 150, 150, 255), width=34)
    for cx in (500, 1140):  # rodas: pneu escuro, aro claro
        d.ellipse((cx - 190, 920, cx + 190, 1300), fill=(5, 5, 5, 255), outline=CONTORNO, width=8)  # bem preto: não vira amarelo no _apertado
        d.ellipse((cx - 120, 990, cx + 120, 1230), outline=(205, 205, 205, 255), width=34)
    d.line([(1140, 1110), (1050, 800)], fill=(210, 210, 210, 255), width=46)  # garfo
    d.line([(500, 1110), (800, 1000)], fill=(160, 160, 160, 255), width=40)  # balança
    pintar(img, [(430, 860), (760, 850), (900, 800), (1080, 790), (1110, 860), (900, 990), (600, 960)], (235, 235, 235), (140, 140, 140), 9)  # tanque e banco
    pintar(img, [(420, 690), (1060, 650), (1150, 700), (1060, 760), (420, 790)], (255, 255, 255), (165, 165, 165), 9)  # piloto deitado
    pintar(img, [(1050, 660), (1330, 640), (1340, 700), (1060, 730)], (230, 230, 230), (140, 140, 140), 9)  # braços esticados
    d.ellipse((1120, 520, 1290, 690), fill=(245, 245, 245, 255), outline=CONTORNO, width=9)  # capacete
    return img.resize((256, 256), Image.LANCZOS)


def cortar_giro():
    """Cortar giro: conta-giros com o ponteiro cravado na faixa vermelha."""
    img = disco()
    d = ImageDraw.Draw(img)
    c, r = (800, 860), 560
    for i in range(11):  # marcas de 0 a 10 (mil rpm), do 225° ao -45°
        a = math.radians(225 - 27 * i)
        cor = (235, 60, 40, 255) if i >= 8 else (235, 235, 235, 255)
        p0 = (c[0] + (r - 120) * math.cos(a), c[1] - (r - 120) * math.sin(a))
        p1 = (c[0] + r * math.cos(a), c[1] - r * math.sin(a))
        d.line([p0, p1], fill=cor, width=48)
    d.arc((c[0] - r, c[1] - r, c[0] + r, c[1] + r), -45 + 0, -45 + 54, fill=(235, 60, 40, 255), width=40)  # faixa vermelha
    a = math.radians(225 - 27 * 9.3)  # ponteiro no corte
    ponta = (c[0] + (r - 40) * math.cos(a), c[1] - (r - 40) * math.sin(a))
    lado = (math.cos(a + math.pi / 2) * 46, -math.sin(a + math.pi / 2) * 46)
    pintar(img, [ponta, (c[0] + lado[0], c[1] + lado[1]), (c[0] - lado[0], c[1] - lado[1])], (255, 255, 255), (170, 170, 170), 9)
    d.ellipse((c[0] - 90, c[1] - 90, c[0] + 90, c[1] + 90), fill=(200, 200, 200, 255), outline=CONTORNO, width=9)
    return img.resize((256, 256), Image.LANCZOS)


def _motinho(img, d):
    """Moto de lado pequena (rodas, garfo, tanque e banco), na metade de baixo do disco."""
    for cx in (480, 1120):
        d.ellipse((cx - 170, 950, cx + 170, 1290), fill=(5, 5, 5, 255), outline=CONTORNO, width=8)
        d.ellipse((cx - 105, 1015, cx + 105, 1225), outline=(205, 205, 205, 255), width=30)
    d.line([(1120, 1120), (1030, 820)], fill=(210, 210, 210, 255), width=42)  # garfo
    d.line([(480, 1120), (780, 1020)], fill=(160, 160, 160, 255), width=38)  # balança
    pintar(img, [(420, 900), (700, 880), (860, 820), (1060, 810), (1090, 880), (880, 1010), (580, 990)], (235, 235, 235), (140, 140, 140), 9)


def descer():
    """Descer da moto: a moto e uma seta saindo dela pra fora e pra baixo."""
    img = disco()
    d = ImageDraw.Draw(img)
    _motinho(img, d)
    pts = [(x * 0.62 + 330, y * 0.62 + 10) for x, y in girar(seta(True), 50)]  # saindo do banco pra cima e pra direita
    pintar(img, pts, (255, 255, 255), (165, 165, 165), 9)
    return img.resize((256, 256), Image.LANCZOS)


def montar():
    """Subir na moto: a seta descendo em cima do banco."""
    img = disco()
    d = ImageDraw.Draw(img)
    _motinho(img, d)
    pts = [(x * 0.75 + 200, y * 0.75 - 100) for x, y in seta(False)]
    pintar(img, pts, (255, 255, 255), (165, 165, 165), 9)
    return img.resize((256, 256), Image.LANCZOS)


def soco():
    """Briga no soco: punho fechado (4 dedos dobrados por cima e o dedão na frente)."""
    img = disco()
    d = ImageDraw.Draw(img)
    pintar(img, [(470, 760), (1130, 760), (1160, 1050), (1050, 1250), (600, 1250), (470, 1050)], (255, 255, 255), (165, 165, 165), 9)  # mão
    for i in range(4):  # dedos
        x0 = 470 + i * 165
        pintar(img, [(x0 + 10 + 70 * math.cos(math.tau * k / 24) + 70, 700 + 110 * math.sin(math.tau * k / 24)) for k in range(24)], (255, 255, 255), (175, 175, 175), 9)
    pintar(img, [(470, 930), (820, 900), (860, 990), (520, 1060)], (225, 225, 225), (140, 140, 140), 9)  # dedão
    pintar(img, [(600, 1250), (1050, 1250), (1030, 1380), (620, 1380)], (200, 200, 200), (120, 120, 120), 9)  # pulso
    return img.resize((256, 256), Image.LANCZOS)


def pistola():
    """Pistola 9 mm de lado (cano pra direita)."""
    img = disco()
    pintar(img, [(330, 560), (1290, 560), (1290, 790), (800, 790), (780, 860), (700, 860), (690, 790), (600, 790),
                 (560, 1250), (330, 1250), (420, 790), (330, 790)], (255, 255, 255), (150, 150, 150), 9)
    d = ImageDraw.Draw(img)
    d.line([(700, 800), (700, 960), (860, 960), (860, 790)], fill=CONTORNO, width=24)  # guarda-mato
    d.line([(400, 620), (1230, 620)], fill=(120, 120, 120, 255), width=18)  # ferrolho
    return img.resize((256, 256), Image.LANCZOS)


def atirar():
    """Atirar: a mira (círculo, cruz e o ponto)."""
    img = disco()
    d = ImageDraw.Draw(img)
    for w, cor in [(110, CONTORNO), (80, (255, 255, 255, 255))]:
        d.ellipse((800 - 400, 800 - 400, 800 + 400, 800 + 400), outline=cor, width=w)
        for a, b in [((800, 280), (800, 620)), ((800, 980), (800, 1320)), ((280, 800), (620, 800)), ((980, 800), (1320, 800))]:
            d.line([a, b], fill=cor, width=w)
    d.ellipse((740, 740, 860, 860), fill=(235, 60, 40, 255), outline=CONTORNO, width=8)
    return img.resize((256, 256), Image.LANCZOS)


def celular():
    """Celular: o aparelho em pé (metal), com a tela escura e 4 apps."""
    img = disco()
    d = ImageDraw.Draw(img)
    pintar(img, [(560, 300), (1040, 300), (1040, 1300), (560, 1300)], (255, 255, 255), (150, 150, 150), 9)
    d.rounded_rectangle((610, 400, 990, 1150), radius=30, fill=DISCO, outline=CONTORNO, width=7)  # tela
    for cx in (720, 880):
        for cy in (560, 730):
            d.rounded_rectangle((cx - 55, cy - 55, cx + 55, cy + 55), radius=24, fill=(205, 205, 205, 255))  # apps
    d.ellipse((770, 1190, 830, 1250), fill=DISCO)  # botão
    return img.resize((256, 256), Image.LANCZOS)


def boneco(ossos, cabeca, extra=None):
    """Bonequinho de metal (a pé: correr, pular, agachar): ossos = linhas grossas [(a, b), ...], cabeca = (x, y)."""
    from PIL import ImageFilter
    img = disco()
    m = Image.new("L", (T, T), 0)
    d = ImageDraw.Draw(m)
    for a, b in ossos:
        d.line([a, b], fill=255, width=118)
        for p in (a, b):
            d.ellipse((p[0] - 59, p[1] - 59, p[0] + 59, p[1] + 59), fill=255)
    d.ellipse((cabeca[0] - 105, cabeca[1] - 105, cabeca[0] + 105, cabeca[1] + 105), fill=255)
    if extra:
        extra(d)
    img.paste(Image.new("RGBA", (T, T), CONTORNO), (0, 0), m.filter(ImageFilter.MaxFilter(17)))  # contorno preto fino
    img.paste(metal((255, 255, 255), (165, 165, 165)), (0, 0), m)
    return img.resize((256, 256), Image.LANCZOS)


def correr():
    def tracos(d):  # riscos de velocidade atrás
        for y, x0 in [(640, 260), (800, 200), (960, 260)]:
            d.line([(x0, y), (x0 + 200, y)], fill=255, width=60)
    return boneco([((930, 560), (800, 880)), ((900, 620), (720, 700)), ((720, 700), (640, 600)), ((900, 620), (1040, 760)),
                   ((1040, 760), (1150, 690)), ((800, 880), (1010, 990)), ((1010, 990), (990, 1240)), ((800, 880), (680, 1070)),
                   ((680, 1070), (500, 1110))], (980, 420), tracos)


def pular():
    def chao(d):
        d.line([(430, 1350), (1170, 1350)], fill=255, width=60)
    return boneco([((800, 560), (800, 860)), ((800, 600), (640, 470)), ((640, 470), (600, 330)), ((800, 600), (960, 470)),
                   ((960, 470), (1000, 330)), ((800, 860), (650, 960)), ((650, 960), (720, 1110)), ((800, 860), (950, 960)),
                   ((950, 960), (880, 1110))], (800, 420), chao)


def agachar():
    def chao(d):
        d.line([(430, 1350), (1170, 1350)], fill=255, width=60)
    return boneco([((760, 740), (820, 1000)), ((780, 800), (960, 900)), ((960, 900), (1030, 1010)), ((820, 1000), (1030, 1030)),
                   ((1030, 1030), (1000, 1290)), ((820, 1000), (650, 1110)), ((650, 1110), (640, 1290))], (730, 610), chao)


def ligar():
    """Liga / desliga a moto: o símbolo de energia (anel aberto em cima e o traço no meio)."""
    from PIL import ImageFilter
    img = disco()
    m = Image.new("L", (T, T), 0)
    d = ImageDraw.Draw(m)
    d.arc((450, 470, 1150, 1170), -60, 240, fill=255, width=120)
    d.line([(800, 330), (800, 800)], fill=255, width=130)
    for p in [(800, 330), (800, 800)]:
        d.ellipse((p[0] - 65, p[1] - 65, p[0] + 65, p[1] + 65), fill=255)
    img.paste(Image.new("RGBA", (T, T), CONTORNO), (0, 0), m.filter(ImageFilter.MaxFilter(17)))
    img.paste(metal((255, 255, 255), (165, 165, 165)), (0, 0), m)
    return img.resize((256, 256), Image.LANCZOS)


if __import__("sys").argv[1:] == ["ligar"]:
    ligar().save(os.path.join(RAIZ, "icons", "ligar.png"))
    raise SystemExit
for nome, f in [("correr", correr), ("pular", pular), ("agachar", agachar)]:
    f().save(os.path.join(RAIZ, "icons", nome + ".png"))
    print("icons/%s.png" % nome)
if __import__("sys").argv[1:] == ["a_pe"]:
    raise SystemExit  # só os 3 de cima (os outros já estão prontos)
for nome, cima in [("marcha_sobe", True), ("marcha_desce", False)]:
    icone(cima).save(os.path.join(RAIZ, "icons", nome + ".png"))
    print("icons/%s.png" % nome)
for nome, img in [("seta_esquerda", seta_lado(False)), ("seta_direita", seta_lado(True)), ("analogico_base", analogico_base()),
                  ("analogico_botao", analogico_botao(False)), ("analogico_botao_apertado", analogico_botao(True))]:
    img.save(os.path.join(RAIZ, "icons", nome + ".png"))
    print("icons/%s.png" % nome)
casinha().save(os.path.join(RAIZ, "icons", "menu.png"))
camera().save(os.path.join(RAIZ, "icons", "camera.png"))
print("icons/menu.png icons/camera.png")
superman().save(os.path.join(RAIZ, "icons", "superman.png"))
cortar_giro().save(os.path.join(RAIZ, "icons", "cortar_giro.png"))
print("icons/superman.png icons/cortar_giro.png")
for nome, f in [("celular", celular), ("descer", descer), ("montar", montar), ("soco", soco), ("pistola", pistola), ("atirar", atirar)]:
    f().save(os.path.join(RAIZ, "icons", nome + ".png"))
    print("icons/%s.png" % nome)
