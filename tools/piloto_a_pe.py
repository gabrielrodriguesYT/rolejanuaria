# O piloto da moto (modelos/piloto/piloto.glb) também a pé: as animações do Mixamo (example/3d/pessoas/anim/*.fbx)
# passadas pro esqueleto dele -> modelos/pessoas/piloto.glb (scripts/pessoa.gd montar("piloto")). Assim o jogador é o
# mesmo personagem andando e pilotando. Os dois esqueletos têm os mesmos ossos (o do Mixamo com prefixo); a rotação de
# cada osso vai em espaço global, relativa à pose de descanso (T) de cada um, então os eixos dos ossos podem diferir.
# Rodar: flatpak run org.blender.Blender -b --python $PWD/tools/piloto_a_pe.py
import bpy, os, glob, re
from mathutils import Matrix, Quaternion

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANIM = os.path.join(RAIZ, "example/3d/pessoas/anim")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(RAIZ, "modelos/piloto/piloto.glb"))
alvo = next(o for o in bpy.data.objects if o.type == "ARMATURE")
for a in list(bpy.data.actions):
    bpy.data.actions.remove(a)
if not alvo.animation_data:
    alvo.animation_data_create()
for pb in alvo.pose.bones:
    pb.rotation_mode = "QUATERNION"
ordem = sorted(alvo.pose.bones, key=lambda b: len(b.parent_recursive))
W = alvo.matrix_world


def mundo(arm, nome):
    return arm.matrix_world @ arm.data.bones[nome].matrix_local


# pra onde cada osso aponta (do começo dele até o começo do filho principal): o Mixamo descansa em T e o piloto em A,
# então antes de copiar o giro cada osso da fonte é alinhado com o do alvo (sem isso os braços saíam tortos)
FILHO = {"Hips": "Spine", "Spine2": "Neck", "LeftHand": "LeftHandMiddle1", "RightHand": "RightHandMiddle1"}


def filho(arm, nome, pre=""):
    b = arm.data.bones.get(pre + nome)
    if b is None:
        return None
    if nome in FILHO:
        return pre + FILHO[nome] if arm.data.bones.get(pre + FILHO[nome]) else None
    return b.children[0].name if len(b.children) == 1 else None


for arq in sorted(glob.glob(os.path.join(ANIM, "*.fbx"))):
    nome = os.path.splitext(os.path.basename(arq))[0]
    antes = set(bpy.data.objects)
    acoes = set(bpy.data.actions)
    bpy.ops.import_scene.fbx(filepath=arq, automatic_bone_orientation=False)
    novos = set(bpy.data.objects) - antes
    fonte = next(o for o in novos if o.type == "ARMATURE")
    acao_fonte = next(iter(set(bpy.data.actions) - acoes))
    pre = next((m.group(1) for b in fonte.data.bones if (m := re.match(r"(mixamorig\d*:)", b.name))), "")
    # quem olha pra onde: a linha de um quadril pro outro dos dois tem que bater (Q leva a fonte pro alvo)
    lado_f = mundo(fonte, pre + "RightUpLeg").translation - mundo(fonte, pre + "LeftUpLeg").translation
    lado_a = mundo(alvo, "RightUpLeg").translation - mundo(alvo, "LeftUpLeg").translation
    Q = lado_f.normalized().rotation_difference(lado_a.normalized())
    Qi = Q.inverted()
    altura = mundo(alvo, "Hips").translation.z / mundo(fonte, pre + "Hips").translation.z
    alinhar = {}  # por osso: o giro que leva a direção de descanso da fonte até a do alvo (no espaço da fonte)
    for pb in ordem:
        fa, ff = filho(alvo, pb.name), filho(fonte, pb.name, pre)
        if fa and ff:
            d_a = mundo(alvo, fa).translation - mundo(alvo, pb.name).translation
            d_f = mundo(fonte, ff).translation - mundo(fonte, pre + pb.name).translation
            alinhar[pb.name] = d_f.normalized().rotation_difference((Qi @ d_a).normalized())
    acao = bpy.data.actions.new(nome)
    alvo.animation_data.action = acao
    ini, fim = [int(round(x)) for x in acao_fonte.frame_range]
    for f in range(ini, fim + 1):
        bpy.context.scene.frame_set(f)
        feito = {}
        for pb in ordem:
            sb = fonte.pose.bones.get(pre + pb.name)
            rest = W @ pb.bone.matrix_local
            if sb is None:
                rot = rest.to_quaternion()
            else:
                Rs = (fonte.matrix_world @ sb.matrix).to_quaternion()
                Rs0 = mundo(fonte, sb.name).to_quaternion()
                A = alinhar.get(pb.name, Quaternion())
                rot = Q @ Rs @ Rs0.inverted() @ A.inverted() @ Qi @ rest.to_quaternion()
            if pb.parent is None:
                if sb is not None:
                    d = (fonte.matrix_world @ sb.matrix).translation - mundo(fonte, sb.name).translation
                    pos = rest.translation + (Q @ d) * altura
                else:
                    pos = rest.translation
            else:
                pai = feito[pb.parent.name]
                rel = pb.parent.bone.matrix_local.inverted() @ pb.bone.matrix_local
                pos = W @ (pai @ rel).translation  # o osso fica preso no pai (só gira), como no Mixamo
            m_arm = W.inverted() @ Matrix.LocRotScale(pos, rot, None)
            feito[pb.name] = m_arm
            base = (feito[pb.parent.name] @ (pb.parent.bone.matrix_local.inverted() @ pb.bone.matrix_local)) if pb.parent else pb.bone.matrix_local
            basis = base.inverted() @ m_arm
            pb.rotation_quaternion = basis.to_quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=f)
            if pb.parent is None:
                pb.location = basis.translation
                pb.keyframe_insert("location", frame=f)
    for o in novos:
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.actions.remove(acao_fonte)
    acao.use_fake_user = True
    alvo.animation_data.action = None
    trilha = alvo.animation_data.nla_tracks.new()
    trilha.name = nome
    trilha.strips.new(nome, ini, acao)
    trilha.mute = True
    print("PILOTO anim", nome, ini, fim)

for pb in alvo.pose.bones:
    pb.rotation_quaternion = Quaternion()
    pb.location = (0, 0, 0)
bpy.ops.export_scene.gltf(filepath=os.path.join(RAIZ, "modelos/pessoas/piloto.glb"), export_format="GLB",
    export_animation_mode="NLA_TRACKS", export_image_format="AUTO", export_apply=False)
