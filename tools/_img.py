import bpy, os, sys
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
nome = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(RAIZ, "example/3d/veiculos/%s.glb" % nome))
for i, img in enumerate(bpy.data.images):
    usado = [m.name for m in bpy.data.materials if m.use_nodes and any(n.type == "TEX_IMAGE" and n.image == img for n in m.node_tree.nodes)]
    print("IMG", i, img.name, img.size[0], img.size[1], usado)
    img.filepath_raw = os.path.join(RAIZ, "prints/_%s/%d.png" % (nome, i))
    img.file_format = "PNG"
    img.save()
