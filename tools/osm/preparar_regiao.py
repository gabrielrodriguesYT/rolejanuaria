# Estrada Januária–Bonito de Minas (LMG-603/604, passando pelo Brejo do Amparo) e o mapa de Bonito de Minas.
# Dados: tools/osm/bonito/osm.json (Overpass, © colaboradores do OpenStreetMap, ODbL), rota.json (caminho mais curto
#   pelas vias do OSM do centro de Januária ao de Bonito), worldcover.npy (ESA WorldCover 2021, CC BY 4.0, recortado
#   de -15.27/-44.80, 12000 px por grau), ms_211020220.csv.gz (Microsoft Building Footprints, ODbL) e o relevo
#   dem_S16W045.tif (Copernicus GLO-30), os mesmos de Januária.
# Saídas:
#   dados/januaria/estrada/  anexo do mapa de Januária: a estrada de onde sai da grade de Januária até ~2 km antes de
#                            Bonito (lá fica a entrada pro mapa de Bonito). A grade vai em pedaços de 64x64 células
#                            (tiles.bin) só em volta da estrada; o resto nos mesmos formatos de dados/januaria.
#   dados/bonito/            mapa de Bonito de Minas (mesmos arquivos de dados/januaria), com os últimos ~2,5 km da
#                            estrada; a saída pra Januária é o portal na estrada.
# Coordenadas como em preparar.py: x = leste, z = sul, metros. O anexo usa a origem de Januária; Bonito, a dele.
#   dados/maria/             Pedras de Maria da Cruz (tools/osm/maria/: osm.json do Overpass, rota.json = BR-135 desde
#                            Januária, de sul.json); o portal fica na saída da ponte do São Francisco. Lá o
#                            WorldCover que temos não chega: água do polígono do rio no OSM, vegetação aproximada.
#                            Também grava em dados/januaria (meta.json e flags.bin) o portal_maria e a parede depois dele.
# Rodar: python3 tools/osm/preparar_regiao.py [so=maria]   (depois de preparar.py + nivelar_vias.py de Januária)
import gzip, json, math, os, random, struct, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, spatial

import preparar as P
from nivelar_vias import nivelar

