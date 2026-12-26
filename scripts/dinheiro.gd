extends Node3D
## Dinheiro que cai de quem morre (pedestre, PM, quem pilota ou dirige): uns levam mais, outros menos, outros nada.
## Passar por cima (a pé ou de moto) pega. scripts/jogo.gd liga `policia` (onde está o jogador) e `carteira`.

static var policia: Node
static var carteira: Node
var valor := 0.0
var _t := 0.0


static func soltar(pai: Node, onde: Vector3) -> void:
	var r := randf()
	if r < 0.35 or policia == null:
		return
	var d: Node3D = load("res://scripts/dinheiro.gd").new()
	d.valor = snappedf(randf_range(2.0, 30.0) if r < 0.75 else (randf_range(30.0, 120.0) if r < 0.95 else randf_range(120.0, 400.0)), 0.5)
	pai.add_child(d)
	d.global_position = onde + Vector3(randf_range(-0.4, 0.4), 0.03, randf_range(-0.4, 0.4))


func _ready() -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.62, 0.38)
	var nota := BoxMesh.new()
	nota.size = Vector3(0.16, 0.012, 0.07)
	for k in clampi(int(valor / 40.0) + 1, 1, 5): # o maço cresce com o valor
		var mi := MeshInstance3D.new()
		mi.mesh = nota
		mi.material_override = m
		mi.position.y = k * 0.013
		mi.rotation.y = k * 0.5
		add_child(mi)
	var l := Label3D.new()
	l.text = "R$ %d" % int(valor)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.004
	l.modulate = Color(0.5, 1.0, 0.5)
	l.outline_size = 8
	l.position.y = 0.45
	l.visibility_range_end = 25.0
	add_child(l)


func _process(delta: float) -> void:
	_t += delta
	if _t > 90.0 or not is_instance_valid(policia):
		queue_free()
		return
	if _t > 0.8 and policia.jogador().distance_to(global_position) < 1.6:
		carteira.ganhar(valor, "Pegou dinheiro do chão")
		queue_free()
