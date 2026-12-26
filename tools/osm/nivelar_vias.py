# Terreno por baixo do asfalto: o asfalto é plano de lado a lado (na altura do eixo da via) e o terreno segue o relevo,
# então na ladeira de lado a beirada da rua ficava enterrada (o chão aparecia por cima do asfalto, até ~3 m). Aqui o
# terreno embaixo e em volta das vias é rebaixado até ficar 4 cm abaixo do asfalto. Pontes ficam de fora.
# (O "chão duplo" entre trechos da mesma rua nas curvas da ladeira foi resolvido no jogo, em scripts/mapa.gd via_em.)
# Também iguala a altura das vias que se sobrepõem (avenida dividida) e sobe o terreno onde a via passava no ar.
# Lê sempre o original guardado em tools/osm/originais/ (dá pra rodar de novo) e grava dados/januaria/relevo.bin.
# Rodar: python3 tools/osm/nivelar_vias.py
import json
import os
import shutil
import numpy as np
from scipy import spatial

AQUI = os.path.dirname(os.path.abspath(__file__))
DADOS = os.path.join(os.path.dirname(os.path.dirname(AQUI)), "dados", "januaria")
ORIG = os.path.join(AQUI, "originais")

ACIMA = np.array([0.1, 0.09, 0.08, 0.05, 0.04, 0.1, 0.0, 0.08])  # o mesmo de scripts/mapa.gd
PONTE = 6
CALCADA, MEIO_FIO, URBANO = 2.2, 0.15, 2  # calçada de avenida/rua/rua de pedra na cidade (scripts/mapa.gd _vias)
COM_CALCADA = (1, 2, 7)


