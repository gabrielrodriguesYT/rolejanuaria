shader_type spatial;
// Chão do mapa (scripts/mapa.gd): terra de foto tingida pela cor do vértice (terra vermelha, quintal, areia)
// misturada com mato de foto pelo alfa do vértice; onde tem mais mato, vira grama (Grass001, ambientCG, CC0).
// Uma segunda amostra grande quebra a repetição.

uniform sampler2D terra_cor : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D terra_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D mato_cor : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grama_cor : source_color, filter_linear_mipmap, repeat_enable;

varying vec2 mundo;

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv = mundo / 3.5;
	float grande = texture(mato_cor, mundo / 61.0).g; // manchas grandes: variação de tom e de mato
	float mancha = texture(terra_cor, mundo / 97.0).r;
	vec3 terra = texture(terra_cor, uv).rgb * mix(0.78, 1.18, mancha);
	terra = mix(terra, vec3(dot(terra, vec3(0.3, 0.59, 0.11))), 0.35) * COLOR.rgb * 1.95; // areia daqui mais acinzentada
	// mato em outra escala e girado: quebra a repetição sem precisar de uma segunda amostra distante
	vec2 uvm = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * mundo / 4.4;
	vec3 mato = texture(mato_cor, uvm).rgb * vec3(1.05, 0.98, 0.72);
	float m = clamp(COLOR.a + (grande - 0.35) * 0.6, 0.0, 1.0);
	vec3 grama = texture(grama_cor, mundo / 10.0).rgb; // escala grande: miúda, de longe ela chiava (granulado)
	float g = smoothstep(0.2, 0.55, m); // terra com tufos na beira, grama fechada no meio
	ALBEDO = mix(mix(terra, mato, m), grama, g) * (0.85 + 0.3 * grande);
	NORMAL_MAP = mix(texture(terra_normal, uv).xyz, vec3(0.5, 0.5, 1.0), g); // grama lisa
	ROUGHNESS = 0.95;
	SPECULAR = 0.3;
}
