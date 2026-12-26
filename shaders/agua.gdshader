shader_type spatial;
// Água do São Francisco: verde-barrenta, com ondinhas andando (duas amostras do mesmo ruído em sentidos diferentes).
render_mode cull_disabled;

uniform vec3 cor : source_color = vec3(0.26, 0.33, 0.25);
uniform sampler2D ondas : hint_normal, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec2 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec3 a = texture(ondas, p * 0.013 + vec2(TIME * 0.006, TIME * 0.004)).xyz;
	vec3 b = texture(ondas, p * 0.021 - vec2(TIME * 0.005, -TIME * 0.007)).xyz;
	NORMAL_MAP = normalize(mix(a, b, 0.5));
	NORMAL_MAP_DEPTH = 0.6;
	ALBEDO = cor;
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
}
