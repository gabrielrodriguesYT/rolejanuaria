# Caminhão do jogador (scripts/moto.gd, modo carro, scripts/caminhao.gd): prepara os modelos do Sketchfab (CC-BY,
# LuizZed36): "Caminhão Volvo Fh12" (o cavalo) e o semirreboque do "Caminhão Genérico Iveco Stralis com Semi Reboque".
# Os dois vêm numa malha só: separa pelos pedaços soltos (rodas = pedaços dentro do cilindro de cada roda).
# - modelos/carros/caminhao.glb + .json (como tools/carros_jogador.py: Corpo e RodaFE/FD/TE/TD com origem no eixo;
#   sem volante nem painel: o modelo não tem cabine por dentro)
# - modelos/carros/reboque.glb + .json (Corpo e Rodas; origem no pino-rei, onde engata na quinta roda)
# Frente pra -z do Godot (+y do Blender), chão em 0, roda com 1,05 m.
# Rodar: flatpak run org.blender.Blender -b --python $PWD/tools/caminhao.py
import bpy, bmesh, json, math, os
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENTRADA = os.path.join(RAIZ, "example", "3d", "veiculos")
SAIDA = os.path.join(RAIZ, "modelos", "carros")
RODA = 1.05  # diâmetro real do pneu de caminhão (m)


