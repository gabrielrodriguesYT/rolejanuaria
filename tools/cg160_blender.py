# Moto 160 do jogo, modelada do zero em cima da foto lateral oficial da CG 160 Titan 2026 vermelha
# (example/titan_lado.png, 860x550, Moto Remaza/Honda) e das fotos de 3/4, painel e farol do mesmo site.
# Roda no Blender em segundo plano:
#   flatpak run org.blender.Blender -b --python tools/cg160_blender.py -- [--render]
# Gera modelos/cg160.glb (e, com --render, prints/blender_*.png; "lado_foto" sai na escala da foto pra sobrepor).
# Coordenadas no padrão do Godot (x direita, y cima, frente = -z), convertidas pro Blender em G().
# Medidas presas ao jogo (scripts/moto.gd, tools/gerar_modelos.gd): eixos em z = ±0,655 e y = 0,31, garfo com 27° de
# cáster saindo de (0, 0,813, -0,365), mãos em (±0,322, 1,04, -0,218), painel em (0, 1,035, -0,355) a -45°.
# Grupos que o jogo usa: Direcao (gira com o guidão, com a RodaFrente), RodaTras, EscapeOriginal, EscapeDore e
# Frente (carenagem, farol e para-lama: somem na 1ª pessoa). Sem logotipos nem nomes da marca.

import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SAIDA = os.path.join(RAIZ, "modelos", "cg160.glb")
RENDER = "--render" in sys.argv

EF = (0.0, 0.31, -0.655)  # eixo da frente
ET = (0.0, 0.31, 0.655)  # eixo de trás
CABECA = (0.0, 0.813, -0.365)  # cabeça da direção (CABECA_DIRECAO em scripts/moto.gd)
GARFO = (0.0, 0.891, 0.454)  # direção do garfo (27° de cáster)
PAINEL = (0.0, 1.035, -0.355)

# foto lateral: eixo de trás em (263, 389), da frente em (627, 389) -> 364 px pra 1,311 m
FOTO_X0, FOTO_Y0, FOTO_PX_M = 445.0, 389.0, 277.66


def PX(xp, yp):
    """Ponto da foto lateral (pixels) -> (z, y) do Godot."""
    return (-(xp - FOTO_X0) / FOTO_PX_M, 0.31 + (FOTO_Y0 - yp) / FOTO_PX_M)


def G(p):
    """Ponto no padrão do Godot -> Blender (z pra cima, frente = +y)."""
    return Vector((p[0], -p[2], p[1]))


def soma(a, b, k=1.0):
    return (a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k)


def lerp3(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def no_garfo(t, x=0.0):
    """Ponto no eixo do garfo, t metros acima do eixo da roda da frente."""
    return (x, EF[1] + GARFO[1] * t, EF[2] + GARFO[2] * t)


def entre(v, a, b, va, vb):
    """Vai de va (em a) até vb (em b), parado fora do intervalo, com início e fim suaves."""
    t = min(max((v - a) / (b - a), 0.0), 1.0)
    t = t * t * (3 - 2 * t)
    return va + (vb - va) * t


def srgb(c):
    return tuple(v ** 2.2 for v in c)


# ---------- cena e materiais ----------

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
        b.inputs["Coat Roughness"].default_value = 0.03
    if brilho:
        b.inputs["Emission Color"].default_value = (*srgb(cor), 1.0)
        b.inputs["Emission Strength"].default_value = brilho
    MATS[nome] = m


# os nomes batem com _materiais_moto() de tools/gerar_modelos.gd (lá viram materiais com textura de foto)
mat("vinho", (0.8, 0.04, 0.05), 0.25, 0.22, 1.0)  # vermelho Maceió da Titan 2026: sólido, brilhante
mat("preto_brilho", (0.02, 0.02, 0.022), 0.0, 0.16, 1.0)  # plásticos pintados (abas, rabeta, visor)
mat("preto_fosco", (0.03, 0.03, 0.032), 0.0, 0.7)  # plástico cru texturizado
mat("plastico", (0.045, 0.045, 0.05), 0.0, 0.45)
mat("banco", (0.04, 0.04, 0.042), 0.0, 0.62)
mat("borracha", (0.025, 0.025, 0.025), 0.0, 0.88)
mat("motor_preto", (0.05, 0.05, 0.055), 0.4, 0.42)
mat("aluminio", (0.78, 0.79, 0.8), 0.9, 0.28)  # aletas, suportes das pedaleiras, tampas
mat("prata", (0.62, 0.63, 0.65), 0.8, 0.35, 0.6)  # guidão prata
mat("cromado", (0.96, 0.96, 0.97), 1.0, 0.05)
mat("aco", (0.6, 0.6, 0.62), 1.0, 0.25)
mat("garfo", (0.18, 0.18, 0.2), 1.0, 0.18)  # bengalas escurecidas
mat("corrente", (0.18, 0.16, 0.14), 0.8, 0.45)
mat("escape_preto", (0.035, 0.035, 0.038), 0.55, 0.42)
mat("titanio", (0.22, 0.25, 0.62), 1.0, 0.22)
mat("lente", (0.75, 0.78, 0.82), 0.9, 0.08)  # fundo espelhado do farol (aparece pela lente)
mat("led", (0.88, 0.94, 1.0), 0.0, 0.1, 0.0, 6.0)
mat("lanterna", (0.85, 0.02, 0.02), 0.0, 0.15, 0.0, 3.0)
mat("pisca", (1.0, 0.55, 0.08), 0.0, 0.15, 0.0, 0.6)
mat("tela", (0.01, 0.02, 0.04), 0.0, 0.08)
mat("espelho", (0.85, 0.88, 0.9), 1.0, 0.03)
mat("adesivo", (0.85, 0.06, 0.08), 0.0, 0.35, 1.0)  # filetes vermelhos
mat("placa", (0.95, 0.95, 0.95), 0.0, 0.4)
mat("faixa_placa", (0.05, 0.2, 0.6), 0.0, 0.4)


def objeto(nome, bm, material, pai=None, angulo=35, bevel=0.0, suave=True):
    me = bpy.data.meshes.new(nome)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(nome, me)
    COL.objects.link(ob)
    me.materials.append(MATS[material])
    if suave:
        for p in me.polygons:
            p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(angulo))
    if bevel:
        bv = ob.modifiers.new("chanfro", "BEVEL")
        bv.width = bevel
        bv.segments = 2
        bv.limit_method = "ANGLE"
        bv.angle_limit = math.radians(35)
    if pai is not None:
        ob.parent = pai
    return ob


def vazio(nome, pos=(0, 0, 0), pai=None):
    e = bpy.data.objects.new(nome, None)
    COL.objects.link(e)
    e.location = G(pos)
    if pai is not None:
        e.parent = pai
    return e


# ---------- formas ----------