AQUI = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(AQUI, "bonito")
DADOS = os.path.join(os.path.dirname(os.path.dirname(AQUI)), "dados")
RIO = 446.0  # altura do São Francisco no modelo (preparar.py imprime): nível 0 do jogo nos dois mapas
FLAG_FORA = 128  # célula fora da área de jogo: parede invisível (scripts/mapa.gd)
BONITO = (-15.3231001, -44.7572539)
ANTES = 2000.0  # a entrada de Bonito fica a esses metros (pela estrada) antes do centro
# Lugares de Bonito do Google Maps (dez/2026): nome, grupo da placa, lat, lon. O posto (Av. José Borges Monteiro, 230,
# depois da Escola Estadual Prof. Henrique de Matos) vira a cobertura de posto do jogo; os outros ganham placa no prédio.
REAIS = [
    ("Posto Santa Rita", "posto", -15.3227614, -44.7567099),
    ("Comercial D e D", "mercado", -15.3229472, -44.7570802),
    ("Supermix Araújo", "mercado", -15.3244476, -44.75852),
    ("Papelaria Brazão e Vieira", "loja", -15.3250002, -44.7577811),
    ("Loja da Mary", "loja", -15.3252845, -44.7557409),
    ("Elisa Closet", "loja", -15.3236389, -44.7560179),
    ("Lojão Pague Menos", "loja", -15.3234767, -44.7561315),
    ("Comercial Araújo", "mercado", -15.323465, -44.7562311),
    ("Maricota Moda & Acessórios", "loja", -15.323232, -44.7549758),
    ("Donna Lis Boutique", "loja", -15.3250987, -44.7569078),
    ("Supermercado Cristo Rei", "mercado", -15.3232228, -44.7565704),
    ("Supermercado Vitória", "mercado", -15.3174321, -44.759094),
    ("Supermercado Coutinho", "mercado", -15.3218205, -44.7594456),
    ("Mini Mercado Vitória", "mercado", -15.3239351, -44.7550204),
    ("Armazém do Povo", "mercado", -15.3266388, -44.7576245),
    ("Mercearia do Celhão", "mercado", -15.3208203, -44.7619472),
    ("Farmax Popular", "farmacia", -15.3233657, -44.7562683),
    ("Drogaria Santa Maria", "farmacia", -15.3248998, -44.7573377),
    ("Drogaria Cristo Rei", "farmacia", -15.3221503, -44.7562922),
    ("Farmácia De Minas", "farmacia", -15.3256348, -44.7557642),
    ("Bar de Dedé", "comida", -15.3173522, -44.7575026),
    ("Bar do Parrachá", "comida", -15.3236419, -44.755283),
    ("Bar JB", "comida", -15.3239067, -44.7593592),
    ("Petisqueira", "comida", -15.3200237, -44.7552228),
    ("Bar Top 10", "comida", -15.3204412, -44.7547841),
    ("Bar e Restaurante do Tico", "comida", -15.3212519, -44.7577035),
    ("Bar de Lizão", "comida", -15.3243199, -44.7574878),
    ("Bar e Restaurante do Beto", "comida", -15.3259551, -44.7561783),
    ("Bar do Ló", "comida", -15.3245665, -44.7575553),
    ("Restaurante LR Arcanjo", "comida", -15.3212165, -44.7613258),
    ("Tempero Dona Maria", "comida", -15.3254366, -44.7593021),
    ("Recanto Singelo", "comida", -15.3179748, -44.7596744),
    ("Restaurante Bom Jesus", "comida", -15.3263787, -44.7564565),
    ("Dí Casa Pizzaria", "comida", -15.3252206, -44.7567246),
    ("Borges Burguer", "comida", -15.3237726, -44.7550471),
    ("Açaí Top Mix", "comida", -15.3225066, -44.7572719),
    ("Igreja Divino Pai Eterno", "igreja", -15.3223765, -44.7600002),
    ("Igreja Bom Jesus", "igreja", -15.3246734, -44.7549024),
    ("Congregação Cristã no Brasil", "igreja", -15.3237584, -44.7581542),
    ("Igreja Cristã Maranata", "igreja", -15.3220177, -44.7590811),
    ("Assembleia de Deus", "igreja", -15.3225145, -44.757242),
    ("Igreja Deus é Amor", "igreja", -15.3247825, -44.7595673),
    ("Igreja Quadrangular", "igreja", -15.3214554, -44.7549379),
    ("Igreja Mundial", "igreja", -15.3209669, -44.7547913),
    ("Prefeitura Municipal", "loja", -15.325084, -44.7551461),
    ("Centro Administrativo Municipal", "loja", -15.3225665, -44.7580673),
    ("Padaria Aliança", "comida", -15.3246436, -44.7573929),
    ("Véu Chérie Confeitaria", "comida", -15.3169062, -44.7585),
    ("Cheiro de Chocolate", "comida", -15.3192459, -44.7575882),
    ("Franco Padaria", "comida", -15.323864, -44.753361),
    ("Padaria Sabor do Trigo", "comida", -15.3217492, -44.7560163),
    ("Hotel Sertão Gerais", "hotel", -15.3249489, -44.7526413),
    ("Bradesco", "banco", -15.3237442, -44.7555845),
    ("D & D Materiais de Construção", "loja", -15.3234444, -44.7569049),
    ("Construir Bonito", "loja", -15.3220861, -44.7571796),
    ("Centro de Saúde Silvina Evangelista", "saude", -15.3276831, -44.7567621),
    ("Secretaria Municipal de Saúde", "saude", -15.3256102, -44.7568852),
    ("Academia da Saúde", "academia", -15.3244775, -44.7536531)
]
T = 64  # células por lado de cada pedaço do anexo
PASSO = 10.0
CORES = 12
# Pedras de Maria da Cruz (Google Maps, dez/2026): nome, grupo da placa, lat, lon
REAIS_MARIA = [
    ("Loja Amor de mamãe", "loja", -15.6100398, -44.388469),
    ("Loja Cleiton Modas", "loja", -15.6065856, -44.3911175),
    ("Loja Cleiton Modas", "loja", -15.6042551, -44.3879069),
    ("Lojas Ramos", "loja", -15.6099632, -44.3885368),
    ("Boutique Cleo Store", "loja", -15.6074581, -44.3907168),
    ("G&L", "loja", -15.6062496, -44.3925581),
    ("Vm. Vitrine da Moda", "loja", -15.6062226, -44.3914696),
    ("Multicoisa", "loja", -15.6068704, -44.3919684),
    ("Elmark Jeans Moda", "loja", -15.6050407, -44.3872838),
    ("Supermercado Pague Menos", "mercado", -15.6056692, -44.3931633),
    ("Parada do Artesanato", "loja", -15.5993652, -44.3894314),
    ("Laysa", "loja", -15.6073615, -44.3914194),
    ("Ana Modas", "loja", -15.607148, -44.38955),
    ("Mega Bom Supermercado", "mercado", -15.6074124, -44.3908973),
    ("Loja Fantasia Frozen", "loja", -15.6054529, -44.3910403),
    ("Lurdes Variedades", "loja", -15.6073193, -44.3913594),
    ("Casa do Campo", "loja", -15.6061495, -44.3927502),
    ("G9 Personalizados", "loja", -15.6061183, -44.3903397),
    ("Bruna Modas", "loja", -15.606723, -44.3903507),
    ("Mercado Carlim", "mercado", -15.6068615, -44.3918907),
    ("Hortifruti e Peixaria do Niso", "mercado", -15.6028423, -44.3914905),
    ("Centro de Saúde Pedras de Maria da Cruz", "saude", -15.6041865, -44.3942612),
    ("Obra Marques", "loja", -15.6061724, -44.3944844),
    ("Conselho Tutelar", "loja", -15.6041461, -44.3942517),
    ("Donna Nuvem Doceria", "comida", -15.6118247, -44.3864662),
    ("Sophie Modas", "loja", -15.6098599, -44.3884655),
    ("Casa das Bicicletas", "loja", -15.6067241, -44.3903471),
    ("Eletrozema", "loja", -15.6082439, -44.3900907),
    ("Peixaria do Nielson", "mercado", -15.6082299, -44.3937436),
    ("Lis Modas", "loja", -15.6076132, -44.3907),
    ("Eletrosom", "loja", -15.6073047, -44.3909565),
    ("Artesanato 10", "loja", -15.6065701, -44.3883785),
    ("Rural Rancho", "loja", -15.6069684, -44.391805),
    ("Sonho Nosso Noivas", "loja", -15.605995, -44.3909065),
    ("Negão Ferragens e Construções", "loja", -15.6061773, -44.3927252),
    ("Milene Brandão", "loja", -15.6074897, -44.389538),
    ("Posto de Gasolina Alê", "posto", -15.6104612, -44.385425),
    ("Primeiros Passos Moda Infantil", "loja", -15.6083434, -44.3899851),
    ("Comercial Santos", "loja", -15.605078, -44.3920531),
    ("Casa de Móveis Dias", "loja", -15.6087177, -44.389891),
    ("GM Celulares", "loja", -15.6100398, -44.388469),
    ("Kekas Bar", "comida", -15.5990711, -44.3932062),
    ("Bar e Restaurante do Luciano", "comida", -15.6072791, -44.3913446),
    ("Rancho Porto do Meio", "comida", -15.600569, -44.3954196),
    ("Lanchonete Dois Irmãos", "comida", -15.6042727, -44.3933217),
    ("Trailer do Boy", "comida", -15.6063796, -44.3924008),
    ("Restaurante Sabor Casa", "comida", -15.6082956, -44.3903414),
    ("Rayh Lanches", "comida", -15.606407, -44.3922386),
    ("Di'Julia Pizzaria", "comida", -15.6064904, -44.3910464),
    ("Drogaria PoupFarma", "farmacia", -15.6075909, -44.3910936),
    ("Drogaria São Lucas", "farmacia", -15.6063151, -44.3920137),
    ("Drogaria Vitória", "farmacia", -15.6053626, -44.3937728),
    ("Farmácia Central", "farmacia", -15.6073158, -44.3905498),
    ("Escola Estadual Pedras de Maria da Cruz", "escola", -15.6042369, -44.3933693),
    ("Prefeitura Municipal", "banco", -15.6050653, -44.3893604),
    ("Secretaria Municipal de Educação", "escola", -15.6059619, -44.3923259),
    ("E. E. Dona Cila", "escola", -15.6004649, -44.3940644),
    ("Câmara Municipal", "banco", -15.6042839, -44.3944919),
    ("Igrejinha Imaculada Conceição do Rio", "igreja", -15.5996193, -44.3939005),
    ("Paróquia Imaculada Conceição", "igreja", -15.6057228, -44.3896389),
    ("Capela de Santa Luzia", "igreja", -15.6065635, -44.3918582),
    ("Paróquia Imaculada Conceição", "igreja", -15.611003, -44.394485),
    ("Congregação Cristã no Brasil", "igreja", -15.6037277, -44.390915),
    ("Igreja Adventista do 7º Dia", "igreja", -15.6036901, -44.3917722),
    ("Igreja Adventista do 7º Dia", "igreja", -15.6060057, -44.3898964),
    ("Igreja de Santo Antônio", "igreja", -15.6034537, -44.3917496),
    ("Assembleia de Deus", "igreja", -15.6098397, -44.3916722),
    ("Igreja Mundial do Poder de Deus", "igreja", -15.6109803, -44.3876046),
    ("Igreja Mundial do Poder de Deus", "igreja", -15.6082758, -44.3922725),
    ("Assembleia de Deus Madureira", "igreja", -15.6080699, -44.3905765),
    ("Salão do Reino das Testemunhas de Jeová", "igreja", -15.6030186, -44.3922481),
    ("Supermercado Avenida", "mercado", -15.6086526, -44.3896652),
    ("Supermercado Mendes", "mercado", -15.6082302, -44.390431),
    ("Supermercado HS", "mercado", -15.606338, -44.3894628),
    ("Mini Mercado", "mercado", -15.6053154, -44.3936933),
    ("Supermercado Santos e Silva", "mercado", -15.6086191, -44.3899849),
    ("Mercearia Letícia", "mercado", -15.6076919, -44.387685),
    ("Mercearia Brigadeiro", "mercado", -15.6050275, -44.3889954),
    ("Mercearia Moreira", "mercado", -15.6086569, -44.3899503),
    ("Mercearia Melo", "mercado", -15.6090198, -44.3892363),
    ("Auto Center Benone", "motos", -15.6084173, -44.3898782),
    ("SP Auto Elétrica", "motos", -15.6035121, -44.3948754),
    ("Maik Moto Peças", "motos", -15.6080754, -44.3901863),
    ("Loja Trilha Moto Peças", "motos", -15.6065985, -44.3910952),
    ("Autopeças São Lucas", "motos", -15.6084159, -44.3899123),
    ("Pep Autopeças", "motos", -15.6097607, -44.3884898),
    ("King Veículos", "motos", -15.6054639, -44.391078),
    ("Posto JB Dias", "posto", -15.6080651, -44.390601),
    ("Dias Motopeças", "motos", -15.6083633, -44.3898883),
    ("Borracharia Minas Lopes", "motos", -15.6074833, -44.3921917),
    ("Salão Magno", "beleza", -15.6047155, -44.3927936),
    ("Barbearia 3 de Maio", "beleza", -15.6068119, -44.389788),
    ("Barbearia NN", "beleza", -15.6068286, -44.3958302),
    ("Barbearia Corte na Régua", "beleza", -15.6119827, -44.3888215),
    ("Barbearia Rey", "beleza", -15.6137723, -44.3955009),
    ("Barbearia DS Cortes", "beleza", -15.6135636, -44.3850958),
    ("Studio de Beleza Ell Shadday", "beleza", -15.608098, -44.3938399),
    ("Estética Facial", "beleza", -15.6057981, -44.3881721),
]
CIDADES = {
    "bonito": dict(centro=BONITO, osm=os.path.join(B, "osm.json"), rota=os.path.join(B, "rota.json"), reais=REAIS,
                   wc=(os.path.join(B, "worldcover.npy"), -15.27, -44.80), ms=(-15.46, -15.26, -44.81, -44.42)),
    "maria": dict(centro=(-15.605833, -44.391944), osm=os.path.join(AQUI, "maria", "osm.json"),
                  rota=os.path.join(AQUI, "maria", "rota.json"), reais=REAIS_MARIA, wc=None, ms=(-15.65, -15.56, -44.44, -44.345),
                  portal=(-15.5981, -44.3898), agua=True, marco="centro_maria"),  # portal: ~80 m depois da ponte (OSM)
}
CID = CIDADES["bonito"]  # a cidade que montar() está fazendo
JX0, JZ0 = P.X0 + 30, P.Z0 + 30  # borda da grade de Januária onde as vias foram cortadas (preparar.py)
JX1, JZ1 = P.X0 + P.LARGURA - 30, P.Z0 + P.ALTURA - 30


