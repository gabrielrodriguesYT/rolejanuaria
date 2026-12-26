extends SceneTree
## Abre uma tela e salva um print dela: ... --script res://tools/print_tela.gd -- res://cenas/x.tscn res://saida.png [quadros]
func _init() -> void:
	_rodar.call_deferred()
func _rodar() -> void:
	var a := OS.get_cmdline_user_args()
	await process_frame
	if a[0] == "carregamento": # a tela de carregamento parada no meio (a cena de destino não entra)
		root.get_node("Carregamento").ir("res://cenas/opcoes.tscn", 4.0)
	else:
		change_scene_to_file(a[0])
	for i in (int(a[2]) if a.size() > 2 else 30):
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(a[1])
	quit()
