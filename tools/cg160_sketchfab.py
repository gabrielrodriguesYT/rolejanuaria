# Moto do jogo a partir do modelo "CG 160" de rafaazx1000 no Sketchfab (CC BY 4.0):
# https://sketchfab.com/3d-models/cg-160-0900747144084e538244f8c504161baa  (example/3d/cg160_sketchfab.glb)
# O modelo vem sem cor e com as peças misturadas: aqui ele é posto na escala e nos eixos do jogo (entre-eixos de
# 1,311 m, eixos em z = ±0,655 e y = 0,31), separado em peças soltas, e cada peça ganha:
#  - um grupo: RodaFrente / RodaTras (giram), Direcao (gira com o guidão), Frente (some na 1ª pessoa), EscapeOriginal;
#  - uma cor tirada da foto lateral oficial da Titan 2026 vermelha (example/titan_lado.png) no lugar da peça.
# Rodar: flatpak run org.blender.Blender -b --python tools/cg160_sketchfab.py -- [--render]
import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# fontes baixadas (Sketchfab): na versão do IF ficam só no projeto original, ../jogonorte/example
FONTES = os.path.join(RAIZ, "example") if os.path.isdir(os.path.join(RAIZ, "example")) else os.path.join(RAIZ, "..", "jogonorte", "example")
ENTRADA = os.path.join(FONTES, "3d", "cg160_sketchfab.glb")
FOTO = os.path.join(FONTES, "titan_lado.png")
SAIDA = os.path.join(RAIZ, "modelos", "cg160.glb")
RENDER = "--render" in sys.argv
CABECA = Vector((0.0, 0.813, -0.365))
GARFO = Vector((0.0, 0.891, 0.454))


def srgb(c):
    return tuple(v ** 2.2 for v in c)


bpy.ops.wm.read_factory_settings(use_empty=True)
COL = bpy.context.scene.collection
MATS = {}


def mat(nome, cor, metal=0.0, rug=0.5, verniz=0.0, brilho=0.0):
    m = bpy.data.materials.new(nome)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*srgb(cor), 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rug
    if verniz:
        b.inputs["Coat Weight"].default_value = verniz
    if brilho:
        b.inputs["Emission Color"].default_value = (*srgb(cor), 1.0)
        b.inputs["Emission Strength"].default_value = brilho
    MATS[nome] = m


# nomes iguais aos de _materiais_moto() em tools/gerar_modelos.gd
mat("vinho", (0.8, 0.04, 0.05), 0.25, 0.22, 1.0)
mat("preto_brilho", (0.02, 0.02, 0.022), 0.0, 0.16, 1.0)
mat("preto_fosco", (0.03, 0.03, 0.032), 0.0, 0.7)
mat("preto_fosco", (0.03, 0.03, 0.032), 0.0, 0.7)
mat("banco", (0.04, 0.04, 0.042), 0.0, 0.62)
mat("borracha", (0.025, 0.025, 0.025), 0.0, 0.88)
mat("motor_preto", (0.05, 0.05, 0.055), 0.4, 0.42)
mat("aluminio", (0.78, 0.79, 0.8), 0.9, 0.28)
mat("cromado", (0.96, 0.96, 0.97), 1.0, 0.05)
mat("aco", (0.6, 0.6, 0.62), 1.0, 0.25)
mat("lente", (0.85, 0.88, 0.92), 0.9, 0.06, 0.0, 1.5)
mat("lanterna", (0.85, 0.02, 0.02), 0.0, 0.15, 0.0, 3.0)
mat("titanio", (0.22, 0.25, 0.62), 1.0, 0.22)

# ---------- importar e pôr na escala/eixos do jogo ----------
bpy.ops.import_scene.gltf(filepath=ENTRADA)
obs = [o for o in bpy.data.objects if o.type == "MESH"]
S = 1.311 / (10.075 - 5.14)  # rodas do modelo em y = 5,14 e 10,075 (raio 1,16 -> 0,31 m)
T = Matrix.Translation((0, 0, 0.31)) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(S, 4) @ Matrix.Translation((54.80, -7.6075, 5.93))
for o in obs:
    mw = o.matrix_world.copy()
    o.parent = None  # os vazios do glTF são apagados no fim: as peças não podem depender deles
    o.data.transform(T @ mw)
    o.matrix_world = Matrix()
