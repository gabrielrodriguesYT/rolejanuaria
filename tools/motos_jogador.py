# Motos da garagem (scripts/moto.gd): prepara cada modelo baixado do Sketchfab pra virar a moto do jogador.
# - tamanho real, frente pra -z do Godot (+y do Blender), rodas no chão, meio do entre-eixos na origem;
# - acha os eixos das rodas (círculo do pneu visto de lado) e separa em 4 peças: Corpo, Direcao (garfo, guidão e o
#   que vira junto, perto do eixo da direção), RodaFrente e RodaTras (com a origem no eixo, pra girar);
# - grava modelos/motos/<nome>.glb e <nome>.json (eixos, raio das rodas, eixo da direção, manoplas, perfil do banco)
#   e prévias em prints/motojog_<nome>.png (peças coloridas: corpo cinza, direção vermelha, rodas azuis).
# Rodar: flatpak run org.blender.Blender -b --python tools/motos_jogador.py -- [so=nome]
import bpy
import bmesh
import json
import math
import os
import sys
import numpy as np
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# fontes baixadas (Sketchfab): na versão do IF ficam só no projeto original, ../jogonorte/example
FONTES = os.path.join(RAIZ, "example") if os.path.isdir(os.path.join(RAIZ, "example")) else os.path.join(RAIZ, "..", "jogonorte", "example")
ENTRADA = os.path.join(FONTES, "3d", "veiculos")
SAIDA = os.path.join(RAIZ, "modelos", "motos")
TRIS = 60000

# nome: [arquivo, comprimento (m), giro extra (graus) pra frente ficar em +y, cáster (graus), raio do pneu da frente e
# de trás (m, da medida do pneu de fábrica: aro/2 + perfil x largura; ex.: 120/70-17 = 0,216 + 0,084)]
MOTOS = {
    "bros": ["bros.glb", 2.07, 0.0, 27.0, 0.322, 0.315],  # 90/90-19 e 110/90-17
    "africa": ["africa.glb", 2.33, 0.0, 27.5, 0.348, 0.334],  # 90/90-21 e 150/70-18
    "gsx": ["gsx.glb", 2.1, 0.0, 25.0, 0.3, 0.315],  # 120/70-17 e 180/55-17
    "z900": ["z900.glb", 2.05, 0.0, 24.5, 0.3, 0.311],  # 120/70-17 e 190/50-17
    "mt09": ["mt09.glb", 2.09, 0.0, 25.0, 0.3, 0.315],  # 120/70-17 e 180/55-17
    "xj6": ["xj6.glb", 2.12, 0.0, 25.0, 0.3, 0.312],  # 120/70-17 e 160/60-17
    "ducati": ["ducati.glb", 2.11, 0.0, 24.5, 0.3, 0.336],  # 120/70-17 e 200/60-17
    "s1000rr": ["s1000rr.glb", 2.07, 0.0, 23.1, 0.3, 0.32],  # 120/70-17 e 190/55-17
    "gs": ["gs.glb", 2.25, 0.0, 26.5, 0.329, 0.321],  # GS Adventure 2014: 120/70-19 e 170/60-17
    "twister": ["twister.glb", 2.03, 0.0, 25.0, 0.293, 0.314],  # 110/70-17 e 140/70-17
    "cbr1000": ["cbr1000.glb", 2.1, 0.0, 24.0, 0.3, 0.326],  # 120/70-17 e 200/55-17
    "h2r": ["h2r.glb", 2.07, 180.0, 24.9, 0.3, 0.325],  # 120/600R17 e 190/650R17
    "zx10r": ["zx10r.glb", 2.11, 0.0, 25.5, 0.3, 0.32],  # 120/70-17 e 190/55-17
    "r15": ["r15.glb", 1.99, 180.0, 25.0, 0.296, 0.314],  # R15 V4: 100/80-17 e 140/70-17
    "cbr600": ["cbr600.glb", 2.03, 0.0, 24.0, 0.3, 0.315],  # CBR600RR 2021: 120/70-17 e 180/55-17
    "concept": ["concept.glb", 2.3, 0.0, 27.0, 0.348, 0.334],  # Honda Concept Adventure: aro 21 e 18 de trail
    "motogp": ["motogp.glb", 2.05, 180.0, 23.5, 0.3, 0.325],  # Desmosedici: slick 17 da MotoGP
    "zx6r": ["zx6r.glb", 2.03, 180.0, 23.5, 0.3, 0.315],  # ZX-6R 636: 120/70-17 e 180/55-17
}
SO = [a[3:] for a in sys.argv if a.startswith("so=")]
for a in sys.argv:
    if "=" in a and not a.startswith("so=") and a.split("=")[0] in MOTOS:
        MOTOS[a.split("=")[0]][2] = float(a.split("=")[1])