class Regiao:
    def __init__(self, nome, lat0, lon0, x0, z0, largura, altura):
        self.nome, self.lat0, self.lon0 = nome, lat0, lon0
        self.kx = 111320.0 * math.cos(math.radians(lat0))
        self.x0, self.z0 = x0, z0
        self.nx, self.nz = int(largura / PASSO) + 1, int(altura / PASSO) + 1

    def xy(self, lat, lon):
        return ((lon - self.lon0) * self.kx, -(lat - self.lat0) * 111320.0)

    def grade(self, x, z):
        return ((x - self.x0) / PASSO, (z - self.z0) / PASSO)

    def dentro_grade(self, x, z, m=30.0):
        return self.x0 + m < x < self.x0 + (self.nx - 1) * PASSO - m and self.z0 + m < z < self.z0 + (self.nz - 1) * PASSO - m


def carregar():
    return json.load(open(CID["osm"]))["elements"]


def rota_local(reg):
    """A estrada em coordenadas da região, a cada ~5 m, com a distância andada desde Januária."""
    pts = [reg.xy(la, lo) for la, lo in json.load(open(CID["rota"]))]
    pts = P.reamostrar(pts, 5.0)
    s = np.concatenate([[0.0], np.cumsum([math.dist(a, b) for a, b in zip(pts, pts[1:])])])
    return np.array(pts), s


def tipo_via(t, x, z, cidade):
    """cidade(x, z) -> metros até o centro da cidade mais perto (Bonito); ruas sem marca: calçamento no centro."""
    h = t["highway"]
    sup = t.get("surface", "")
    perto = cidade(x, z)
    if t.get("bridge") and h in ("primary", "trunk", "secondary", "tertiary"):
        return 6
    if h in ("primary", "trunk", "primary_link", "trunk_link", "secondary", "secondary_link"):
        return 1 if perto < 1300 else 0  # LMG-603/604: rodovia; dentro de Bonito, a avenida
    if sup in ("unpaved", "ground", "dirt", "gravel", "sand", "compacted"):
        return 3 if h == "residential" else 4
    if sup in ("paving_stones", "sett", "cobblestone"):
        return 7
    if sup in ("asphalt", "paved", "concrete"):
        return 2
    if h in ("residential", "living_street", "pedestrian", "tertiary", "tertiary_link"):
        return 7 if perto < 750 else 3  # Street View: bloquete na praça e em volta; o resto, terra
    return 4