with bpy.context.temp_override(active_object=obs[0], selected_editable_objects=obs, selected_objects=obs):
    bpy.ops.object.join()
moto = obs[0]
bm = bmesh.new()
bm.from_mesh(moto.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0004)
bm.to_mesh(moto.data)
bm.free()
moto.data.materials.clear()
bpy.context.view_layer.objects.active = moto
moto.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.separate(type="LOOSE")
bpy.ops.object.mode_set(mode="OBJECT")
partes = [o for o in bpy.data.objects if o.type == "MESH"]
print("PECAS", len(partes))

# ---------- foto pra tirar as cores ----------
foto = bpy.data.images.load(FOTO)
FW, FH = foto.size
PIX = list(foto.pixels)


def cor_foto(y, z):
    """Cor (r, g, b, a) da foto lateral no ponto (y, z) do jogo, ou None fora dela."""
    xp = int(445.0 - z * 277.66)
    yp = int(389.0 - (y - 0.31) * 277.66)
    if not (0 <= xp < FW and 0 <= yp < FH):
        return None
    i = ((FH - 1 - yp) * FW + xp) * 4  # o Blender guarda de baixo pra cima
    return PIX[i:i + 4]


def classe_cor(c):
    r, g, b, a = c
    if a < 0.5:
        return None
    lum = 0.3 * r + 0.59 * g + 0.11 * b
    if r > 0.3 and r > 1.8 * g and r > 1.8 * b:
        return "vermelho"
    if lum > 0.5 and max(r, g, b) - min(r, g, b) < 0.12:
        return "prata"
    return "preto"


def godot(v):
    return Vector((v.x, v.z, -v.y))


