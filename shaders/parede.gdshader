shader_type spatial;
// Parede das casas, prédios e muros (scripts/mapa.gd e scripts/marcos.gd): reboco de foto tingido na cor da casa
// (ou tijolo aparente / chapisco cru), com portas, janelas com grade, portão de ferro e faixas desenhadas aqui.
// UV = metros (ao longo da parede, altura a partir do chão), UV2.x = estilo, UV2.y = semente (no muro: onde começa
// o portão, -1 sem portão), COLOR.rgb = cor da tinta, COLOR.a = acabamento (1 pintada, 0.5 chapisco cru, 0 tijolo).
// Estilos: 0 casa, 1 comércio, 2 prédio de apartamentos, 3 lateral/fundo, 4 prédio do IF (colonial salmão), 5 muro,
// 6 galpão, 7 ginásio do IF, 8 prédio de salas do IF (2 andares), 9 prédio branco de faixa vermelha do IF.
// Nos estilos 7, 8 e 9 a semente (UV2.y) é a altura da parede, pra faixa de cima.

uniform sampler2D reboco_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D reboco_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tijolo_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tijolo_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D chapisco_cor : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D chapisco_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D madeira_cor : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D aco_cor : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D aco_normal : hint_normal, filter_linear_mipmap, repeat_enable;

const vec3 VERDE_IF = vec3(0.13, 0.42, 0.06); // verde-limão das faixas e pilares do IF (linear)
const vec3 TIJOLO_IF = vec3(0.36, 0.075, 0.04); // vermelho-tijolo dos pilares e barrados do IF (linear)
const vec3 VERMELHO_IF = vec3(0.55, 0.05, 0.035); // faixa vermelha do prédio branco
const vec3 VIDRO = vec3(0.012, 0.016, 0.02);

varying flat float estilo;
varying flat float semente;

void vertex() {
	estilo = UV2.x;
	semente = UV2.y;
}

float caixa(vec2 p, vec2 a, vec2 b) {
	return step(a.x, p.x) * step(p.x, b.x) * step(a.y, p.y) * step(p.y, b.y);
}

float sorteio(float n) {
	return fract(sin(n * 12.9898 + semente * 78.233) * 43758.5453);
}

