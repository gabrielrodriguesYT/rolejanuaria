# Carros da garagem (scripts/moto.gd, modo carro): prepara cada modelo baixado do Sketchfab pra virar o carro do jogador.
# - tamanho real, frente pra -z do Godot (+y do Blender), rodas no chão, meio do entre-eixos na origem;
# - mão brasileira: modelo de volante à direita é espelhado (o volante vai pra esquerda);
# - separa Corpo, Volante (com a origem no meio dele, pra girar no eixo da coluna) e as 4 rodas RodaFE, RodaFD,
#   RodaTE, RodaTD (origem no eixo; tudo o que fica dentro do cilindro do pneu gira junto: aro, cubo, disco);
# - grava modelos/carros/<nome>.glb e <nome>.json (rodas, raio, volante, olho do motorista, painel)
#   e prévias em prints/carrojog_<nome>_0/1.png (corpo cinza, volante vermelho, rodas azuis).
# Rodar: flatpak run org.blender.Blender -b --python $PWD/tools/carros_jogador.py -- [so=nome]
import bpy
import bmesh
import json
import math
import os
import re
import sys
import numpy as np
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENTRADA = os.path.join(RAIZ, "example", "3d", "veiculos")
SAIDA = os.path.join(RAIZ, "modelos", "carros")

# nome: [arquivo, comprimento real (m), giro extra (graus) pra frente ficar em +y, espelhar, padrão do nome dos
#        objetos do volante, padrão dos pneus, triângulos do corpo, padrão do vidro do quadro de instrumentos,
#        padrão das peças com letreiro em relevo, simétricas, que ficam sem espelhar (o "TOYOTA" da tampa)]
CARROS = {
    "hilux": ["hilux.glb", 5.325, 0.0, True, r"^movsteer_1\.0_", r"^wheel_rf", 160000, r"^speedometer_glass", r"^boot_"],
    "m4": ["m4.glb", 5.02, 180.0, False, r"SteeringWheel", r"Tire:BMW_M4GT3", 120000, "", ""],
}
SO = [a[3:] for a in sys.argv if a.startswith("so=")]


def godot(v):  # Blender (x, y, z) -> Godot (x, z, -y)
    return [round(float(v[0]), 4), round(float(v[2]), 4), round(float(-v[1]), 4)]


def juntar(obs, nome):
    if not obs:
        me = bpy.data.meshes.new(nome)
        o = bpy.data.objects.new(nome, me)
        bpy.context.scene.collection.objects.link(o)
        return o
    with bpy.context.temp_override(active_object=obs[0], selected_editable_objects=obs, selected_objects=obs):
        bpy.ops.object.join()
    obs[0].name = nome
    return obs[0]


def reduzir(ob, alvo):
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    bpy.context.view_layer.objects.active = ob
    while tris > alvo * 1.02:
        d = ob.modifiers.new("menos", "DECIMATE")
        d.ratio = max(alvo / tris, 0.35)
        bpy.ops.object.modifier_apply(modifier="menos")
        antes, tris = tris, sum(len(p.vertices) - 2 for p in ob.data.polygons)
        if tris > antes * 0.95:
            break