def montar(reg, modo):
    rng = random.Random(11 if modo == "cheio" else 13)
    els = carregar()
    nx, nz = reg.nx, reg.nz
    xs = reg.x0 + np.arange(nx) * PASSO
    zs = reg.z0 + np.arange(nz) * PASSO
    gx, gz = np.meshgrid(xs, zs)
    centro_bonito = reg.xy(*CID["centro"])
    cidade = lambda x, z: math.hypot(x - centro_bonito[0], z - centro_bonito[1])

    # ---------- a estrada: distância de cada célula até ela e quanto já se andou ----------
    rota, s_rota = rota_local(reg)
    i_bonito = int(np.argmin(np.hypot(rota[:, 0] - centro_bonito[0], rota[:, 1] - centro_bonito[1])))
    s_portal = s_rota[i_bonito] - ANTES
    if "portal" in CID:
        px, pz = reg.xy(*CID["portal"])
        s_portal = s_rota[int(np.argmin(np.hypot(rota[:, 0] - px, rota[:, 1] - pz)))]
    k_portal = int(np.searchsorted(s_rota, s_portal))
    portal = rota[k_portal]
    rumo_bonito = math.atan2(-(rota[k_portal + 4][0] - rota[k_portal - 4][0]), -(rota[k_portal + 4][1] - rota[k_portal - 4][1]))
    arv_rota = spatial.cKDTree(rota)
    d_rota, k_rota = arv_rota.query(np.stack([gx.ravel(), gz.ravel()], -1))
    d_rota = d_rota.reshape(nz, nx)
    s_celula = s_rota[k_rota].reshape(nz, nx)
    em_janu = (gx > P.X0) & (gx < P.X0 + P.LARGURA) & (gz > P.Z0) & (gz < P.Z0 + P.ALTURA) if modo == "anexo" else np.zeros_like(gx, bool)
    if modo == "anexo":
        dentro = (d_rota < 1300.0) & (s_celula < s_portal + 900.0) & ~em_janu
        fora = dentro & ((d_rota > 450.0) | (s_celula > s_portal + 40.0))  # o portal fica dentro
    else:
        dentro = np.ones((nz, nx), bool)
        longe_centro = np.hypot(gx - centro_bonito[0], gz - centro_bonito[1]) > 1600.0
        fora = (s_celula < s_portal - 40.0) & (d_rota < 700.0) & longe_centro
        if "portal" in CID:  # portal perto da cidade: parede em tudo que fica pra trás dele (a ponte e o rio)
            ux, uz = math.sin(-rumo_bonito), -math.cos(rumo_bonito)  # pra dentro da cidade
            atras = (gx - portal[0]) * ux + (gz - portal[1]) * uz < -40.0
            fora = atras & (np.hypot(gx - portal[0], gz - portal[1]) < 3000.0)
    print(reg.nome, "grade", nx, nz, "portal a %.0f m de Januária, %.0f m do centro em linha reta" % (s_portal, math.dist(portal, centro_bonito)))

    # ---------- vias do OSM ----------
    def serve(x, z):
        if not reg.dentro_grade(x, z):
            return False
        i, j = int((x - reg.x0) / PASSO), int((z - reg.z0) / PASSO)
        return dentro[j, i] and (modo == "cheio" or d_rota[j, i] < 1100.0)

    vias = []  # [tipo, pts, nome, mão (1 a->b, -1, 0)]
    for e in els:
        t = e.get("tags", {})
        if e["type"] != "way" or "highway" not in t or t["highway"] in ("path", "footway", "cycleway", "steps", "construction", "proposed"):
            continue
        pts = [reg.xy(p["lat"], p["lon"]) for p in e["geometry"]]
        pecas = [pts]
        if modo == "anexo":  # o pedaço dentro da grade de Januária já está lá (mesmo ponto de corte)
            pecas = P.cortar_no_retangulo(pts, JX0, JZ0, JX1, JZ1, False)
        mao = {"yes": 1, "1": 1, "-1": -1}.get(t.get("oneway", ""), 1 if t.get("junction") in ("roundabout", "circular") else 0)
        for peca in pecas:
            for pc in P.cortar_no_retangulo(peca, reg.x0 + 30, reg.z0 + 30, reg.x0 + (nx - 1) * PASSO - 30, reg.z0 + (nz - 1) * PASSO - 30, True):
                if not any(serve(x, z) for x, z in pc):
                    continue
                mx, mz = pc[len(pc) // 2]
                vias.append([tipo_via(t, mx, mz, cidade), pc, t.get("name", t.get("ref", "")), mao])
    vias = [[tp, P.reamostrar(pts, 12.0 if tp in (0, 1, 6) else 15.0), nome, mao] for tp, pts, nome, mao in vias]
    print("vias:", len(vias))

    # ---------- relevo (o mesmo tratamento de preparar.py) ----------
    dem = np.array(Image.open(os.path.join(AQUI, "dem_S16W045.tif")), dtype=np.float32)
    lon = reg.lon0 + gx / reg.kx
    lat = reg.lat0 - gz / 111320.0
    h = ndimage.map_coordinates(dem, [(-15.0 - lat) * 3600.0 - 0.5, (lon + 45.0) * 3600.0 - 0.5], order=1, mode="nearest")
    agua = np.zeros((nz, nx), bool)
    if CID.get("agua"):  # o rio: polígonos de água do OSM (relação do São Francisco)
        img = Image.new("L", (nx, nz), 0)
        dr = ImageDraw.Draw(img)
        for e in els:
            if e.get("tags", {}).get("natural") != "water":
                continue
            partes = [[(p["lat"], p["lon"]) for p in m["geometry"]] for m in e.get("members", []) if m.get("role") == "outer" and m.get("geometry")]
            if e["type"] == "way":
                partes = [[(p["lat"], p["lon"]) for p in e["geometry"]]]
            for anel in P.montar_aneis(partes):
                dr.polygon([reg.grade(*reg.xy(la, lo)) for la, lo in anel], fill=255)
        agua = np.array(img) > 0
    if CID["wc"]:
        arq, la0, lo0 = CID["wc"]
        wc = np.load(arq)
        linha = np.clip(((la0 - lat) * 12000.0).astype(int), 0, wc.shape[0] - 1)
        coluna = np.clip(((lo0 - lon) * -12000.0).astype(int), 0, wc.shape[1] - 1)
        vegetacao = wc[linha, coluna].astype(np.uint8)
    else:  # sem WorldCover: capim e arbusto em manchas, mata na beira do rio, água no rio
        mancha = ndimage.gaussian_filter(np.random.default_rng(5).random((nz, nx)), 4.0)
        vegetacao = np.where(mancha > np.median(mancha), 20, 30).astype(np.uint8)
        beira = ndimage.binary_dilation(agua, iterations=12) & ~agua
        vegetacao[beira & (mancha > np.percentile(mancha, 30))] = 10
        vegetacao[agua] = 80
    coberto = ndimage.binary_dilation(np.isin(vegetacao, (10, 50)), iterations=2)
    h = np.where(coberto, ndimage.grey_opening(h, size=(7, 7)), ndimage.grey_opening(h, size=(3, 3)))
    h = ndimage.gaussian_filter(h, 1.5) - RIO
    if agua.any():  # o relevo de 30 m não tem fundo: rio a 3 m, barranco de pelo menos 1,5 m
        perto_agua = ndimage.binary_dilation(agua, iterations=2)
        h = np.where(agua, -3.0, np.where(perto_agua, np.maximum(h, 0.8), np.maximum(h, 1.5)))
    img = Image.new("L", (nx, nz), 0)
    dr = ImageDraw.Draw(img)
    for tp, pts, _, _ in vias:
        if tp != 6:
            dr.line([reg.grade(x, z) for x, z in pts], fill=255, width=2)
    dist_via = ndimage.distance_transform_edt(~(np.array(img) > 0)) * PASSO
    suave = ndimage.gaussian_filter(h, 2.5)
    peso = 1.0 - np.clip((dist_via - 12.0) / 45.0, 0.0, 1.0)
    h = h + (suave - h) * peso
    if modo == "anexo":  # emenda com o relevo de Januária: a diferença na borda some em 500 m
        jm = json.load(open(os.path.join(DADOS, "januaria", "meta.json")))
        jh = np.fromfile(os.path.join(DADOS, "januaria", "relevo.bin"), dtype="<f4").reshape(jm["nz"], jm["nx"])
        gi = np.clip(np.round((gx - P.X0) / PASSO).astype(int), 0, jm["nx"] - 1)
        gj = np.clip(np.round((gz - P.Z0) / PASSO).astype(int), 0, jm["nz"] - 1)
        ri = np.clip(((P.X0 + gi * PASSO) - reg.x0) / PASSO, 0, nx - 1).astype(int)
        rj = np.clip(((P.Z0 + gj * PASSO) - reg.z0) / PASSO, 0, nz - 1).astype(int)
        diferenca = jh[gj, gi] - h[rj, ri]
        d_borda = np.hypot(gx - (P.X0 + gi * PASSO), gz - (P.Z0 + gj * PASSO))
        h = h + diferenca * np.clip(1.0 - d_borda / 500.0, 0.0, 1.0) * ~em_janu
    h = h.astype(np.float32)

    def altura(x, z):
        fx, fz = (x - reg.x0) / PASSO, (z - reg.z0) / PASSO
        i, j = min(max(int(fx), 0), nx - 2), min(max(int(fz), 0), nz - 2)
        u, v = fx - i, fz - j
        return float((h[j, i] * (1 - u) + h[j, i + 1] * u) * (1 - v) + (h[j + 1, i] * (1 - u) + h[j + 1, i + 1] * u) * v)

    # ---------- trechos de via ----------
    registros, maos = [], []
    for tp, pts, nome, mao in vias:
        meia = P.LARG[tp] / 2.0
        alts = [altura(x, z) for x, z in pts]
        if len(alts) > 4 and cidade(*pts[len(pts) // 2]) > 1500:
            # o relevo de 30 m é de superfície (copa do cerrado na beira): na roça a estrada sai em ondas de até 5 m;
            # estrada de verdade sobe e desce liso (~40 m de suavização ao longo dela, pontas no lugar)
            lisas = ndimage.gaussian_filter1d(np.array(alts), 3.0 if tp in (0, 1) else 1.5, mode="nearest")
            alts = [alts[0]] + list(lisas[1:-1]) + [alts[-1]]
        if tp == 6:  # ponte: acima do rio, rampa nas pontas (como em preparar.py)
            n = len(alts) - 1
            alts = [a + max(0.0, 9.0 - a) * (1.0 - (2.0 * k / max(n, 1) - 1.0) ** 6) for k, a in enumerate(alts)]
        lados = []
        for k, (x, z) in enumerate(pts):
            a, b = pts[max(k - 1, 0)], pts[min(k + 1, len(pts) - 1)]
            L = math.hypot(b[0] - a[0], b[1] - a[1]) or 1.0
            nx_, nz_ = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
            lados.append(((x + nx_ * meia, z + nz_ * meia), (x - nx_ * meia, z - nz_ * meia)))
        dist = 0.0
        for k in range(len(pts) - 1):
            d = math.dist(pts[k], pts[k + 1])
            if d < 0.01:
                continue
            (l0, r0), (l1, r1) = lados[k], lados[k + 1]
            registros.append([*pts[k], alts[k], *pts[k + 1], alts[k + 1], meia, tp, *l0, *r0, *l1, *r1, dist, dist + d])
            maos.append(mao)
            dist += d
    reg_v = np.array(registros, dtype=np.float32).reshape(-1, 18)
    print("trechos de via:", len(reg_v))

    # ---------- flags ----------
    flags = np.zeros((nz, nx), dtype=np.uint8)
    img = Image.new("L", (nx, nz), 0)
    dr = ImageDraw.Draw(img)
    for tp, pts, _, _ in vias:
        dr.line([reg.grade(x, z) for x, z in pts], fill=255, width=max(1, int(P.LARG[tp] / PASSO) + 2))
    flags[np.array(img) > 0] |= P.FLAG_VIA
    img = Image.new("L", (nx, nz), 0)
    dr = ImageDraw.Draw(img)
    for tp, pts, _, _ in vias:
        if tp in (1, 2, 3, 7) and (cidade(*pts[len(pts) // 2]) < 2200 or tp in (2, 7)):
            dr.line([reg.grade(x, z) for x, z in pts], fill=255, width=7)
    flags[ndimage.binary_closing(np.array(img) > 0, iterations=4)] |= P.FLAG_URBANO
    img = Image.new("L", (nx, nz), 0)
    dr = ImageDraw.Draw(img)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and t.get("leisure") in ("park", "pitch", "garden", "stadium") and len(e["geometry"]) > 3:
            dr.polygon([reg.grade(*reg.xy(p["lat"], p["lon"])) for p in e["geometry"]], fill=255)
    flags[np.array(img) > 0] |= P.FLAG_PARQUE
    flags[agua] |= P.FLAG_AGUA
    flags[fora | ~dentro] |= FLAG_FORA

    reg_v, h = nivelar(reg_v, h, flags, reg.x0, reg.z0, PASSO)
    if modo == "anexo":  # as pontas na borda de Januária ficam na altura das de lá (sem degrau na emenda)
        jv = np.fromfile(os.path.join(DADOS, "januaria", "vias.bin"), dtype="<f4").reshape(-1, 18)
        alt_j = {}
        for r in jv:
            alt_j[(round(float(r[0]), 1), round(float(r[1]), 1))] = r[2]
            alt_j[(round(float(r[3]), 1), round(float(r[4]), 1))] = r[5]
        emendas = 0
        for r in reg_v:
            for c in ((0, 1, 2), (3, 4, 5)):
                y = alt_j.get((round(float(r[c[0]]), 1), round(float(r[c[1]]), 1)))
                if y is not None:
                    r[c[2]] = y
                    emendas += 1
        print("emendas com Januária:", emendas)

    # ---------- quebra-molas: nas ruas de Bonito, um a cada ~150 m longe das esquinas ----------
    quebra = []
    inicio_via = 0
    for tp, pts, nome, _ in vias:
        n = sum(1 for k in range(len(pts) - 1) if math.dist(pts[k], pts[k + 1]) >= 0.01)
        trechos = registros[inicio_via:inicio_via + n]
        inicio_via += n
        if tp not in (1, 2, 3, 7) or not trechos or cidade(*pts[len(pts) // 2]) > 1500:
            continue
        total = trechos[-1][17]
        s0 = 70.0 + (P.zlib.crc32(nome.encode()) % 50)
        while s0 < total - 30.0:
            for k, r in enumerate(trechos):
                if r[16] <= s0 <= r[17]:
                    quebra.append([inicio_via - n + k, (s0 - r[16]) / max(r[17] - r[16], 0.01)])
                    break
            s0 += 150.0
    print("quebra-molas:", len(quebra))

    # ---------- canteiro central (avenida de pista dupla) ----------
    canteiros = []
    av = [r for r in registros if r[7] in (0, 1)]
    if len(av) > 1:
        meios = np.array([((r[0] + r[3]) / 2, (r[1] + r[4]) / 2) for r in av])
        arv = spatial.cKDTree(meios)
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
    print("canteiros:", len(canteiros))

    # ---------- prédios: OSM + Microsoft Building Footprints ----------
    casas, predios, muros = [], [], []
    contornos = []  # (pts, osm?, tags)
    for e in els:
        t = e.get("tags", {})
        if e["type"] == "way" and "building" in t and len(e["geometry"]) > 3:
            contornos.append(([reg.xy(p["lat"], p["lon"]) for p in e["geometry"][:-1]], True, t))
    la0, la1, lo0, lo1 = CID["ms"]
    for linha_ms in gzip.open(os.path.join(AQUI, "ms_211020220.csv.gz"), "rt"):
        g = json.loads(linha_ms)["geometry"]["coordinates"][0]
        lo, la = g[0]
        if not (la0 < la < la1 and lo0 < lo < lo1):
            continue
        pts = [reg.xy(la, lo) for lo, la in g[:-1]]
        if all(serve(x, z) for x, z in pts):
            contornos.append((pts, False, {}))
    contornos = [c for c in contornos if all(serve(x, z) and not flags[int((z - reg.z0) / PASSO), int((x - reg.x0) / PASSO)] & FLAG_FORA for x, z in c[0])]
    print("contornos:", len(contornos))
    # raster de 1 m em volta da cidade (prédio não entra na rua, muros); na estrada, em volta de cada povoado
    amostras, tipos_amostra = [], []
    for tp, pts, _, _ in vias:
        for a, b in zip(pts, pts[1:]):
            n = max(1, int(math.dist(a, b) / 3.0))
            for k in range(n):
                amostras.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
                tipos_amostra.append(tp)
    arvore_vias = spatial.cKDTree(np.array(amostras))
    grupos = []  # caixas [x0, z0, x1, z1] onde tem prédio
    if contornos:
        centros = np.array([np.mean(c[0], axis=0) for c in contornos])
        arv_c = spatial.cKDTree(centros)
        pares = arv_c.query_pairs(250.0)
        pai = list(range(len(centros)))

        def raiz(a):
            while pai[a] != a:
                pai[a] = pai[pai[a]]
                a = pai[a]
            return a
        for a, b in pares:
            pai[raiz(a)] = raiz(b)
        membros = {}
        for k in range(len(centros)):
            membros.setdefault(raiz(k), []).append(k)
        for ks in membros.values():
            c = centros[ks]
            grupos.append((c[:, 0].min() - 80, c[:, 1].min() - 80, c[:, 0].max() + 80, c[:, 1].max() + 80, ks))
    for gx0, gz0, gx1, gz1, ks in grupos:
        UX0, UZ0 = math.floor(gx0), math.floor(gz0)
        W, H = int(gx1 - UX0) + 1, int(gz1 - UZ0) + 1
        U = lambda x, z: (x - UX0, z - UZ0)
        via_img = Image.new("1", (W, H), 0)
        vd = ImageDraw.Draw(via_img)
        for tp, pts, _, _ in vias:
            if not any(gx0 - 50 < x < gx1 + 50 and gz0 - 50 < z < gz1 + 50 for x, z in pts):
                continue
            larg = P.LARG[tp] + (4.2 if tp in (1, 2, 7) else 1.5)
            vd.line([U(x, z) for x, z in pts], fill=1, width=int(round(larg)))
            for x, z in pts:
                r = larg / 2
                vd.ellipse([U(x - r, z - r), U(x + r, z + r)], fill=1)
        via_occ = np.array(via_img, dtype=bool)
        ocupado = np.zeros((H, W), dtype=bool)

        def mascara(us):
            i0, j0 = int(min(p[0] for p in us)) - 1, int(min(p[1] for p in us)) - 1
            i1, j1 = int(max(p[0] for p in us)) + 2, int(max(p[1] for p in us)) + 2
            if i0 < 0 or j0 < 0 or i1 >= W or j1 >= H:
                return None
            pm = Image.new("1", (i1 - i0, j1 - j0), 0)
            ImageDraw.Draw(pm).polygon([(x - i0, z - j0) for x, z in us], fill=1)
            return i0, j0, i1, j1, np.array(pm, dtype=bool)
        ordem = sorted(ks, key=lambda k: not contornos[k][1])  # os do OSM primeiro
        for k in ordem:
            pts, do_osm, tags = contornos[k]
            area = abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))) / 2
            if area < 12.0:
                continue
            r = mascara([U(x, z) for x, z in pts])
            if r is None:
                continue
            i0, j0, i1, j1, pm = r
            invade = via_occ[j0:j1, i0:i1] & pm
            if invade.any():  # invade a rua: empurra pra fora (até 4 m) ou tira
                m = 12
                jj0, ii0 = max(j0 - m, 0), max(i0 - m, 0)
                recorte = via_occ[jj0:j1 + m, ii0:i1 + m]
                dist, (qj, qi) = ndimage.distance_transform_edt(recorte, return_indices=True)
                pior, desloc = 0.0, (0.0, 0.0)
                for x, z in pts:
                    a_, b_ = int(z - UZ0) - jj0, int(x - UX0) - ii0
                    if 0 <= a_ < recorte.shape[0] and 0 <= b_ < recorte.shape[1] and recorte[a_, b_] and dist[a_, b_] > pior:
                        pior = dist[a_, b_]
                        d = np.array([qi[a_, b_] - b_, qj[a_, b_] - a_], dtype=float)
                        desloc = d / max(np.hypot(*d), 1e-6)
                if pior > 4.0 or pior == 0.0 and invade.sum() > 0.15 * pm.sum():
                    continue
                pts = [(x + desloc[0] * (pior + 0.4), z + desloc[1] * (pior + 0.4)) for x, z in pts]
                r = mascara([U(x, z) for x, z in pts])
                if r is None:
                    continue
                i0, j0, i1, j1, pm = r
                if (via_occ[j0:j1, i0:i1] & pm).sum() > 0.05 * pm.sum():
                    continue
            if (ocupado[j0:j1, i0:i1] & pm).sum() > 0.4 * pm.sum():
                continue
            ocupado[j0:j1, i0:i1] |= pm
            c = np.mean(pts, axis=0)
            p_ = np.array(pts)
            try:
                hull = p_[spatial.ConvexHull(p_).vertices]
            except Exception:
                hull = p_
            melhor = None
            for a_, b_ in zip(hull, np.roll(hull, -1, axis=0)):
                u = b_ - a_
                if np.hypot(*u) < 1e-6:
                    continue
                u = u / np.hypot(*u)
                v = np.array([-u[1], u[0]])
                pu, pv = p_ @ u, p_ @ v
                ar = (pu.max() - pu.min()) * (pv.max() - pv.min())
                if melhor is None or ar < melhor[0]:
                    melhor = (ar, u * (pu.max() + pu.min()) / 2 + v * (pv.max() + pv.min()) / 2, u, v, (pu.max() - pu.min()) / 2, (pv.max() - pv.min()) / 2)
            _, c, u, v, hu, hv = melhor
            dv, iv = arvore_vias.query(c)
            tipo_rua = tipos_amostra[iv]
            para_fora = c - np.array(amostras[iv]) if dv <= 45.0 else (v if hv < hu else u)
            if abs(para_fora @ u) > abs(para_fora @ v):
                ez, meia_d, meia_w = u * np.sign(para_fora @ u), hu, hv
            else:
                ez, meia_d, meia_w = v * np.sign(para_fora @ v), hv, hu
            ang = math.atan2(ez[0], ez[1])
            d_centro = cidade(*c)
            frente_na_rua = dv - meia_d < P.LARG[tipo_rua] / 2 + 4.0
            igreja = tags.get("amenity") == "place_of_worship" or tags.get("building") in ("church", "chapel")
            if area > 650:
                tipo_c, alt = 3, rng.uniform(6.0, 8.0)  # galpão, ginásio
            elif d_centro < 600 and frente_na_rua and tipo_rua in (1, 2, 7) and rng.random() < 0.5:
                tipo_c, alt = 1, rng.choice((4.2, 4.5, 4.8))  # comércio da avenida e da praça
            elif rng.random() < 0.12:
                tipo_c, alt = 5, 3.3  # caixote de laje
            elif d_centro < 900 and rng.random() < 0.05 and area > 60:
                tipo_c, alt = 0, 6.3  # sobrado (pouco: cidade pequena e baixa)
            else:
                tipo_c, alt = 0, rng.uniform(2.8, 3.4)  # casa térrea
            if igreja or area / (4 * hu * hv) <= 0.8 or do_osm and len(pts) > 5:
                predios.append((pts, 9.0 if igreja else alt, 1 if igreja else (3 if tipo_c == 3 else 0)))
            else:
                casas.append([float(c[0]), float(c[1]), ang, 2 * meia_w, 2 * meia_d, alt, rng.randrange(CORES), tipo_c])
        # muros só na cidade (Street View: lote murado de tijolo/reboco; na roça, cerca)
        if modo == "cheio":
            com_img = Image.new("1", (W, H), 0)
            cd_ = ImageDraw.Draw(com_img)
            for c in casas:
                if c[7] in (1, 3, 6) and gx0 < c[0] < gx1 and gz0 < c[1] < gz1:
                    ex, ez2 = (math.cos(c[2]), -math.sin(c[2])), (math.sin(c[2]), math.cos(c[2]))
                    cd_.polygon([U(c[0] + ex[0] * sx * c[3] / 2 + ez2[0] * sz * c[4] / 2, c[1] + ex[1] * sx * c[3] / 2 + ez2[1] * sz * c[4] / 2)
                                 for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))], fill=1)
            comercio = ndimage.binary_dilation(np.array(com_img, dtype=bool), iterations=9)
            vias_muro = [(tp, pts) for tp, pts, _, _ in vias if tp in (1, 2, 3, 7) and cidade(*pts[len(pts) // 2]) < 2200
                         and any(gx0 < x < gx1 and gz0 < z < gz1 for x, z in pts)]
            muros += P.gerar_muros(vias_muro, ocupado, via_occ, comercio, UX0, UZ0, rng, CORES)
    print("casas:", len(casas), "prédios:", len(predios), "muros:", len(muros))
    for c in casas:
        i, j = int((c[0] - reg.x0) / PASSO), int((c[1] - reg.z0) / PASSO)
        flags[j, i] |= P.FLAG_CONSTRUIDO
    for pts, _, _ in predios:
        for x, z in pts:
            flags[int((z - reg.z0) / PASSO), int((x - reg.x0) / PASSO)] |= P.FLAG_CONSTRUIDO

    # ---------- estabelecimentos do OSM (poucos na região) ----------
    placas = []
    if casas:
        arv_casas = spatial.cKDTree(np.array([[c[0], c[1]] for c in casas]))
        grupo = {"school": "escola", "place_of_worship": "igreja", "pharmacy": "farmacia", "fuel": "posto", "bank": "banco",
                 "hospital": "saude", "clinic": "saude", "restaurant": "comida", "bar": "comida", "supermarket": "mercado"}
        for e in els:
            t = e.get("tags", {})
            if e["type"] != "node" or not ("shop" in t or t.get("amenity") in grupo):
                continue
            x, z = reg.xy(e["lat"], e["lon"])
            if not serve(x, z):
                continue
            d, k = arv_casas.query([x, z])
            if d < 35.0:
                g = grupo.get(t.get("amenity"), "mercado" if t.get("shop") == "supermarket" else "loja")
                nome = t.get("name") or {"escola": "Escola", "igreja": "Igreja", "posto": "Posto"}.get(g, "")
                if nome:
                    placas.append([nome, g, int(k), 0])
    # lugares que o OSM não tem, do Google Maps (dez/2026): o posto vira a cobertura de posto (tipo 6) do jogo
    for nome, g, la, lo in CID["reais"]:
        x, z = reg.xy(la, lo)
        if not serve(x, z) or not casas:
            continue
        ds, ks = spatial.cKDTree(np.array([[c[0], c[1]] for c in casas])).query([x, z], k=6)
        usadas = {pl[2] for pl in placas}
        k = next((int(k) for d, k in zip(ds, ks) if d < 35.0 and int(k) not in usadas and 30.0 < casas[int(k)][3] * casas[int(k)][4] < 1500.0), -1)
        if g != "posto":
            if k >= 0:
                placas.append([nome, g, k, 0])
            continue
        if k < 0:  # sem prédio no lugar: cobertura de 16 x 12 m virada pra rua mais perto
            _, iv = arvore_vias.query([x, z])
            dx, dz = x - amostras[iv][0], z - amostras[iv][1]
            casas.append([x, z, math.atan2(dx, dz), 16.0, 12.0, 5.6, 0, 6])
            k = len(casas) - 1
        casas[k][7], casas[k][5] = 6, 5.6
        cx, cz = casas[k][0], casas[k][1]
        muros = [m for m in muros if math.hypot((m[0] + m[2]) / 2 - cx, (m[1] + m[3]) / 2 - cz) > 22.0]  # posto é aberto
        placas.append([nome, g, k, 0])
    print("estabelecimentos:", len(placas))

    # ---------- lugares (praças, escolas) e marcos ----------
    lugares = []
    for e in els:
        t = e.get("tags", {})
        if e["type"] != "way" or len(e.get("geometry", [])) < 4 or e["geometry"][0] != e["geometry"][-1]:
            continue
        tipo = "praca" if t.get("leisure") == "park" else ("escola" if t.get("amenity") == "school" else
                ("hospital" if t.get("amenity") in ("hospital", "clinic") else None))
        pts = [reg.xy(p["lat"], p["lon"]) for p in e["geometry"][:-1]]
        if tipo and all(serve(x, z) for x, z in pts):
            lugares.append([tipo, t.get("name", ""), [[round(x, 1), round(z, 1)] for x, z in pts]])
    yp = altura(*portal)
    if modo == "anexo":
        marcos = {"portal_bonito": [round(float(portal[0]), 2), round(float(portal[1]), 2), round(yp, 2), round(rumo_bonito, 4)]}
    else:
        rumo_janu = rumo_bonito + math.pi
        # começa um pouco depois do portal, já indo pra cidade
        ini = rota[min(k_portal + 6, len(rota) - 1)]
        marcos = {"portal_janu": [round(float(portal[0]), 2), round(float(portal[1]), 2), round(yp, 2), round(rumo_janu, 4)],
                  "inicio": [round(float(ini[0]), 2), round(float(ini[1]), 2), round(altura(*ini), 2), round(rumo_bonito, 4)],
                  CID.get("marco", "igreja_bonito"): [round(centro_bonito[0], 2), round(centro_bonito[1], 2), round(altura(*centro_bonito), 2)]}
    return dict(reg=reg, h=h, flags=flags, vegetacao=vegetacao, reg_v=reg_v, maos=maos, vias=vias, casas=casas,
                predios=predios, muros=muros, canteiros=canteiros, quebra=quebra, placas=placas, lugares=lugares,
                marcos=marcos, dentro=dentro)


def gravar_listas(r, saida):
    os.makedirs(saida, exist_ok=True)
    r["reg_v"].astype("<f4").tofile(os.path.join(saida, "vias.bin"))
    np.array(r["maos"], dtype=np.int8).tofile(os.path.join(saida, "mao.bin"))
    np.array(r["casas"], dtype=np.float32).tofile(os.path.join(saida, "casas.bin"))
    plano = []
    for pts, alt, tipo_p in r["predios"]:
        plano += [len(pts), alt, tipo_p] + [v for p in pts for v in p]
    np.array(plano, dtype=np.float32).tofile(os.path.join(saida, "predios.bin"))
    np.array(r["muros"], dtype=np.float32).tofile(os.path.join(saida, "muros.bin"))
    np.array(r["canteiros"], dtype=np.float32).tofile(os.path.join(saida, "canteiros.bin"))
    np.array(r["quebra"], dtype=np.float32).tofile(os.path.join(saida, "quebra_molas.bin"))
    json.dump(r["placas"], open(os.path.join(saida, "estabelecimentos.json"), "w"), ensure_ascii=False)
    json.dump(r["lugares"], open(os.path.join(saida, "lugares.json"), "w"), ensure_ascii=False)
    nomes = sorted({nome for _, _, nome, _ in r["vias"] if nome})
    plano = []
    for tipo, pts, nome, _ in r["vias"]:
        plano += [tipo, nomes.index(nome) if nome else -1, len(pts)] + [v for p in pts for v in p]
    np.array(plano, dtype=np.float32).tofile(os.path.join(saida, "mapa_vias.bin"))
    return nomes


def imagens(r, saida, mpx, x0, z0, largura, altura):
    """minimapa.png (com as ruas) e mapa_fundo.png (sem), nas cores do Google Maps, como em preparar.py."""
    reg, flags = r["reg"], r["flags"]
    mw, mh = int(largura / mpx), int(altura / mpx)
    i0, j0 = int((x0 - reg.x0) / PASSO), int((z0 - reg.z0) / PASSO)
    f = flags[j0:j0 + int(altura / PASSO), i0:i0 + int(largura / PASSO)]
    base = np.zeros(f.shape + (3,), dtype=np.uint8)
    base[...] = (232, 238, 226)
    base[(f & P.FLAG_URBANO) > 0] = (243, 244, 246)
    base[(f & P.FLAG_PARQUE) > 0] = (205, 235, 211)
    base[(f & P.FLAG_AGUA) > 0] = (170, 218, 255)
    fundo = Image.fromarray(base).resize((mw, mh), Image.BILINEAR)
    fundo.save(os.path.join(saida, "mapa_fundo.png"))
    mini = Image.fromarray(base).resize((mw * 2, mh * 2), Image.BILINEAR)
    md = ImageDraw.Draw(mini)
    M = lambda x, z: ((x - x0) / mpx * 2, (z - z0) / mpx * 2)
    k = 8.0 / mpx  # ruas na mesma largura de tela que no minimapa de Januária
    estilo = {4: (None, 0, (226, 216, 196), 2), 3: (None, 0, (226, 216, 196), 2), 2: ((200, 205, 213), 5, (255, 255, 255), 3),
              7: ((200, 205, 213), 5, (255, 255, 255), 3), 1: ((222, 196, 120), 7, (255, 243, 196), 5),
              0: ((242, 178, 59), 9, (253, 226, 147), 7), 6: ((242, 178, 59), 9, (253, 226, 147), 7), 5: (None, 0, (160, 164, 168), 6)}
    for camada in (0, 1):
        for ordem in (4, 3, 2, 7, 1, 0, 6, 5):
            borda, lb, miolo, lm = estilo[ordem]
            cor, larg = (borda, lb) if camada == 0 else (miolo, lm)
            if cor is None:
                continue
            for tipo, pts, _, _ in r["vias"]:
                if tipo == ordem:
                    md.line([M(x, z) for x, z in pts], fill=cor, width=max(2, int(round(larg * max(k, 0.6)))), joint="curve")
    mini.resize((mw, mh), Image.LANCZOS).save(os.path.join(saida, "minimapa.png"))


def cidade_cheia(nome, reg):
    """Mapa inteiro de uma cidade (dados/<nome>/), como o de Bonito."""
    global CID
    CID = CIDADES[nome]
    r = montar(reg, "cheio")
    saida = os.path.join(DADOS, nome)
    nomes = gravar_listas(r, saida)
    r["h"].astype("<f4").tofile(os.path.join(saida, "relevo.bin"))
    r["flags"].tofile(os.path.join(saida, "flags.bin"))
    r["vegetacao"].tofile(os.path.join(saida, "vegetacao.bin"))
    imagens(r, saida, 8.0, reg.x0, reg.z0, (reg.nx - 1) * PASSO, (reg.nz - 1) * PASSO)
    json.dump({"origem": [reg.x0, reg.z0], "passo": PASSO, "nx": reg.nx, "nz": reg.nz,
               "nivel_agua": 0.0 if CID.get("agua") else -1000.0,
               "campos_via": 18, "campos_casa": 8, "marcos": r["marcos"], "ruas": nomes, "regiao": nome,
               "creditos": "Mapa: © colaboradores do OpenStreetMap (ODbL); prédios: Microsoft Building Footprints (ODbL)"},
              open(os.path.join(saida, "meta.json"), "w"), ensure_ascii=False, indent=1)
    print("ok:", saida)
    return r


def portal_maria_em_januaria():
    """O portal pra Maria da Cruz no mapa de Januária (saída da ponte) e a parede invisível depois dele."""
    global CID
    CID = CIDADES["maria"]
    rj = Regiao("januaria", P.LAT0, P.LON0, P.X0, P.Z0, P.LARGURA, P.ALTURA)
    rota, _ = rota_local(rj)
    px, pz = rj.xy(*CID["portal"])
    k = int(np.argmin(np.hypot(rota[:, 0] - px, rota[:, 1] - pz)))
    dx, dz = rota[k + 4] - rota[k - 4]
    rumo = math.atan2(-dx, -dz)  # pra Maria da Cruz (scripts/portal.gd)
    ux, uz = np.array([dx, dz]) / math.hypot(dx, dz)
    pasta = os.path.join(DADOS, "januaria")
    meta = json.load(open(os.path.join(pasta, "meta.json")))
    flags = np.fromfile(os.path.join(pasta, "flags.bin"), dtype=np.uint8).reshape(meta["nz"], meta["nx"])
    gx, gz = np.meshgrid(P.X0 + np.arange(meta["nx"]) * PASSO, P.Z0 + np.arange(meta["nz"]) * PASSO)
    depois = ((gx - rota[k][0]) * ux + (gz - rota[k][1]) * uz > 40.0) & (np.hypot(gx - rota[k][0], gz - rota[k][1]) < 3000.0)
    flags[depois] |= FLAG_FORA
    flags.tofile(os.path.join(pasta, "flags.bin"))
    h = np.fromfile(os.path.join(pasta, "relevo.bin"), dtype="<f4").reshape(meta["nz"], meta["nx"])
    i, j = int(round((rota[k][0] - P.X0) / PASSO)), int(round((rota[k][1] - P.Z0) / PASSO))
    meta["marcos"]["portal_maria"] = [round(float(rota[k][0]), 2), round(float(rota[k][1]), 2), round(float(h[j, i]), 2), round(rumo, 4)]
    json.dump(meta, open(os.path.join(pasta, "meta.json"), "w"), ensure_ascii=False, indent=1)
    print("portal_maria em Januária:", meta["marcos"]["portal_maria"], "células na parede:", int(depois.sum()))


def main():
    if "so=maria" in sys.argv:
        c = CIDADES["maria"]["centro"]
        cidade_cheia("maria", Regiao("maria", c[0], c[1], -4000.0, -4000.0, 8000.0, 8000.0))
        portal_maria_em_januaria()
        return
    # ---------- anexo de Januária: a estrada ----------
    rj = Regiao("estrada", P.LAT0, P.LON0, 0, 0, 1, 1)
    rota, s_rota = rota_local(rj)
    centro_b = rj.xy(*BONITO)
    fora_janu = rota[(rota[:, 0] < JX0 + 600) | (rota[:, 1] < JZ0 + 600)]
    x0 = P.X0 + 640.0 * math.floor((fora_janu[:, 0].min() - 2200 - P.X0) / 640.0)
    z0 = P.Z0 + 640.0 * math.floor((fora_janu[:, 1].min() - 2200 - P.Z0) / 640.0)
    x1 = fora_janu[:, 0].max() + 1400
    z1 = fora_janu[:, 1].max() + 1400
    largura = 640.0 * math.ceil((x1 - x0) / 640.0)
    altura = 640.0 * math.ceil((z1 - z0) / 640.0)
    rj = Regiao("estrada", P.LAT0, P.LON0, x0, z0, largura, altura)
    r = montar(rj, "anexo")
    saida = os.path.join(DADOS, "januaria", "estrada")
    nomes = gravar_listas(r, saida)
    # pedaços da grade: só os que têm célula da área da estrada
    ti0, tj0 = int(round((x0 - P.X0) / PASSO)) // T, int(round((z0 - P.Z0) / PASSO)) // T
    pedacos = []
    for tj in range(rj.nz // T):
        for ti in range(rj.nx // T):
            sl = (slice(tj * T, tj * T + T), slice(ti * T, ti * T + T))
            if r["dentro"][sl].any():
                pedacos.append((ti0 + ti, tj0 + tj, sl))
    with open(os.path.join(saida, "tiles.bin"), "wb") as f:
        f.write(struct.pack("<ii", T, len(pedacos)))
        for ti, tj, sl in pedacos:
            f.write(struct.pack("<ii", ti, tj))
            f.write(r["h"][sl].astype("<f4").tobytes())
            f.write(r["flags"][sl].astype(np.uint8).tobytes())
            f.write(r["vegetacao"][sl].astype(np.uint8).tobytes())
    print("pedaços da grade: %d (%.1f MB)" % (len(pedacos), len(pedacos) * T * T * 6 / 1e6))
    MPX = 16.0
    imagens(r, saida, MPX, x0, z0, largura, altura)
    json.dump({"origem_imagem": [x0, z0], "mpx": MPX, "tile": T, "ruas": nomes, "marcos": r["marcos"]},
              open(os.path.join(saida, "meta.json"), "w"), ensure_ascii=False, indent=1)
    print("ok:", saida)

    # ---------- Bonito de Minas ----------
    rb = Regiao("bonito", BONITO[0], BONITO[1], -4500.0, -4500.0, 9000.0, 9000.0)
    r = montar(rb, "cheio")
    saida = os.path.join(DADOS, "bonito")
    nomes = gravar_listas(r, saida)
    r["h"].astype("<f4").tofile(os.path.join(saida, "relevo.bin"))
    r["flags"].tofile(os.path.join(saida, "flags.bin"))
    r["vegetacao"].tofile(os.path.join(saida, "vegetacao.bin"))
    imagens(r, saida, 8.0, rb.x0, rb.z0, (rb.nx - 1) * PASSO, (rb.nz - 1) * PASSO)
    json.dump({"origem": [rb.x0, rb.z0], "passo": PASSO, "nx": rb.nx, "nz": rb.nz, "nivel_agua": -1000.0,
               "campos_via": 18, "campos_casa": 8, "marcos": r["marcos"], "ruas": nomes, "regiao": "bonito",
               "creditos": "Mapa: © colaboradores do OpenStreetMap (ODbL); prédios: Microsoft Building Footprints (ODbL)"},
              open(os.path.join(saida, "meta.json"), "w"), ensure_ascii=False, indent=1)
    print("ok:", saida)


if __name__ == "__main__":
    main()
