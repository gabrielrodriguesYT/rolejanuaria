# Prepara o mapa de Januária pro jogo a partir do OpenStreetMap (© colaboradores do OpenStreetMap, licença ODbL).
# Entrada: tools/osm/januaria.json, sul.json, pontes.json (baixados da API Overpass, ver consulta.overpassql) e
#   ms_*.csv.gz (Microsoft Global ML Building Footprints, ODbL: contornos de prédio detectados no satélite),
#   dem_S16W045.tif (Copernicus GLO-30, relevo) e worldcover_januaria.npy (ESA WorldCover 2021 recortado, CC BY 4.0).
# Saída: dados/januaria/ (lidos por scripts/mapa.gd):
#   meta.json      origem, passo e tamanho da grade, nível da água, marcos (lojas, rodoviária, IF...)
#   relevo.bin     float32 nx*nz: altura do chão (m) a cada PASSO metros
#   flags.bin      uint8 nx*nz: o que tem em cada célula (bits em FLAG_*)
#   vegetacao.bin  uint8 nx*nz: classe do ESA WorldCover 2021 (10 árvores, 20 arbustos, 30 capim, 40 plantação, 50 construído, 60 chão nu...)
#   vias.bin       float32 por trecho de via: centro, alturas, largura, tipo e as 4 quinas da faixa
#   casas.bin      float32 por casa (contornos retangulares do satélite): x, z, ângulo, largura, fundo, altura, cor, tipo
#   casas.bin      (tipos: 0 casa de telhado, 1 comércio, 2 apartamentos, 3 galpão, 4 prédio do IF, 5 caixote de laje, 6 posto)
#   predios.bin    float32 por prédio de contorno torto (OSM ou satélite): n, altura, tipo (0 comum, 1 igreja, 2 IF, 3 galpão), x0, z0...
#   quebra_molas.bin float32 por quebra-molas: índice do trecho de via, posição no trecho (0 a 1)
#   estabelecimentos.json [nome, grupo, índice da casa, posição da placa (0/1)] (Overture Maps + Google Maps)
#   canteiros.bin  float32 por pedaço de canteiro central: 4 cantos (x, z), altura, largura do vão inteiro
#   muros.bin      float32 por muro de frente de lote: x0, z0, x1, z1, altura, cor, onde começa o portão (-1 sem)
#   minimapa.png   8 m por pixel nas cores do Google Maps (mapa_fundo.png: o mesmo sem as ruas, pro mapa grande)
#   lugares.json   praças, escolas e hospitais do OSM: [tipo, nome, [[x, z]...]] (scripts/lugares.gd)
#   mapa_vias.bin  float32 por via (pro mapa grande): tipo, índice do nome em meta.json "ruas" (-1 sem nome), n, x0, z0...
# Coordenadas no padrão do Godot: x = leste, z = sul (frente = -z = norte), em metros a partir do centro de Januária.
# Rodar: python3 tools/osm/preparar.py
import gzip, json, math, os, struct, random, zlib
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, spatial

AQUI = os.path.dirname(os.path.abspath(__file__))
SAIDA = os.environ.get("SAIDA") or os.path.join(os.path.dirname(os.path.dirname(AQUI)), "dados", "januaria")
LAT0, LON0 = -15.488, -44.362  # centro (praça / Av. Cônego Ramiro Leite)
KY = 111320.0
KX = 111320.0 * math.cos(math.radians(LAT0))
X0, Z0 = -9500.0, -7500.0  # canto noroeste do mapa
LARGURA, ALTURA = 16000.0, 21000.0
PASSO = 10.0
NX, NZ = int(LARGURA / PASSO) + 1, int(ALTURA / PASSO) + 1
NIVEL_AGUA = 0.0
CENTRO_URBANO = 2600.0  # até aqui é cidade cheia; depois vai rareando
PORTARIA_IF = (-15.44668, -44.37185)  # pórtico e guarita da entrada do IF (satélite)
# semáforos (o OSM não tem nenhum em Januária): os dois primeiros conferidos no Street View (mai/2026);
# os outros dois são cruzamentos movimentados do centro escolhidos pra completar
SINAIS = [(-15.483745, -44.364867, True),   # Av. Cônego Ramiro Leite x Av. Mal. Eurico Gaspar Dutra (Praça Sete Rodas)
          (-15.478355, -44.369349, True),   # Av. Cônego Ramiro Leite x Av. Leão XIII (Praça Cristo Redentor)
          (-15.485019, -44.363755, False),  # Av. Cônego Ramiro Leite x R. Cícero Torres / R. Padre João Maria
          (-15.490528, -44.364318, False)]  # Av. Mal. Teodoro da Fonseca x Av. Coronel Cassiano (BR-135 na cidade)

FLAG_VIA, FLAG_URBANO, FLAG_AGUA, FLAG_PARQUE, FLAG_CONSTRUIDO, FLAG_AREIA, FLAG_AUTODROMO = 1, 2, 4, 8, 16, 32, 64
# tipos de via (também usados no jogo): 0 rodovia, 1 avenida, 2 rua asfaltada, 3 rua de terra, 4 estrada de terra, 5 autódromo,
# 6 ponte, 7 rua de paralelepípedo (calçamento do centro antigo)
LARG = {0: 9.0, 1: 10.0, 2: 7.0, 3: 7.0, 4: 6.0, 5: 13.0, 6: 9.0, 7: 7.0}

rng = random.Random(7)


def xy(lat, lon):
    return ((lon - LON0) * KX, -(lat - LAT0) * KY)


def carregar():
    els = {}
    for arq in ("januaria.json", "sul.json", "pontes.json"):
        for e in json.load(open(os.path.join(AQUI, arq)))["elements"]:
            els[(e["type"], e["id"])] = e
    return list(els.values())


# ---------- rio e lagoas ----------

def montar_aneis(trechos):
    """Junta pedaços de contorno (listas de pontos) em anéis fechados."""
    trechos = [list(t) for t in trechos if len(t) > 1]
    aneis = []
    while trechos:
        anel = trechos.pop()
        mudou = True
        while mudou and anel[0] != anel[-1]:
            mudou = False
            for i, t in enumerate(trechos):
                if t[0] == anel[-1]:
                    anel += t[1:]
                elif t[-1] == anel[-1]:
                    anel += t[::-1][1:]
                elif t[-1] == anel[0]:
                    anel = t[:-1] + anel
                elif t[0] == anel[0]:
                    anel = t[::-1][:-1] + anel
                else:
                    continue
                trechos.pop(i)
                mudou = True
                break
        if len(anel) > 3:
            aneis.append(anel)
    return aneis


def dentro_poligono(x, z, poli):
    dentro = False
    for (x0, z0), (x1, z1) in zip(poli, poli[1:] + poli[:1]):
        if (z0 > z) != (z1 > z) and x < x0 + (z - z0) * (x1 - x0) / (z1 - z0):
            dentro = not dentro
    return dentro


def grade(x, z):
    return ((x - X0) / PASSO, (z - Z0) / PASSO)


def mascara_agua(els):
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "relation" and t.get("natural") == "water":
            for papel, cor in (("outer", 255), ("inner", 0)):
                trechos = [[(round(p["lat"], 7), round(p["lon"], 7)) for p in m["geometry"]]
                           for m in e["members"] if m["role"] == papel and "geometry" in m]
                for anel in montar_aneis(trechos):
                    dr.polygon([grade(*xy(la, lo)) for la, lo in anel], fill=cor)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("natural") == "water" and len(e["geometry"]) > 3:
            dr.polygon([grade(*xy(p["lat"], p["lon"])) for p in e["geometry"]], fill=255)
    return np.array(img) > 0


# ---------- vias ----------

def tipo_via(t, x, z):
    h = t["highway"]
    sup = t.get("surface", "")
    if t.get("bridge") and h in ("primary", "trunk", "secondary"):
        return 6
    if h in ("primary", "trunk", "primary_link", "trunk_link"):
        return 0
    if h in ("secondary", "secondary_link"):
        return 1
    if sup in ("unpaved", "ground", "dirt", "gravel", "sand"):
        return 3 if h == "residential" else 4
    if sup in ("paving_stones", "sett", "cobblestone"):
        return 7
    if sup in ("asphalt", "paved", "concrete"):
        return 2
    if h in ("tertiary", "tertiary_link"):
        return 2
    if h in ("residential", "living_street", "pedestrian"):
        d = math.hypot(x, z)
        if d < 1300 and rng.random() < 0.4:
            return 7  # boa parte das ruas do centro antigo é de calçamento
        return 2 if d < CENTRO_URBANO else 3
    return 4  # unclassified, service, track fora da cidade


