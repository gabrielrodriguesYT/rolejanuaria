# Personagens do Mixamo (example/3d/pessoas/*.fbx) -> modelos/pessoas/<nome>.glb, leves pro celular:
# malha reduzida (~TRIS triângulos), texturas 512 px e as animações de example/3d/pessoas/anim/ (sem pele, mesmo
# esqueleto "mixamorig") dentro de cada GLB, com o nome do arquivo (andar, correr, parado, soco, arma_parado,
# arma_andar, cair). Rodar: flatpak run org.blender.Blender -b --python $PWD/tools/pessoas.py [-- so=nome]
import bpy, os, sys, glob, re

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTE = os.path.join(RAIZ, "example/3d/pessoas")
SAIDA = os.path.join(RAIZ, "modelos/pessoas")
TRIS = 6000
ALTURA = {"remy": 1.78}  # metros; o resto (moças) 1,65. Os FBX do Mixamo vêm em escalas diferentes
LADO = 512

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
so = [a[3:] for a in args if a.startswith("so=")]


def limpar():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def prefixo(arm):
    for b in arm.data.bones:
        m = re.match(r"(mixamorig\d*:)", b.name)
        if m:
            return m.group(1)
    return ""


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def processar(nome):
    limpar()
    bpy.ops.import_scene.fbx(filepath=os.path.join(FONTE, nome + ".fbx"), automatic_bone_orientation=False)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    pre = prefixo(arm)
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    arm.animation_data_clear()
    malhas = [o for o in bpy.data.objects if o.type == "MESH"]
    bpy.context.view_layer.update()
    zs = [(o.matrix_world @ v.co).z for o in malhas for v in o.data.vertices]
    k = ALTURA.get(nome, 1.65) / (max(zs) - min(zs))
    arm.scale = arm.scale * k  # as animações (posição do quadril) ficam no espaço do esqueleto: escalam juntas
    print("PESSOA", nome, "altura", max(zs) - min(zs), "x", k)
    total = sum(tris(o) for o in malhas)
    razao = min(1.0, TRIS / max(total, 1))
    for o in malhas:
        if razao < 1.0:
            d = o.modifiers.new("dec", "DECIMATE")
            d.ratio = razao
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_move_to_index(modifier="dec", index=0) # decimar a malha antes da pose do Armature
            bpy.ops.object.modifier_apply(modifier="dec")
    print("PESSOA", nome, "tris", total, "->", sum(tris(o) for o in malhas))
    for m in bpy.data.materials: # só a cor (e o recorte do cabelo): normal/specular/gloss pesam e quase não aparecem
        if not m.use_nodes:
            continue
        nt = m.node_tree
        for n in [n for n in nt.nodes if n.type in ("TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR", "INVERT", "MATH")]:
            usado = any(l.to_socket.name in ("Base Color", "Alpha") for l in nt.links if l.from_node == n)
            if not usado:
                nt.nodes.remove(n)
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)
    for img in bpy.data.images:
        if img.size[0] > LADO:
            img.scale(LADO, max(1, int(LADO * img.size[1] / img.size[0])))
    # animações: cada FBX traz um esqueleto igual; pega a ação e joga fora o resto
    if not arm.animation_data:
        arm.animation_data_create()
    for arq in sorted(glob.glob(os.path.join(FONTE, "anim", "*.fbx"))):
        antes = set(bpy.data.objects)
        acoes = set(bpy.data.actions)
        bpy.ops.import_scene.fbx(filepath=arq, automatic_bone_orientation=False)
        novos = set(bpy.data.objects) - antes
        acao = next(iter(set(bpy.data.actions) - acoes))
        acao.name = os.path.splitext(os.path.basename(arq))[0]
        outro = next(o for o in novos if o.type == "ARMATURE")
        pre_a = prefixo(outro)
        if pre_a != pre: # renomear o osso também renomeia os canais da ação que está nele
            for b in outro.data.bones:
                b.name = b.name.replace(pre_a, pre)
        for o in novos:
            bpy.data.objects.remove(o, do_unlink=True)
        acao.use_fake_user = True
        trilha = arm.animation_data.nla_tracks.new()
        trilha.name = acao.name
        trilha.strips.new(acao.name, 1, acao)
        trilha.mute = True
    os.makedirs(SAIDA, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(SAIDA, nome + ".glb"), export_format="GLB",
        export_animation_mode="NLA_TRACKS", export_image_format="AUTO", export_apply=False)


for f in sorted(glob.glob(os.path.join(FONTE, "*.fbx"))):
    n = os.path.splitext(os.path.basename(f))[0]
    if not so or n in so:
        processar(n)