def preparar(nome, arquivo, comprimento, giro, espelhar, pad_volante, pad_pneu, tris_corpo, pad_painel, pad_texto):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ENTRADA, arquivo))
    obs = [o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("Icosphere") and len(o.data.polygons)]
    for o in obs:
        if o.data.users > 1:
            o.data = o.data.copy()
        mw = o.matrix_world.copy()
        o.parent = None
        o.data.transform(mw)
        o.matrix_world = Matrix()
    for o in [o for o in bpy.data.objects if o not in obs]:
        bpy.data.objects.remove(o)
    # orientação, tamanho e espelho (tudo junto, aplicado em cada malha)
    pts = np.concatenate([np.array([v.co for v in o.data.vertices]) for o in obs])
    mn, mx = pts.min(0), pts.max(0)
    tam = mx - mn
    gira = (0.0 if tam[1] >= tam[0] else math.pi / 2) + math.radians(giro)
    esc = comprimento / max(tam[0], tam[1])
    c = (mn + mx) * 0.5
    m = Matrix.Rotation(gira, 4, "Z") @ Matrix.Scale(esc, 4) @ Matrix.Translation(-Vector((c[0], c[1], mn[2])))
    espelho = Matrix.Scale(-1.0, 4, Vector((1, 0, 0))) @ m
    for o in obs:
        # as peças com letreiro em relevo (tampa da caçamba, simétrica) não espelham: o "TOYOTA" saía ao contrário
        if espelhar and not (pad_texto and re.search(pad_texto, o.name)):
            o.data.transform(espelho)
            o.data.flip_normals()
        else:
            o.data.transform(m)
    volante = [o for o in obs if re.search(pad_volante, o.name)]
    pneus = [o for o in obs if re.search(pad_pneu, o.name)]
    resto = [o for o in obs if o not in volante]
    quadro = [o for o in obs if pad_painel and re.search(pad_painel, o.name)]
    if quadro:
        q = np.concatenate([np.array([v.co for v in o.data.vertices]) for o in quadro])
        quadro = (q.min(0) + q.max(0)) * 0.5
    # rodas: o cilindro de cada pneu (centro e raio pela caixa dele)
    rodas = {}
    for o in pneus:
        p = np.array([v.co for v in o.data.vertices])
        cen = (p.min(0) + p.max(0)) * 0.5
        chave = ("RodaF" if cen[1] > 0 else "RodaT") + ("E" if cen[0] < 0 else "D")
        r = rodas.setdefault(chave, [])
        r.append(p)
    cil = {}
    for chave, lista in rodas.items():
        p = np.concatenate(lista)
        lo, hi = p.min(0), p.max(0)
        cen = (lo + hi) * 0.5
        raio = (hi[2] - lo[2]) * 0.5
        cil[chave] = [cen, raio, lo[0] - 0.02, hi[0] + 0.02]
    assert len(cil) == 4, "achei %d rodas" % len(cil)
    # o carro é posto com o meio do entre-eixos na origem e o pneu tocando o chão
    yf = (cil["RodaFE"][0][1] + cil["RodaFD"][0][1]) * 0.5
    yt = (cil["RodaTE"][0][1] + cil["RodaTD"][0][1]) * 0.5
    chao = min(c[0][2] - c[1] for c in cil.values())
    desloc = Vector((0.0, -(yf + yt) * 0.5, -chao))
    for o in obs:
        o.data.transform(Matrix.Translation(desloc))
    for c in cil.values():
        c[0] = c[0] + np.array(desloc)
    # cada face do resto vai pra roda cujo cilindro a contém, ou pro corpo
    corpo = juntar(resto, "Corpo")
    bm = bmesh.new()
    bm.from_mesh(corpo.data)
    bm.faces.ensure_lookup_table()
    classe = []
    for f in bm.faces:
        cf = np.array(f.calc_center_median())
        k = "Corpo"
        for chave, (cen, raio, x0, x1) in cil.items():
            if x0 <= cf[0] <= x1 and math.hypot(cf[1] - cen[1], cf[2] - cen[2]) < raio * 0.99:
                k = chave
                break
        classe.append(k)
    bm.free()
    partes = {}
    for parte in ["Corpo"] + list(cil):
        copia = corpo.copy()
        copia.data = corpo.data.copy()
        bpy.context.scene.collection.objects.link(copia)
        b2 = bmesh.new()
        b2.from_mesh(copia.data)
        b2.faces.ensure_lookup_table()
        bmesh.ops.delete(b2, geom=[f for f in b2.faces if classe[f.index] != parte], context="FACES")
        b2.to_mesh(copia.data)
        b2.free()
        copia.name = parte
        partes[parte] = copia
    bpy.data.objects.remove(corpo)
    vol = juntar(volante, "Volante")
    partes["Volante"] = vol
    for o in partes.values():  # junta vértices repetidos antes de reduzir (malha de jogo vem toda picada)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0004)
        bm.to_mesh(o.data)
        bm.free()
    reduzir(partes["Corpo"], tris_corpo)
    for k in cil:
        reduzir(partes[k], 7000)
    reduzir(vol, 5000)
    # volante: o eixo é a direção de menor espalhamento dos vértices (normal do aro), apontando pro motorista (-y)
    vp = np.array([v.co for v in vol.data.vertices])
    centro_vol = (vp.min(0) + vp.max(0)) * 0.5
    _, _, vt = np.linalg.svd(vp - vp.mean(0), full_matrices=False)
    eixo_vol = vt[2] if vt[2][1] < 0 else -vt[2]
    for nome_p, cen in [("Volante", centro_vol)] + [(k, c[0]) for k, c in cil.items()]:
        o = partes[nome_p]
        o.data.transform(Matrix.Translation(-Vector(cen)))
        o.location = Vector(cen)
    # olho do motorista: atrás e acima do volante, alinhado com ele
    olho = centro_vol + np.array([0.0, -0.52, 0.4])
    painel = quadro + np.array(desloc) if len(quadro) else centro_vol + np.array([0.0, 0.16, 0.1])  # sem o vidro do quadro: logo atrás do aro
    os.makedirs(SAIDA, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, nome + ".glb"), export_format="GLB", export_yup=True,
                              export_apply=True, export_image_format="JPEG", export_jpeg_quality=85)
    dados = {
        "entre_eixos": round(float(cil["RodaFE"][0][1] - cil["RodaTE"][0][1]), 4),
        "rodas": {k: godot(c[0]) for k, c in cil.items()},
        "raio": round(float(np.mean([c[1] for c in cil.values()])), 4),
        "volante": godot(centro_vol), "eixo_volante": godot(eixo_vol),
        "olho": godot(olho), "painel": godot(painel),
        "largura": round(float(cil["RodaFD"][0][0] - cil["RodaFE"][0][0]), 4),
        "tris": {k: len(o.data.polygons) for k, o in partes.items()},
    }
    json.dump(dados, open(os.path.join(SAIDA, nome + ".json"), "w"), indent=1)
    print("CARRO", nome, json.dumps(dados))

    cena = bpy.context.scene
    cena.render.engine = "BLENDER_WORKBENCH"
    cena.display.shading.color_type = "OBJECT"
    for k, o in partes.items():
        o.color = (0.9, 0.15, 0.1, 1) if k == "Volante" else ((0.1, 0.4, 0.9, 1) if k.startswith("Roda") else (0.6, 0.6, 0.6, 1))
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    cena.collection.objects.link(cam)
    cena.camera = cam
    cena.render.resolution_x, cena.render.resolution_y = 600, 420
    vistas = [((8, 2, 2.5), (0, 0, 0.8), "ORTHO"), (tuple(olho), tuple(centro_vol + np.array([0, 2.0, -0.3])), "PERSP")]
    for k, (pos, alvo, tipo) in enumerate(vistas):
        cam.data.type = tipo
        cam.data.ortho_scale = comprimento * 1.2
        cam.data.lens = 18
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector(alvo) - cam.location).to_track_quat("-Z", "Y").to_euler()
        cena.render.filepath = os.path.join(RAIZ, "prints", "carrojog_%s_%d.png" % (nome, k))
        bpy.ops.render.render(write_still=True)


for nome, args in CARROS.items():
    if SO and nome not in SO:
        continue
    if not os.path.exists(os.path.join(ENTRADA, args[0])):
        print("FALTA", nome)
        continue
    preparar(nome, *args)
