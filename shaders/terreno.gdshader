shader_type spatial;
// Chão do mapa (scripts/mapa.gd): terra de foto tingida pela cor do vértice (terra vermelha, quintal, areia)
// misturada com mato de foto pelo alfa do vértice; onde tem mais mato, vira grama (Grass001, ambientCG, CC0).
// Uma segunda amostra grande quebra a repetição.

uniform sampler2D terra_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D terra_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D mato_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mato_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grama_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 mundo;

void vertex() {
	mundo = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv = mundo / 3.5;
	float grande = texture(mato_cor, mundo / 61.0).g; // manchas grandes: variação de tom e de mato
	// duas amostras da terra em escalas e giros diferentes, misturadas por manchas: some a repetição vista de longe
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * mundo / 9.0;
	float mancha = smoothstep(0.3, 0.7, texture(terra_cor, mundo / 97.0).r);
	vec3 terra = mix(texture(terra_cor, uv).rgb, texture(terra_cor, uv2).rgb, mancha * 0.6);
	terra = mix(terra, vec3(dot(terra, vec3(0.3, 0.59, 0.11))), 0.35) * COLOR.rgb * 1.95; // a areia daqui é mais acinzentada
	vec3 mato = texture(mato_cor, uv * 0.8).rgb * vec3(1.05, 0.98, 0.72);
	// de longe a textura miúda vira grade de pontinhos: troca por uma amostra bem maior
	float longe = smoothstep(35.0, 160.0, length(VERTEX));
	terra = mix(terra, texture(terra_cor, mundo / 40.0).rgb * COLOR.rgb * 1.6, longe * 0.85);
	mato = mix(mato, texture(mato_cor, mundo / 33.0).rgb * vec3(1.05, 0.98, 0.72), longe * 0.85);
	float m = clamp(COLOR.a + (grande - 0.35) * 0.6, 0.0, 1.0);
	vec3 grama = texture(grama_cor, mundo / 10.0).rgb; // escala grande: miúda, de longe ela chiava (granulado)
	float g = smoothstep(0.2, 0.55, m); // terra com tufos na beira, grama fechada no meio
	ALBEDO = mix(mix(terra, mato, m), grama, g) * (0.85 + 0.3 * grande);
	NORMAL_MAP = mix(mix(texture(terra_normal, uv).xyz, texture(mato_normal, uv * 0.8).xyz, m), vec3(0.5, 0.5, 1.0), g); // grama lisa: o relevo dela também chiava
	ROUGHNESS = 0.95;
	SPECULAR = 0.3;
}