def nivelar(v, h, flags, ox, oz, passo):
    """Acerta as alturas das vias sobrepostas e o terreno em volta delas. v: trechos (n, 18), h: relevo (nz, nx).
    Devolve (v, h) novos. Também usado por tools/osm/preparar_regiao.py (estrada e Bonito)."""
    v = v.copy()
    h = h.copy()
    nz, nx = h.shape
    a = v[:, [0, 1]].astype(np.float64)
    b = v[:, [3, 4]].astype(np.float64)
    meia = v[:, 6].astype(np.float64)
    tipo = v[:, 7].astype(int)
    ponte = tipo == PONTE

    # vias que se sobrepõem sem se ligar (as duas mãos de uma avenida dividida, rua que encosta noutra) vinham com
    # alturas diferentes, cada uma do relevo no próprio eixo: na descida da rodoviária as pistas ficavam até 66 cm
    # desniveladas e a moto dava degrau ao passar de uma pra outra. Aqui cada ponta de trecho puxa a altura das vias
    # que a cobrem (média), até elas se encontrarem. Ponte fica de fora (passa por cima de verdade).
    chave = lambda p: (round(float(p[0]), 2), round(float(p[1]), 2))
    nos = {}
    ponta = np.zeros((len(v), 2), dtype=int)
    for k in range(len(v)):
        for e, (x, z, y) in enumerate(((v[k, 0], v[k, 1], v[k, 2]), (v[k, 3], v[k, 4], v[k, 5]))):
            ponta[k, e] = nos.setdefault(chave((x, z)), len(nos))
    H = np.zeros(len(nos))
    conta = np.zeros(len(nos))
    np.add.at(H, ponta[:, 0], v[:, 2])
    np.add.at(H, ponta[:, 1], v[:, 5])
    np.add.at(conta, ponta[:, 0], 1)
    np.add.at(conta, ponta[:, 1], 1)
    H /= conta
    pos = np.zeros((len(nos), 2))
    pos[ponta[:, 0]] = a
    pos[ponta[:, 1]] = b
    meia_no = np.zeros(len(nos))
    np.maximum.at(meia_no, ponta[:, 0], np.where(ponte, 0.0, meia))
    np.maximum.at(meia_no, ponta[:, 1], np.where(ponte, 0.0, meia))
    no_ponte = np.zeros(len(nos), dtype=bool)
    no_ponte[ponta[ponte].ravel()] = True
    meios = (a + b) * 0.5
    arvore = spatial.cKDTree(meios)
    cobre = [[] for _ in range(len(nos))]  # nó -> [(trecho, t)]
    for n in np.where(~no_ponte)[0]:
        for k in arvore.query_ball_point(pos[n], 40.0):
            if ponte[k] or n in ponta[k]:
                continue
            ab = b[k] - a[k]
            t = float(np.clip(np.dot(pos[n] - a[k], ab) / max(np.dot(ab, ab), 1e-9), 0.0, 1.0))
            if np.linalg.norm(a[k] + ab * t - pos[n]) < meia_no[n] + meia[k]:
                cobre[n].append((k, t))
    com = [n for n in range(len(nos)) if cobre[n]]
    antes_h = H.copy()
    for n in com:  # uma passagem só, com as alturas originais: repetir espalhava a mudança em cadeia (afundava cruzamento)
        alvo = [antes_h[n]]
        for k, t in cobre[n]:
            y = antes_h[ponta[k, 0]] + (antes_h[ponta[k, 1]] - antes_h[ponta[k, 0]]) * t
            if abs(y - antes_h[n]) < 1.5:  # mais que isso é passagem por cima/baixo de verdade
                alvo.append(y)
        H[n] = np.mean(alvo)
    v[:, 2] = H[ponta[:, 0]]
    v[:, 5] = H[ponta[:, 1]]
    print("vias sobrepostas: %d pontas acertadas, mudança máx %.2f m" % (len(com), np.abs(H - antes_h).max()))

    # terreno: rebaixa os vértices da grade onde o terreno passaria por cima do asfalto (com 4 cm de folga)
    def terreno(x, z):
        gx = np.clip((x - ox) / passo, 0, nx - 1.001)
        gz = np.clip((z - oz) / passo, 0, nz - 1.001)
        i = gx.astype(int)
        j = gz.astype(int)
        return i, j, gx - i, gz - j


    def altura(i, j, u, w):
        """O mesmo plano do triângulo desenhado (scripts/mapa.gd chao: diagonal (i,j)-(i+1,j+1))."""
        h00, h10, h01, h11 = h[j, i], h[j, i + 1], h[j + 1, i], h[j + 1, i + 1]
        return np.where(u >= w, h00 + u * (h10 - h00) + w * (h11 - h10), h00 + w * (h01 - h00) + u * (h11 - h01))


    amostras = []
    for k in np.where(~ponte)[0]:
        L = np.linalg.norm(b[k] - a[k])
        d = (b[k] - a[k]) / max(L, 1e-9)
        n = np.array([-d[1], d[0]])
        gi = int(np.clip(round((a[k][0] - ox) / passo), 0, nx - 1))
        gj = int(np.clip(round((a[k][1] - oz) / passo), 0, nz - 1))
        calcada = tipo[k] in COM_CALCADA and flags[gj, gi] & URBANO
        for t in np.linspace(0.0, 1.0, max(int(L / 2.0), 1) + 1):
            topo = v[k, 2] + (v[k, 5] - v[k, 2]) * t + ACIMA[tipo[k]]
            for s in (-1.0, -0.5, 0.0, 0.5, 1.0):
                p = a[k] + (b[k] - a[k]) * t + n * (meia[k] + 0.4) * s
                amostras.append((p[0], p[1], topo - 0.04))
            if calcada:  # o terreno não cobre a calçada (o meio dela e a borda de fora)
                for s in (-1.0, 1.0):
                    for f in (CALCADA * 0.5, CALCADA):
                        p = a[k] + (b[k] - a[k]) * t + n * (meia[k] + f) * s
                        amostras.append((p[0], p[1], topo + MEIO_FIO - 0.04))
    amostras = np.array(amostras)
    # o terreno também sobe até encostar embaixo da via onde ela passava no ar (aterro): a beira da rua ficava até
    # 1 m acima do chão. Ajuste por mínimos quadrados: cada vértice da grade anda a média ponderada (peso do
    # triângulo) do que falta nas amostras que ele sustenta; nunca na água, no máx. 3 m pra cima; o rebaixamento
    # abaixo garante depois que o terreno não fura a via.
    agua = (flags & 4) != 0
    h0 = h.copy()
    alvo = amostras[:, 2] - 0.03
    i, j, u, w = terreno(amostras[:, 0], amostras[:, 1])
    sup = u >= w
    cantos = [(0, 0, np.where(sup, 1 - u, 1 - w)), (1, 0, np.where(sup, u - w, 0.0)),
              (0, 1, np.where(sup, 0.0, w - u)), (1, 1, np.where(sup, w, u))]
    for rodada in range(60):
        r = alvo - altura(i, j, u, w)
        soma = np.zeros_like(h)
        peso = np.zeros_like(h)
        for di, dj, pw in cantos:
            np.add.at(soma, (j + dj, i + di), pw * r)
            np.add.at(peso, (j + dj, i + di), pw * pw)
        h = h + np.where(peso > 1e-6, soma / np.maximum(peso, 1e-6), 0.0) * 0.5
        h = np.where(agua, h0, np.minimum(h, h0 + 3.0))
    antes = None
    for rodada in range(8):
        i, j, u, w = terreno(amostras[:, 0], amostras[:, 1])
        ht = altura(i, j, u, w)
        excesso = ht - amostras[:, 2]
        if antes is None:
            antes = excesso.copy()
        m = excesso > 0.0
        for di, dj in ((0, 0), (1, 0), (0, 1), (1, 1)):
            np.minimum.at(h, (j[m] + dj, i[m] + di), h[j[m] + dj, i[m] + di] - excesso[m])
    i, j, u, w = terreno(amostras[:, 0], amostras[:, 1])
    ht = altura(i, j, u, w)
    depois = ht - amostras[:, 2]
    print("terreno por cima do asfalto: >5 cm %.2f%% -> %.2f%% das amostras; máx %.2f -> %.2f m"
          % (100 * (antes > 0.05).mean(), 100 * (depois > 0.05).mean(), antes.max(), depois.max()))

    i, j, u, w = terreno(amostras[:, 0], amostras[:, 1])
    vao = amostras[:, 2] - altura(i, j, u, w)
    print("via no ar: >30 cm %.2f%% das amostras, máx %.2f m" % (100 * (vao > 0.3).mean(), vao.max()))
    return v, h


if __name__ == "__main__":
    os.makedirs(ORIG, exist_ok=True)
    for nome in ("vias.bin", "relevo.bin"):  # o vias.bin original fica guardado também (versões antigas mexiam nele)
        if not os.path.exists(os.path.join(ORIG, nome)):
            shutil.copy(os.path.join(DADOS, nome), os.path.join(ORIG, nome))
    v = np.fromfile(os.path.join(ORIG, "vias.bin"), dtype="<f4").reshape(-1, 18).copy()
    meta = json.load(open(os.path.join(DADOS, "meta.json")))
    nx, nz, passo = meta["nx"], meta["nz"], meta["passo"]
    ox, oz = meta["origem"]
    h = np.fromfile(os.path.join(ORIG, "relevo.bin"), dtype="<f4").reshape(nz, nx).copy()
    flags = np.fromfile(os.path.join(DADOS, "flags.bin"), dtype=np.uint8).reshape(nz, nx)

    v, h = nivelar(v, h, flags, ox, oz, passo)
    v.astype("<f4").tofile(os.path.join(DADOS, "vias.bin"))
    h.astype("<f4").tofile(os.path.join(DADOS, "relevo.bin"))
