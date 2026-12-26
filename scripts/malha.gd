extends RefCounted
## Monta malhas rápido (arrays crus, sem índice) pros blocos do mapa e pros lugares modelados.
## Cada face é virada pro lado de `normal` sozinha, então a ordem dos cantos não importa.
## Calcula tangentes (pros mapas de normal das texturas de foto) e, se não vier UV, projeta a textura:
## chão em x/z do mundo (contínuo entre peças); paredes e telhados alinhados ao primeiro lado da face.

const ESCALA_UV := 0.25 # 1 repetição da textura a cada 4 m (os materiais ajustam com uv1_scale)

var v := PackedVector3Array()
var n := PackedVector3Array()
var t := PackedFloat32Array()
var c := PackedColorArray()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array() # estilo e semente da parede (shaders/parede.gdshader)


func tri(a: Vector3, b: Vector3, d: Vector3, normal: Vector3, cor: Color, ua := Vector2.INF, ub := Vector2.ZERO, ud := Vector2.ZERO, estilo := Vector2.ZERO) -> void:
	if ua == Vector2.INF:
		var proj := _projecao(a, b, normal)
		ua = proj.call(a)
		ub = proj.call(b)
		ud = proj.call(d)
	if (d - a).cross(b - a).dot(normal) < 0.0: # sentido horário visto de frente (padrão do Godot)
		var tv := b
		b = d
		d = tv
		var tu := ub
		ub = ud
		ud = tu
	v.append_array([a, b, d])
	n.append_array([normal, normal, normal])
	c.append_array([cor, cor, cor])
	uv.append_array([ua, ub, ud])
	uv2.append_array([estilo, estilo, estilo])
	# tangente pela variação do UV no triângulo
	var e1 := b - a
	var e2 := d - a
	var du1 := ub - ua
	var du2 := ud - ua
	var det := du1.x * du2.y - du2.x * du1.y
	var tg := Vector3.RIGHT
	var w := 1.0
	if absf(det) > 1e-8:
		var r := 1.0 / det
		tg = ((e1 * du2.y - e2 * du1.y) * r)
		var bn := (e2 * du1.x - e1 * du2.x) * r
		tg = (tg - normal * normal.dot(tg)).normalized()
		w = -1.0 if normal.cross(tg).dot(bn) < 0.0 else 1.0
	if not tg.is_finite() or tg == Vector3.ZERO:
		tg = Vector3.RIGHT
	for k in 3:
		t.append_array([tg.x, tg.y, tg.z, w])


func _projecao(a: Vector3, b: Vector3, normal: Vector3) -> Callable:
	if absf(normal.y) > 0.9: # chão: x/z do mundo
		return func(p: Vector3) -> Vector2: return Vector2(p.x, p.z) * ESCALA_UV
	var eixo_u := (b - a)
	eixo_u = (eixo_u - normal * normal.dot(eixo_u)).normalized()
	if absf(normal.y) < 0.3: # parede: horizontal ao longo da face, vertical = altura
		eixo_u = Vector3.UP.cross(normal).normalized()
		return func(p: Vector3) -> Vector2: return Vector2(p.dot(eixo_u), -p.y) * ESCALA_UV
	var eixo_v := normal.cross(eixo_u).normalized() # telhado: u no beiral, v descendo a água
	return func(p: Vector3) -> Vector2: return Vector2(p.dot(eixo_u), p.dot(eixo_v)) * ESCALA_UV


## Quadrilátero a-b-d-e (cantos em volta). `uvs`: os 4 UVs na mesma ordem (ou vazio = projeção automática).
func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, normal: Vector3, cor: Color, uvs: Array = [], estilo := Vector2.ZERO) -> void:
	var u: Array = uvs
	if u.is_empty():
		var proj := _projecao(a, b, normal)
		u = [proj.call(a), proj.call(b), proj.call(d), proj.call(e)]
	tri(a, b, d, normal, cor, u[0], u[1], u[2], estilo)
	tri(a, d, e, normal, cor, u[0], u[2], u[3], estilo)


## Caixa (6 faces) com centro, meias medidas e giro em y.
func caixa(centro: Vector3, meia: Vector3, giro: float, cor: Color, sem_fundo := true) -> void:
	var b := Basis(Vector3.UP, giro)
	var ex := b.x * meia.x
	var ey := Vector3.UP * meia.y
	var ez := b.z * meia.z
	var p := func(sx: float, sy: float, sz: float) -> Vector3: return centro + ex * sx + ey * sy + ez * sz
	quad(p.call(-1, 1, -1), p.call(1, 1, -1), p.call(1, 1, 1), p.call(-1, 1, 1), Vector3.UP, cor)
	if not sem_fundo:
		quad(p.call(-1, -1, -1), p.call(1, -1, -1), p.call(1, -1, 1), p.call(-1, -1, 1), Vector3.DOWN, cor)
	for lado in [[b.x, 1, 0], [-b.x, -1, 0], [b.z, 0, 1], [-b.z, 0, -1]]:
		var sx: float = lado[1]
		var sz: float = lado[2]
		if sx != 0:
			quad(p.call(sx, -1, -1), p.call(sx, -1, 1), p.call(sx, 1, 1), p.call(sx, 1, -1), lado[0], cor)
		else:
			quad(p.call(-1, -1, sz), p.call(1, -1, sz), p.call(1, 1, sz), p.call(-1, 1, sz), lado[0], cor)


## Põe o que foi montado como uma superfície de `malha` (se tiver algo).
func gravar(malha: ArrayMesh, material: Material, com_uv2 := false) -> void:
	if v.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TANGENT] = t
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_TEX_UV] = uv
	if com_uv2:
		arr[Mesh.ARRAY_TEX_UV2] = uv2
	malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	malha.surface_set_material(malha.get_surface_count() - 1, material)
