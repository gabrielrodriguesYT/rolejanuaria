shader_type canvas_item;
// Vento na velocidade: borrão puxado pro centro só nas bordas da tela (o meio, onde se pilota, fica nítido).
uniform sampler2D tela : hint_screen_texture, filter_linear_mipmap;
uniform float forca = 0.0; // 0 a 1 (scripts/jogo.gd)

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	float borda = forca * smoothstep(0.22, 0.62, length(c * vec2(1.0, 0.7)));
	vec3 cor = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		cor += texture(tela, 0.5 + c * (1.0 - borda * 0.035 * float(i))).rgb;
	}
	COLOR = vec4(cor * 0.25, 1.0);
}