void fragment() {
	vec2 p = UV;
	float modulo = (estilo > 5.5 && estilo < 6.5) ? 6.0 : 3.4;
	float i = floor(p.x / modulo);
	float andar = floor(p.y / 3.0);
	vec2 q = vec2(p.x - i * modulo, p.y - andar * 3.0);

	// parede: reboco pintado, chapisco cru ou tijolo aparente (casa sem acabamento)
	vec3 cor;
	vec3 nmap;
	float rug = 0.9;
	float metal = 0.0;
	if (COLOR.a < 0.25) {
		cor = texture(tijolo_cor, p / vec2(1.6, 1.6)).rgb * 1.05;
		nmap = texture(tijolo_normal, p / vec2(1.6, 1.6)).xyz;
	} else if (COLOR.a < 0.75) {
		cor = texture(chapisco_cor, p / 2.0).rgb * vec3(0.92, 0.9, 0.86);
		nmap = texture(chapisco_normal, p / 2.0).xyz;
	} else {
		vec3 reboco = texture(reboco_cor, p / 2.5).rgb * 1.3;
		cor = reboco * COLOR.rgb;
		nmap = texture(reboco_normal, p / 2.5).xyz;
		// barrado: faixa mais escura embaixo em parte das casas e muros (tinta ou cerâmica)
		if ((estilo < 0.5 || estilo > 4.5 && estilo < 5.5) && sorteio(3.0) > 0.55 && p.y < 0.9) {
			cor *= 0.62;
		}
	}
	// encardido: escorrido da chuva de cima pra baixo e terra respingada perto do chão
	float escorrido = texture(reboco_cor, vec2(p.x * 0.9, p.y * 0.04 + semente * 0.1)).r;
	cor *= mix(0.86, 1.04, escorrido);
	cor *= mix(0.7, 1.0, smoothstep(0.0, 0.8, p.y));

	float janela = 0.0;
	vec2 ja = vec2(0.85, 1.0); // retângulo da janela (pra desenhar a moldura)
	vec2 jb = vec2(2.55, 2.15);
	float grade = 0.0;
	float porta = 0.0;
	float aco = 0.0;
	float aberta = 0.0;
	if (estilo < 0.5) { // casa: porta no 2º módulo do térreo, janelas com grade no resto
		if (andar < 0.5 && mod(i, 3.0) == 1.0) {
			porta = caixa(q, vec2(1.15, 0.0), vec2(2.25, 2.15));
		} else {
			ja = vec2(0.95, 1.05);
			jb = vec2(2.45, 2.15);
			janela = caixa(q, ja, jb);
			grade = andar < 0.5 ? 1.0 : 0.0;
		}
	} else if (estilo < 1.5) { // comércio: porta de aço ou loja aberta no térreo, janelas em cima
		if (andar < 0.5) {
			aco = caixa(q, vec2(0.2, 0.0), vec2(3.2, 2.75));
			aberta = step(0.45, sorteio(i)) * aco;
		} else {
			ja = vec2(0.7, 0.9);
			jb = vec2(2.7, 2.2);
			janela = caixa(q, ja, jb);
		}
	} else if (estilo < 2.5) { // apartamentos: janelas em todos os andares
		ja = vec2(0.6, 0.9);
		jb = vec2(2.8, 2.25);
		janela = caixa(q, ja, jb);
		if (andar < 0.5 && i < 0.5) {
			porta = caixa(q, vec2(0.6, 0.0), vec2(2.8, 2.3));
			janela = 0.0;
		}
	} else if (estilo < 3.5) { // lateral e fundo: uma janelinha basculante aqui e ali
		ja = vec2(1.3, 1.5);
		jb = vec2(2.1, 2.1);
		janela = caixa(q, ja, jb) * step(0.62, sorteio(i + andar * 7.0));
	} else if (estilo < 4.5) { // IF: prédios antigos salmão, pilares e barrado vermelho-tijolo, janelas de alumínio
		ja = vec2(0.6, 1.0);
		jb = vec2(2.8, 2.3);
		janela = caixa(q, ja, jb);
		float pilar = step(mod(p.x, 6.8), 0.4);
		float barra = step(p.y, 0.45);
		if (COLOR.a > 0.75 && pilar + barra > 0.5) { // no tijolo aparente (prédio do EAD) não tem pintura
			janela = 0.0;
			cor = TIJOLO_IF * mix(0.85, 1.05, escorrido);
			rug = 0.7;
		}
	} else if (estilo < 5.5) { // muro: portão de ferro de 3 m
		if (semente >= 0.0 && p.x > semente && p.x < semente + 3.0 && p.y < 2.0 && p.y > -0.3) {
			float x = p.x - semente;
			float tom = sorteio(5.0);
			vec3 tinta = tom < 0.4 ? vec3(0.02) : (tom < 0.7 ? vec3(0.05, 0.12, 0.05) : vec3(0.35, 0.33, 0.3));
			float barra = step(0.5, fract(x / 0.11));
			float moldura = step(x, 0.06) + step(2.94, x) + step(1.92, p.y) + step(abs(x - 1.5), 0.03);
			cor = mix(tinta * 0.35, tinta, max(barra, moldura)); // entre as barras: a sombra do quintal
			metal = 0.5;
			rug = 0.45;
			nmap = vec3(0.5, 0.5, 1.0);
		}
	} else if (estilo > 6.5 && estilo < 7.5) { // ginásio: pilares vermelhos a cada 5 m e faixa de cobogó no alto
		float alto = semente;
		if (mod(p.x, 5.0) < 0.45 || p.y < 0.45) {
			cor = TIJOLO_IF * mix(0.85, 1.05, escorrido);
			rug = 0.7;
		} else if (p.y > alto - 1.8 && p.y < alto - 0.35) { // vãos de ventilação
			vec2 g = vec2(fract(p.x / 0.5), fract(p.y / 0.3));
			if (g.x > 0.18 && g.y > 0.22) {
				cor = vec3(0.015);
				nmap = vec3(0.5, 0.5, 1.0);
				rug = 1.0;
			}
		}
	} else if (estilo > 7.5 && estilo < 8.5) { // salas do IF: creme embaixo, faixa e pilares verdes, branco em cima
		float alto = semente;
		float cima = step(3.4, p.y);
		q = vec2(q.x, p.y - cima * 3.4);
		cor = texture(reboco_cor, p / 2.5).rgb * 1.3 * mix(vec3(0.78, 0.7, 0.55), vec3(0.86, 0.86, 0.84), cima);
		ja = vec2(0.5, 0.95);
		jb = vec2(2.9, 2.35);
		janela = caixa(q, ja, jb) * step(p.y, 6.4);
		if ((cima < 0.5 && mod(p.x, 6.8) < 0.5) || (p.y > 2.75 && p.y < 3.45)) {
			janela = 0.0;
			cor = VERDE_IF * mix(0.85, 1.05, escorrido) * 1.3;
			rug = 0.6;
		} else if (p.y > alto - 0.8) { // platibanda salmão-avermelhada
			janela = 0.0;
			cor = vec3(0.62, 0.17, 0.12) * mix(0.85, 1.05, escorrido);
		}
	} else if (estilo > 8.5) { // prédio branco: faixa vermelha no alto, janelas em fita, barrado cinza
		float alto = semente;
		ja = vec2(0.5, 1.0);
		jb = vec2(2.9, 2.4);
		janela = caixa(q, ja, jb) * step(p.y, 3.0);
		if (p.y > alto - 0.9) {
			janela = 0.0;
			cor = VERMELHO_IF * mix(0.85, 1.05, escorrido);
			rug = 0.6;
		} else if (p.y < 0.35) {
			cor *= 0.55;
		}
	} else { // galpão: portão grande de aço no meio, janelas altas
		aco = caixa(q, vec2(1.2, 0.0), vec2(4.8, 4.0)) * step(andar, 0.5) * step(0.6, sorteio(i));
		ja = vec2(1.0, 4.3);
		jb = vec2(5.0, 5.0);
		janela = caixa(vec2(q.x, p.y), ja, jb) * (1.0 - aco);
	}

	if (janela > 0.5) {
		float borda = min(min(q.x - ja.x, jb.x - q.x), min(q.y - ja.y, jb.y - q.y));
		if (estilo > 5.5 && estilo < 6.5) {
			borda = min(min(q.x - ja.x, jb.x - q.x), min(p.y - ja.y, jb.y - p.y));
		}
		if (borda < 0.07) { // caixilho de alumínio
			cor = vec3(0.7, 0.71, 0.72);
			metal = 0.6;
			rug = 0.4;
		} else { // vidro: escuro e liso, reflete o céu; folhas de correr
			cor = VIDRO;
			rug = 0.05;
			metal = 0.0;
			if (abs(q.x - (ja.x + jb.x) * 0.5) < 0.025) {
				cor = vec3(0.6, 0.61, 0.62);
				rug = 0.4;
			}
			if (grade > 0.5 && (fract(q.x / 0.14) < 0.18 || abs(q.y - 1.6) < 0.02)) { // grade de ferro
				cor = vec3(0.025);
				rug = 0.5;
				metal = 0.4;
			}
		}
		nmap = vec3(0.5, 0.5, 1.0);
	}
	if (porta > 0.5) {
		cor = estilo < 0.5 ? texture(madeira_cor, q * vec2(0.6, 0.3)).rgb * 0.75 : vec3(0.03, 0.035, 0.04);
		rug = estilo < 0.5 ? 0.6 : 0.08;
		nmap = vec3(0.5, 0.5, 1.0);
	}
	if (aco > 0.5) {
		vec2 ua = vec2(q.y * 0.9, q.x * 0.35); // frisos deitados, como porta de enrolar
		cor = mix(texture(aco_cor, ua).rgb * 0.85, vec3(0.04, 0.04, 0.05), aberta);
		nmap = mix(texture(aco_normal, ua).xyz, vec3(0.5, 0.5, 1.0), aberta);
		rug = mix(0.45, 0.9, aberta);
		metal = mix(0.7, 0.0, aberta);
	}
	ALBEDO = cor;
	NORMAL_MAP = nmap;
	ROUGHNESS = rug;
	METALLIC = metal;
}