def _plano(pts, detalhe):
    """Malha plana preenchendo o contorno (z, y): [coords], [faces], [borda em ordem]."""
    bm = bmesh.new()
    vs = [bm.verts.new((z, y, 0.0)) for z, y in pts]
    es = [bm.edges.new((vs[i], vs[(i + 1) % len(vs)])) for i in range(len(vs))]
    bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=False, edges=es)
    for _ in range(detalhe):
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True)
    bmesh.ops.beautify_fill(bm, faces=bm.faces[:], edges=[e for e in bm.edges if not e.is_boundary])
    bm.verts.index_update()
    coords = [(v.co.x, v.co.y) for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    # borda em ordem, andando pelas arestas de fora
    vizinhos = {}
    for e in bm.edges:
        if e.is_boundary:
            a, b = e.verts[0].index, e.verts[1].index
            vizinhos.setdefault(a, []).append(b)
            vizinhos.setdefault(b, []).append(a)
    inicio = next(iter(vizinhos))
    borda = [inicio]
    antes = None
    atual = inicio
    while True:
        prox = [v for v in vizinhos[atual] if v != antes]
        if not prox or prox[0] == inicio:
            break
        antes, atual = atual, prox[0]
        borda.append(atual)
    bm.free()
    return coords, faces, borda


def _dist_borda(p, pts):
    melhor = 1e9
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        ab = (b[0] - a[0], b[1] - a[1])
        l2 = ab[0] * ab[0] + ab[1] * ab[1] or 1e-9
        t = max(0.0, min(1.0, ((p[0] - a[0]) * ab[0] + (p[1] - a[1]) * ab[1]) / l2))
        q = (a[0] + ab[0] * t - p[0], a[1] + ab[1] * t - p[1])
        melhor = min(melhor, q[0] * q[0] + q[1] * q[1])
    return math.sqrt(melhor)


def peca(nome, contorno, fora, dentro, material, pai=None, espelhar=False, detalhe=2, angulo=38, px=True):
    """Peça de carenagem: contorno lateral (pixels da foto ou (z, y) em metros) preenchido por uma malha fina; a face de
    fora fica em x = fora(z, y, d) e a de dentro em x = dentro(z, y, d) (d = distância até a borda, pra arredondar a
    quina), ligadas por uma faixa na borda. `espelhar` faz o par dos dois lados (laterais, abas)."""
    pts = [PX(*p) for p in contorno] if px else list(contorno)
    if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1])) < 0:
        pts = pts[::-1]
    coords, faces, borda = _plano(pts, detalhe)
    dist = [_dist_borda(c, pts) for c in coords]
    obs = []
    for s in ((1, -1) if espelhar else (1,)):
        bm = bmesh.new()
        A = [bm.verts.new(G((s * fora(z, y, d), y, z))) for (z, y), d in zip(coords, dist)]
        B = [bm.verts.new(G((s * dentro(z, y, d), y, z))) for (z, y), d in zip(coords, dist)]
        for f in faces:
            bm.faces.new([A[i] for i in f])
            bm.faces.new([B[i] for i in reversed(f)])
        n = len(borda)
        for i in range(n):
            a, b = borda[i], borda[(i + 1) % n]
            bm.faces.new((A[a], A[b], B[b], B[a]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        obs.append(objeto(nome, bm, material, pai, angulo=angulo))
    return obs


def solido(nome, contorno, largura, material, pai=None, raio=0.015, detalhe=2, angulo=38, x0=0.0, px=True, redondo=0.0):
    """Volume simétrico (tanque, banco, para-lama): meia largura largura(z, y), quina arredondada de `raio`.
    Com `redondo` (m), a seção fica oval como um tubo achatado (escapamento)."""
    def x(z, y, d):
        if redondo:
            return largura(z, y) * math.sqrt(max(0.0, 1.0 - (1.0 - min(d / redondo, 1.0)) ** 2)) + 0.001
        return largura(z, y) - raio * (1.0 - min(d / raio, 1.0)) ** 2
    return peca(nome, contorno, lambda z, y, d: x0 + x(z, y, d), lambda z, y, d: x0 - x(z, y, d), material, pai,
                detalhe=detalhe, angulo=angulo, px=px)


def casca(nome, contorno, x_de, espessura, material, pai=None, raio=0.008, detalhe=2, angulo=38, px=True, espelhar=True):
    """Painel lateral (abas, laterais, rabeta): face de fora em x_de(z, y), espessura pra dentro; dos dois lados."""
    def fora(z, y, d):
        return x_de(z, y) - espessura * 0.7 * (1.0 - min(d / raio, 1.0)) ** 2
    return peca(nome, contorno, fora, lambda z, y, d: x_de(z, y) - espessura, material, pai, espelhar=espelhar,
                detalhe=detalhe, angulo=angulo, px=px)


def torno(nome, perfil, material, pai=None, eixo="x", centro=(0, 0, 0), lados=48, angulo=35):
    """Revolução de perfil (raio, altura) em volta de um eixo do Godot."""
    bm = bmesh.new()
    aneis = []
    for j in range(lados):
        a = 2 * math.pi * j / lados
        anel = []
        for r, h in perfil:
            if eixo == "x":
                p = (h, r * math.cos(a), r * math.sin(a))
            elif eixo == "y":
                p = (r * math.cos(a), h, r * math.sin(a))
            else:
                p = (r * math.cos(a), r * math.sin(a), h)
            anel.append(bm.verts.new(G(soma(centro, p))))
        aneis.append(anel)
    for j in range(lados):
        k = (j + 1) % lados
        for i in range(len(perfil) - 1):
            vs = (aneis[j][i], aneis[j][i + 1], aneis[k][i + 1], aneis[k][i])
            if len(set(vs)) == 4:
                bm.faces.new(vs)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return objeto(nome, bm, material, pai, angulo=angulo)


def torno_em(nome, perfil, material, pai, base, direcao_, lados=24, angulo=35):
    """Torno com o eixo apontando pra `direcao_` (Godot) e o zero do perfil em `base`."""
    ob = torno(nome, perfil, material, pai, eixo="y", lados=lados, angulo=angulo)
    giro = Vector((0, 0, 1)).rotation_difference(G(direcao_).normalized()).to_matrix().to_4x4()
    ob.data.transform(Matrix.Translation(G(base)) @ giro)
    return ob


def disco(r0, r1, h0, h1):
    return [(r0, h0), (r1, h0), (r1, h1), (r0, h1), (r0, h0)]


def tubo(nome, pontos, raio, material, pai=None, suave=True, resolucao=4):
    """Tubo seguindo pontos (quadro, escapamento, guidão, cabos), convertido em malha."""
    cu = bpy.data.curves.new(nome, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = raio
    cu.bevel_resolution = resolucao
    cu.use_fill_caps = True
    if suave:
        sp = cu.splines.new("BEZIER")
        sp.bezier_points.add(len(pontos) - 1)
        for bp, p in zip(sp.bezier_points, pontos):
            bp.co = G(p)
            bp.handle_left_type = bp.handle_right_type = "AUTO"
        cu.resolution_u = 10
    else:
        sp = cu.splines.new("POLY")
        sp.points.add(len(pontos) - 1)
        for pt, p in zip(sp.points, pontos):
            pt.co = (*G(p), 1.0)
    tmp = bpy.data.objects.new(nome + "_curva", cu)
    COL.objects.link(tmp)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    bm = bmesh.new()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    return objeto(nome, bm, material, pai, angulo=60)


def mola(nome, a, b, raio, fio, voltas, material, pai=None):
    eixo = Vector(b) - Vector(a)
    base = eixo.normalized().to_track_quat("Y", "Z").to_matrix()
    pts = []
    passos = int(voltas * 9)
    for i in range(passos + 1):
        t = i / passos
        ang = 2 * math.pi * voltas * t
        p = Vector(a) + eixo * t + base @ Vector((math.cos(ang) * raio, 0, math.sin(ang) * raio))
        pts.append(tuple(p))
    return tubo(nome, pts, fio, material, pai, suave=False, resolucao=2)


def caixa(nome, centro, tamanho, material, pai=None, rot_x=0.0, rot_z=0.0, rot_y=0.0, chanfro=0.004):
    """Caixa com quinas chanfradas (centro e tamanho total no Godot; giros em graus)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.transform(bm, matrix=Matrix.Diagonal((tamanho[0], tamanho[2], tamanho[1], 1.0)), verts=bm.verts)
    rot = Matrix.Rotation(math.radians(rot_x), 4, "X") @ Matrix.Rotation(math.radians(-rot_z), 4, "Y") @ \
        Matrix.Rotation(math.radians(rot_y), 4, "Z")
    bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=G(centro), verts=bm.verts)
    return objeto(nome, bm, material, pai, angulo=30, bevel=chanfro)


def barra(nome, a, b, grossura, x0, x1, material, pai=None, chanfro=0.004):
    """Barra chata de a até b (pixels da foto), `grossura` em pixels, com espessura em x."""
    pa, pb = Vector(PX(*a)), Vector(PX(*b))
    n = (pb - pa).normalized()
    n = Vector((-n.y, n.x)) * grossura / FOTO_PX_M * 0.5
    return prisma(nome, [tuple(pa - n), tuple(pb - n), tuple(pb + n), tuple(pa + n)], x0, x1, material, pai, chanfro, px=False)


def prisma(nome, contorno, x0, x1, material, pai=None, chanfro=0.003, px=True):
    """Chapa recortada: contorno lateral com espessura em x (x0 a x1), quinas chanfradas."""
    pts = [PX(*p) for p in contorno] if px else list(contorno)
    bm = bmesh.new()
    lados = [[bm.verts.new(G((x, y, z))) for z, y in pts] for x in (x0, x1)]
    bm.faces.new(lados[0])
    bm.faces.new(list(reversed(lados[1])))
    for i in range(len(pts)):
        j = (i + 1) % len(pts)
        bm.faces.new((lados[0][i], lados[0][j], lados[1][j], lados[1][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    return objeto(nome, bm, material, pai, angulo=30, bevel=chanfro)


def frontal(nome, contorno_xy, z0, z1, material, pai=None, chanfro=0.003, inclina=0.0):
    """Peça vista de frente (painel, farol, retrovisor): contorno (x, y) local extrudado em z de z0 a z1."""
    bm = bmesh.new()
    lados = [[bm.verts.new((x, y, z)) for x, y in contorno_xy] for z in (z0, z1)]
    bm.faces.new(lados[0])
    bm.faces.new(list(reversed(lados[1])))
    for i in range(len(contorno_xy)):
        j = (i + 1) % len(contorno_xy)
        bm.faces.new((lados[0][i], lados[0][j], lados[1][j], lados[1][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    return bm


def posicionar(bm, centro, rot_x=0.0, rot_y=0.0):
    """Leva uma bmesh feita em coordenadas locais do Godot (x, y, z) pro lugar, girando em x e depois em y."""
    m = Matrix.Rotation(math.radians(rot_y), 3, "Y") @ Matrix.Rotation(math.radians(rot_x), 3, "X")
    for v in bm.verts:
        p = m @ Vector(v.co)
        v.co = G(soma(centro, tuple(p)))
    return bm


# ---------- rodas: liga leve preta de 10 raios retos, pneu com cravos, disco furado ----------

def roda(nome, pai, centro, traseira):
    r = vazio(nome, centro, pai)
    lg = 0.05 if traseira else 0.044  # meia largura do pneu (100/80 atrás, 80/100 na frente)
    pneu = [(0.228, -lg * 0.6), (0.24, -lg * 0.9), (0.255, -lg * 1.02), (0.274, -lg * 1.04), (0.291, -lg * 0.93),
            (0.302, -lg * 0.72), (0.309, -lg * 0.38), (0.311, 0.0), (0.309, lg * 0.38), (0.302, lg * 0.72),
            (0.291, lg * 0.93), (0.274, lg * 1.04), (0.255, lg * 1.02), (0.24, lg * 0.9), (0.228, lg * 0.6)]
    torno(nome + "_pneu", pneu, "borracha", r, lados=72, angulo=70)
    for i in range(72):  # cravos em V, alternados, como o pneu de rua da CG
        a = 2 * math.pi * i / 72
        for lado in (-1, 1):
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=1.0)
            bmesh.ops.transform(bm, matrix=Matrix.Diagonal((lg * 0.62, 0.004, 0.0012, 1)), verts=bm.verts)
            desloc = lado * lg * 0.42 + (0.004 if i % 2 else -0.004)
            bmesh.ops.transform(bm, matrix=Matrix.Rotation(-a, 4, "X") @ Matrix.Rotation(math.radians(28 * lado), 4, "Z"), verts=bm.verts)
            bmesh.ops.translate(bm, vec=G((desloc, 0.3108 * math.cos(a), 0.3108 * math.sin(a))), verts=bm.verts)
            objeto(nome + "_cravo", bm, "preto_fosco", r, suave=False)
    aro = [(0.205, -0.031), (0.212, -0.037), (0.229, -0.038), (0.235, -0.033), (0.234, -0.027), (0.223, -0.024),
           (0.223, 0.024), (0.234, 0.027), (0.235, 0.033), (0.229, 0.038), (0.212, 0.037), (0.205, 0.031)]
    torno(nome + "_aro", aro, "preto_brilho", r, lados=72, angulo=50)
    torno(nome + "_cubo", [(0.0, -0.07), (0.03, -0.07), (0.048, -0.055), (0.056, -0.025), (0.056, 0.025),
                            (0.048, 0.055), (0.03, 0.07), (0.0, 0.07)], "preto_brilho", r, lados=32, angulo=40)
    torno(nome + "_eixo", disco(0.0, 0.013, -0.105, 0.105), "aco", r, lados=16)
    for k in range(10):  # 10 raios retos que afinam do cubo pro aro
        a = math.radians(k * 36 + 9)
        bm = bmesh.new()
        anel = []
        for rr, w, e in ((0.05, 0.012, 0.016), (0.207, 0.0065, 0.01)):
            cen = Vector((0, rr * math.cos(a), rr * math.sin(a)))
            perp = Vector((0, -math.sin(a), math.cos(a))) * w
            anel.append([cen + Vector((-e, 0, 0)) - perp, cen + Vector((-e, 0, 0)) + perp,
                         cen + Vector((e, 0, 0)) + perp, cen + Vector((e, 0, 0)) - perp])
        vs = [[bm.verts.new(G(tuple(p))) for p in q] for q in anel]
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((vs[0][i], vs[0][j], vs[1][j], vs[1][i]))
        bm.faces.new(vs[0])
        bm.faces.new(list(reversed(vs[1])))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        objeto(nome + "_raio", bm, "preto_brilho", r, angulo=30, bevel=0.002)
    # disco de freio do lado direito (276 mm na frente, 220 mm atrás) com duas fileiras de furos
    r0, r1 = (0.07, 0.11) if traseira else (0.085, 0.138)
    torno(nome + "_disco", disco(r0, r1, 0.056, 0.0605), "aco", r, lados=72)
    torno(nome + "_flange", disco(0.04, r0 + 0.004, 0.052, 0.058), "preto_brilho", r, lados=32)
    for fileira, (rr, n) in enumerate(((r0 + (r1 - r0) * 0.38, 12), (r0 + (r1 - r0) * 0.72, 12))):
        for i in range(n):
            a = 2 * math.pi * (i + fileira * 0.5) / n
            torno(nome + "_furo", disco(0.0, 0.0045, 0.0, 0.0012), "preto_fosco", r,
                  centro=(0.0612, rr * math.cos(a), rr * math.sin(a)), lados=8)
    for i in range(5):  # parafusos do disco
        a = 2 * math.pi * i / 5
        torno(nome + "_parafuso", disco(0.0, 0.006, 0.0, 0.006), "aco", r, centro=(0.06, 0.065 * math.cos(a), 0.065 * math.sin(a)), lados=6)
    if traseira:  # coroa do lado esquerdo
        coroa = []
        for i in range(84):
            a = 2 * math.pi * i / 84
            rr = 0.112 if i % 2 == 0 else 0.103
            coroa.append((rr * math.sin(a), rr * math.cos(a)))
        prisma(nome + "_coroa", coroa, -0.074, -0.068, "aco", r, chanfro=0.0, px=False)
        torno(nome + "_flange_coroa", disco(0.04, 0.09, -0.07, -0.064), "aluminio", r, lados=32)
    return r


# ---------- montagem ----------

direcao = vazio("Direcao")
roda("RodaFrente", direcao, EF, False)
roda("RodaTras", None, ET, True)
frente = []  # nomes das peças que somem na 1ª pessoa

# --- garfo: bengalas escuras, tubos de baixo pretos, mesas, pinça e para-lama ---
for s in (-1, 1):
    x = 0.085 * s
    tubo("bengala", [no_garfo(0.2, x), no_garfo(0.79, x)], 0.0185, "garfo", direcao, suave=False, resolucao=5)
    torno_em("tubo_baixo", [(0.0, -0.035), (0.021, -0.035), (0.026, 0.0), (0.0265, 0.3), (0.023, 0.33), (0.0, 0.33)], "preto_brilho",
             direcao, no_garfo(0.0, x), GARFO, lados=20)
    torno_em("tampa_bengala", disco(0.0, 0.017, 0.0, 0.012), "aco", direcao, no_garfo(0.79, x), GARFO, lados=12)
    torno_em("retentor", disco(0.018, 0.027, 0.0, 0.018), "borracha", direcao, no_garfo(0.33, x), GARFO, lados=20)
caixa("mesa_inferior", no_garfo(0.56), (0.24, 0.04, 0.085), "preto_brilho", direcao, rot_x=27, chanfro=0.008)
caixa("mesa_superior", no_garfo(0.775), (0.235, 0.028, 0.09), "preto_brilho", direcao, rot_x=27, chanfro=0.008)
torno("porca_direcao", disco(0.0, 0.019, 0.0, 0.016), "aco", direcao, eixo="y", centro=no_garfo(0.79), lados=6)
caixa("pinca", soma(EF, (0.088, 0.075, 0.095)), (0.045, 0.1, 0.07), "preto_brilho", direcao, rot_x=-35, chanfro=0.01)
caixa("suporte_pinca", soma(EF, (0.088, 0.03, 0.05)), (0.03, 0.06, 0.08), "preto_brilho", direcao, rot_x=-35, chanfro=0.006)
tubo("mangueira", [soma(EF, (0.09, 0.13, 0.12)), soma(EF, (0.11, 0.33, 0.1)), (0.13, 0.8, -0.42), (0.18, 1.0, -0.3),
                   (0.21, 1.05, -0.255)], 0.005, "borracha", direcao, resolucao=2)
# para-lama dianteiro vermelho em lâmina, com a ponta preta embaixo (contorno da foto)
PARALAMA = [(627, 297), (641, 299), (663, 306), (677, 313), (686, 320), (680, 322), (662, 320), (639, 320), (634, 324),
            (619, 347), (614, 340), (614, 335), (607, 325), (607, 319), (610, 316), (604, 314), (596, 302), (598, 300)]
solido("paralama", PARALAMA, lambda z, y: entre(z, -0.95, -0.62, 0.055, 0.072), "vinho", direcao, raio=0.012)
casca("paralama_lateral", [(604, 316), (614, 336), (619, 347), (626, 338), (634, 324), (612, 318)],
      lambda z, y: 0.075, 0.006, "preto_fosco", direcao)
frente += ["paralama", "paralama_lateral"]

# --- guidão tubular prata, torres pretas, punhos, comandos, manetes e retrovisores ---
tubo("guidao", [(-0.36, 1.045, -0.21), (-0.27, 1.046, -0.215), (-0.19, 1.04, -0.235), (-0.13, 1.005, -0.27), (-0.06, 0.995, -0.285),
                (0.06, 0.995, -0.285), (0.13, 1.005, -0.27), (0.19, 1.04, -0.235), (0.27, 1.046, -0.215), (0.36, 1.045, -0.21)],
     0.011, "prata", direcao, resolucao=5)
for s in (-1, 1):
    caixa("torre_guidao", (0.055 * s, 0.985, -0.29), (0.032, 0.05, 0.034), "preto_brilho", direcao, rot_x=27, chanfro=0.008)
    caixa("capa_torre", (0.055 * s, 1.0, -0.287), (0.036, 0.022, 0.04), "preto_brilho", direcao, rot_x=12, chanfro=0.01)
    torno("punho", [(0.0, 0.0), (0.0175, 0.0), (0.0175, 0.003), (0.016, 0.01), (0.0165, 0.11), (0.019, 0.118), (0.0, 0.12)],
          "borracha", direcao, eixo="x", centro=(0.25 * s if s > 0 else -0.37, 1.045, -0.213), lados=16)
    caixa("comando", (0.232 * s, 1.052, -0.222), (0.05, 0.05, 0.06), "preto_fosco", direcao, chanfro=0.012)
    tubo("manete", [(0.22 * s, 1.055, -0.255), (0.29 * s, 1.06, -0.29), (0.36 * s, 1.055, -0.275)], 0.0065, "preto_fosco", direcao)
    caixa("ponta_guidao", (0.375 * s, 1.045, -0.21), (0.016, 0.034, 0.034), "preto_brilho", direcao, chanfro=0.006)
    # retrovisor: haste preta subindo e cabeça hexagonal
    tubo("haste_retrovisor", [(0.205 * s, 1.07, -0.24), (0.22 * s, 1.13, -0.245), (0.25 * s, 1.21, -0.25), (0.275 * s, 1.245, -0.25)],
         0.0055, "preto_brilho", direcao)
    cabeca = [(-0.07, -0.02), (-0.05, -0.04), (0.055, -0.035), (0.075, -0.005), (0.06, 0.035), (-0.045, 0.04), (-0.07, 0.02)]
    bm = frontal("retrovisor", cabeca, -0.016, 0.016, "preto_brilho")
    objeto("retrovisor", posicionar(bm, (0.3 * s, 1.26, -0.245), rot_y=12 * s), "preto_brilho", direcao, angulo=30, bevel=0.006)
    bm = frontal("espelho", [(x * 0.9, y * 0.85) for x, y in cabeca], 0.0, 0.002, "espelho")
    objeto("espelho", posicionar(bm, (0.3 * s, 1.26, -0.228), rot_y=12 * s), "espelho", direcao, suave=False)
caixa("botao_partida", (0.232, 1.04, -0.19), (0.016, 0.014, 0.012), "adesivo", direcao, chanfro=0.003)
caixa("botao_alerta", (-0.232, 1.06, -0.19), (0.016, 0.014, 0.012), "adesivo", direcao, chanfro=0.003)
caixa("cilindro_mestre", (0.18, 1.06, -0.25), (0.05, 0.034, 0.036), "preto_brilho", direcao, chanfro=0.008)
caixa("reservatorio", (0.175, 1.088, -0.25), (0.045, 0.022, 0.034), "plastico", direcao, chanfro=0.006)
torno("ignicao", disco(0.0, 0.024, 0.0, 0.02), "preto_brilho", direcao, eixo="y", centro=(0.0, 0.985, -0.33), lados=20)
tubo("chave", [(0.0, 1.0, -0.33), (0.0, 1.03, -0.33)], 0.004, "aco", direcao, suave=False)
tubo("cabo_embreagem", [(-0.21, 1.055, -0.25), (-0.16, 0.98, -0.37), (-0.15, 0.78, -0.37), (-0.13, 0.56, -0.22), (-0.1, 0.47, -0.12)],
     0.004, "borracha", direcao, resolucao=2)
tubo("cabo_acelerador", [(0.22, 1.04, -0.215), (0.14, 0.96, -0.34), (0.08, 0.8, -0.32), (0.04, 0.72, 0.06)], 0.004, "borracha", direcao, resolucao=2)

# --- painel digital (foto oficial): moldura preta larga com cantos cortados, luzes-espia em cima, tela de LCD,
# botões SEL/SET à esquerda. A tela fica em z local 0,0205 (o jogo escreve velocidade, marcha e giro em cima) ---
MOLDURA = [(-0.125, 0.06), (0.125, 0.06), (0.135, 0.025), (0.118, -0.04), (0.03, -0.066), (-0.03, -0.066), (-0.118, -0.04),
           (-0.135, 0.025)]
bm = frontal("painel", MOLDURA, -0.03, 0.019, "preto_brilho")
objeto("painel", posicionar(bm, PAINEL, rot_x=-45), "preto_brilho", direcao, angulo=30, bevel=0.006)
TELA = [(-0.09, -0.04), (0.09, -0.04), (0.098, 0.003), (0.09, 0.034), (-0.09, 0.034), (-0.098, 0.003)]
bm = frontal("tela", TELA, 0.0185, 0.0205, "tela")
objeto("tela", posicionar(bm, PAINEL, rot_x=-45), "tela", direcao, suave=False)
for x, material in ((-0.07, "pisca"), (-0.03, "pisca"), (0.03, "led"), (0.07, "pisca")):  # espias em cima da tela
    bm = frontal("espia", [(x - 0.006, 0.043), (x + 0.006, 0.043), (x + 0.006, 0.051), (x - 0.006, 0.051)], 0.019, 0.0205, material)
    objeto("espia", posicionar(bm, PAINEL, rot_x=-45), material, direcao, suave=False)
for k in range(2):  # botões SEL/SET à esquerda da tela
    y = 0.012 - k * 0.024
    bm = frontal("botao_painel", [(-0.118, y - 0.008), (-0.102, y - 0.008), (-0.102, y + 0.008), (-0.118, y + 0.008)], 0.018, 0.023, "plastico")
    objeto("botao_painel", posicionar(bm, PAINEL, rot_x=-45), "plastico", direcao, angulo=30)

# --- carenagem do farol (fotos): laterais vermelhas pontudas, visor preto com vinco em V, farol de LED em pentágono
# (V de luz de posição em cima e projetor embaixo) e piscas de lente clara nas hastes ---
CARENAGEM = [(545, 198), (570, 206), (576, 213), (585, 212), (590, 215), (607, 242), (608, 246), (613, 259), (610, 263),
             (588, 252), (580, 236), (552, 216)]
casca("carenagem", CARENAGEM, lambda z, y: entre(z, -0.6, -0.36, 0.085, 0.118) + entre(y, 0.78, 0.98, -0.01, 0.0), 0.006,
      "vinho", direcao)
VISOR = [(545, 198), (553, 183), (562, 176), (575, 178), (592, 190), (603, 203), (610, 218), (612, 240), (607, 242), (590, 215),
         (585, 212), (576, 213), (570, 206)]
solido("visor", VISOR, lambda z, y: entre(z, -0.6, -0.4, 0.07, 0.105) * entre(y, 0.88, 1.08, 1.0, 0.45), "preto_brilho", direcao,
       raio=0.012, detalhe=3)
BAIXO_CARENAGEM = [(572, 248), (580, 236), (588, 252), (608, 263), (602, 270), (586, 265)]
solido("carenagem_baixo", BAIXO_CARENAGEM, lambda z, y: entre(z, -0.58, -0.45, 0.06, 0.1), "preto_fosco", direcao, raio=0.008)
# farol: pentágono visto de frente (largo em cima, fechando embaixo), metido entre as laterais
FAROL = [(-0.088, 0.06), (0.088, 0.06), (0.094, 0.02), (0.06, -0.045), (0.022, -0.068), (-0.022, -0.068), (-0.06, -0.045), (-0.094, 0.02)]
z_farol = PX(611, 0)[0]
y_farol = PX(0, 236)[1]
bm = frontal("farol", FAROL, -0.05, 0.0, "preto_brilho")
objeto("farol", posicionar(bm, (0.0, y_farol, z_farol + 0.05), rot_x=-12), "preto_brilho", direcao, angulo=30, bevel=0.004)
bm = frontal("lente", [(x * 0.92, y * 0.9) for x, y in FAROL], -0.006, 0.0, "lente")
objeto("lente", posicionar(bm, (0.0, y_farol, z_farol - 0.001), rot_x=-12), "lente", direcao, suave=False)
for s in (-1, 1):  # V de LED (luz de posição) em cima e o projetor embaixo
    tubo("drl", [(0.08 * s, y_farol + 0.045, z_farol - 0.004), (0.02 * s, y_farol + 0.006, z_farol - 0.012)], 0.004, "led", direcao, suave=False)
torno("projetor", disco(0.0, 0.026, 0.0, 0.01), "led", direcao, eixo="z", centro=(0.0, y_farol - 0.03, z_farol - 0.016), lados=24)
torno("anel_projetor", disco(0.026, 0.034, 0.0, 0.012), "aco", direcao, eixo="z", centro=(0.0, y_farol - 0.03, z_farol - 0.014), lados=24)
for s in (-1, 1):
    tubo("haste_pisca", [(0.1 * s, 0.98, -0.5), (0.17 * s, 0.985, -0.5)], 0.008, "preto_fosco", direcao, suave=False)
    tubo("pisca", [(0.165 * s, 0.985, -0.5), (0.24 * s, 0.99, -0.505)], 0.014, "pisca", direcao, suave=False, resolucao=2)
    tubo("suporte_farol", [no_garfo(0.62, 0.085 * s), (0.07 * s, 0.9, -0.5)], 0.007, "preto_brilho", direcao, suave=False)
frente += ["carenagem", "visor", "carenagem_baixo", "farol", "lente", "drl", "projetor", "anel_projetor"]
tubo("buzina", [(0.0, 0.66, -0.47), (0.0, 0.66, -0.43)], 0.035, "preto_fosco", direcao, suave=False, resolucao=3)

# --- quadro (berço de aço preto) ---
tubo("tubo_direcao", [soma(CABECA, GARFO, -0.1), soma(CABECA, GARFO, 0.12)], 0.032, "preto_brilho", None, suave=False, resolucao=5)
tubo("quadro_espinha", [(0, 0.88, -0.33), (0, 0.84, -0.1), (0, 0.76, 0.1), (0, 0.6, 0.17)], 0.028, "preto_brilho")
tubo("quadro_descida", [(0, 0.78, -0.39), (0, 0.6, -0.4), (0, 0.4, -0.31), (0, 0.24, -0.15)], 0.027, "preto_brilho")
for s in (-1, 1):
    tubo("quadro_baixo", [(0, 0.24, -0.15), (0.06 * s, 0.22, 0.0), (0.08 * s, 0.32, 0.15), (0.08 * s, 0.6, 0.17)], 0.018, "preto_brilho")
    tubo("subquadro", [(0.06 * s, 0.6, 0.17), (0.075 * s, 0.75, 0.45), (0.07 * s, 0.82, 0.86)], 0.014, "preto_brilho")
    tubo("subquadro_baixo", [(0.08 * s, 0.42, 0.18), (0.085 * s, 0.68, 0.5)], 0.012, "preto_brilho")

# --- tanque: o volume vermelho da foto, largo e facetado (vinco na altura do joelho), com as bordas pretas ---
TANQUE = [(458, 200), (472, 202), (499, 212), (507, 221), (500, 225), (513, 239), (514, 245), (491, 253), (479, 261), (414, 282),
          (409, 286), (411, 294), (402, 298), (383, 295), (360, 289), (354, 286), (354, 283), (374, 266), (389, 249), (392, 239),
          (400, 228), (418, 213), (434, 206)]


def largura_tanque(z, y):
    w = entre(z, 0.23, 0.0, 0.12, 0.185) * entre(z, -0.17, -0.3, 1.0, 0.8)  # estreito atrás (joelhos), largo na frente
    w *= entre(y, 0.68, 0.84, 0.82, 1.0)  # embaixo do vinco, a lateral entra
    w *= entre(y, 0.93, 1.0, 1.0, 0.8)  # e em cima fecha arredondado
    return w


solido("tanque", TANQUE, largura_tanque, "vinho", raio=0.035, detalhe=3)
# acabamento preto por cima do tanque (a borda de cima da foto) e a frente preta encostada na coluna de direção
solido("borda_tanque", [(434, 202), (458, 196), (474, 198), (500, 208), (510, 220), (506, 224), (499, 214), (472, 204),
                        (458, 202), (436, 208), (416, 216)], lambda z, y: 0.09, "preto_brilho", raio=0.012)
torno("bocal_tanque", disco(0.04, 0.062, 0.0, 0.008), "aluminio", None, eixo="y", centro=(0, 1.012, -0.17), lados=40)
torno("tampa_bocal", [(0.0, 0.004), (0.042, 0.004), (0.042, 0.01), (0.0, 0.012)], "plastico", None, eixo="y", centro=(0, 1.012, -0.17), lados=40)
for k in range(4):
    a = 2 * math.pi * (k + 0.5) / 4
    torno("parafuso_bocal", disco(0.0, 0.005, 0.0, 0.004), "aco", None, eixo="y",
          centro=(0.052 * math.cos(a), 1.02, -0.17 + 0.052 * math.sin(a)), lados=8)

# --- abas do tanque (pretas, abrindo pra fora na frente) com o filete vermelho, e a lateral preta de baixo ---
ABA = [(491, 253), (512, 247), (514, 240), (505, 225), (515, 218), (532, 226), (546, 242), (556, 263), (566, 290), (572, 305),
       (556, 311), (528, 313), (498, 307), (468, 305), (440, 305), (420, 302), (414, 290), (414, 282), (479, 261)]


def x_aba(z, y):
    return entre(z, -0.05, -0.33, 0.13, 0.172) * entre(y, 0.6, 0.72, 0.9, 1.0) * entre(y, 0.8, 0.97, 1.0, 0.62)


casca("aba", ABA, x_aba, 0.008, "preto_brilho")
FRISO = [(504, 265), (509, 265), (530, 272), (536, 275), (534, 276), (526, 274), (517, 274), (511, 277), (504, 268)]
casca("friso_aba", FRISO, lambda z, y: x_aba(z, y) + 0.0015, 0.002, "adesivo")
casca("friso_baixo", [(440, 300), (500, 301), (545, 300), (558, 302), (545, 306), (500, 305), (440, 304)],
      lambda z, y: x_aba(z, y) + 0.0015, 0.002, "adesivo")

# --- banco inteiriço (baixo no piloto, sobe na garupa) ---
BANCO = [(196, 218), (230, 219), (260, 224), (300, 236), (330, 245), (355, 248), (375, 246), (388, 240), (396, 231), (403, 228),
         (404, 236), (392, 246), (372, 266), (354, 284), (330, 279), (300, 273), (278, 262), (250, 251), (230, 248), (212, 240),
         (190, 230), (184, 225)]


def largura_banco(z, y):
    return entre(z, 0.95, 0.75, 0.085, 0.112) * entre(z, 0.35, 0.15, 1.0, 1.25) * entre(z, -0.02, -0.12, 1.0, 0.6)


solido("banco", BANCO, largura_banco, "banco", raio=0.03, detalhe=3)
# --- rabeta: laterais vermelhas pontudas, miolo preto, alça, lanterna de LED e suporte da placa ---
RABETA = [(181, 228), (210, 238), (220, 245), (237, 248), (248, 249), (263, 253), (278, 260), (296, 272), (280, 270), (277, 272),
          (292, 286), (270, 290), (258, 286), (236, 274), (236, 270), (225, 258), (185, 234)]
casca("rabeta", RABETA, lambda z, y: entre(z, 1.0, 0.55, 0.07, 0.112), 0.006, "vinho")
solido("miolo_rabeta", [(150, 222), (182, 225), (212, 240), (250, 251), (296, 272), (300, 290), (270, 292), (230, 272), (190, 248),
                        (160, 236)], lambda z, y: entre(z, 1.05, 0.6, 0.055, 0.09), "preto_brilho", raio=0.01)
solido("alca", [(145, 216), (170, 213), (198, 216), (196, 222), (182, 227), (160, 229), (148, 226)],
       lambda z, y: entre(z, 1.07, 0.9, 0.07, 0.1), "preto_brilho", raio=0.008)
LANTERNA = [(-0.05, 0.012), (0.05, 0.012), (0.04, -0.012), (-0.04, -0.012)]
bm = frontal("lanterna", LANTERNA, 0.0, 0.02, "lanterna")
objeto("lanterna", posicionar(bm, (0.0, PX(0, 226)[1], PX(147, 0)[0] - 0.012), rot_x=-15), "lanterna", None, suave=False)
SUPORTE_PLACA = [(200, 252), (216, 256), (205, 270), (186, 292), (166, 322), (153, 340), (144, 336), (150, 314), (166, 284), (182, 262)]
solido("suporte_placa", SUPORTE_PLACA, lambda z, y: 0.03, "preto_fosco", raio=0.006)
y_placa, z_placa = PX(0, 318)[1], PX(160, 0)[0]
caixa("placa", (0, y_placa, z_placa), (0.2, 0.17, 0.004), "placa", rot_x=-20, chanfro=0.002)
caixa("faixa_placa", (0, y_placa + 0.07, z_placa + 0.003), (0.2, 0.03, 0.0045), "faixa_placa", rot_x=-20, chanfro=0.0)
for s in (-1, 1):
    tubo("haste_pisca_tras", [(0.03 * s, PX(0, 262)[1], PX(178, 0)[0]), (0.1 * s, PX(0, 262)[1], PX(178, 0)[0])], 0.006, "preto_fosco", None, suave=False)
    tubo("pisca_tras", [(0.09 * s, PX(0, 262)[1], PX(178, 0)[0]), (0.13 * s, PX(0, 262)[1], PX(178, 0)[0])], 0.012, "pisca", None, suave=False, resolucao=2)
# --- laterais pretas embaixo do banco (o lugar do adesivo do nome) e o miolo que tapa a caixa do filtro ---
LATERAL = [(296, 273), (354, 285), (395, 298), (420, 302), (418, 322), (404, 336), (370, 330), (330, 318), (305, 300), (294, 285)]
casca("lateral", LATERAL, lambda z, y: entre(z, 0.5, 0.15, 0.085, 0.11), 0.006, "preto_brilho")
casca("filete_lateral", [(318, 300), (390, 309), (392, 313), (318, 305)], lambda z, y: entre(z, 0.5, 0.15, 0.085, 0.11) + 0.0015,
      0.002, "adesivo")
solido("filtro_ar", [(300, 275), (420, 300), (430, 330), (404, 345), (330, 330), (300, 300)], lambda z, y: 0.075, "preto_fosco", raio=0.01)
# para-barro preso na balança
solido("para_barro", [(238, 300), (262, 292), (300, 300), (330, 320), (320, 330), (290, 316), (258, 310), (240, 312)],
       lambda z, y: 0.06, "preto_fosco", raio=0.008)

# --- motor: cárter preto, cilindro com aletas prata inclinado pra frente, tampas, partida e pinhão ---
C = PX(470, 380)
CIL = (0.0, math.cos(math.radians(15)), -math.sin(math.radians(15)))
base_cil = (0.0, PX(0, 352)[1], PX(478, 0)[0])
CARTER = [(400, 340), (440, 333), (470, 345), (500, 350), (520, 360), (527, 385), (512, 405), (482, 416), (445, 416), (420, 406),
          (404, 386), (397, 362)]
solido("carter", CARTER, lambda z, y: 0.115, "motor_preto", raio=0.015)
torno("tampa_embreagem", [(0.0, 0.0), (0.075, 0.0), (0.085, 0.012), (0.085, 0.03), (0.07, 0.042), (0.0, 0.045)], "motor_preto",
      None, eixo="x", centro=(0.11, *reversed(PX(466, 382))), lados=40)
torno("tampa_oleo", [(0.0, 0.0), (0.02, 0.0), (0.02, 0.012), (0.0, 0.016)], "aluminio", None, eixo="x",
      centro=(0.155, *reversed(PX(450, 365))), lados=12)
torno("tampa_volante", [(0.0, 0.0), (0.08, 0.0), (0.088, -0.015), (0.08, -0.04), (0.0, -0.045)], "motor_preto", None, eixo="x",
      centro=(-0.11, *reversed(PX(462, 382))), lados=40)
for i in range(13):  # aletas do cilindro (prata) em volta do cilindro preto
    t = 0.012 + i * 0.012
    torno_em("aleta", disco(0.045, 0.072 - 0.0008 * i, -0.0025, 0.0025), "aluminio", None, soma(base_cil, CIL, t), CIL, lados=24)
tubo("cilindro", [soma(base_cil, CIL, 0.0), soma(base_cil, CIL, 0.165)], 0.046, "motor_preto", suave=False, resolucao=6)
caixa("cabecote", soma(base_cil, CIL, 0.19), (0.17, 0.06, 0.15), "aluminio", rot_x=-15, chanfro=0.012)
caixa("tampa_valvulas", soma(base_cil, CIL, 0.235), (0.14, 0.04, 0.12), "motor_preto", rot_x=-15, chanfro=0.012)
tubo("cachimbo_vela", [soma(soma(base_cil, CIL, 0.2), (-0.09, 0, 0.02)), (-0.12, 0.84, -0.12), (-0.08, 0.85, 0.0)], 0.009, "borracha")
tubo("admissao", [soma(soma(base_cil, CIL, 0.19), (0, 0, 0.08)), (0, 0.68, 0.14)], 0.028, "borracha")
caixa("corpo_injecao", (0, 0.69, 0.16), (0.065, 0.055, 0.065), "preto_brilho", chanfro=0.01)
tubo("motor_partida", [(-0.06, *reversed(PX(430, 340))), (0.06, *reversed(PX(430, 340)))], 0.032, "preto_brilho", suave=False, resolucao=5)
caixa("pinhao_tampa", (-0.12, *reversed(PX(420, 378))), (0.03, 0.09, 0.1), "motor_preto", chanfro=0.012)

# --- escapamentos: o original (todo preto, coletor descendo na frente do motor e silencioso grande subindo) e o Dore ---
porta = soma(soma(base_cil, CIL, 0.17), (0.0, 0.0, -0.08))
COLETOR = [porta, (0.03, 0.58, -0.33), (0.06, 0.46, -0.36), (0.09, 0.3, -0.27), (0.11, 0.22, -0.12), (0.13, 0.2, 0.05),
           (0.155, 0.24, 0.2)]
original = vazio("EscapeOriginal")
tubo("coletor", COLETOR + [(0.175, 0.29, 0.3)], 0.019, "escape_preto", original, resolucao=5)
SILENCIOSO = [(180, 340), (205, 336), (262, 356), (332, 384), (352, 400), (346, 414), (320, 418), (262, 402), (200, 385), (178, 368)]
solido("silencioso", SILENCIOSO, lambda z, y: 0.065, "escape_preto", original, x0=0.205, redondo=0.07, detalhe=3)
casca("protetor_escape", [(250, 352), (330, 384), (322, 398), (246, 370)], lambda z, y: 0.272, 0.004, "preto_fosco", original,
      espelhar=False)
torno("ponteira", disco(0.016, 0.026, 0.0, 0.008), "aluminio", original, eixo="z", centro=(0.205, *reversed(PX(181, 354))), lados=24)
tubo("suporte_escape", [(0.18, PX(0, 360)[1], PX(250, 0)[0]), (0.1, PX(0, 330)[1], PX(270, 0)[0])], 0.009, "preto_brilho", original, suave=False)
dore = vazio("EscapeDore")
tubo("coletor_dore", COLETOR + [(0.165, 0.3, 0.32)], 0.019, "cromado", dore, resolucao=5)
INCL = math.radians(10)


def na_ponteira(t):
    return (0.165, 0.3 + t * math.sin(INCL), 0.31 + t * math.cos(INCL))


for nome_, perfil_, material_, t0 in (
        ("dore_corpo", [(0.0, 0.0), (0.03, 0.0), (0.052, 0.035), (0.056, 0.07), (0.056, 0.34), (0.054, 0.36), (0.0, 0.362)], "cromado", 0.0),
        ("dore_boca", [(0.04, 0.0), (0.057, 0.0), (0.058, 0.03), (0.042, 0.035)], "titanio", 0.338),
        ("dore_ponteira", disco(0.022, 0.03, 0.0, 0.05), "preto_fosco", 0.33)):
    p_ = torno(nome_, perfil_, material_, dore, eixo="z", lados=32, angulo=40)
    p_.rotation_euler = (-INCL, 0, 0)
    p_.location = G(na_ponteira(t0))
for t in (0.09, 0.27):
    tubo("dore_abracadeira", [na_ponteira(t), na_ponteira(t + 0.012)], 0.059, "preto_fosco", dore, suave=False, resolucao=5)
tubo("suporte_dore", [(0.165, 0.37, 0.6), (0.1, 0.45, 0.5)], 0.009, "preto_brilho", dore, suave=False)

# --- suportes prata das pedaleiras (o triângulo de alumínio bem visível na foto), pedaleiras, pedais e descanso ---
for s in (-1, 1):  # o "A" de alumínio: barra de cima, a de descida da pedaleira e a diagonal
    x0, x1 = 0.105 * s, 0.12 * s
    barra("suporte_pedaleira", (292, 362), (404, 344), 13, x0, x1, "aluminio")
    barra("suporte_pedaleira", (404, 344), (398, 408), 14, x0, x1, "aluminio")
    barra("suporte_pedaleira", (322, 368), (396, 400), 10, x0, x1, "aluminio")
    torno("bucha_pedaleira", disco(0.0, 0.022, 0.0, 0.004 * s), "aluminio", None, eixo="x", centro=(x1, *reversed(PX(398, 402))), lados=16)
    pz, py = PX(398, 402)
    tubo("pedaleira", [(0.11 * s, py, pz), (0.22 * s, py, pz)], 0.016, "borracha", suave=False, resolucao=4)
    gz, gy = PX(298, 362)
    tubo("pedaleira_garupa", [(0.11 * s, gy, gz), (0.2 * s, gy, gz)], 0.014, "borracha", suave=False)
pz, py = PX(398, 402)
tubo("cambio", [(-0.12, py + 0.06, pz - 0.05), (-0.15, py + 0.02, pz - 0.12), (-0.17, py + 0.01, pz - 0.2)], 0.009, "preto_brilho")
tubo("pino_cambio", [(-0.17, py + 0.01, pz - 0.2), (-0.22, py + 0.01, pz - 0.2)], 0.011, "borracha", suave=False)
tubo("pedal_freio", [(0.12, py + 0.03, pz - 0.02), (0.15, py, pz - 0.1), (0.16, py - 0.01, pz - 0.2)], 0.01, "preto_brilho")
tubo("descanso", [(-0.09, 0.27, 0.05), (-0.13, 0.22, 0.28)], 0.012, "preto_brilho", suave=False)

# --- balança, amortecedores (molas pretas), corrente e freio de trás ---
PIVO = (0.0, *reversed(PX(400, 372)))
for s in (-1, 1):
    pivo = (0.105 * s, PIVO[1], PIVO[2])
    ponta = (0.105 * s, ET[1], ET[2])
    tubo("balanca", [pivo, lerp3(pivo, ponta, 0.5), ponta], 0.022, "preto_brilho", suave=False, resolucao=3)
    caixa("esticador", (0.105 * s, ET[1], ET[2] + 0.04), (0.022, 0.04, 0.06), "aluminio", chanfro=0.005)
    baixo = (0.11 * s, *reversed(PX(290, 364)))
    cima = (0.1 * s, *reversed(PX(300, 280)))
    tubo("corpo_amortecedor", [baixo, lerp3(baixo, cima, 0.42)], 0.02, "preto_brilho", suave=False, resolucao=5)
    tubo("haste_amortecedor", [lerp3(baixo, cima, 0.42), cima], 0.009, "cromado", suave=False)
    mola("mola", lerp3(baixo, cima, 0.12), lerp3(cima, baixo, 0.08), 0.028, 0.0058, 9.0, "preto_brilho")
    tubo("tampa_amortecedor", [lerp3(cima, baixo, 0.1), cima], 0.022, "preto_brilho", suave=False, resolucao=5)
tubo("travessa", [(-0.105, PIVO[1] + 0.01, PIVO[2] + 0.12), (0.105, PIVO[1] + 0.01, PIVO[2] + 0.12)], 0.018, "preto_brilho", suave=False)
tubo("pino_balanca", [(-0.125, *PIVO[1:]), (0.125, *PIVO[1:])], 0.012, "aco", suave=False)
caixa("pinca_tras", (0.09, ET[1] + 0.09, ET[2] - 0.07), (0.035, 0.08, 0.06), "preto_brilho", rot_x=40, chanfro=0.008)
xc = -0.071
pts = []
for k in range(17):
    a = math.radians(90 - 180 * k / 16)
    pts.append((xc, ET[1] + math.sin(a) * 0.108, ET[2] + math.cos(a) * 0.108))
for k in range(11):
    a = math.radians(-90 - 180 * k / 10)
    pts.append((xc, PIVO[1] - 0.02 + math.sin(a) * 0.043, PIVO[2] - 0.06 + math.cos(a) * 0.043))
pts.append(pts[0])
tubo("corrente", pts, 0.0065, "corrente", suave=False, resolucao=2)
prisma("protetor_corrente", [(PIVO[2], PIVO[1] + 0.05), (0.6, ET[1] + 0.12), (0.62, ET[1] + 0.1), (PIVO[2] + 0.02, PIVO[1] + 0.03)],
       -0.092, -0.082, "preto_brilho", chanfro=0.002, px=False)

# ---------- juntar peças por material (bem menos chamadas de desenho no celular) ----------
dg = bpy.context.evaluated_depsgraph_get()
malhas = [o for o in bpy.data.objects if o.type == "MESH"]
for ob in malhas:
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    ob.modifiers.clear()
    ob.data = me
FRENTE = set(frente)  # aparecem acima do painel: scripts/moto.gd esconde na 1ª pessoa
grupos = {}
for ob in malhas:
    nome = ob.name.split(".")[0]
    pai = "Frente" if nome in FRENTE else (ob.parent.name if ob.parent else "Corpo")
    grupos.setdefault((pai, ob.data.materials[0].name), []).append(ob)
for (pai, material), obs in grupos.items():
    if len(obs) > 1:
        with bpy.context.temp_override(active_object=obs[0], selected_editable_objects=obs, selected_objects=obs):
            bpy.ops.object.join()
    obs[0].name = pai + "_" + material

# ---------- exportar ----------
os.makedirs(os.path.dirname(SAIDA), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=SAIDA, export_format="GLB", export_apply=True, export_yup=True)
tris = sum(sum(len(p.vertices) - 2 for p in o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh().polygons)
           for o in bpy.data.objects if o.type == "MESH")
print("EXPORTADO", SAIDA, "triangulos ~", tris)

# ---------- prévias pra comparar com as fotos ----------
if RENDER:
    cena = bpy.context.scene
    for motor in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            cena.render.engine = motor
            break
        except TypeError:
            pass
    mundo = bpy.data.worlds.new("mundo")
    mundo.use_nodes = True
    mundo.node_tree.nodes["Background"].inputs["Color"].default_value = (0.8, 0.82, 0.85, 1)
    mundo.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.7
    cena.world = mundo
    cena.view_settings.view_transform = "AgX"
    for nome, energia, rot in (("sol", 3.5, (50, 10, 30)), ("contra", 1.5, (60, 0, 210))):
        sol = bpy.data.objects.new(nome, bpy.data.lights.new(nome, "SUN"))
        sol.data.energy = energia
        sol.rotation_euler = tuple(math.radians(a) for a in rot)
        COL.objects.link(sol)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    COL.objects.link(cam)
    cena.camera = cam
    vistas = {
        "lado_foto": None,
        "frente_3_4": ((2.4, 2.9, 1.15), (0, 0.1, 0.6), 30),
        "tras_3_4": ((-2.3, -2.9, 1.3), (0, 0, 0.6), 30),
        "frente": ((0.0, 4.0, 0.85), (0, 0, 0.7), 22),
        "piloto": ((0.0, -0.05, 1.6), (0, 0.45, 0.95), 70),
    }
    for nome, v in vistas.items():
        if v is None:  # na escala e no enquadramento de example/titan_lado.png, olhando o lado direito
            cam.data.type = "ORTHO"
            cam.data.ortho_scale = 860.0 / FOTO_PX_M
            cena.render.resolution_x, cena.render.resolution_y = 860, 550
            cena.render.film_transparent = True
            zc, yc = PX(430, 275)
            cam.location = G((5.0, yc, zc))
            cam.rotation_euler = (Vector(G((0, yc, zc))) - cam.location).to_track_quat("-Z", "Y").to_euler()
        else:
            pos, alvo, lente = v
            cam.data.type = "PERSP"
            cena.render.resolution_x, cena.render.resolution_y = 1280, 800
            cena.render.film_transparent = False
            cam.location = Vector(pos)
            cam.rotation_euler = (Vector(alvo) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
            cam.data.angle = math.radians(lente)
        cena.render.filepath = os.path.join(RAIZ, "prints", "blender_" + nome + ".png")
        bpy.ops.render.render(write_still=True)
        print("RENDER", cena.render.filepath)