def carregar(arq):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ENTRADA, arq))
    obs = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in obs:  # aplica a transformação e junta tudo
        o.data.transform(o.matrix_world)
        o.parent = None
        o.matrix_world = Matrix()
    for o in [o for o in bpy.data.objects if o.type != "MESH"]:
        bpy.data.objects.remove(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1:
        bpy.ops.object.join()
    return bpy.context.view_layer.objects.active


def pedacos(ob):
    """Índices dos vértices de cada pedaço solto."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    vis, partes = set(), []
    for v in bm.verts:
        if v.index in vis:
            continue
        pilha, grupo = [v], []
        vis.add(v.index)
        while pilha:
            a = pilha.pop()
            grupo.append(a.index)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in vis:
                    vis.add(b.index)
                    pilha.append(b)
        partes.append(grupo)
    bm.free()
    return partes


def orientar(ob, comprimento, frente, altura, escala):
    """Eixo do comprimento (0 = x, 1 = y), sinal da frente e eixo da altura -> frente +y, de pé em +z."""
    m = Matrix.Identity(4)
    if comprimento == 0:  # x vira y
        m = Matrix.Rotation(math.radians(90 if frente > 0 else -90), 4, "Z")
    elif frente < 0:
        m = Matrix.Rotation(math.pi, 4, "Z")
    ob.data.transform(Matrix.Scale(escala, 4) @ m)
    zmin = min(v.co.z for v in ob.data.vertices)
    ob.data.transform(Matrix.Translation((0, 0, -zmin)))


def separar(ob, grupos):
    """grupos: {nome: [índices]} -> objetos novos com esses vértices (o resto fica em ob, que vira Corpo)."""
    novos = {}
    for nome, idx in grupos.items():
        if not idx:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = ob
        ob.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.object.mode_set(mode="OBJECT")
        s = set(idx)
        for v in ob.data.vertices:
            v.select = v.index in s
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_linked()
        bpy.ops.mesh.separate(type="SELECTED")
        bpy.ops.object.mode_set(mode="OBJECT")
        novo = [o for o in bpy.context.selected_objects if o != ob][0]
        novo.name = nome
        novos[nome] = novo
        # os índices de ob mudaram: os grupos seguintes são recalculados por posição (ver chamadores)
    ob.name = "Corpo"
    return novos


def rodas_por_cilindro(ob, eixos, raio, meio_y):
    """eixos: [(nome base, y do eixo, z do eixo)] -> {RodaXE/XD: índices} (pedaços dentro do cilindro)."""
    vs = ob.data.vertices
    grupos = {}
    for g in pedacos(ob):
        ps = [vs[i].co for i in g]
        cy = sum(p.y for p in ps) / len(ps)
        cz = sum(p.z for p in ps) / len(ps)
        cx = sum(p.x for p in ps) / len(ps)
        for nome, ey, ez in eixos:
            if all(math.hypot(p.y - ey, p.z - ez) < raio * 1.06 for p in ps) and abs(cx) > meio_y:
                grupos.setdefault(nome + ("D" if cx > 0 else "E"), []).extend(g)
    return grupos


def origem_em(ob, ponto):
    ob.data.transform(Matrix.Translation(-ponto))
    ob.location = ponto


def gravar(nome, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, nome + ".glb"), use_selection=True, export_format="GLB",
                              export_yup=True, export_apply=True)


def eixos_das_rodas(ob, raio):
    """Centros (y) dos eixos: pedaços em forma de disco de pneu (altura ~ 2 raios, centro a 1 raio do chão)."""
    vs = ob.data.vertices
    ys = []
    for g in pedacos(ob):
        ps = [vs[i].co for i in g]
        alt = max(p.z for p in ps) - min(p.z for p in ps)
        comp = max(p.y for p in ps) - min(p.y for p in ps)
        if abs(alt - 2 * raio) < 0.1 * raio and abs(comp - 2 * raio) < 0.1 * raio and min(p.z for p in ps) < 0.05:
            ys.append(round((max(p.y for p in ps) + min(p.y for p in ps)) / 2, 1))
    return sorted(set(ys))


# ---------- cavalo: Volvo ----------
ob = carregar("volvo.glb")
# no modelo: comprimento em x (a cabine no -x, dois eixos), roda com 0,44 de diâmetro
orientar(ob, 0, -1, 2, RODA / 0.44)
r = RODA / 2
ys = eixos_das_rodas(ob, r)
print("eixos do cavalo:", ys)
yf, yt = max(ys), min(ys)
meio = (yf + yt) / 2
ob.data.transform(Matrix.Translation((0, -meio, 0)))
yf, yt = yf - meio, yt - meio
grupos = rodas_por_cilindro(ob, [("RodaF", yf, r), ("RodaT", yt, r)], r, 0.3)
print({k: len(v) for k, v in grupos.items()})
pecas = {}
for nome in ["RodaFE", "RodaFD", "RodaTE", "RodaTD"]:  # separa uma por vez (índices mudam a cada separação)
    g = rodas_por_cilindro(ob, [("RodaF", yf, r), ("RodaT", yt, r)], r, 0.3).get(nome, [])
    pecas.update(separar(ob, {nome: g}))
xs = {}
for nome, o in pecas.items():
    xs[nome] = sum(v.co.x for v in o.data.vertices) / len(o.data.vertices)
    origem_em(o, Vector((xs[nome], yf if "F" in nome[4] else yt, r)))
largura = max(v.co.x for v in ob.data.vertices) - min(v.co.x for v in ob.data.vertices)
quinta = max((v.co for v in ob.data.vertices if v.co.y < yt + 0.6 and v.co.y > yt - 0.6 and abs(v.co.x) < 0.3), key=lambda c: c.z)
dados = {
    "entre_eixos": round(yf - yt, 4),
    "rodas": {n: [round(xs[n], 4), r, round(-(yf if n[4] == "F" else yt), 4)] for n in pecas},
    "raio": r, "largura": round(largura, 4),
    "olho": [-0.55, 2.6, -2.35],  # cabine montada no jogo (scripts/caminhao.gd)
    "quinta_roda": [0.0, round(quinta.z, 4), round(-yt, 4)],
    "comprimento": round(max(v.co.y for v in ob.data.vertices) - min(v.co.y for v in ob.data.vertices), 3),
}
gravar("caminhao", [ob] + list(pecas.values()))
json.dump(dados, open(os.path.join(SAIDA, "caminhao.json"), "w"), indent=1)
print("caminhao", dados)

# ---------- semirreboque: o do Iveco ----------
ob = carregar("iveco.glb")
# no modelo: comprimento em y (a cabine no -y), roda com 0,17 de diâmetro
orientar(ob, 1, -1, 2, RODA / 0.17)
vs = ob.data.vertices
ys = eixos_das_rodas(ob, r)
print("eixos do Iveco:", ys)
# fica do reboque: a prancha (o pedaço mais comprido), o que está em cima dela e, embaixo, o que fica bem atrás do
# eixo traseiro do cavalo (rodas, suspensão e pés do reboque); a cabine fica na frente da prancha
partes = pedacos(ob)
maior = max(partes, key=lambda g: max(vs[i].co.y for i in g) - min(vs[i].co.y for i in g))
z_deck = min(vs[i].co.z for i in maior)
y_ini = max(vs[i].co.y for i in maior)  # frente da prancha
for v in vs:
    v.select = False
for e in ob.data.edges:
    e.select = False
for f in ob.data.polygons:
    f.select = False
traseiro_cavalo = 2.9  # eixo traseiro do cavalo do Iveco (y -0,47 no modelo; o detector só acha os do reboque)
for g in partes:
    ps = [vs[i].co for i in g]
    cy = sum(p.y for p in ps) / len(ps)
    zmin = min(p.z for p in ps)
    reboque = g is maior or cy <= y_ini + 0.1 and (zmin > z_deck - 0.15 or cy < traseiro_cavalo - 1.5)
    if not reboque:
        for i in g:
            vs[i].select = True
print("deck z", round(z_deck, 3), "começa em y", round(y_ini, 3))
bpy.context.view_layer.objects.active = ob
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.delete(type="VERT")
bpy.ops.object.mode_set(mode="OBJECT")
vs = ob.data.vertices
ys = [y for y in ys if y < traseiro_cavalo - 1.5]  # os eixos do reboque (os do cavalo foram apagados)
print("eixos do reboque:", ys)
eixos = [("Roda%d" % k, y, r) for k, y in enumerate(ys)]
g = rodas_por_cilindro(ob, eixos, r, 0.2)
todas = [i for v in g.values() for i in v]
rodas = separar(ob, {"Rodas": todas}).get("Rodas")
pino = Vector((0, y_ini - 1.2, z_deck))  # pino-rei: ~1,2 m atrás da frente
for o in [ob] + ([rodas] if rodas else []):
    o.data.transform(Matrix.Translation(-pino))
dados_r = {"eixos": [round(-(y - pino.y), 4) for y in ys], "raio": r, "altura_pino": round(pino.z, 4),
           "comprimento": round(max(v.co.y for v in ob.data.vertices) - min(v.co.y for v in ob.data.vertices), 3),
           "deck": round(z_deck - pino.z, 4), "largura": round(max(v.co.x for v in ob.data.vertices) * 2, 3)}
gravar("reboque", [ob] + ([rodas] if rodas else []))
json.dump(dados_r, open(os.path.join(SAIDA, "reboque.json"), "w"), indent=1)
print("reboque", dados_r)

# prévia
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.color_type = "TEXTURE"
sc.render.resolution_x, sc.render.resolution_y = 900, 450
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
sc.collection.objects.link(cam)
sc.camera = cam
cam.location = (14, -4, 4)
cam.rotation_euler = (Vector((0, 0, 1.5)) - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.render.filepath = os.path.join(RAIZ, "prints", "caminhao_reboque.png")
bpy.ops.render.render(write_still=True)
