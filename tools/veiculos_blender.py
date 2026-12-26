# Prepara os veículos do trânsito (scripts/transito.gd) a partir dos modelos baixados do Sketchfab (as motos que
# também estão na garagem vêm da versão já limpa de tools/motos_jogador.py; GSX, XTZ, MT-09 e XJ6 o trânsito usa direto de
# modelos/motos, porque reduzir aqui picotava a malha delas: o Godot faz os níveis de detalhe na importação)
# (example/3d/veiculos/*.glb e a CG 160 de example/3d/cg160_sketchfab.glb): põe no tamanho real, com a frente pra -z
# do Godot e as rodas no chão, junta tudo numa malha e reduz os triângulos pra rodar muitos ao mesmo tempo no celular.
# Rodar: flatpak run org.blender.Blender -b --python tools/veiculos_blender.py -- [--render]
# Saída: modelos/veiculos/<nome>.glb
import bpy
import math
import os
import sys
from mathutils import Vector, Matrix

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENTRADA = os.path.join(RAIZ, "example", "3d")
SAIDA = os.path.join(RAIZ, "modelos", "veiculos")
RENDER = "--render" in sys.argv
MAX_TRIS = 6000
MAX_TRIS_MODELO = {"cg160": 16000, "africa": 14000, "bentley": 200000, "viatura": 14000, "s1000rr": 14000, "twister": 70000}  # CG: com menos as rodas viram borrão; Bentley: reduzir picotava (é raro, o Godot faz os níveis de detalhe)

# nome: [arquivo, comprimento real (m), giro extra em graus pra frente ficar em -z do Godot, tipo]
VEICULOS = {
    "uno": ["veiculos/uno.glb", 3.69, 180.0, "carro"],
    "gol": ["veiculos/gol.glb", 3.9, 0.0, "carro"],
    "strada": ["veiculos/strada.glb", 4.4, 180.0, "carro"],
    "celta": ["veiculos/celta.glb", 3.75, 180.0, "carro"],
    "kwid": ["veiculos/kwid.glb", 3.68, 180.0, "carro"],
    "corolla": ["veiculos/corolla.glb", 4.5, 180.0, "carro"],
    "cg160": ["../../modelos/cg160.glb", 2.0, 0.0, "moto"],  # a moto do jogador já colorida (tools/cg160_sketchfab.py)
    "titan": ["veiculos/titan.glb", 2.0, 180.0, "moto"],
    "bros": ["veiculos/bros.glb", 2.1, 0.0, "moto"],
    "moto1": ["veiculos/moto1.glb", 2.0, 0.0, "moto"],
    "moto2": ["veiculos/moto2.glb", 2.0, 180.0, "moto"],
    "scooter": ["veiculos/scooter.glb", 1.85, 0.0, "moto"],
    "africa": ["veiculos/africa.glb", 2.33, 0.0, "moto"],  # Africa Twin 2023 (rara no trânsito, a mais rápida)
    "z900": ["../../modelos/motos/z900.glb", 2.05, 0.0, "moto"],  # Kawasaki Z1000 2014 (não há Z900 grátis): faz a Z900
    "ducati": ["../../modelos/motos/ducati.glb", 2.11, 0.0, "moto"],  # Ducati Streetfighter V4 S
    "bentley": ["veiculos/bentley.glb", 4.8, 0.0, "carro"],  # Bentley Continental GT (raro)
    "twister": ["../../modelos/motos/twister.glb", 2.03, 0.0, "moto"],  # moto da PM (140 km/h): sem reduzir, picotava
    "s1000rr": ["../../modelos/motos/s1000rr.glb", 2.07, 0.0, "moto"],  # moto da PM (250 km/h)
    "viatura": ["../../models/police_car.glb", 4.9, 180.0, "carro"],  # Police car (SpatialNeglect, CC BY): a viatura da PM
}
# modelos que vieram sem rodas: [posições no comprimento (m), meia bitola, raio, largura do pneu] (medidos nos para-lamas)
RODAS = {"corolla": [[-1.25, 1.30], 0.78, 0.30, 0.19]}
GIROS = {}  # ajustes conferidos nas prévias (nome -> graus)
for arg in sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []:
    if "=" in arg and not arg.startswith("so="):
        n, g = arg.split("=")
        GIROS[n] = float(g)

