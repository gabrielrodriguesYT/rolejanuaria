# Pistola 9mm (example/3d/armas/pistola.glb, TORI106, CC BY) -> modelos/armas/pistola.glb: 19 cm de comprido, cano
# no -Z e o cabo na origem (a mão), texturas 512 px. Rodar: flatpak run org.blender.Blender -b --python $PWD/tools/pistola.py
import bpy, os, mathutils
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(RAIZ, "example/3d/armas/pistola.glb"))
obs = [o for o in bpy.data.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")
for o in obs:
    o.select_set(True)
bpy.context.view_layer.objects.active = obs[0]
if len(obs) > 1:
    bpy.ops.object.join()
o = bpy.context.view_layer.objects.active
o.parent = None
o.matrix_world = o.matrix_world  # aplica a hierarquia
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for e in [x for x in bpy.data.objects if x.type == "EMPTY"]:
    bpy.data.objects.remove(e)
vs = [v.co for v in o.data.vertices]
mn = mathutils.Vector([min(v[i] for v in vs) for i in range(3)])
mx = mathutils.Vector([max(v[i] for v in vs) for i in range(3)])
print("PISTOLA caixa", mn, mx)
baixo = [v for v in vs if v.z < mn.z + 0.3]
cabo_x = sum(v.x for v in baixo) / len(baixo)
print("PISTOLA cabo_x", cabo_x, "topo z do cabo", max(v.z for v in vs if abs(v.x - cabo_x) < 0.15))
import math
for v in o.data.vertices:
    v.co -= mathutils.Vector((cabo_x, 0, -0.35))  # a mão segura no meio do cabo
o.rotation_euler = (0, 0, math.radians(-90))  # cano (-X) pra +Y do Blender = -Z do Godot
s = 0.19 / (mx.x - mn.x)
o.scale = (s, s, s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for img in bpy.data.images:
    if img.size[0] > 512:
        img.scale(512, 512)
os.makedirs(os.path.join(RAIZ, "modelos/armas"), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(RAIZ, "modelos/armas/pistola.glb"), export_format="GLB", export_image_format="JPEG")
print("PISTOLA ok", len(o.data.polygons))
