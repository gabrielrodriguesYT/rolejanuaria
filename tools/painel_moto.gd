extends SceneTree
## Acha o visor de verdade de cada moto: sem args -> fotos em 1ª pessoa com km/h e marcha no visor (prints/painel_<moto>.png);
## "zoom [nomes...]" -> fotos com a câmera fechada no painel (prints/painel_<moto>_zoom.png);
## "nome x0 y0 x1 y1" -> no zoom, lança raios pelo retângulo da tela do painel (pixels de 1280x720) e escreve o visor
## pronto pra MOTOS em scripts/moto.gd: [centro, normal, largura e altura] no espaço da direção.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var jogo: Node = load("res://cenas/jogo.scn").instantiate()
	root.add_child(jogo)
	for i in 20:
		await process_frame
	jogo.get_node("HUD").visible = false
	var moto: Node3D = jogo.get_node("Moto")
	moto.set_process(false)
	var nomes: Array = ["cg160", "africa", "bros", "z900", "mt09", "xj6", "ducati", "s1000rr", "gs", "twister", "cbr1000", "h2r", "zx10r", "gsx"]
	var zoom := args.size() >= 3 or (args.size() >= 1 and args[0] == "zoom")
	if args.size() >= 3:
		nomes = [args[0]]
	elif args.size() >= 2 and args[0] == "zoom":
		nomes = args.slice(1)
	for nome: String in nomes:
		moto.trocar_moto(nome)
		moto.trocar_escape(0)
		moto.primeira_pessoa = true
		moto._aplicar_camera()
		moto.velocidade = 0.0
		moto._process(0.016)
		if zoom: # câmera fechada no visor atual (a moto não roda _process: fica assim)
			moto._cam_fp.fov = 24.0
			var alvo: Vector3 = moto._visor.global_position if moto._visor else moto._lcd[0].values()[0].global_transform * moto._lcd[0].values()[0].get_aabb().get_center()
			moto._cam_fp.look_at(alvo)
		for k in 6:
			await process_frame
		if args.size() < 3:
			root.get_viewport().get_texture().get_image().save_png("res://prints/painel_%s%s.png" % [nome, "_zoom" if zoom else ""])
			continue
		# corpo físico de cada malha do modelo, pro raio
		for mi: MeshInstance3D in moto.visual.find_children("*", "MeshInstance3D", true, false):
			if not mi.is_visible_in_tree() or mi.mesh == null or moto.piloto.is_ancestor_of(mi):
				continue
			var corpo := StaticBody3D.new()
			var forma := CollisionShape3D.new()
			forma.shape = mi.mesh.create_trimesh_shape()
			corpo.add_child(forma)
			mi.add_child(corpo)
		for k in 3:
			await physics_frame
		var cam: Camera3D = moto._cam_fp
		var escala_px := root.get_viewport().get_visible_rect().size / Vector2(1280, 720)
		var raio := func(px: Vector2) -> Vector3:
			var de := cam.project_ray_origin(px * escala_px)
			var r := cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(de, de + cam.project_ray_normal(px * escala_px) * 3.0))
			return moto.direcao.global_transform.affine_inverse() * r.position if not r.is_empty() else Vector3.INF
		if args.size() >= 5: # retângulo da tela: x0 y0 x1 y1
			var a := Vector2(float(args[1]), float(args[2]))
			var b := Vector2(float(args[3]), float(args[4]))
			var c := (a + b) * 0.5
			var centro: Vector3 = raio.call(c)
			var de := cam.project_ray_origin(c * escala_px) # de quem é a peça do meio: carenagem (visor_corpo) ou guidão
			var r := cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(de, de + cam.project_ray_normal(c * escala_px) * 3.0))
			if not r.is_empty():
				print("PECA ", r.collider.get_parent().get_path(), " no guidão: ", moto.direcao.is_ancestor_of(r.collider))
			var dir: Vector3 = raio.call(Vector2(b.x - 2, c.y)) - raio.call(Vector2(a.x + 2, c.y))
			var cima: Vector3 = raio.call(Vector2(c.x, a.y + 2)) - raio.call(Vector2(c.x, b.y - 2))
			var n := dir.cross(cima).normalized().snapped(Vector3.ONE * 0.001)
			print("VISOR %s visor = [Vector3(%.3f, %.3f, %.3f), Vector3(%.3f, %.3f, %.3f), Vector2(%.3f, %.3f)]" % [nome, centro.x, centro.y, centro.z, n.x, n.y, n.z, dir.length(), cima.length()])
		else:
			print("PAINEL ", nome, " ponto ", raio.call(Vector2(float(args[1]), float(args[2]))).snapped(Vector3.ONE * 0.001))
	quit()