os.makedirs(SAIDA, exist_ok=True)
SO = [a[3:] for a in sys.argv if a.startswith("so=")]  # so=africa: converte só esse
for nome, (arquivo, comprimento, giro, tipo) in VEICULOS.items():
    if SO and nome not in SO:
        continue
    caminho = os.path.join(ENTRADA, arquivo)
    if not os.path.exists(caminho):
        print("FALTA", nome)
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=caminho)
    for o in [o for o in bpy.data.objects if o.name.startswith(("dore", "Icosphere"))]:  # escape Dore da moto do jogador; esferas soltas da Africa Twin
        bpy.data.objects.remove(o)
    obs = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in obs:  # aplica a transformação da cena do glTF em cada malha e solta dos vazios
        if o.data.users > 1:  # peça repetida (rodas, lado espelhado) usando a mesma malha: senão ela é movida várias vezes
            o.data = o.data.copy()
        mw = o.matrix_world.copy()
        o.parent = None
        o.data.transform(mw)
        o.matrix_world = Matrix()
    bpy.context.view_layer.update()  # dimensões e caixas das malhas depois do transform acima
    # chão/sombra embaixo do modelo: placa plana e grande no ponto mais baixo de tudo (teto e lateral planos ficam)
    fundo = min(min((o.matrix_world @ Vector(c)).z for c in o.bound_box) for o in obs)
    for o in [o for o in obs if o.dimensions.z < 0.02 and min(o.dimensions.x, o.dimensions.y) > 1.0
              and max((o.matrix_world @ Vector(c)).z for c in o.bound_box) < fundo + 0.05]:
        obs.remove(o)
        bpy.data.objects.remove(o)
    print("TRIS_ORIGINAL", nome, sum(len(p.vertices) - 2 for o in obs for p in o.data.polygons))
    for o in [o for o in bpy.data.objects if o.type != "MESH"]:
        bpy.data.objects.remove(o)
    with bpy.context.temp_override(active_object=obs[0], selected_editable_objects=obs, selected_objects=obs):
        bpy.ops.object.join()
    ob = obs[0]
    me = ob.data
    pts = [v.co for v in me.vertices]
    mn = Vector(map(min, *pts))
    mx = Vector(map(max, *pts))
    tam = mx - mn
    # o lado comprido no chão vira o eixo y do Blender (z do Godot)
    gira = 0.0 if tam.y >= tam.x else math.pi / 2
    gira += math.radians(giro + GIROS.get(nome, 0.0))
    escala = comprimento / max(tam.x, tam.y)
    centro = (mn + mx) * 0.5
    me.transform(Matrix.Rotation(gira, 4, "Z") @ Matrix.Scale(escala, 4) @ Matrix.Translation(-Vector((centro.x, centro.y, mn.z))))
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    limite = MAX_TRIS_MODELO.get(nome, MAX_TRIS)
    if tris > limite:  # vértices repetidos (malha em triângulos soltos) fazem a redução jogar pontos longe: solda antes
        import bmesh
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
        bm.to_mesh(me)
        bm.free()
        tris = sum(len(p.vertices) - 2 for p in me.polygons)
    caixa = [Vector(map(min, *[v.co for v in me.vertices])), Vector(map(max, *[v.co for v in me.vertices]))]
    while tris > limite * 1.02:  # aos poucos: reduzir de 400 mil pra 6 mil de uma vez jogava vértices a dezenas de metros
        d = ob.modifiers.new("menos", "DECIMATE")
        d.ratio = max(limite / tris, 0.35)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier="menos")
        antes, tris = tris, sum(len(p.vertices) - 2 for p in me.polygons)
        if tris > antes * 0.95:  # a malha não reduz mais (peças soltas demais): para em vez de rodar pra sempre
            break
    import bmesh
    bm = bmesh.new()  # a redução às vezes joga uns vértices pra longe: apaga o que saiu da caixa do modelo
    bm.from_mesh(me)
    fora = [v for v in bm.verts if any(v.co[k] < caixa[0][k] - 0.03 or v.co[k] > caixa[1][k] + 0.03 for k in range(3))]
    bmesh.ops.delete(bm, geom=fora, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    ob.name = nome
    if nome in RODAS:
        posicoes, bitola, raio, largura = RODAS[nome]
        pecas = [ob]
        for nome_mat, cor, aspereza, metal in (("pneu", (0.025, 0.025, 0.025, 1), 0.9, 0.0), ("roda", (0.6, 0.6, 0.62, 1), 0.35, 0.8)):
            m = bpy.data.materials.new(nome_mat)
            m.use_nodes = True
            bsdf = m.node_tree.nodes["Principled BSDF"]
            bsdf.inputs["Base Color"].default_value = cor
            bsdf.inputs["Roughness"].default_value = aspereza
            bsdf.inputs["Metallic"].default_value = metal
        for y in posicoes:
            for s in (-1.0, 1.0):
                bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=raio, depth=largura, location=(s * bitola, y, raio), rotation=(0, math.pi / 2, 0))
                bpy.context.object.data.materials.append(bpy.data.materials["pneu"])
                pecas.append(bpy.context.object)
                bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=raio * 0.6, depth=0.02, location=(s * (bitola + largura * 0.5), y, raio), rotation=(0, math.pi / 2, 0))
                bpy.context.object.data.materials.append(bpy.data.materials["roda"])
                pecas.append(bpy.context.object)
        with bpy.context.temp_override(active_object=ob, selected_editable_objects=pecas, selected_objects=pecas):
            bpy.ops.object.join()
        me = ob.data
    # transparente só o vidro: modelo com um material só pra tudo (a Strada) ficava todo transparente e o jogo
    # desenhava o interior por cima da lataria
    for m in me.materials:
        if m and m.use_nodes and not any(p in m.name.lower() for p in ("window", "glass", "vidro")):
            for no in m.node_tree.nodes:
                if no.type == "BSDF_PRINCIPLED":
                    for ligacao in list(no.inputs["Alpha"].links):
                        m.node_tree.links.remove(ligacao)
                    no.inputs["Alpha"].default_value = 1.0
    pts = [v.co for v in me.vertices]
    mn = Vector(map(min, *pts))
    mx = Vector(map(max, *pts))
    print("VEICULO", nome, tipo, "tris", sum(len(p.vertices) - 2 for p in me.polygons), "tamanho", tuple(round(v, 2) for v in (mx - mn)))
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, nome + ".glb"), export_format="GLB", export_apply=True, export_yup=True,
                              export_image_format="JPEG", export_jpeg_quality=80)
    if RENDER:  # de lado (a frente tem que ficar pra direita da imagem = -z do Godot = +y do Blender)
        cena = bpy.context.scene
        cena.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
        w = bpy.data.worlds.new("w")
        w.use_nodes = True
        w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
        cena.world = w
        cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
        bpy.context.scene.collection.objects.link(cam)
        cena.camera = cam
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = comprimento * 1.3
        cam.location = Vector((8, 0, (mx.z) * 0.5))
        cam.rotation_euler = (Vector((0, 0, mx.z * 0.5)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        cena.render.resolution_x, cena.render.resolution_y = 400, 250
        cena.render.filepath = os.path.join(RAIZ, "prints", "veiculo_" + nome + ".png")
        bpy.ops.render.render(write_still=True)