# ---------- classificar cada peça ----------
grupos = {}
for o in partes:
    me = o.data
    pts = [godot(v.co) for v in me.vertices]
    if not pts:
        continue
    c = sum(pts, Vector()) / len(pts)
    mn = Vector(map(min, *pts)) if len(pts) > 1 else pts[0]
    mx = Vector(map(max, *pts)) if len(pts) > 1 else pts[0]
    grupo = "Corpo"
    material = None
    for nome, eixo_z in (("RodaFrente", -0.655), ("RodaTras", 0.655)):
        raios = [math.hypot(p.y - 0.31, p.z - eixo_z) for p in pts]
        if max(raios) <= 0.33 and max(abs(p.x) for p in pts) <= 0.09:
            angs = sorted(math.atan2(p.y - 0.31, p.z - eixo_z) for p in pts)
            folga = max([b - a for a, b in zip(angs, angs[1:])] + [angs[0] + 2 * math.pi - angs[-1]])
            if 2 * math.pi - folga > math.radians(120) or max(raios) - min(raios) > 0.12:
                grupo = nome
                if min(raios) > 0.215:
                    material = "borracha"
                elif min(raios) > 0.06 and max(raios) < 0.15 and abs(c.x) > 0.04:
                    material = "aco"  # disco de freio
                else:
                    material = "preto_brilho"
    if grupo == "Corpo":
        frente = -0.454 * (c.y - CABECA.y) + 0.891 * (c.z - CABECA.z)
        retrovisor = c.y > 1.12 and 0.05 < abs(c.x) < 0.2 and c.z > -0.22
        if retrovisor:  # vinham de lado, um olhando pro outro: gira 90° na ponta da haste, o vidro fica pro piloto
            lado = 1.0 if c.x > 0 else -1.0
            pivo = Vector((0.16 * lado, 0.2, 1.15))  # (0,16 lado; 1,15; -0,2) do Godot no Blender
            o.data.transform(Matrix.Translation(pivo) @ Matrix.Rotation(math.radians(90.0 * lado), 4, "Z") @ Matrix.Translation(-pivo))
            pts = [godot(v.co) for v in me.vertices]
            c = sum(pts, Vector()) / len(pts)
            grupo = "Direcao"
            if "--pecas" in sys.argv:
                ordem = sorted(pts, key=lambda q: abs(q.x))
                k = max(1, len(ordem) // 10)
                print("RETRO", len(pts), "dentro y=%.3f" % (sum(q.y for q in ordem[:k]) / k), "fora y=%.3f" % (sum(q.y for q in ordem[-k:]) / k),
                      "x %.3f..%.3f" % (abs(ordem[0].x), abs(ordem[-1].x)))
        # a tampa do tanque (no meio, logo atrás da mesa) é do corpo: girava com o guidão e o tanque "abria"
        elif frente < -0.03 or (c.y > 0.93 and c.z < -0.12 and (abs(c.x) > 0.06 or c.z < -0.2)):
            grupo = "Direcao"
            # carenagem, farol, piscas e para-lama (grupo Frente, preso na direção)
            guidao = c.y > 0.98 and abs(c.x) < 0.27
            if not guidao:
                grupo = "Frente"
        elif c.x > 0.1 and c.y < 0.6 and c.z > 0.0:
            grupo = "EscapeOriginal"
    if material is None:
        votos = {}
        for f in me.polygons:
            p = godot(f.center)
            k = cor_foto(p.y, p.z)
            k = classe_cor(k) if k else None
            if k:
                votos[k] = votos.get(k, 0.0) + f.area
        cls = max(votos, key=votos.get) if votos else "preto"
        if cls == "vermelho":
            material = "vinho"
        elif cls == "prata":
            material = "aluminio"
        else:
            if 0.75 < c.y < 0.95 and 0.05 < c.z < 0.95 and abs(c.x) < 0.17 and grupo == "Corpo":
                material = "banco"
            elif grupo == "Corpo" and c.y < 0.62 and -0.35 < c.z < 0.2 and abs(c.x) < 0.17:
                material = "motor_preto"
            elif grupo == "EscapeOriginal":
                material = "motor_preto"
            else:
                material = "preto_brilho"
        if grupo == "Frente" and c.z < -0.55 and 0.75 < c.y < 0.97 and abs(c.x) < 0.1 and cls != "vermelho":
            material = "lente"
        if grupo == "Corpo" and c.z > 1.0 and c.y > 0.78 and abs(c.x) < 0.08 and (mx - mn).length < 0.15:
            material = "lanterna"
    if (grupo in ("Frente", "Direcao") or c.y > 1.1) and "--pecas" in sys.argv:
        print("PECA", grupo, material, len(pts), tuple(round(v, 3) for v in c), tuple(round(v, 3) for v in mn), tuple(round(v, 3) for v in mx))
    me.materials.append(MATS[material])
    grupos.setdefault((grupo, material), []).append(o)

# painel: o que estiver perto de onde o piloto olha, no guidão
cand = []
for o in partes:
    pts = [godot(v.co) for v in o.data.vertices]
    if pts:
        c = sum(pts, Vector()) / len(pts)
        if abs(c.x) < 0.08 and 0.95 < c.y < 1.15 and -0.5 < c.z < -0.25:
            cand.append((len(pts), c, Vector(map(min, *pts)), Vector(map(max, *pts))))
for n, c, a, b in sorted(cand, key=lambda t: -t[0])[:6]:
    print("PAINEL?", n, tuple(round(v, 3) for v in c), tuple(round(v, 3) for v in a), tuple(round(v, 3) for v in b))

# ---------- montar a hierarquia e juntar por grupo/material ----------
vazios = {}


def vazio(nome, pos=(0, 0, 0), pai=None):
    e = bpy.data.objects.new(nome, None)
    COL.objects.link(e)
    e.location = Vector((pos[0], -pos[2], pos[1]))
    if pai is not None:
        e.parent = pai
    return e


vazios["Direcao"] = vazio("Direcao")
vazios["RodaFrente"] = vazio("RodaFrente", (0, 0.31, -0.655), vazios["Direcao"])
vazios["RodaTras"] = vazio("RodaTras", (0, 0.31, 0.655))
vazios["EscapeOriginal"] = vazio("EscapeOriginal")
vazios["EscapeDore"] = vazio("EscapeDore")
for (grupo, material), lista in grupos.items():
    if len(lista) > 1:
        with bpy.context.temp_override(active_object=lista[0], selected_editable_objects=lista, selected_objects=lista):
            bpy.ops.object.join()
    o = lista[0]
    o.name = grupo + "_" + material
    for p in o.data.polygons:
        p.use_smooth = True
    if grupo in ("RodaFrente", "RodaTras"):  # malha relativa ao eixo da roda (o jogo gira o nó)
        centro = Vector((0, 0.655 if grupo == "RodaFrente" else -0.655, 0.31))
        o.data.transform(Matrix.Translation(-centro))
        o.parent = vazios[grupo]
    elif grupo == "Frente":
        o.parent = vazios["Direcao"]
    elif grupo in vazios:
        o.parent = vazios[grupo]


# ---------- Dore: coletor cromado e ponteira curta de inox com boca de titânio ----------
def torno(nome, perfil, material, pai, base, direcao, lados=32):
    bm = bmesh.new()
    aneis = []
    for j in range(lados):
        a = 2 * math.pi * j / lados
        aneis.append([bm.verts.new((r * math.cos(a), r * math.sin(a), h)) for r, h in perfil])
    for j in range(lados):
        k = (j + 1) % lados
        for i in range(len(perfil) - 1):
            bm.faces.new((aneis[j][i], aneis[j][i + 1], aneis[k][i + 1], aneis[k][i]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    me = bpy.data.meshes.new(nome)
    bm.to_mesh(me)
    bm.free()
    d = Vector((direcao[0], -direcao[2], direcao[1])).normalized()
    me.transform(Matrix.Translation(Vector((base[0], -base[2], base[1]))) @ Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4())
    me.materials.append(MATS[material])
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(nome, me)
    COL.objects.link(ob)
    ob.parent = pai
    return ob


INCL = math.radians(10)
eixo = (0.0, math.sin(INCL), math.cos(INCL))
base = (0.17, 0.33, 0.33)
dore = vazios["EscapeDore"]
torno("dore_corpo", [(0.0, 0.0), (0.03, 0.0), (0.052, 0.035), (0.056, 0.07), (0.056, 0.34), (0.054, 0.36), (0.0, 0.362)], "cromado", dore, base, eixo)
torno("dore_boca", [(0.04, 0.338), (0.057, 0.338), (0.058, 0.368), (0.042, 0.373)], "titanio", dore, base, eixo)
torno("dore_ponteira", [(0.022, 0.33), (0.03, 0.33), (0.03, 0.38), (0.022, 0.38)], "preto_fosco", dore, base, eixo)

# ---------- exportar ----------
os.makedirs(os.path.dirname(SAIDA), exist_ok=True)
for o in list(bpy.data.objects):
    if o.type == "EMPTY" and o.name not in vazios:
        bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=SAIDA, export_format="GLB", export_apply=True, export_yup=True)
print("EXPORTADO", SAIDA, "triangulos ~", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH"))
for (g, m), l in sorted(grupos.items()):
    print("GRUPO", g, m)

if RENDER:
    cena = bpy.context.scene
    for motor in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            cena.render.engine = motor
            break
        except TypeError:
            pass
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.8, 0.82, 0.85, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    cena.world = w
    for nome, e, rot in (("sol", 3.5, (50, 10, 30)), ("contra", 1.5, (60, 0, 210))):
        s = bpy.data.objects.new(nome, bpy.data.lights.new(nome, "SUN"))
        s.data.energy = e
        s.rotation_euler = tuple(math.radians(a) for a in rot)
        COL.objects.link(s)
    vazios["EscapeDore"].hide_render = True
    for o in dore.children:
        o.hide_render = True
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    COL.objects.link(cam)
    cena.camera = cam
    cena.render.resolution_x, cena.render.resolution_y = 1280, 800
    for nome, pos, alvo, lente in (("frente_3_4", (2.4, 2.9, 1.15), (0, 0.1, 0.6), 30), ("tras_3_4", (-2.3, -2.9, 1.3), (0, 0, 0.6), 30),
                                   ("lado", (4.0, 0.0, 0.7), (0, 0.0, 0.6), 30)):
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector(alvo) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        cam.data.angle = math.radians(lente)
        cena.render.filepath = os.path.join(RAIZ, "prints", "sk_" + nome + ".png")
        bpy.ops.render.render(write_still=True)