def reamostrar(pts, passo):
    """Polilinha com pontos a cada `passo` metros no máximo."""
    saida = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        d = math.dist(a, b)
        n = max(1, int(math.ceil(d / passo)))
        for k in range(1, n + 1):
            saida.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
    return saida


def catmull_fechada(pts, por_trecho=12):
    saida = []
    n = len(pts)
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for k in range(por_trecho):
            t = k / por_trecho
            saida.append(tuple(0.5 * (2 * p1[j] + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                      + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(2)))
    saida.append(saida[0])
    return saida


def catmull_aberta(pts, por_trecho=12):
    ext = [pts[0]] + pts + [pts[-1]]
    saida = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for k in range(por_trecho):
            t = k / por_trecho
            saida.append(tuple(0.5 * (2 * p1[j] + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                      + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(2)))
    saida.append(pts[-1])
    return saida


# Autódromo (circuito misto, ~4 km): pontos de controle a partir do centro AUT, sentido horário visto de cima.
# Reta dos boxes de ~1,1 km pra top speed, curvas de alta, um "S", grampo e chicane.
AUT_CONTROLE = [(-560, 160), (560, 160), (700, 120), (760, 0), (720, -120), (560, -170), (420, -110), (330, -230),
                (380, -380), (300, -470), (120, -430), (40, -300), (-60, -330), (-200, -440), (-380, -420),
                (-520, -300), (-480, -190), (-620, -110), (-700, 20), (-680, 120)]
# Pista do Sertão (oeste): laço grande com retão de ~3 km, morros e curvas; liga no Anel por uma estrada nova.
SERTAO_CONTROLE = [(-5400, -2600), (-6400, -3300), (-7600, -3500), (-8700, -2800), (-8900, -1500), (-8900, 1500),
                   (-8700, 2700), (-7800, 3500), (-6900, 3200), (-6500, 2200), (-7100, 1200), (-6600, 200),
                   (-5600, -300), (-5000, -1300)]


def girar(pts, graus):
    a = math.radians(graus)
    return [(x * math.cos(a) - z * math.sin(a), x * math.sin(a) + z * math.cos(a)) for x, z in pts]


def escolher_autodromo(agua, ocupado):
    """Lugar do autódromo: fora da cidade, sem rio nem ruas em cima, o mais perto possível da cidade."""
    melhor = None
    contorno = catmull_fechada(AUT_CONTROLE, 3)
    rotulos, _ = ndimage.label(~agua)
    margem_cidade = rotulos[int(-Z0 / PASSO), int(-X0 / PASSO)]  # só a margem do rio onde fica a cidade
    for giro in range(0, 180, 30):
        forma = girar(contorno, giro)
        for cx in range(-5000, 5001, 200):
            for cz in range(-5500, 7001, 200):
                d = math.hypot(cx, cz)
                if not (2800 < d < 6000):
                    continue
                ruim = 0
                for a, b in forma:
                    i, j = int((cx + a - X0) / PASSO), int((cz + b - Z0) / PASSO)
                    win = (slice(max(j - 8, 0), j + 9), slice(max(i - 8, 0), i + 9))
                    if agua[win].any() or not (0 <= i < NX and 0 <= j < NZ) or rotulos[j, i] != margem_cidade:
                        ruim += 1000
                    ruim += int(ocupado[win].sum())
                nota = ruim * 400 + d
                if melhor is None or nota < melhor[0]:
                    melhor = (nota, cx, cz, giro, ruim)
    print("autódromo em", melhor)
    return melhor[1], melhor[2], melhor[3]


def cortar_no_retangulo(pts, x0, z0, x1, z1, dentro):
    """Pedaços da polilinha dentro (ou fora) do retângulo, com o ponto exato onde cruza a borda nas pontas: o pedaço
    de dentro e o de fora começam no mesmo ponto (o GPS e o trânsito passam de um pro outro)."""
    def esta(p):
        return (x0 <= p[0] <= x1 and z0 <= p[1] <= z1) == dentro

    def cruza(a, b):  # ponto na borda entre a (de um lado) e b (do outro)
        melhor = None
        for eixo, lim in ((0, x0), (0, x1), (1, z0), (1, z1)):
            if (a[eixo] - lim) * (b[eixo] - lim) < 0:
                t = (lim - a[eixo]) / (b[eixo] - a[eixo])
                q = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
                q = (round(q[0], 3), round(q[1], 3))
                if x0 - 0.01 <= q[0] <= x1 + 0.01 and z0 - 0.01 <= q[1] <= z1 + 0.01 and (melhor is None or t < melhor[0]):
                    melhor = (t, q)
        return melhor[1] if melhor else (a if esta(a) else b)
    pecas, atual = [], []
    for k, p in enumerate(pts):
        if esta(p):
            if not atual and k > 0:
                atual.append(cruza(pts[k - 1], p))
            atual.append(p)
        elif atual:
            atual.append(cruza(pts[k - 1], p))
            pecas.append(atual)
            atual = []
    if atual:
        pecas.append(atual)
    return [pc for pc in pecas if len(pc) >= 2]


# ---------- muros ----------

def gerar_muros(vias_muro, casa, via, proibido, ux0, uz0, rng, cores):
    """Muro de frente de lote (com as laterais até a casa) nas ruas da cidade. Grades a 1 m por pixel começando em
    (ux0, uz0): casa (prédios postos), via (faixa da rua com calçada), proibido (comércio aberto, lugares feitos à mão).
    Saída: [x0, z0, x1, z1, altura, cor, portão] por muro (muros.bin).
    Só tem muro onde tem casa no lote logo atrás; perto das dobras da rua o muro é aparado (os dos trechos vizinhos não
    se cruzam) e pedaço curto sozinho não entra."""
    H, W = casa.shape
    perto = ndimage.binary_dilation(casa, iterations=3)

    def px(x, z):
        i, j = int(x - ux0), int(z - uz0)
        return (j, i) if 0 <= i < W and 0 <= j < H else None

    def fundo(x, z, nx_, nz_, alvo, ate):
        """Metros andando pra dentro do lote até `alvo` (antes de outra rua); None se não achou."""
        for k in range(2, ate):
            q = px(x + nx_ * k, z + nz_ * k)
            if q is None or via[q]:
                return None
            if alvo[q]:
                return k
        return None

    muros = []
    for tipo, pts in vias_muro:
        meia = LARG[tipo] / 2.0
        off = meia + (2.25 if tipo in (1, 2, 7) else 0.9) + 0.12
        for lado in (-1, 1):
            for idx, (a, b) in enumerate(zip(pts, pts[1:])):
                L = math.dist(a, b)
                if L < 2.0:
                    continue
                ux, uz = (b[0] - a[0]) / L, (b[1] - a[1]) / L
                nx_, nz_ = -uz * lado, ux * lado

                def dobra(p0, p1, p2):
                    a1, a2 = math.atan2(p1[1] - p0[1], p1[0] - p0[0]), math.atan2(p2[1] - p1[1], p2[0] - p1[0])
                    ang = abs((a2 - a1 + math.pi) % (2 * math.pi) - math.pi)
                    return off * math.tan(min(ang, 2.6) / 2) + (0.5 if ang > 0.05 else 0.0)
                t0 = dobra(pts[idx - 1], a, b) if idx > 0 else 0.0
                t1 = dobra(a, b, pts[idx + 2]) if idx + 2 < len(pts) else 0.0
                corridas = []  # [s0, s1, fundo no começo, fundo no fim, casa colada antes, casa colada depois]
                corrida = None
                frente_ant = False
                for s in np.arange(0.5 + t0, L - t1, 1.0):
                    x, z = a[0] + ux * s + nx_ * off, a[1] + uz * s + nz_ * off
                    q = px(x + nx_ * 0.5, z + nz_ * 0.5)
                    bom, frente = False, False
                    if q is not None and not via[q] and not proibido[q]:
                        frente = any(casa[r] for r in (px(x + nx_ * k, z + nz_ * k) for k in (0.5, 1.2, 2.0)) if r)
                        bom = not frente and fundo(x, z, nx_, nz_, perto, 25) is not None
                    if bom:
                        d = fundo(x, z, nx_, nz_, casa, 19)
                        if corrida is None:
                            corrida = [s - 0.5, s + 0.5, d, d, frente_ant, False]
                        corrida[1], corrida[3] = s + 0.5, d
                    elif corrida is not None:
                        corrida[5] = frente
                        corridas.append(corrida)
                        corrida = None
                    frente_ant = frente
                if corrida is not None:
                    corridas.append(corrida)
                juntas = []  # buraco pequeno no meio (sem casa colada) vira muro inteiro
                for c in corridas:
                    if juntas and c[0] - juntas[-1][1] <= 3.0 and not juntas[-1][5] and not c[4]:
                        juntas[-1][1], juntas[-1][3], juntas[-1][5] = c[1], c[3], c[5]
                    else:
                        juntas.append(c)
                for s0, s1, d0, d1, colada0, colada1 in juntas:
                    if s1 - s0 < 4.0:
                        continue
                    alto = rng.choice((1.8, 2.1, 2.1, 2.4, 2.7))
                    cor = rng.randrange(cores)
                    p0 = (a[0] + ux * s0 + nx_ * off, a[1] + uz * s0 + nz_ * off)
                    p1 = (a[0] + ux * s1 + nx_ * off, a[1] + uz * s1 + nz_ * off)
                    portao = rng.uniform(0.3, s1 - s0 - 3.3) if s1 - s0 > 4.5 and rng.random() < 0.8 else -1.0
                    muros.append([p0[0], p0[1], p1[0], p1[1], alto, cor, portao])
                    # laterais: do canto até a parede da casa (vizinho de casa colada na calçada já fecha)
                    for ponta, d, colada in ((p0, d0, colada0), (p1, d1, colada1)):
                        if colada or d is None or d < 4.0:
                            continue
                        muros.append([ponta[0], ponta[1], ponta[0] + nx_ * (d - 0.3), ponta[1] + nz_ * (d - 0.3), alto, cor, -1.0])
    return muros


# ---------- relevo ----------

def ruido(semente, celulas, forma):
    """Ruído suave: grade aleatória pequena ampliada com interpolação cúbica."""
    r = np.random.default_rng(semente)
    pequena = r.standard_normal((forma[0] // celulas + 3, forma[1] // celulas + 3))
    grande = ndimage.zoom(pequena, celulas, order=3)
    return grande[:forma[0], :forma[1]]


def main():
    os.makedirs(SAIDA, exist_ok=True)
    els = carregar()
    xs = X0 + np.arange(NX) * PASSO
    zs = Z0 + np.arange(NZ) * PASSO
    gx, gz = np.meshgrid(xs, zs)
    dist_centro = np.hypot(gx, gz)

    agua = mascara_agua(els)
    print("água:", agua.mean())

    # vias do OSM
    vias = []  # [tipo, [(x,z)...], nome]
    for e in els:
        t = e.get("tags", {})
        if e["type"] != "way" or "highway" not in t or t["highway"] in ("path", "footway", "cycleway", "steps", "construction", "proposed"):
            continue
        pts = [xy(p["lat"], p["lon"]) for p in e["geometry"]]
        if not any(X0 + 50 < x < X0 + LARGURA - 50 and Z0 + 50 < z < Z0 + ALTURA - 50 for x, z in pts):
            continue
        # cortada na borda (30 m pra dentro): a estrada pro Bonito continua no anexo (preparar_regiao.py) do mesmo ponto
        for peca in cortar_no_retangulo(pts, X0 + 30, Z0 + 30, X0 + LARGURA - 30, Z0 + ALTURA - 30, True):
            mx, mz = peca[len(peca) // 2]
            vias.append([tipo_via(t, mx, mz), peca, t.get("name", t.get("ref", ""))])

    # ruas do IF: a parte principal (entre os prédios) é asfaltada (Street View 3D); as trilhas das plantações seguem de terra
    if_geo = [xy(p["lat"], p["lon"]) for e in els if e["type"] == "way" and e.get("tags", {}).get("amenity") == "university" for p in e["geometry"]]
    blocos_if = [xy(e["geometry"][0]["lat"], e["geometry"][0]["lon"]) for e in els if e["type"] == "way" and "building" in e.get("tags", {})]
    blocos_if = [b for b in blocos_if if dentro_poligono(b[0], b[1], if_geo)] + [xy(*PORTARIA_IF)]
    for v in vias:
        if v[0] in (2, 3, 4, 7) and dentro_poligono(*v[1][len(v[1]) // 2], if_geo):
            perto = sum(1 for x, z in v[1] if min(math.hypot(x - bx, z - bz) for bx, bz in blocos_if) < 90.0)
            if perto >= max(1, len(v[1]) // 2):
                v[0] = 2

    # ocupação das vias (pra escolher o autódromo e não passar por cima de nada)
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for tipo, pts, _ in vias:
        dr.line([grade(x, z) for x, z in pts], fill=255, width=1)
    ocupado = np.array(img) > 0
    ax, az, giro = escolher_autodromo(agua, ocupado)
    aut_local = girar(AUT_CONTROLE, giro)
    autodromo = catmull_fechada([(ax + a, az + b) for a, b in aut_local], 14)
    # tira estradinhas de terra que cruzariam o autódromo
    poly_aut = Image.new("L", (NX, NZ), 0)
    ImageDraw.Draw(poly_aut).polygon([grade(ax + a, az + b) for a, b in girar([(x * 1.15, z * 1.3 - 20) for x, z in catmull_fechada(AUT_CONTROLE, 3)], giro)], fill=255)
    area_aut = ndimage.binary_dilation(np.array(poly_aut) > 0, iterations=6)
    antes = len(vias)
    vias = [v for v in vias if v[0] in (0, 1, 6) or not any(area_aut[min(max(int(grade(x, z)[1]), 0), NZ - 1), min(max(int(grade(x, z)[0]), 0), NX - 1)] for x, z in v[1])]
    print("vias tiradas pelo autódromo:", antes - len(vias))
    vias.append([5, autodromo, "Autódromo do Sertão"])
    # acesso ao autódromo: da via asfaltada mais perto até a reta dos boxes
    ex, ez = girar([(0.0, 160 + 60)], giro)[0]
    entrada = (ax + ex, az + ez)
    melhor = None
    for tipo, pts, _ in vias:
        if tipo in (0, 1, 2):
            for p in pts:
                d = math.dist(p, entrada)
                if melhor is None or d < melhor[0]:
                    melhor = (d, p)
    acesso = catmull_aberta([melhor[1], ((melhor[1][0] + entrada[0]) / 2, (melhor[1][1] + entrada[1]) / 2 + 40), entrada], 10)
    vias.append([2, acesso, "Acesso ao Autódromo"])
    print("acesso ao autódromo:", round(melhor[0]), "m")

    sertao = catmull_fechada(SERTAO_CONTROLE, 16)
    vias.append([0, sertao, "Pista do Sertão"])
    # ligação do Anel (oeste) até a Pista do Sertão
    alvo = (-5000, -1300)
    melhor = None
    for tipo, pts, nome in vias:
        if tipo == 0 and nome != "Pista do Sertão":
            for p in pts:
                if p[0] < -2500:
                    d = math.dist(p, alvo)
                    if melhor is None or d < melhor[0]:
                        melhor = (d, p)
    if melhor:
        vias.append([0, catmull_aberta([melhor[1], ((melhor[1][0] + alvo[0]) / 2, (melhor[1][1] + alvo[1]) / 2 - 150), alvo], 20), "Ligação Sertão"])
        print("ligação do sertão:", round(melhor[0]), "m a partir de", melhor[1])

    vias = [[tipo, reamostrar(pts, 12.0 if tipo in (0, 1, 5, 6) else 15.0), nome] for tipo, pts, nome in vias]

    # ---------- relevo real (Copernicus GLO-30), barranco no rio, vias suavizadas, autódromo plano ----------
    # o modelo é de superfície (pega telhado e copa de árvore): suaviza ~25 m pra ficar só o chão
    dem = np.array(Image.open(os.path.join(AQUI, "dem_S16W045.tif")), dtype=np.float32)
    lon = LON0 + gx / KX
    lat = LAT0 - gz / KY
    h = ndimage.map_coordinates(dem, [(-15.0 - lat) * 3600.0 - 0.5, (lon + 45.0) * 3600.0 - 0.5], order=1, mode="nearest")
    # chão nu: onde o satélite vê prédio ou copa de árvore (WorldCover), o modelo fica alto em calombos; a abertura
    # (mínimo e depois máximo, ~70 m) tira os calombos e mantém as ladeiras. Suavização leve: a subida continua íngreme.
    wc = np.load(os.path.join(AQUI, "worldcover_januaria.npy"))
    linha = np.clip(((-15.405 - lat) * 12000.0).astype(int), 0, wc.shape[0] - 1)
    coluna = np.clip(((lon + 44.44) * 12000.0).astype(int), 0, wc.shape[1] - 1)
    vegetacao = wc[linha, coluna].astype(np.uint8)
    coberto = ndimage.binary_dilation(np.isin(vegetacao, (10, 50)), iterations=2)
    h = np.where(coberto, ndimage.grey_opening(h, size=(7, 7)), ndimage.grey_opening(h, size=(3, 3)))
    h = ndimage.gaussian_filter(h, 1.5)
    rio = float(np.median(h[agua]))
    h = h - rio  # nível do São Francisco = 0 (água do jogo)
    print("relevo real: rio a %.0f m; mapa de %.0f a %.0f m acima do rio" % (rio, h[~agua].min(), h.max()))
    dist_agua = ndimage.distance_transform_edt(~agua) * PASSO
    margem = np.clip(dist_agua / 120.0, 0.0, 1.0)
    margem = margem * margem * (3 - 2 * margem)
    # o modelo de 30 m tira a força das ladeiras curtas: na cidade, o relevo local (o que sobe e desce em relação à
    # tendência de ~400 m) é realçado 1,6x pra subida e descida ficarem como se sentem na rua
    cidade = np.clip(1.0 - (dist_centro - 3000.0) / 1500.0, 0.0, 1.0)
    tendencia = ndimage.gaussian_filter(h, 20.0)
    h = h + (h - tendencia) * 0.6 * cidade
    # rodoviária: o pátio dos ônibus fica embaixo, numa descida forte vindo da rua (Street View, mai/2026)
    rod = [xy(p["lat"], p["lon"]) for e in els if e["type"] == "way" and e.get("tags", {}).get("amenity") == "bus_station" for p in e["geometry"]]
    if rod:
        img = Image.new("L", (NX, NZ), 0)
        ImageDraw.Draw(img).polygon([grade(x, z) for x, z in rod], fill=255)
        patio = np.array(img) > 0
        fundo = float(h[patio].mean()) - 3.5
        dist_patio = ndimage.distance_transform_edt(~patio) * PASSO
        rampa = np.clip(1.0 - dist_patio / 60.0, 0.0, 1.0) ** 1.3  # a descida começa ~60 m antes do pátio
        h = h + (fundo - h) * np.where(patio, 1.0, rampa) * (h > fundo)
        print("rodoviária: pátio a %.1f m, descida de %.1f m" % (fundo, float(h[ndimage.binary_dilation(patio, iterations=6) & ~patio].max()) - fundo))
    h = np.where(agua, -4.0, -0.5 + (h + 0.5) * margem)  # barranco descendo até a água
    perto_agua = dist_agua < 80.0
    h = np.where(perto_agua, ndimage.gaussian_filter(h, 2.0), h)  # margem suave: a água não corta o chão em degraus
    areia = (~agua) & (dist_agua < 35.0)

    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for tipo, pts, _ in vias:
        if tipo != 6:
            dr.line([grade(x, z) for x, z in pts], fill=255, width=2)
    via_mask = np.array(img) > 0
    dist_via = ndimage.distance_transform_edt(~via_mask) * PASSO
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for tipo, pts, _ in vias:
        if tipo == 6:
            dr.line([grade(x, z) for x, z in pts[3:-3]], fill=255, width=5)
    debaixo_ponte = np.array(img) > 0
    h = np.where(debaixo_ponte, np.minimum(h, 1.0), h)
    suave = ndimage.gaussian_filter(h, 2.5)  # ~25 m: tira degrau da rua sem apagar as ladeiras
    peso = 1.0 - np.clip((dist_via - 12.0) / 45.0, 0.0, 1.0)
    h = np.where(agua | debaixo_ponte, h, h + (suave - h) * peso)
    # autódromo: pista plana na altura média do terreno dela, emendando suave em volta
    plano = ndimage.gaussian_filter(ndimage.binary_dilation(area_aut, iterations=6).astype(np.float32), 4.0)
    plano = np.clip(plano * 1.6, 0.0, 1.0)
    h = h * (1.0 - plano) + float(h[area_aut].mean()) * plano
    h = h.astype(np.float32)

    def altura(x, z):
        fx, fz = (x - X0) / PASSO, (z - Z0) / PASSO
        i, j = min(max(int(fx), 0), NX - 2), min(max(int(fz), 0), NZ - 2)
        u, v = fx - i, fz - j
        return float((h[j, i] * (1 - u) + h[j, i + 1] * u) * (1 - v) + (h[j + 1, i] * (1 - u) + h[j + 1, i + 1] * u) * v)

    # ---------- trechos de via (física e desenho) ----------
    registros = []
    for tipo, pts, nome in vias:
        meia = LARG[tipo] / 2.0
        alts = [altura(x, z) for x, z in pts]
        if tipo == 6:  # ponte: sai na altura das cabeceiras e sobe rápido até ~9 m acima da água
            n = len(pts) - 1
            alts = [alts[0] + (alts[-1] - alts[0]) * k / n for k in range(n + 1)]
            alts = [a + max(0.0, NIVEL_AGUA + 9.0 - a) * (1.0 - (2.0 * k / n - 1.0) ** 6) for k, a in enumerate(alts)]
        lados = []
        for k, (x, z) in enumerate(pts):
            a = pts[max(k - 1, 0)]
            b = pts[min(k + 1, len(pts) - 1)]
            dx, dz = b[0] - a[0], b[1] - a[1]
            L = math.hypot(dx, dz) or 1.0
            nx_, nz_ = -dz / L, dx / L  # esquerda
            lados.append(((x + nx_ * meia, z + nz_ * meia), (x - nx_ * meia, z - nz_ * meia)))
        dist = 0.0
        for k in range(len(pts) - 1):
            (x0, z0), (x1, z1) = pts[k], pts[k + 1]
            d = math.dist(pts[k], pts[k + 1])
            if d < 0.01:
                continue
            (l0, r0), (l1, r1) = lados[k], lados[k + 1]
            registros.append([x0, z0, alts[k], x1, z1, alts[k + 1], meia, tipo, *l0, *r0, *l1, *r1, dist, dist + d])
            dist += d
    reg = np.array(registros, dtype=np.float32)
    print("trechos de via:", len(reg))

    # ---------- quebra-molas: o OSM não marca nenhum em Januária; um a cada ~180 m nas ruas da cidade, longe das esquinas ----------
    quebra = []
    inicio_via = 0
    for tipo, pts, nome in vias:
        n = sum(1 for k in range(len(pts) - 1) if math.dist(pts[k], pts[k + 1]) >= 0.01)
        trechos = registros[inicio_via:inicio_via + n]
        inicio_via += n
        if tipo not in (1, 2, 3, 7) or not trechos:
            continue
        total = trechos[-1][17]
        mx, mz = pts[len(pts) // 2]
        if math.hypot(mx, mz) > 3500:
            continue
        s0 = 90.0 + (zlib.crc32(nome.encode()) % 60)  # hash() do Python muda a cada execução
        while s0 < total - 35.0:
            if s0 > 35.0:
                for k, r in enumerate(trechos):
                    if r[16] <= s0 <= r[17]:
                        quebra.append([inicio_via - n + k, (s0 - r[16]) / max(r[17] - r[16], 0.01)])
                        break
            s0 += 180.0
    print("quebra-molas:", len(quebra))

    # ---------- canteiro central: avenida de pista dupla (duas vias paralelas no OSM) ----------
    # cada pista desenha a metade do canteiro do lado dela (as duas metades se encontram no meio)
    av = [r for r in registros if r[7] in (0, 1)]
    meios = np.array([((r[0] + r[3]) / 2, (r[1] + r[4]) / 2) for r in av])
    arv = spatial.cKDTree(meios)
    canteiros = []
    for i, r in enumerate(av):
        L = math.hypot(r[3] - r[0], r[4] - r[1])
        ux, uz = (r[3] - r[0]) / L, (r[4] - r[1]) / L
        nx_, nz_ = -uz, ux
        melhor = None
        for j in arv.query_ball_point(meios[i], 30.0):
            q = av[j]
            Lq = math.hypot(q[3] - q[0], q[4] - q[1])
            if j == i or abs(ux * (q[3] - q[0]) / Lq + uz * (q[4] - q[1]) / Lq) < 0.96:
                continue
            dx, dz = meios[j] - meios[i]
            off, ao_longo = dx * nx_ + dz * nz_, dx * ux + dz * uz
            vao = abs(off) - r[6] - q[6]
            if abs(ao_longo) < L / 2 + 4 and 0.8 < vao < 32.0 and (melhor is None or abs(off) < abs(melhor[0])):
                melhor = (off, vao)
        if melhor:
            sl = math.copysign(1.0, melhor[0])
            e0, e1 = r[6], r[6] + melhor[1] / 2
            canteiros.append([r[0] + nx_ * sl * e0, r[1] + nz_ * sl * e0, r[3] + nx_ * sl * e0, r[4] + nz_ * sl * e0,
                              r[3] + nx_ * sl * e1, r[4] + nz_ * sl * e1, r[0] + nx_ * sl * e1, r[1] + nz_ * sl * e1,
                              (r[2] + r[5]) / 2, melhor[1]])
    print("pedaços de canteiro central:", len(canteiros))

    # ---------- flags ----------
    flags = np.zeros((NZ, NX), dtype=np.uint8)
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for tipo, pts, _ in vias:
        dr.line([grade(x, z) for x, z in pts], fill=255, width=max(1, int(LARG[tipo] / PASSO) + 2))
    flags[np.array(img) > 0] |= FLAG_VIA
    flags[agua] |= FLAG_AGUA
    flags[areia] |= FLAG_AREIA
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for tipo, pts, _ in vias:
        if tipo in (1, 2, 3, 7) and math.hypot(*pts[len(pts) // 2]) < 4200:
            dr.line([grade(x, z) for x, z in pts], fill=255, width=7)
    urbano = ndimage.binary_closing(np.array(img) > 0, iterations=4)
    flags[urbano] |= FLAG_URBANO
    img = Image.new("L", (NX, NZ), 0)
    dr = ImageDraw.Draw(img)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("leisure") in ("park", "pitch", "garden") and len(e["geometry"]) > 3:
            dr.polygon([grade(*xy(p["lat"], p["lon"])) for p in e["geometry"]], fill=255)
    flags[np.array(img) > 0] |= FLAG_PARQUE
    img = Image.new("L", (NX, NZ), 0)
    ImageDraw.Draw(img).line([grade(x, z) for x, z in autodromo], fill=255, width=14)
    flags[ndimage.binary_dilation(np.array(img) > 0, iterations=4)] |= FLAG_AUTODROMO

    # ---------- prédios: OSM (igrejas, IF...) + contornos reais do Microsoft Building Footprints ----------
    # O OSM de Januária só tem ~130 prédios; os outros ~20 mil vêm dos contornos detectados nas fotos de satélite.
    # Prédio que invade a rua é empurrado pra fora (até 4 m); muito dentro, sai. Retângulo vira "casa" (telhado,
    # porta virada pra rua mais perto); forma torta vira "prédio" (contorno com laje).
    if_poly = None
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("amenity") == "university":
            if_poly = [xy(p["lat"], p["lon"]) for p in e["geometry"]]
    UX0, UZ0, UL = -5200.0, -5200.0, 10400
    U = lambda x, z: (x - UX0, z - UZ0)
    dentro_if = Image.new("1", (UL, UL), 0)
    ImageDraw.Draw(dentro_if).polygon([U(x, z) for x, z in if_poly], fill=1)
    dentro_if = np.array(dentro_if, dtype=bool)

    def no_if(x, z):
        i, j = int(x - UX0), int(z - UZ0)
        return 0 <= i < UL and 0 <= j < UL and dentro_if[j, i]

    predios = []  # (pts, altura, tipo): tipo 0 comum, 1 igreja, 2 IF, 3 galpão
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and "building" in t and len(e["geometry"]) > 3:
            pts = [xy(p["lat"], p["lon"]) for p in e["geometry"][:-1]]
            niveis = float(t.get("building:levels", "1") or 1)
            cx, cz = np.mean(pts, axis=0)
            tipo_p = 1 if t.get("building") in ("church", "cathedral") or t.get("amenity") == "place_of_worship" else (2 if no_if(cx, cz) else 0)
            predios.append((pts, 3.6 * niveis + 0.4, tipo_p))

    # faixa das vias com calçada: prédio não entra
    via_img = Image.new("1", (UL, UL), 0)
    vd = ImageDraw.Draw(via_img)
    for tipo, pts, _ in vias:
        larg = LARG[tipo] + (4.2 if tipo in (1, 2, 7) else 1.5)
        vd.line([U(x, z) for x, z in pts], fill=1, width=int(round(larg)))
        for x, z in pts:  # juntas arredondadas (curvas e cruzamentos)
            r = larg / 2
            vd.ellipse([U(x - r, z - r), U(x + r, z + r)], fill=1)
    via_occ = np.array(via_img, dtype=bool)
    # lugares modelados à parte (scripts/marcos.gd): nada em cima
    livre = np.ones((UL, UL), dtype=bool)
    lv = Image.new("1", (UL, UL), 0)
    ld = ImageDraw.Draw(lv)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("amenity") == "bus_station":
            ld.polygon([U(*xy(p["lat"], p["lon"])) for p in e["geometry"]], fill=1)
    for la, lo, r in ((-15.4825279, -44.3657101, 16.0), (-15.486012, -44.3649789, 16.0), (-15.478391, -44.3687887, 40.0), (*PORTARIA_IF, 14.0)):
        x, z = xy(la, lo)
        ld.rectangle([U(x - r, z - r), U(x + r, z + r)], fill=1)
    reservado = np.array(lv, dtype=bool)
    osm_occ = Image.new("1", (UL, UL), 0)
    od = ImageDraw.Draw(osm_occ)
    for pts, _, _ in predios:
        od.polygon([U(x, z) for x, z in pts], fill=1)
    osm_occ = np.array(osm_occ, dtype=bool)

    # pontos das vias (pra saber de que lado fica a rua e o tipo dela)
    amostras, tipos_amostra = [], []
    for tipo, pts, _ in vias:
        for a, b in zip(pts, pts[1:]):
            n = max(1, int(math.dist(a, b) / 3.0))
            for k in range(n):
                amostras.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
                tipos_amostra.append(tipo)
    arvore_vias = spatial.cKDTree(np.array(amostras))

    def mascara(us):
        i0, j0 = int(min(p[0] for p in us)) - 1, int(min(p[1] for p in us)) - 1
        i1, j1 = int(max(p[0] for p in us)) + 2, int(max(p[1] for p in us)) + 2
        if i0 < 0 or j0 < 0 or i1 >= UL or j1 >= UL:
            return None
        pm = Image.new("1", (i1 - i0, j1 - j0), 0)
        ImageDraw.Draw(pm).polygon([(x - i0, z - j0) for x, z in us], fill=1)
        return i0, j0, i1, j1, np.array(pm, dtype=bool)

    def retangulo(pts):
        """Menor retângulo em volta: centro, eixos (u, v unitários) e meias medidas."""
        p = np.array(pts)
        try:
            hull = p[spatial.ConvexHull(p).vertices]
        except Exception:
            hull = p
        melhor = None
        for a, b in zip(hull, np.roll(hull, -1, axis=0)):
            u = b - a
            if np.hypot(*u) < 1e-6:
                continue
            u = u / np.hypot(*u)
            v = np.array([-u[1], u[0]])
            pu, pv = p @ u, p @ v
            area = (pu.max() - pu.min()) * (pv.max() - pv.min())
            if melhor is None or area < melhor[0]:
                c = u * (pu.max() + pu.min()) / 2 + v * (pv.max() + pv.min()) / 2
                melhor = (area, c, u, v, (pu.max() - pu.min()) / 2, (pv.max() - pv.min()) / 2)
        return melhor

    def area_poligono(pts):
        return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))) / 2

    ms = []
    for arq in sorted(os.listdir(AQUI)):
        if arq.startswith("ms_") and arq.endswith(".csv.gz"):
            for linha in gzip.open(os.path.join(AQUI, arq), "rt"):
                g = json.loads(linha)["geometry"]["coordinates"][0]
                lo, la = g[0]
                if not (-15.545 < la < -15.405 and -44.44 < lo < -44.29):
                    continue
                pts = [xy(la, lo) for lo, la in g[:-1]]
                if all(UX0 + 20 < x < UX0 + UL - 20 and UZ0 + 20 < z < UZ0 + UL - 20 for x, z in pts):
                    ms.append(pts)
    print("contornos do satélite:", len(ms))

    ocupado_b = np.zeros((UL, UL), dtype=bool)  # prédios já postos (pros muros e pra não sobrepor)
    for pts, _, _ in predios:
        r = mascara([U(x, z) for x, z in pts])
        if r:
            i0, j0, i1, j1, pm = r
            ocupado_b[j0:j1, i0:i1] |= pm
    casas = []
    CORES = 12  # tamanho da paleta de scripts/mapa.gd
    tirados = empurrados = 0
    for pts in ms:
        area = area_poligono(pts)
        if area < 12.0:
            continue
        r = mascara([U(x, z) for x, z in pts])
        if r is None:
            continue
        i0, j0, i1, j1, pm = r
        if (osm_occ[j0:j1, i0:i1] & pm).sum() > 0.3 * pm.sum() or (reservado[j0:j1, i0:i1] & pm).any():
            continue
        dentro = via_occ[j0:j1, i0:i1] & pm
        if dentro.any():
            # empurra pra fora da faixa: pela distância de cada canto até a saída mais perto
            m = 12
            jj0, ii0 = max(j0 - m, 0), max(i0 - m, 0)
            recorte = via_occ[jj0:j1 + m, ii0:i1 + m]
            dist, (qj, qi) = ndimage.distance_transform_edt(recorte, return_indices=True)
            pior, desloc = 0.0, (0.0, 0.0)
            for x, z in pts:
                a, b = int(z - UZ0) - jj0, int(x - UX0) - ii0
                if 0 <= a < recorte.shape[0] and 0 <= b < recorte.shape[1] and recorte[a, b] and dist[a, b] > pior:
                    pior = dist[a, b]
                    d = np.array([qi[a, b] - b, qj[a, b] - a], dtype=float)
                    desloc = d / max(np.hypot(*d), 1e-6)
            if pior > 4.0 or pior == 0.0 and dentro.sum() > 0.15 * pm.sum():
                tirados += 1
                continue
            pts = [(x + desloc[0] * (pior + 0.4), z + desloc[1] * (pior + 0.4)) for x, z in pts]
            r = mascara([U(x, z) for x, z in pts])
            if r is None:
                continue
            i0, j0, i1, j1, pm = r
            if (via_occ[j0:j1, i0:i1] & pm).sum() > 0.05 * pm.sum():
                tirados += 1
                continue
            empurrados += 1
        if (ocupado_b[j0:j1, i0:i1] & pm).sum() > 0.4 * pm.sum():
            continue
        ocupado_b[j0:j1, i0:i1] |= pm
        cx, cz = np.mean(pts, axis=0)
        gi, gj = int((cx - X0) / PASSO), int((cz - Z0) / PASSO)
        if agua[min(gj, NZ - 1), min(gi, NX - 1)]:
            continue
        ret = retangulo(pts)
        _, c, u, v, hu, hv = ret
        dv, iv = arvore_vias.query(c)
        tipo_rua = tipos_amostra[iv]
        para_fora = c - np.array(amostras[iv])
        if dv > 45.0:  # longe de rua: frente no lado comprido
            para_fora = v if hv < hu else u
        # eixo que aponta pra rua vira o "fundo" (z da casa)
        if abs(para_fora @ u) > abs(para_fora @ v):
            ez, meia_d, meia_w = u * np.sign(para_fora @ u), hu, hv
        else:
            ez, meia_d, meia_w = v * np.sign(para_fora @ v), hv, hu
        ang = math.atan2(ez[0], ez[1])
        d_centro = math.hypot(cx, cz)
        frente_na_rua = dv - meia_d < LARG[tipo_rua] / 2 + 4.0  # fachada colada na calçada
        ifnmg = no_if(cx, cz)
        rect = area / (4 * hu * hv) > 0.8
        if ifnmg:
            tipo_c, alt = (3, 9.0) if area > 700 else (4, 4.2 if area < 500 else 7.4)
        elif area > 650:
            tipo_c, alt = 3, rng.uniform(6.0, 8.5)  # galpão, supermercado, depósito
        elif d_centro < 1100 and frente_na_rua and tipo_rua in (0, 1, 2, 7) and rng.random() < (0.7 if tipo_rua in (0, 1) else 0.45):
            tipo_c, alt = 1, rng.choice((4.2, 4.5, 4.8, 7.6))  # comércio
        elif d_centro < 1500 and 180 < area < 650 and rng.random() < 0.07:
            tipo_c, alt = 2, rng.choice((9.6, 12.8))  # predinho de apartamentos
        elif rng.random() < (0.18 if d_centro < 1500 else 0.08):
            tipo_c, alt = 5, rng.choice((3.3, 6.4))  # caixote de laje com platibanda (térreo ou sobrado)
        elif rng.random() < 0.1 and area > 60:
            tipo_c, alt = 0, 6.3  # sobrado de telhado
        else:
            tipo_c, alt = 0, rng.uniform(2.9, 3.5)  # casa térrea
        if rect:
            casas.append([float(c[0]), float(c[1]), ang, 2 * meia_w, 2 * meia_d, alt, rng.randrange(CORES), tipo_c])
        else:
            predios.append((pts, alt, 2 if ifnmg else (3 if tipo_c == 3 else 0)))
    print("casas de retângulo:", len(casas), " prédios de contorno:", len(predios), " empurradas:", empurrados, " tiradas da rua:", tirados)

    # ---------- completar o centro: o satélite deixa de fora muita casa geminada (telhado emendado no do vizinho).
    # Onde a frente do lote está vazia numa quadra que tem casa, entra uma casa colada na calçada, como no centro.
    perto20 = ndimage.binary_dilation(ocupado_b, iterations=20)
    completadas = 0
    for tipo, pts, nome in vias:
        if tipo not in (1, 2, 7):
            continue
        meia = LARG[tipo] / 2.0
        mx, mz = pts[len(pts) // 2]
        d_via = math.hypot(mx, mz)
        if d_via > 2200 or no_if(mx, mz):
            continue
        chance = 0.9 if d_via < 1300 else 0.5
        for lado in (-1, 1):
            resto = rng.uniform(0, 3)
            for a, b in zip(pts, pts[1:]):
                L = math.dist(a, b)
                if L < 1.0:
                    continue
                ux, uz = (b[0] - a[0]) / L, (b[1] - a[1]) / L
                nx_, nz_ = -uz * lado, ux * lado
                s = resto
                while s < L:
                    frente = rng.uniform(6.0, 10.0)
                    fundo = rng.uniform(12.0, 22.0)
                    recuo = meia + 2.3
                    cx = a[0] + ux * (s + frente / 2) + nx_ * (recuo + fundo / 2)
                    cz = a[1] + uz * (s + frente / 2) + nz_ * (recuo + fundo / 2)
                    cantos = [(cx + ux * fx * frente / 2 + nx_ * fz * fundo / 2, cz + uz * fx * frente / 2 + nz_ * fz * fundo / 2)
                              for fx, fz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                    r = mascara([U(x, z) for x, z in cantos])
                    if r is None:
                        s += frente
                        continue
                    i0, j0, i1, j1, pm = r
                    if ((ocupado_b[j0:j1, i0:i1] | via_occ[j0:j1, i0:i1] | reservado[j0:j1, i0:i1]) & pm).any():
                        s += 2.0
                        continue
                    if rng.random() > chance or not perto20[int(cz - UZ0), int(cx - UX0)]:
                        s += frente
                        continue
                    ocupado_b[j0:j1, i0:i1] |= pm
                    if d_via < 1100 and rng.random() < (0.6 if tipo == 1 else 0.4):
                        tipo_c, alt = 1, rng.choice((4.2, 4.5, 4.8, 7.6))
                    elif rng.random() < 0.15:
                        tipo_c, alt = 5, rng.choice((3.3, 6.4))
                    else:
                        tipo_c, alt = 0, rng.uniform(3.0, 3.6)
                    casas.append([cx, cz, math.atan2(nx_, nz_), frente - 0.2, fundo, alt, rng.randrange(CORES), tipo_c])
                    completadas += 1
                    s += frente
                resto = s - L
    print("casas completadas no centro:", completadas)

    # ---------- estabelecimentos: Overture Maps (lugares_overture.json, CDLA) + lista do Google Maps (lugares_google.txt) ----------
    # cada um vira placa na fachada do prédio mais perto (até 30 m); o prédio passa a ser comércio. Posto vira cobertura.
    GRUPOS = {"mercado": ("food_and_beverage_store", "warehouse_club_store", "shopping", "mercado", "supermarket"),
              "farmacia": ("pharmacy_and_drug_store", "farmacia"),
              "comida": ("restaurant", "casual_eatery", "bar", "smoothie_juice_bar", "acai", "lanche", "restaurante", "bakery", "cafe"),
              "academia": ("gym", "sport_or_fitness_facility", "academia"),
              "posto": ("gas_station",),
              "banco": ("bank_or_credit_union", "financial_service", "banco"),
              "loterica": ("loterica",),
              "motos": ("vehicle_parts_store", "automotive_service", "vehicle_service", "motos", "posto"),
              "beleza": ("personal_or_beauty_service", "personal_care_and_beauty_store", "beleza"),
              "escola": ("place_of_learning", "education", "college_university", "escola"),
              "igreja": ("christian_place_of_worship",),
              "saude": ("hospital", "dental_clinic", "diagnostics_imaging_or_lab_service", "health_care", "physical_medicine_and_rehabilitation"),
              "hotel": ("hotel",)}
    def grupo(cat, nome):
        n = nome.lower()
        if "lot" in n and "loter" in n:
            return "loterica"
        if any(p in n for p in ("posto ", "combust", "petrobras", "shell", "ipiranga", "vibra energia")) and "saúde" not in n:
            return "posto"
        for g, cats in GRUPOS.items():
            if cat in cats:
                return g
        return "loja"
    brutos = []
    for l in json.load(open(os.path.join(AQUI, "lugares_overture.json"))):
        if l["nome"] and (l["confianca"] or 0) >= 0.5 and l.get("status") != "permanently_closed":
            brutos.append((l["nome"], l["lat"], l["lon"], grupo(l["categoria"], l["nome"]), 0))
    for linha in open(os.path.join(AQUI, "lugares_google.txt")):
        nome, la, lo, cat = linha.strip().rsplit(";", 3)
        brutos.append((nome, float(la), float(lo), grupo(cat, nome), 1))
    lugares = []
    for nome, la, lo, g, fonte in sorted(brutos, key=lambda b: -b[4]):  # Google primeiro (coordenada melhor)
        n = nome.strip()
        if len(n) < 3 or n.lower().startswith(("r. ", "rua ", "av. ", "praça", "praca", "januária", "januaria", "povoado")):
            continue
        x, z = xy(la, lo)
        if not (UX0 + 50 < x < UX0 + UL - 50 and UZ0 + 50 < z < UZ0 + UL - 50) or no_if(x, z):
            continue
        chave = "".join(ch for ch in n.lower() if ch.isalnum())[:14]
        if any(o[4] == chave and math.hypot(o[1] - x, o[2] - z) < 60.0 for o in lugares):
            continue
        lugares.append([n, x, z, g, chave])
    centros = np.array([[c[0], c[1]] for c in casas])
    arvore_casas = spatial.cKDTree(centros)
    usadas = {}
    placas = []
    for n, x, z, g, _ in lugares:
        ds, ks = arvore_casas.query([x, z], k=6, distance_upper_bound=35.0)
        for d, k in zip(np.atleast_1d(ds), np.atleast_1d(ks)):
            if not np.isfinite(d) or usadas.get(int(k), 0) >= (1 if g == "posto" else 2):
                continue
            k = int(k)
            usadas[k] = usadas.get(k, 0) + 1
            c = casas[k]
            if g == "posto":
                if 60.0 < c[3] * c[4] < 1500.0:
                    c[7], c[5] = 6, 5.6  # cobertura do posto
            elif g in ("escola", "igreja", "saude", "hotel"):
                pass
            elif c[7] in (0, 5):
                c[7] = 1  # vira loja: porta de aço e vitrine no térreo
                c[5] = max(c[5], 4.2)
            placas.append([n, g, k, usadas[k] - 1])
            break
    print("estabelecimentos: %d lugares, %d com placa" % (len(lugares), len(placas)), {g: sum(1 for p in placas if p[1] == g) for g in GRUPOS})

    # ---------- muros: frente de lote sem casa colada na calçada (bem típico das ruas daqui) ----------
    # loja, galpão e posto abrem pra calçada: sem muro na frente deles
    com_img = Image.new("1", (UL, UL), 0)
    cd_ = ImageDraw.Draw(com_img)
    for c in casas:
        if c[7] in (1, 3, 6):
            ex, ez = (math.cos(c[2]), -math.sin(c[2])), (math.sin(c[2]), math.cos(c[2]))
            pts = [(c[0] + ex[0] * sx * c[3] / 2 + ez[0] * sz * c[4] / 2, c[1] + ex[1] * sx * c[3] / 2 + ez[1] * sz * c[4] / 2) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            cd_.polygon([U(x, z) for x, z in pts], fill=1)
    comercio = ndimage.binary_dilation(np.array(com_img, dtype=bool), iterations=9)
    vias_muro = [(tipo, pts) for tipo, pts, _ in vias if tipo in (1, 2, 3, 7)
                 and flags[min(int((pts[len(pts) // 2][1] - Z0) / PASSO), NZ - 1), min(int((pts[len(pts) // 2][0] - X0) / PASSO), NX - 1)] & FLAG_URBANO
                 and not no_if(*pts[len(pts) // 2])]  # no IF não tem muro na beira das ruas internas
    muros = gerar_muros(vias_muro, ocupado_b, via_occ, reservado | comercio, UX0, UZ0, rng, CORES)
    print("muros:", len(muros))
    # IF: gramado em volta dos prédios (o resto do campus é cerrado e plantação)
    perto_if = np.zeros((NZ, NX), dtype=bool)
    for c in casas:
        if no_if(c[0], c[1]):
            perto_if[int((c[1] - Z0) / PASSO), int((c[0] - X0) / PASSO)] = True
    for pts, _, tipo_p in predios:
        if tipo_p == 2:
            for x, z in pts:
                perto_if[int((z - Z0) / PASSO), int((x - X0) / PASSO)] = True
    perto_if = ndimage.binary_dilation(perto_if, iterations=4)
    flags[perto_if & ~agua] |= FLAG_PARQUE
    for c in casas:
        gi, gj = int((c[0] - X0) / PASSO), int((c[1] - Z0) / PASSO)
        if 0 <= gi < NX and 0 <= gj < NZ:
            flags[gj, gi] |= FLAG_CONSTRUIDO
    for pts, _, _ in predios:
        for x, z in pts:
            gi, gj = int((x - X0) / PASSO), int((z - Z0) / PASSO)
            if 0 <= gi < NX and 0 <= gj < NZ:
                flags[gj, gi] |= FLAG_CONSTRUIDO

    # ---------- marcos ----------
    def ponto(lat, lon):
        x, z = xy(lat, lon)
        return [round(x, 2), round(z, 2), round(altura(x, z), 2)]

    def via_mais_perto(p, tipos=(0, 1, 2, 3, 7)):
        melhor = None
        for r in registros:
            if r[7] in tipos:
                mx, mz = (r[0] + r[3]) / 2, (r[1] + r[4]) / 2
                d = math.hypot(mx - p[0], mz - p[1])
                if melhor is None or d < melhor[0]:
                    melhor = (d, r)
        r = melhor[1]
        return math.atan2(r[3] - r[0], r[4] - r[1])  # rumo da rua

    marcos = {
        "honda": ponto(-15.4825279, -44.3657101),
        "yamaha": ponto(-15.486012, -44.3649789),
        "rodoviaria": ponto(-15.478391, -44.3687887),
        "if": ponto(-15.4477816, -44.3685158),
        "portaria_if": ponto(*PORTARIA_IF),
    }
    marcos["portaria_if"].append(round(via_mais_perto(marcos["portaria_if"], (2, 3, 4)), 4))
    marcos["sinais"] = [[round(c, 2) for c in xy(la, lo)] + [1 if real else 0] for la, lo, real in SINAIS]
    for nome in ("honda", "yamaha"):
        marcos[nome].append(round(via_mais_perto(marcos[nome]), 4))
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("amenity") == "bus_station":
            pts = [xy(p["lat"], p["lon"]) for p in e["geometry"]]
            marcos["rodoviaria_contorno"] = [[round(x, 1), round(z, 1)] for x, z in pts]
        if e["type"] == "way" and t.get("amenity") == "university":
            marcos["if_contorno"] = [[round(x, 1), round(z, 1)] for x, z in (xy(p["lat"], p["lon"]) for p in e["geometry"])]
    # praças, escolas e hospitais com contorno no OSM (scripts/lugares.gd): [tipo, nome, [[x, z]...]]
    lugares = []
    for e in els:
        t = e.get("tags", {})
        if e["type"] != "way" or len(e.get("geometry", [])) < 4 or e["geometry"][0] != e["geometry"][-1]:
            continue
        tipo = "praca" if t.get("leisure") == "park" else ("escola" if t.get("amenity") == "school" else
                ("hospital" if t.get("amenity") in ("hospital", "clinic") else None))
        if tipo:
            lugares.append([tipo, t.get("name", ""), [[round(x, 1), round(z, 1)] for x, z in (xy(p["lat"], p["lon"]) for p in e["geometry"][:-1])]])
    json.dump(lugares, open(os.path.join(SAIDA, "lugares.json"), "w"), ensure_ascii=False)
    print("praças, escolas e hospitais:", {k: sum(1 for l in lugares if l[0] == k) for k in ("praca", "escola", "hospital")})
    marcos["autodromo"] = [ax, az, round(altura(ax, az), 2), giro]
    # início: na frente do IF? não: em casa, no centro, perto da praça (a jornada começa indo pro IF)
    inicio = (-120.0, -420.0)
    melhor = None
    for r in registros:
        if r[7] in (1, 2):
            mx, mz = (r[0] + r[3]) / 2, (r[1] + r[4]) / 2
            d = math.hypot(mx - inicio[0], mz - inicio[1])
            if melhor is None or d < melhor[0]:
                melhor = (d, r)
    r = melhor[1]
    marcos["inicio"] = [r[0], r[1], r[2], math.atan2(-(r[3] - r[0]), -(r[4] - r[1]))]

    # ---------- vegetação de verdade: ESA WorldCover 2021 (10 m), recortado de Januária em worldcover_januaria.npy ----------
    # 10 árvores, 20 arbustos, 30 capim, 40 plantação, 50 construído, 60 chão nu, 80 água, 90 brejo
    print("vegetação:", {int(k): round(float(v), 3) for k, v in zip(*np.unique(vegetacao, return_counts=True))})

    # ---------- gravar ----------
    h.tofile(os.path.join(SAIDA, "relevo.bin"))
    flags.tofile(os.path.join(SAIDA, "flags.bin"))
    vegetacao.tofile(os.path.join(SAIDA, "vegetacao.bin"))
    reg.tofile(os.path.join(SAIDA, "vias.bin"))
    np.array(casas, dtype=np.float32).tofile(os.path.join(SAIDA, "casas.bin"))
    plano = []
    for pts, alt, tipo_p in predios:
        plano += [len(pts), alt, tipo_p] + [v for p in pts for v in p]
    np.array(plano, dtype=np.float32).tofile(os.path.join(SAIDA, "predios.bin"))
    np.array(muros, dtype=np.float32).tofile(os.path.join(SAIDA, "muros.bin"))
    np.array(canteiros, dtype=np.float32).tofile(os.path.join(SAIDA, "canteiros.bin"))
    np.array(quebra, dtype=np.float32).tofile(os.path.join(SAIDA, "quebra_molas.bin"))
    json.dump(placas, open(os.path.join(SAIDA, "estabelecimentos.json"), "w"), ensure_ascii=False)
    nomes = sorted({nome for _, _, nome in vias if nome})
    json.dump({"origem": [X0, Z0], "passo": PASSO, "nx": NX, "nz": NZ, "nivel_agua": NIVEL_AGUA,
               "campos_via": 18, "campos_casa": 8, "marcos": marcos, "ruas": nomes,
               "creditos": "Mapa: © colaboradores do OpenStreetMap (ODbL); prédios: Microsoft Building Footprints (ODbL)"},
              open(os.path.join(SAIDA, "meta.json"), "w"), ensure_ascii=False, indent=1)
    print("ok:", SAIDA)

    # minimapa do GPS e fundo do mapa grande (scripts/minimapa.gd, scripts/mapa_tela.gd): 8 m por pixel, norte pra
    # cima, nas cores do Google Maps. Desenhado no dobro e reduzido, pra as ruas saírem finas e lisas.
    MPX = 8.0
    mw, mh = int(LARGURA / MPX), int(ALTURA / MPX)
    base = np.zeros((NZ, NX, 3), dtype=np.uint8)
    base[...] = (232, 238, 226)  # mato e cerrado: verde bem claro
    base[(flags & FLAG_URBANO) > 0] = (243, 244, 246)
    base[(flags & FLAG_PARQUE) > 0] = (205, 235, 211)
    base[agua] = (170, 211, 247)
    fundo = Image.fromarray(base).resize((mw, mh), Image.BILINEAR)
    fundo.save(os.path.join(SAIDA, "mapa_fundo.png"))  # sem as ruas: o mapa grande desenha as ruas em vetor por cima
    mini = Image.fromarray(base).resize((mw * 2, mh * 2), Image.BILINEAR)
    md = ImageDraw.Draw(mini)
    M = lambda x, z: ((x - X0) / MPX * 2, (z - Z0) / MPX * 2)
    # tipo: (borda, largura da borda, miolo, largura do miolo), em pixels do desenho dobrado
    estilo = {4: (None, 0, (226, 216, 196), 2), 3: (None, 0, (226, 216, 196), 2), 2: ((200, 205, 213), 5, (255, 255, 255), 3),
              7: ((200, 205, 213), 5, (255, 255, 255), 3), 1: ((222, 196, 120), 7, (255, 243, 196), 5),
              0: ((242, 178, 59), 9, (253, 226, 147), 7), 6: ((242, 178, 59), 9, (253, 226, 147), 7), 5: (None, 0, (160, 164, 168), 6)}
    for camada in (0, 1):  # todas as bordas antes dos miolos: as ruas se emendam nos cruzamentos
        for ordem in (4, 3, 2, 7, 1, 0, 6, 5):
            borda, lb, miolo, lm = estilo[ordem]
            cor, larg = (borda, lb) if camada == 0 else (miolo, lm)
            if cor is None:
                continue
            for tipo, pts, _ in vias:
                if tipo == ordem:
                    md.line([M(x, z) for x, z in pts], fill=cor, width=larg, joint="curve")
    mini = mini.resize((mw, mh), Image.LANCZOS)
    mini.save(os.path.join(SAIDA, "minimapa.png"))
    # as vias em vetor pro mapa grande desenhar de perto: tipo, índice do nome em meta.json "ruas" (-1 sem), n, x0, z0...
    plano = []
    for tipo, pts, nome in vias:
        plano += [tipo, nomes.index(nome) if nome else -1, len(pts)] + [v for p in pts for v in p]
    np.array(plano, dtype=np.float32).tofile(os.path.join(SAIDA, "mapa_vias.bin"))

    # prévia pra conferir
    prev = np.zeros((NZ, NX, 3), dtype=np.uint8)
    hn = np.clip((h + 4) / 40.0, 0, 1)
    prev[...] = (np.stack([0.45 + 0.4 * hn, 0.4 + 0.35 * hn, 0.25 + 0.2 * hn], -1) * 255).astype(np.uint8)
    prev[agua] = (60, 110, 160)
    prev[(flags & FLAG_URBANO) > 0] = (150, 140, 130)
    prev[(flags & FLAG_CONSTRUIDO) > 0] = (200, 110, 70)
    prev[(flags & FLAG_VIA) > 0] = (40, 40, 40)
    prev[(flags & FLAG_AUTODROMO) > 0] = (255, 40, 40)
    Image.fromarray(prev).resize((NX // 2, NZ // 2)).save(os.path.join(AQUI, "previa.png"))


if __name__ == "__main__":
    main()
