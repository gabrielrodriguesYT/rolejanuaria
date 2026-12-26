# Mão única de cada trecho de via (pro trânsito, scripts/transito.gd): casa os trechos de vias.bin com as vias do OSM
# marcadas oneway=yes/-1 ou rotatória: o meio de cada trecho cai em cima da via do OSM (preparar.py divide os trechos compridos).
# Saída: dados/januaria/mao.bin, int8 por trecho: 1 só de a pra b, -1 só de b pra a, 0 mão dupla.
# Rodar: python3 tools/osm/mao_unica.py
import os
import numpy as np
from scipy import spatial
from preparar import carregar, xy, X0, Z0, LARGURA, ALTURA, SAIDA

vias = np.fromfile(os.path.join(SAIDA, "vias.bin"), dtype="<f4").reshape(-1, 18)


amostras = []  # pontos a cada ~1 m sobre as vias de mão única, com o sentido
sentidos = []
for e in carregar():
    t = e.get("tags", {})
    if e["type"] != "way" or "highway" not in t or "geometry" not in e:
        continue
    mao = t.get("oneway", "no")
    rotatoria = t.get("junction") in ("roundabout", "circular")
    if mao not in ("yes", "-1", "1", "true") and not rotatoria:
        continue
    pts = [xy(p["lat"], p["lon"]) for p in e["geometry"]]
    pts = [(min(max(x, X0 + 30), X0 + LARGURA - 30), min(max(z, Z0 + 30), Z0 + ALTURA - 30)) for x, z in pts]
    if mao == "-1":
        pts.reverse()
    for a, b in zip(pts, pts[1:]):  # preparar.py ainda divide os trechos compridos: casa pelo meio de cada trecho
        a, b = np.array(a), np.array(b)
        n = max(int(np.linalg.norm(b - a)), 1)
        d = (b - a) / max(np.linalg.norm(b - a), 1e-6)
        for k in range(n + 1):
            amostras.append(a + (b - a) * k / n)
            sentidos.append(d)

arvore = spatial.cKDTree(np.array(amostras))
sentidos = np.array(sentidos)
meios = (vias[:, [0, 1]] + vias[:, [3, 4]]) * 0.5
dirs = vias[:, [3, 4]] - vias[:, [0, 1]]
dirs /= np.maximum(np.linalg.norm(dirs, axis=1, keepdims=True), 1e-6)
dist, idx = arvore.query(meios, distance_upper_bound=0.8)
saida = np.zeros(len(vias), dtype=np.int8)
for k in np.where(np.isfinite(dist))[0]:
    alinhado = float(dirs[k] @ sentidos[idx[k]])
    if abs(alinhado) > 0.9:
        saida[k] = 1 if alinhado > 0 else -1
saida.tofile(os.path.join(SAIDA, "mao.bin"))
print("trechos de mão única:", int((saida != 0).sum()), "de", len(vias))