def godot(v):  # Blender (x, y, z) -> Godot (x, z, -y)
    return [round(float(v[0]), 4), round(float(v[2]), 4), round(float(-v[1]), 4)]


def roda(pts, regiao, frente):
    """Onde o pneu toca o chão (o eixo fica em cima): os pontos mais baixos na ponta da moto (no meio dela o pé de
    apoio também encosta no chão)."""
    p = pts[regiao]
    chao = p[p[:, 2] < p[:, 2].min() + 0.015][:, 1]
    chao = chao[chao > chao.max() - 0.3] if frente else chao[chao < chao.min() + 0.3]
    return float(np.median(chao))


def preparar(nome, arquivo, comprimento, giro, caster, rf, rt):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ENTRADA, arquivo))
    obs = [o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("Icosphere") and len(o.data.polygons) > 0 and not o.name.startswith("Man_")  # sem faces: linhas de aresta do SketchUp (Lander)
           and not any(m and "stand" in m.name.lower() for m in o.data.materials)]  # cavalete de paddock (CBR1000) fica de fora
    for o in obs:
        if o.data.users > 1:
            o.data = o.data.copy()
        mw = o.matrix_world.copy()
        o.parent = None
        o.data.transform(mw)
        if o.name.endswith("_Decal_0"):  # adesivo colado na peça (ZX-6R, tela do painel): sai 2 mm pra fora, senão some dentro dela
            for v in o.data.vertices:
                v.co += v.normal * 0.002 * max(mw.to_scale())
        o.matrix_world = Matrix()
    for o in [o for o in bpy.data.objects if o not in obs]:
        bpy.data.objects.remove(o)
    with bpy.context.temp_override(active_object=obs[0], selected_editable_objects=obs, selected_objects=obs):
        bpy.ops.object.join()
    ob = obs[0]
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bm.to_mesh(me)
    bm.free()
    # orientação e tamanho (o comprido no chão vira +y; frente em +y)
    pts = np.array([v.co for v in me.vertices])
    mn, mx = pts.min(0), pts.max(0)
    tam = mx - mn
    gira = (0.0 if tam[1] >= tam[0] else math.pi / 2) + math.radians(giro)
    esc = comprimento / max(tam[0], tam[1])
    c = (mn + mx) * 0.5
    me.transform(Matrix.Rotation(gira, 4, "Z") @ Matrix.Scale(esc, 4) @ Matrix.Translation(-Vector((c[0], c[1], mn[2]))))
    # nivela: as duas rodas encostando no chão (sem o cavalete a traseira da CBR1000 ficava no ar)
    pts = np.array([v.co for v in me.vertices])
    pf, pt = pts[pts[:, 1] > pts[:, 1].max() - 0.6], pts[pts[:, 1] < pts[:, 1].min() + 0.6]
    zf, zt = pf[:, 2].min(), pt[:, 2].min()
    yf0, yt0 = pf[pf[:, 2].argmin(), 1], pt[pt[:, 2].argmin(), 1]
    if abs(zf - zt) > 0.005:
        me.transform(Matrix.Rotation(math.atan2(zt - zf, yf0 - yt0), 4, "X"))
        me.transform(Matrix.Translation(Vector((0.0, 0.0, -np.array([v.co for v in me.vertices])[:, 2].min()))))
    # menos triângulos, aos poucos
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    bpy.context.view_layer.objects.active = ob
    while tris > TRIS * 1.02:
        d = ob.modifiers.new("menos", "DECIMATE")
        d.ratio = max(TRIS / tris, 0.35)
        bpy.ops.object.modifier_apply(modifier="menos")
        antes, tris = tris, sum(len(p.vertices) - 2 for p in me.polygons)
        if tris > antes * 0.95:  # a malha não reduz mais (peças soltas demais): para em vez de rodar pra sempre
            break
    pts = np.array([v.co for v in me.vertices])
    meio = pts[:, 0].mean()
    centro = np.abs(pts[:, 0] - meio) < 0.12
    baixo = pts[:, 2] < 0.95
    yf = roda(pts, centro & baixo & (pts[:, 1] > pts[:, 1].max() - 0.8), True)
    yt = roda(pts, centro & baixo & (pts[:, 1] < pts[:, 1].min() + 0.8), False)
    # meio do entre-eixos na origem
    me.transform(Matrix.Translation(Vector((-meio, -(yf + yt) * 0.5, 0.0))))
    desloc = (yf + yt) * 0.5
    yf -= desloc
    yt -= desloc
    eixo_f = np.array([0.0, yf, rf])
    eixo_t = np.array([0.0, yt, rt])
    dir_eixo = np.array([0.0, -math.sin(math.radians(caster)), math.cos(math.radians(caster))])

    # peças soltas (componentes ligados) e a classe de cada uma
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    comp = [-1] * len(bm.faces)
    pecas = []
    for f0 in bm.faces:
        if comp[f0.index] >= 0:
            continue
        pilha = [f0]
        comp[f0.index] = len(pecas)
        faces = []
        while pilha:
            f = pilha.pop()
            faces.append(f.index)
            for e in f.edges:
                for g in e.link_faces:
                    if comp[g.index] < 0:
                        comp[g.index] = len(pecas)
                        pilha.append(g)
        pecas.append(faces)
    co = np.array([v.co for v in bm.verts])
    classe_peca = []
    for faces in pecas:
        vs = sorted({v.index for fi in faces for v in bm.faces[fi].verts})
        p = co[vs]
        cen = p.mean(0)
        ext = (p.max(0) - p.min(0)).max()
        lado = np.abs(p[:, 0]) < 0.17
        dentro_f = lado & (np.hypot(p[:, 1] - yf, p[:, 2] - rf) < rf * 1.15)
        dentro_t = lado & (np.hypot(p[:, 1] - yt, p[:, 2] - rt) < rt * 1.15)
        rel = cen - eixo_f
        perto_eixo = abs(rel[1] * dir_eixo[2] - rel[2] * dir_eixo[1])  # distância (de lado) até a linha do eixo da direção
        rel_p = p - eixo_f
        quase_tudo_perto = (np.abs(rel_p[:, 1] * dir_eixo[2] - rel_p[:, 2] * dir_eixo[1]) < 0.2).mean() > 0.85
        embaixo = p[:, 2].min() < min(rf, rt) * 0.6  # roda de verdade desce até perto do chão; para-lama e pinça não
        cravo_f = ext < 0.08 and rf * 0.75 < np.hypot(cen[1] - yf, cen[2] - rf) < rf * 1.1  # cravo do pneu solto (Lander)
        cravo_t = ext < 0.08 and rt * 0.75 < np.hypot(cen[1] - yt, cen[2] - rt) < rt * 1.1
        if dentro_f.mean() > 0.92:
            classe_peca.append("RodaFrente" if embaixo or cravo_f else "Direcao")  # para-lama da frente (Twister) vira com o guidão, sem rodar
        elif dentro_t.mean() > 0.92:
            classe_peca.append("RodaTras" if embaixo or cravo_t else "Corpo")
        elif perto_eixo < 0.13 and quase_tudo_perto and cen[2] > rf + 0.05 and ext < 0.95 and abs(cen[0]) < 0.5 \
                and not (len(faces) < 20 and ext > 0.15):  # adesivo (poucas faces, grande) na carenagem (ZX-6R) fica no corpo
            classe_peca.append("Direcao")
        else:
            classe_peca.append("Corpo")
    classe_face = [classe_peca[comp[i]] for i in range(len(bm.faces))]
    if max(len(f) for f in pecas) > len(bm.faces) * 0.6:  # moto numa malha só (a CBR): decide face por face
        for f in bm.faces:
            c = np.array(f.calc_center_median())
            rel = c - eixo_f
            if abs(c[0]) < 0.17 and np.hypot(c[1] - yf, c[2] - rf) < rf * 1.02:
                classe_face[f.index] = "RodaFrente"
            elif abs(c[0]) < 0.17 and np.hypot(c[1] - yt, c[2] - rt) < rt * 1.02:
                classe_face[f.index] = "RodaTras"
            elif abs(rel[1] * dir_eixo[2] - rel[2] * dir_eixo[1]) < 0.09 and c[2] > rf * 1.1 and abs(c[0]) < 0.45:
                classe_face[f.index] = "Direcao"
            else:
                classe_face[f.index] = "Corpo"
    bm.free()

    partes = {}
    for nome_parte in ("Corpo", "Direcao", "RodaFrente", "RodaTras"):
        copia = ob.copy()
        copia.data = me.copy()
        bpy.context.scene.collection.objects.link(copia)
        b2 = bmesh.new()
        b2.from_mesh(copia.data)
        b2.faces.ensure_lookup_table()
        fora = [f for f in b2.faces if classe_face[f.index] != nome_parte]
        bmesh.ops.delete(b2, geom=fora, context="FACES")
        b2.to_mesh(copia.data)
        b2.free()
        copia.name = nome_parte
        partes[nome_parte] = copia
    bpy.data.objects.remove(ob)
    for nome_roda, e in (("RodaFrente", eixo_f), ("RodaTras", eixo_t)):  # origem no eixo, pra girar
        o = partes[nome_roda]
        o.data.transform(Matrix.Translation(-Vector(e)))
        o.location = Vector(e)

    # manoplas: pontas da direção mais pra fora, na faixa mais baixa (os retrovisores ficam mais altos)
    dv = np.array([v.co for v in partes["Direcao"].data.vertices]) if len(partes["Direcao"].data.vertices) else np.zeros((1, 3))
    largos = dv[np.abs(dv[:, 0]) > 0.2]
    maos = []
    if len(largos):
        for s in (-1.0, 1.0):
            l = largos[largos[:, 0] * s > 0]
            if not len(l):
                continue
            baixa = l[l[:, 2] < np.percentile(l[:, 2], 40)]
            ponta = baixa[np.abs(baixa[:, 0]).argmax()]
            maos.append([abs(ponta[0]) - 0.05, ponta[1], ponta[2]])
    if maos:  # as duas manoplas no mesmo lugar, espelhadas (de um lado o manete e o reservatório atrapalham)
        m = np.mean(np.array(maos), axis=0)
        maos = [godot([-m[0], m[1], m[2]]), godot([m[0], m[1], m[2]])]
    # perfil de cima do corpo no meio (banco e tanque), a cada 5 cm
    cv = np.array([v.co for v in partes["Corpo"].data.vertices])
    meio_x = cv[np.abs(cv[:, 0]) < 0.08]
    perfil = []
    for y in np.arange(yt, yf, 0.05):
        faixa = meio_x[np.abs(meio_x[:, 1] - y) < 0.025]
        if len(faixa):
            perfil.append([round(float(-y), 3), round(float(faixa[:, 2].max()), 3)])  # z do Godot e altura
    os.makedirs(SAIDA, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, nome + ".glb"), export_format="GLB", export_yup=True,
                              export_apply=True, export_image_format="JPEG", export_jpeg_quality=85)
    dados = {
        "entre_eixos": round(float(yf - yt), 4),
        "roda_frente": godot(eixo_f), "raio_frente": round(rf, 4),
        "roda_tras": godot(eixo_t), "raio_tras": round(rt, 4),
        "eixo_direcao": godot(dir_eixo), "ponto_direcao": godot(eixo_f),
        "maos": maos, "perfil": perfil,
        "tris": {k: len(o.data.polygons) for k, o in partes.items()},
    }
    json.dump(dados, open(os.path.join(SAIDA, nome + ".json"), "w"), indent=1)
    print("MOTO", nome, "entre-eixos %.3f raios %.3f %.3f" % (yf - yt, rf, rt), "maos", maos, "tris", dados["tris"])

    # prévia: peças coloridas, de lado e de 3/4
    cena = bpy.context.scene
    cena.render.engine = "BLENDER_WORKBENCH"
    cena.display.shading.color_type = "OBJECT"
    for k, cor in (("Corpo", (0.6, 0.6, 0.6, 1)), ("Direcao", (0.9, 0.15, 0.1, 1)), ("RodaFrente", (0.1, 0.3, 0.9, 1)), ("RodaTras", (0.1, 0.6, 0.9, 1))):
        partes[k].color = cor
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    cena.collection.objects.link(cam)
    cena.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = comprimento * 1.25
    cena.render.resolution_x, cena.render.resolution_y = 600, 420
    for k, (pos, alvo) in enumerate((((6, 0, 0.6), (0, 0, 0.6)), ((3, -3, 2.0), (0, 0, 0.6)))):
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector(alvo) - cam.location).to_track_quat("-Z", "Y").to_euler()
        cena.render.filepath = os.path.join(RAIZ, "prints", "motojog_%s_%d.png" % (nome, k))
        bpy.ops.render.render(write_still=True)


for nome, (arquivo, comprimento, giro, caster, rf, rt) in MOTOS.items():
    if SO and nome not in SO:
        continue
    if not os.path.exists(os.path.join(ENTRADA, arquivo)):
        print("FALTA", nome)
        continue
    preparar(nome, arquivo, comprimento, giro, caster, rf, rt)
