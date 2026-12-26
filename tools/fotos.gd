extends SceneTree
## Tira fotos de lugares do mapa pra comparar com as fotos reais (prints/foto_<nome>.png), sem HUD.
## Rodar: godot --path . --resolution 1280x720 --script res://tools/fotos.gd -- nome x z rumo altura distancia [nome x z ...]
## (x, z em metros do mapa; rumo em graus, 0 = câmera ao sul olhando pro norte; altura e distância da câmera em metros)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var jogo: Node = load("res://cenas/jogo.scn").instantiate()
	root.add_child(jogo)
	for i in 30:
		await process_frame
	var mapa: Node3D = jogo.get_node("Mapa")
	mapa.alvo = null # nada de montar e desmontar blocos em volta da moto: cada foto monta o seu lugar
	jogo.get_node("HUD").visible = false
	var cam := Camera3D.new()
	cam.fov = 70.0
	jogo.add_child(cam)
	cam.make_current()
	var i := 0
	while i + 5 < args.size():
		var nome := args[i]
		var alvo := Vector3(float(args[i + 1]), 0.0, float(args[i + 2]))
		var rumo := deg_to_rad(float(args[i + 3]))
		alvo.y = mapa.altura(alvo.x, alvo.z)
		mapa.montar_em_volta(alvo, 450.0)
		cam.global_position = alvo + Vector3(sin(rumo) * float(args[i + 5]), float(args[i + 4]), cos(rumo) * float(args[i + 5]))
		cam.look_at(alvo + Vector3(0, 1.5, 0))
		for k in 12:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png("res://prints/foto_%s.png" % nome)
		print("foto: ", nome)
		i += 6
	quit()
