extends Node3D
## Chuva passageira barata: um CPUParticles3D de riscos (um draw call, sem luz/sombra/colisão) seguindo a câmera,
## com o clima escurecendo junto (sol, céu, neblina e asfalto molhado). Começa e para sozinha ao longo do rolê.

var _particulas: CPUParticles3D
var _env: Environment
var _sol: DirectionalLight3D
var _asfalto: StandardMaterial3D
var _base := {}
var _asfalto_rubroso := 0.9
var _asfalto_cor := Color.WHITE
var _forca := 0.0
var _alvo := 0.0
var _duracao := 0.0
var _espera := 60.0
var _forcado := -1.0
var _rng := RandomNumberGenerator.new()


func montar(_jogo: Node, env: Environment, sol: DirectionalLight3D, mapa: Node3D, mobile: bool) -> void:
	_env = env
	_sol = sol
	if mapa.get("mat_asfalto") != null:
		_asfalto = mapa.mat_asfalto
		_asfalto_rubroso = _asfalto.roughness
		_asfalto_cor = _asfalto.albedo_color
	_base = {
		"sol_energia": sol.light_energy, "sol_cor": sol.light_color,
		"amb": env.ambient_light_energy, "fog_cor": env.fog_light_color, "fog_energia": env.fog_light_energy,
		"fog_densidade": env.fog_density, "fog_sol": env.fog_sun_scatter,
		"fundo": env.background_energy_multiplier, "saturacao": env.adjustment_saturation,
	}
	_rng.randomize()
	_espera = _rng.randf_range(45.0, 85.0)
	_montar_particulas(mobile)


func _montar_particulas(mobile: bool) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.78, 0.86, 1.0, 0.36)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.62)
	quad.material = mat
	_particulas = CPUParticles3D.new()
	_particulas.name = "Gotas"
	_particulas.amount = 180 if mobile else 340
	_particulas.lifetime = 0.85
	_particulas.preprocess = 0.6
	_particulas.local_coords = false
	_particulas.mesh = quad
	_particulas.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_particulas.emission_box_extents = Vector3(14.0, 0.6, 14.0)
	_particulas.direction = Vector3(0.0, -1.0, 0.0)
	_particulas.spread = 2.0
	_particulas.gravity = Vector3(0.0, -20.0, 0.0)
	_particulas.initial_velocity_min = 12.0
	_particulas.initial_velocity_max = 17.0
	_particulas.fixed_fps = 30
	_particulas.emitting = false
	add_child(_particulas)


## 0..1 para capturar/testar; -1 volta ao ciclo automático.
func forcar(forca: float) -> void:
	_forcado = forca
	if forca >= 0.0:
		_forca = forca
		_alvo = forca
		_aplicar()


func _process(delta: float) -> void:
	if _particulas == null:
		return
	if _forcado >= 0.0:
		_alvo = clampf(_forcado, 0.0, 1.0)
	else:
		if _duracao > 0.0:
			_duracao -= delta
			if _duracao <= 5.0:
				_alvo = 0.0
			if _duracao <= 0.0:
				_alvo = 0.0
				_espera = _rng.randf_range(100.0, 180.0)
		else:
			_espera -= delta
			if _espera <= 0.0:
				_duracao = _rng.randf_range(32.0, 46.0)
				_alvo = 1.0
	_forca = move_toward(_forca, _alvo, delta / 4.0)
	_aplicar()
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		global_position = cam.global_position + Vector3.UP * 9.0 - cam.global_basis.z * 6.0
	_particulas.emitting = _forca > 0.015


func _aplicar() -> void:
	var k := smoothstep(0.0, 1.0, _forca)
	_sol.light_energy = _base.sol_energia * lerpf(1.0, 0.52, k)
	_sol.light_color = _base.sol_cor.lerp(Color(0.64, 0.72, 0.9), k * 0.75)
	_env.ambient_light_energy = _base.amb * lerpf(1.0, 0.85, k)
	_env.fog_light_color = _base.fog_cor.lerp(Color(0.48, 0.55, 0.65), k)
	_env.fog_light_energy = _base.fog_energia * lerpf(1.0, 0.95, k)
	_env.fog_density = _base.fog_densidade * lerpf(1.0, 1.8, k)
	_env.fog_sun_scatter = _base.fog_sol * lerpf(1.0, 0.2, k)
	_env.background_energy_multiplier = _base.fundo * lerpf(1.0, 0.55, k)
	_env.adjustment_saturation = _base.saturacao * lerpf(1.0, 0.82, k)
	if _asfalto != null:
		_asfalto.roughness = lerpf(_asfalto_rubroso, 0.45, k)
		_asfalto.albedo_color = _asfalto_cor.lerp(Color(0.55, 0.6, 0.68), k)
