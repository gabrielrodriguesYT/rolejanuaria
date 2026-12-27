extends Node3D
## Moto 160: vira de verdade, segue o relevo (sobe devagar, desce embalada), anda mais devagar na terra,
## tem marchas, grau (empinar e grau de frente), superman, câmera em 1ª/3ª pessoa, corte de giro e ronco do motor.
## O escape escolhido na garagem (scripts/garagem.gd) muda o ronco, a velocidade máxima e o modelo do escapamento.
## Dá pra cair: grau passando do ponto, RL alto demais ou curva fechada demais pra velocidade.
## Sem física de veículo de propósito: a altura do chão vem de scripts/jogo.gd, mais estável e leve no celular.

@export var freio := 18.0
@export var atrito := 2.0
@export var giro_lento := 1.3 # rad/s de curva em baixa velocidade
@export var raio_roda := 0.31

## Velocidade (m/s) em que cada marcha chega no corte de giro, com a 5ª chegando em 38 m/s;
## cada escape escala tudo pra 5ª cortar giro na velocidade máxima dele deitado.
const MARCHAS := [9.7, 15.3, 20.8, 26.4, 38.0]
const RPM_LENTA := 1400.0
const RPM_MAX := 9500.0 # corte de giro; as gravações de example/ronco foram feitas nele (~79 explosões/s)
const TAXA_SOM := 16000.0 # o ronco fica abaixo de 4 kHz: menos amostras = menos trabalho pro celular
const EIXO_DIRECAO := Vector3(0, 0.891, 0.454) # garfo com 27° de cáster; igual a GARFO em tools/gerar_modelos.gd
const CABECA_DIRECAO := Vector3(0, 0.813, -0.365)
const CONTATO_TRAS := Vector3(0, 0, 0.655) # onde o pneu toca o chão: pivô do grau
const CONTATO_FRENTE := Vector3(0, 0, -0.655) # pivô do grau de frente
const GANHO_SUPERMAN := 0.12 # deitado, a moto anda 12% mais (com o escape original: ~120 pra 135 km/h)
const TERRA := 0.6 # fora do asfalto, a moto chega a só 60% da velocidade
const GRAU_QUEDA := 1.5 # ~86°: passou do ponto de equilíbrio, vira pra trás (antes 1.0)
const GRAU_EQUILIBRIO := 1.15 # ~66°: segurando o grau, ela sobe até aqui e fica balançando; acelerando vai mais alto
const RL_QUEDA := -0.55 # ~31°: capota pra frente
const INCLINACAO_MAX := 1.0 # o joystick todo pede no máximo ~57° de inclinação (joelho no chão)
const ADERENCIA := 1.12 # só cai passando de ~64° (frear deitado na curva, por exemplo)
const ADERENCIA_TERRA := 0.8 # na terra escorrega bem antes (~46°)
# esportiva (acima de 400 cc, sem superman): pneu de pista e ciclística de corrida, como na MotoGP
const INCLINACAO_ESPORTIVA := 1.15 # ~66° no joystick todo: a 200 km/h faz curva de ~140 m de raio
const ADERENCIA_ESPORTIVA := 1.4 # só escorrega passando de ~80°
const JOELHO := 0.68 # a partir de ~39° o joelho de dentro raspa no asfalto
const TEMPO_QUEDA := 3.0
const SENTADO := 0.1 # do banco até a junta do quadril do piloto (a bunda e a calça no meio)
## olho_atras (MOTOS): metros a mais pra trás na vista de 1ª pessoa, no espaço da moto (as carenadas ficam ~0,3 m atrás da manopla, como a ZX-10R)
const OLHO_ATRAS := Vector3(0, 0.13, 0.34) # 1ª pessoa mais atrás e acima: de onde o piloto vê o tanque, o guidão e os retrovisores
## Câmera de 1ª pessoa: compensa o piloto abaixando ao acelerar/agachar e o guidão baixo das esportivas (curvar),
## pra pista continuar aparecendo à frente. Valores em rad (pitch) e m (altura no espaço da moto); ajuste fino aqui.
const CAM_FP_MEXER_PITCH := 0.10 # o piloto.mexer deita o tronco 0,1 rad (scripts/piloto.gd)
const CAM_FP_AGACHAR_PITCH := 0.10 # de normal pra agachado a cabeça cai 0,1 rad (scripts/piloto.gd)
const CAM_FP_CURVAR_PITCH := 1.0 # fração do curvar compensada (guidão baixo das esportivas)
const CAM_FP_MEXER_ALTURA := 0.025 # m
const CAM_FP_AGACHAR_ALTURA := 0.03 # m
const CAM_FP_ESPORTIVA_ALTURA := 0.02 # m quando curvar = 0,1
const RE_MAX := 1.4 # m/s (~5 km/h): de ré, empurrando a moto com os pés no chão
const RE_CARRO := 6.0 # m/s: o carro dá ré com o motor
const ESTERCO := 0.6 # rad: o máximo que as rodas da frente do carro viram
const VOLTAS_VOLANTE := 4.0 # o volante gira 4x o ângulo das rodas (8x girava demais)
enum Queda {CURVA, GRAU, RL, CAPOTA, VOO} # VOO: bateu de frente (parede, carro) ou foi atropelado: o piloto é lançado
static var GARAGEM: String: # na pasta do perfil (scripts/perfil.gd): offline ou do servidor
	get: return preload("res://scripts/perfil.gd").pasta + "garagem.cfg"
const GRATIS: bool = preload("res://teste.gd").MOTOS_GRATIS # liga/desliga em teste.gd (raiz do projeto)
const OPCOES := "user://opcoes.cfg" # scripts/opcoes.gd
## acerto do piloto em cada moto, feito à mão na vista do piloto (m): mao = meio da manopla esquerda a mais (a direita
## é espelhada), banco = a vista de 1ª pessoa a mais (o acerto foi feito olhando por ela; o corpo continua sentado no
## banco da moto), painel = números do visor a mais. Soma no que vem de MOTOS e da malha.
## true: volta o botão AJUSTAR da garagem (scripts/ajuste_editor.gd) e o user://ajuste.cfg vale por cima do AJUSTE
const EDITOR_AJUSTE := false
const AJUSTE := {
	cbr1000 = {mao = Vector3(0.055, 0.105, 0.01), banco = Vector3(-0.03, 0.055, 0.055), painel = Vector3(0, 0.05, 0)},
	cg160 = {mao = Vector3(0.04, 0.055, 0.06), banco = Vector3(0, 0, 0), painel = Vector3(0.005, 0.005, 0.005)},
	mt09 = {mao = Vector3(0.065, 0.11, 0.025), banco = Vector3(-0.07, -0.285, -0.015), painel = Vector3(0, 0, 0)},
	xj6 = {mao = Vector3(0.05, 0.36, 0.26), banco = Vector3(-0.03, -0.28, -0.08), painel = Vector3(0, 0, 0)},
	twister = {mao = Vector3(0.04, 0.035, 0.05), banco = Vector3(-0.02, -0.11, 0.1), painel = Vector3(0, 0, 0)},
	bros = {mao = Vector3(0.055, 0.03, 0.035), banco = Vector3(0, -0.09, 0.025), painel = Vector3(0, 0, 0)},
	africa = {mao = Vector3(0.05, 0.04, 0.01), banco = Vector3(0, -0.18, -0.03), painel = Vector3(0, 0, 0)},
	gsx = {mao = Vector3(0.05, 0.19, 0.03), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	z900 = {mao = Vector3(0.06, 0.045, 0.015), banco = Vector3(-0.02, -0.29, -0.06), painel = Vector3(0, 0, 0)},
	ducati = {mao = Vector3(0.05, -0.02, 0.03), banco = Vector3(-0.025, -0.07, 0.1), painel = Vector3(0, 0, 0.01)},
	s1000rr = {mao = Vector3(0.055, 0.01, 0.02), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	gs = {mao = Vector3(0.065, 0.095, 0.015), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	h2r = {mao = Vector3(0.07, 0.01, 0.02), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	zx10r = {mao = Vector3(0.06, 0.07, 0.015), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	zx6r = {mao = Vector3(0.01, 0.06, 0.05), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	motogp = {mao = Vector3(0.02, 0.08, 0.09), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	cbr600 = {mao = Vector3(0.02, 0.06, 0.09), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
	r15 = {mao = Vector3(0.04, 0.2, 0.09), banco = Vector3(0, -0.1, -0.15), painel = Vector3(0, 0, 0)},
	concept = {mao = Vector3(0.03, 0, 0.06), banco = Vector3(0, 0, 0), painel = Vector3(0, 0, 0)},
}
## Escapes da garagem. vel: km/h máximos deitado (superman). ronco: loop gravado no corte de giro
## (tools/fazer_roncos.py), entra no giro alto por cima do motor sintetizado; vazio = só o sintetizado (Dore).
## modelo: nó do escapamento no modelo da moto. so_no_corte: a gravação (pipocos) só entra segurando o corte de giro,
## por cima do ronco do Dore, que nunca para.
## pops e tiro: pop and bang no escape (como POPS, por escape) e o quanto cada estouro é mais forte. althon_grave.ogg é
## o althon.ogg 30% mais grave, com reforço de grave e sem os agudos (ffmpeg asetrate 0,7 + bass + lowpass 2,8 kHz).
## forca e folga: aceleração dv/dt = forca * (1 - (v / (folga * final))²), ajustada pra original fazer 0-100 em 8 s
## e só chegar na final aos 12,5 s (as modificadas: 7,6/12,4 s, 7,1/12,3 s e 6,6/12,6 s).
const ESCAPES := [
	{nome = "Original", info = "Silencioso, de fábrica", vel = 135.0, ronco = "res://sons/original.ogg",
		volume = 0.45, brilho = 0.55, modelo = "EscapeOriginal", forca = 3.929, folga = 1.3176},
	{nome = "Sem filtro", info = "Escape original, sem filtro de ar", vel = 140.0, ronco = "res://sons/sem_filtro.ogg",
		volume = 0.8, brilho = 0.85, modelo = "EscapeOriginal", forca = 4.087, folga = 1.3256},
	{nome = "Dore", info = "Esportivo, ronco grosso", vel = 147.0, ronco = "",
		volume = 1.0, brilho = 1.0, modelo = "EscapeDore", forca = 4.322, folga = 1.3274},
	{nome = "Dore + módulo Althon", info = "Pipoca no corte e na reduzida: tiros graves", vel = 158.0, ronco = "res://sons/althon_grave.ogg",
		volume = 1.0, brilho = 0.8, modelo = "EscapeDore", forca = 4.595, folga = 1.3059, so_no_corte = true, pops = 1.0, tiro = 1.8},
]

## Motos da garagem. cc acima de 400: sem superman (a final é sentado). As que não são a CG vêm de
## modelos/motos/<nome>.glb e .json (tools/motos_jogador.py: eixos, rodas, eixo da direção e manoplas); aqui ficam só
## o que o modelo não diz: onde senta (quadril), onde vão os pés e o painel. fixo: o escape não troca na garagem.
## escapes: vel (km/h máximos), zero_cem (s, dá a força), ronco gravado (ou "": só o sintetizado), volume e brilho.
## explosoes: em que ponto do ciclo (2 voltas do virabrequim) cada cilindro explode; rpm: lenta e corte.
## O caminhão tem volume 0: o ronco dele é gravado (scripts/caminhao.gd).
## timbre (motor sintetizado): [quão rápido cada explosão some, quantas oscilações ela tem, chiado, força de cada cilindro]:
## cada moto de vários cilindros soa diferente. agacha: quanto o piloto se abaixa com a velocidade (1 = como na CG; nas
## grandes, menos, pra câmera não descer atrás da carenagem); olho: câmera de 1ª pessoa mais alta (m);
## visor: o visor do painel do próprio modelo, onde aparecem km/h e marcha (só os números, sem caixa por cima):
## [centro, normal, largura e altura (m)], medidos com raios por tools/painel_moto.gd; visor_corpo: ele é da carenagem,
## não vira com o guidão; visor_sem_marcha: só a velocidade; visor_por_cima: atrás de para-brisa escuro (H2R),
## os números são desenhados por cima. manopla: [meio da manopla esquerda, direção dela pra dentro] (a direita é espelhada).
## painel_lcd (GSX): km/h nos dígitos de LCD de 7 segmentos do próprio painel (peças 3D): o "0" do modelo sai e entram
## segmentos com o mesmo material, acesos conforme a velocidade; centro e normal do dígito na tela, tamanho dele e
## a distância de um dígito pro outro. painel_segmentos (R15): os 7 segmentos que já vêm no painel (ver
## _montar_segmentos): retângulos [unidade, dezena, centena, marcha] no plano da tela e o itálico. painel_imagem (Streetfighter): km/h e marcha redesenhados na própria imagem da
## tela (pixels do "0" e do "N" nela), com os dígitos de modelos/motos/ducati_digitos.png (tools/digitos_painel.py);
## na M4 GT3, no "000" e no "8" apagados da tela do painel (pasta e digitos: onde estão a imagem e os dígitos).
## preco: R$ de mercado: a FIPE (out-nov/2026, do ano/versão do modelo) mais o que a velocidade, a preparação (remap,
## escape) e o visual valem na rua (moto de 300 km/h não sai por menos de ~55 mil); sem_fipe: não tem FIPE (H2R de pista:
## importação; M4 GT3: 578 mil euros de fábrica). A garagem ordena e só mostra, não dá pra comprar.
## carro: vem de modelos/carros/<nome>.glb e .json (tools/carros_jogador.py: rodas, volante, olho do motorista e painel);
## vira pelo esterço das rodas da frente, sem inclinar; capota: km/h no quebra-molas a partir do qual capota;
## olho_carro: a câmera do motorista mais alta e mais pra frente que o olho calculado (pra ver a pista por cima do painel).
const MOTOS := {
	cg160 = {nome = "Honda CG 160", preco = 18500, manopla = [Vector3(-0.3070, 1.050, -0.2030), Vector3(0.955, 0, -0.295)], cc = 160, visor = [Vector3(-0.016, 1.023, -0.433), Vector3(0.0, 0.8, 0.6), Vector2(0.120, 0.040)], escapes = ESCAPES},
	bros = {nome = "Honda NXR Bros 150 (2003)", preco = 9500, manopla = [Vector3(-0.4070, 1.117, -0.2175), Vector3(0.987, 0, -0.160)], cc = 150, modelo = "bros", rpm = [1400.0, 8500.0], fixo = true,
		visor = [Vector3(-0.041, 1.052, -0.361), Vector3(0.074, 0.866, 0.495), Vector2(0.050, 0.045)], visor_sem_marcha = true, quadril = Vector3(0, 0.93, 0.18), pe = Vector3(0.17, 0.4, 0.08), escapes = [
		{nome = "Original", info = "De fábrica", vel = 132.0, zero_cem = 10.5, ronco = "", volume = 0.7, brilho = 0.6}]},
	africa = {nome = "Honda Africa Twin 1100", preco = 95000, manopla = [Vector3(-0.38, 1.125, -0.2), Vector3(0.96, 0, -0.28)], cc = 1084, modelo = "africa", rpm = [1300.0, 8000.0], explosoes = [0.0, 0.375], marchas = 6,
		visor = [Vector3(0.009, 1.209, -0.489), Vector3(0.0, 0.6, 0.8), Vector2(0.048, 0.041)], quadril = Vector3(0, 1.0, 0.22), pe = Vector3(0.18, 0.44, 0.1), agacha = 0.4, timbre = [3.5, 1.5, 0.7, [1.0, 0.85]], escapes = [
		{nome = "Original", info = "Bicilíndrico de fábrica", vel = 240.0, zero_cem = 3.6, ronco = "", volume = 0.7, brilho = 0.55},
		{nome = "Sem filtro", info = "Sem filtro de ar: ronco mais aberto", vel = 250.0, zero_cem = 3.4, ronco = "", volume = 0.95, brilho = 0.8}]},
	gsx = {nome = "Suzuki GSX 750", preco = 48000, manopla = [Vector3(-0.3420, 0.720, -0.4070), Vector3(0.868, 0, -0.497)], cc = 750, modelo = "gsx", rpm = [1300.0, 13000.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		quadril = Vector3(0, 0.98, 0.26), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.06,
		painel_lcd = {centro = Vector3(0.085, 0.9642, -0.6407), normal = Vector3(0, 0.693, 0.721), digito = Vector2(0.0157, 0.0181), passo = 0.0196, material = "renan__spec"}, timbre = [6.0, 2.2, 0.45, [1.0, 0.8, 0.95, 0.85]], escapes = [
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 270.0, zero_cem = 3.2, ronco = "", volume = 1.0, brilho = 1.0}]},
	z900 = {nome = "Kawasaki Z900", preco = 58000, manopla = [Vector3(-0.3255, 1.000, -0.3535), Vector3(0.965, 0, -0.263)], cc = 948, modelo = "z900", rpm = [1200.0, 11500.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(-0.007, 1.053, -0.415), Vector3(0.015, 0.514, 0.857), Vector2(0.112, 0.027)], tft = "z900", quadril = Vector3(0, 0.93, 0.2), pe = Vector3(0.17, 0.46, 0.14), curvar = 0.05, agacha = 0.3, olho = 0.04, timbre = [4.0, 1.6, 0.75, [1.0, 0.92, 0.7, 0.9]], escapes = [
		# backup do ronco antigo (só o sintetizado), pra voltar: troque a linha de baixo por esta
		#{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 264.0, zero_cem = 3.0, ronco = "", volume = 1.0, brilho = 1.0}]},
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 264.0, zero_cem = 3.0, ronco = "res://sons/z900.ogg", volume = 1.0, brilho = 1.0,
			ronco_leve = "res://sons/z900_leve.ogg"}]}, # tools/som_xj6.py: forte no acelerador cheio, leve andando de boa
	mt09 = {nome = "Yamaha MT-09 SP", preco = 68000, manopla = [Vector3(-0.3930, 0.985, -0.2825), Vector3(0.951, 0, -0.309)], cc = 890, modelo = "mt09", rpm = [1200.0, 11000.0], explosoes = [0.0, 0.3333, 0.6667], marchas = 6, fixo = true,
		visor = [Vector3(-0.016, 1.048, -0.4655), Vector3(0.0, 0.63, 0.777), Vector2(0.158, 0.086)], tft = "mt09", quadril = Vector3(0, 0.95, 0.2), pe = Vector3(0.17, 0.46, 0.14), curvar = 0.1, agacha = 0.3, timbre = [4.5, 1.8, 0.6, [1.0, 0.9, 0.8]], escapes = [
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 256.0, zero_cem = 3.0, ronco = "", volume = 1.0, brilho = 1.0}]},
	xj6 = {nome = "Yamaha XJ6F", olho_atras = 0.12, preco = 36000, manopla = [Vector3(-0.3900, 0.750, -0.5750), Vector3(1.000, 0, 0.000)], cc = 600, modelo = "xj6", rpm = [1300.0, 12000.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(-0.044, 1.042, -0.631), Vector3(0.05, 0.755, 0.653), Vector2(0.080, 0.036)], visor_corpo = true, quadril = Vector3(0, 0.95, 0.2), pe = Vector3(0.17, 0.44, 0.12), curvar = 0.05, agacha = 0.3, olho = 0.07, timbre = [7.0, 2.6, 0.35, [1.0, 0.96, 0.9, 0.98]], escapes = [
		# backup do ronco antigo (só o sintetizado), pra voltar: troque a linha de baixo por esta
		# {nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 231.0, zero_cem = 3.8, ronco = "", volume = 1.0, brilho = 1.0}]},
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 231.0, zero_cem = 3.8, ronco = "res://sons/xj6.ogg", volume = 1.0, brilho = 1.0}]}, # tools/som_xj6.py
	ducati = {nome = "Ducati Streetfighter V4 S", preco = 125000, manopla = [Vector3(-0.3710, 1.035, -0.3940), Vector3(0.887, 0, -0.461)], cc = 1103, modelo = "ducati", rpm = [1300.0, 14500.0], explosoes = [0.0, 0.125, 0.4028, 0.5278], marchas = 6, fixo = true,
		painel_na_direcao = [5, 6], painel_imagem = {textura = "ducati_Image_4.jpg", tela = Rect2i(40, 22, 183, 108), vel = Rect2i(68, 63, 17, 24), marcha = Rect2i(157, 60, 26, 31), fundo = Color8(153, 153, 153)}, quadril = Vector3(0, 0.98, 0.22), pe = Vector3(0.17, 0.48, 0.16), curvar = 0.05, agacha = 0.3, olho = 0.07, timbre = [3.2, 1.3, 0.9, [1.0, 0.7, 1.0, 0.75]], escapes = [
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 299.0, zero_cem = 2.8, ronco = "", volume = 1.0, brilho = 1.0}]},
	s1000rr = {nome = "BMW S 1000 RR", preco = 92000, manopla = [Vector3(-0.3410, 0.885, -0.3980), Vector3(0.920, 0, -0.390)], cc = 999, modelo = "s1000rr", rpm = [1300.0, 14600.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(0.015, 0.960, -0.584), Vector3(0.0, 0.565, 0.825), Vector2(0.143, 0.060)], visor_corpo = true, tft = true, quadril = Vector3(0, 0.95, 0.24), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [5.0, 1.8, 0.85, [1.0, 0.75, 1.0, 0.7]], escapes = [ # backup do timbre antes do grave: [5.0, 2.4, 1.1, [1.0, 0.75, 1.0, 0.7]]
		# backup antes do grave: volume = 1.45, brilho = 1.0 (e a lenta a 0.7 em _encher_som)
		{nome = "Escape direto", info = "Sem miolo: a moto mais barulhenta do jogo", vel = 312.0, zero_cem = 2.6, ronco = "", volume = 1.25, brilho = 0.85,
			lenta = "res://sons/s1000rr_lenta.ogg"}]}, # lenta fria gravada (tools/som_s1000rr.py)
	gs = {nome = "BMW R 1200 GS Adventure", preco = 60000, manopla = [Vector3(-0.4385, 1.066, -0.2445), Vector3(0.912, 0, -0.410)], cc = 1170, modelo = "gs", rpm = [1150.0, 9000.0], explosoes = [0.0, 0.5], marchas = 6, fixo = true,
		visor = [Vector3(-0.011, 1.137, -0.519), Vector3(0.001, 0.607, 0.795), Vector2(0.098, 0.071)], visor_corpo = true, quadril = Vector3(0, 1.02, 0.22), pe = Vector3(0.18, 0.46, 0.1), agacha = 0.4, timbre = [2.6, 1.1, 0.8, [1.0, 0.95]], escapes = [
		{nome = "Original", info = "Boxer de fábrica", vel = 215.0, zero_cem = 3.6, ronco = "", volume = 0.8, brilho = 0.6}]},
	twister = {nome = "Honda CB 300F Twister", preco = 26500, manopla = [Vector3(-0.3805, 0.995, -0.3155), Vector3(0.900, 0, -0.440)], cc = 293, modelo = "twister", rpm = [1400.0, 9500.0], marchas = 6, ganho_superman = 0.053,
		visor = [Vector3(-0.007, 0.995, -0.412), Vector3(-0.01, 0.299, 0.954), Vector2(0.104, 0.030)], quadril = Vector3(0, 0.9, 0.2), pe = Vector3(0.17, 0.42, 0.1), escapes = [
		{nome = "Original", info = "Silencioso, de fábrica", vel = 159.0, zero_cem = 7.5, ronco = "res://sons/original.ogg", volume = 0.45, brilho = 0.55},
		{nome = "Sem filtro", info = "Sem filtro de ar: um tiquinho mais forte", vel = 161.0, zero_cem = 7.3, ronco = "res://sons/sem_filtro.ogg", volume = 0.8, brilho = 0.85}]},
	cbr1000 = {nome = "Honda CBR 1000RR-R Fireblade SP", preco = 165000, manopla = [Vector3(-0.3445, 0.777, -0.4155), Vector3(0.915, 0, -0.404)], cc = 999, modelo = "cbr1000", rpm = [1300.0, 14500.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(-0.009, 0.942, -0.568), Vector3(0.0, 0.795, 0.607), Vector2(0.115, 0.054)], visor_corpo = true, tft = "redondo", quadril = Vector3(0, 0.95, 0.26), pe = Vector3(0.17, 0.5, 0.22), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [5.5, 2.3, 0.6, [1.0, 0.9, 0.95, 0.88]], escapes = [
		# backup do ronco antigo (só o sintetizado), pra voltar: troque a linha de baixo por esta
		#{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 343.0, zero_cem = 2.5, ronco = "", volume = 1.1, brilho = 1.0}]},
		{nome = "Esportivo", info = "Escape esportivo de fábrica", vel = 343.0, zero_cem = 2.5, ronco = "res://sons/cbr1000.ogg", volume = 1.1, brilho = 1.0}]}, # tools/som_xj6.py
	h2r = {nome = "Kawasaki Ninja H2R", olho_atras = 0.04, preco = 380000, sem_fipe = true, manopla = [Vector3(-0.3440, 0.844, -0.3895), Vector3(0.911, 0, -0.412)], cc = 998, modelo = "h2r", rpm = [1300.0, 14000.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(0.036, 0.923, -0.607), Vector3(0.0, 0.513, 0.859), Vector2(0.103, 0.052)], visor_corpo = true, visor_por_cima = true, quadril = Vector3(0, 0.95, 0.24), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [4.5, 2.0, 0.8, [1.0, 0.85, 0.95, 0.8]],
		assobio = 1.0, nervosa = 1.0, escapes = [
		{nome = "Supercharger", info = "Compressor assobiando: a mais rápida e a mais difícil", vel = 402.0, zero_cem = 2.3, ronco = "", volume = 1.2, brilho = 1.0}]},
	zx10r = {nome = "Kawasaki Ninja ZX-10R (remap)", preco = 58000, manopla = [Vector3(-0.3275, 0.852, -0.3610), Vector3(0.900, 0, -0.435)], cc = 998, modelo = "zx10r", rpm = [1300.0, 13500.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(-0.011, 0.968, -0.627), Vector3(0.0, 0.479, 0.878), Vector2(0.100, 0.040)], visor_corpo = true, quadril = Vector3(0, 0.95, 0.24), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [3.0, 1.2, 1.4, [1.0, 0.6, 1.1, 0.55]], escapes = [
		# backup do ronco antigo (só o sintetizado), pra voltar: troque a linha de baixo por esta
		#{nome = "Remapeada", info = "Sem limitador, ronco assustador", vel = 305.0, zero_cem = 2.7, ronco = "", volume = 1.35, brilho = 1.0}]},
		{nome = "Remapeada", info = "Sem limitador, ronco assustador", vel = 305.0, zero_cem = 2.7, ronco = "res://sons/zx10r.ogg", volume = 1.1, brilho = 1.0}]}, # tools/som_xj6.py
	r15 = {nome = "Yamaha YZF-R15 V4", olho_atras = 0.19, superman = false, preco = 24000, manopla = [Vector3(-0.3111, 0.6977, -0.3950), Vector3(0.915, 0, -0.404)], cc = 155, modelo = "r15", rpm = [1400.0, 10500.0], marchas = 6, fixo = true,
		painel_segmentos = {centro = Vector3(0.000, 0.883, -0.535), normal = Vector3(-0.002, 0.612, 0.791), material = "black", inclina = 0.18,
			digitos = [Rect2(0.0156, -0.0219, 0.0219, 0.0207), Rect2(-0.0063, -0.0219, 0.0219, 0.0207), Rect2(-0.0138, -0.0219, 0.0069, 0.0207),
				Rect2(-0.0469, 0.0056, 0.0163, 0.0138)],
			giro = [Vector2(-0.075, -0.0057), Vector2(-0.037, -0.0057), Vector2(0.0, 0.0101), Vector2(0.046, 0.0101), Vector2(0.048, 0.012), Vector2(0.08, 0.012)]},
		quadril = Vector3(0, 0.92, 0.22), pe = Vector3(0.17, 0.46, 0.18), curvar = 0.1, agacha = 0.4, escapes = [
		{nome = "Original", info = "Monocilíndrica de 155 cc com VVA, sem superman", vel = 170.0, zero_cem = 11.5, ronco = "", volume = 0.8, brilho = 0.8}]},
	cbr600 = {nome = "Honda CBR 600RR", olho_atras = 0.09, preco = 72000, manopla = [Vector3(-0.2939, 0.8135, -0.4565), Vector3(0.915, 0, -0.404)], cc = 599, modelo = "cbr600", rpm = [1300.0, 15500.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(0.001, 0.923, -0.579), Vector3(-0.002, 0.407, 0.914), Vector2(0.108, 0.043)], visor_corpo = true, tft = "cbr", quadril = Vector3(0, 0.95, 0.24), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [6.0, 2.5, 0.6, [1.0, 0.9, 0.95, 0.88]], escapes = [
		{nome = "Original", info = "Quatro cilindros gritando a 15 mil giros", vel = 260.0, zero_cem = 3.2, ronco = "", volume = 1.0, brilho = 1.0}]},
	concept = {nome = "Honda Concept Adventure", preco = 52000, sem_fipe = true, manopla = [Vector3(-0.3420, 1.2118, -0.3330), Vector3(0.96, 0, -0.28)], cc = 471, modelo = "concept", rpm = [1300.0, 9000.0], explosoes = [0.0, 0.5], marchas = 6, fixo = true,
		visor = [Vector3(-0.041, 1.197, -0.529), Vector3(0.001, 0.506, 0.862), Vector2(0.052, 0.022)], visor_corpo = true,
		visor_lcd = {textura = ["concept_Image_7.jpg", "concept_lcd.jpg"], vel = Vector3(-0.0045, -0.005, 0.010), marcha = Vector3(-0.0022, -0.0063, 0.007)}, quadril = Vector3(0, 1.0, 0.22), pe = Vector3(0.18, 0.44, 0.1), agacha = 0.4, escapes = [
		{nome = "Original", info = "Bicilíndrica de trilha (protótipo)", vel = 180.0, zero_cem = 5.5, ronco = "", volume = 0.9, brilho = 0.7}]},
	motogp = {nome = "Ducati Desmosedici (MotoGP)", olho_atras = 0.04, garupa = false, preco = 1500000, sem_fipe = true, manopla = [Vector3(-0.2982, 0.7449, -0.5201), Vector3(0.915, 0, -0.404)], cc = 1000, modelo = "motogp", rpm = [1600.0, 18000.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		visor = [Vector3(-0.003, 0.897, -0.589), Vector3(0.000, 0.501, 0.865), Vector2(0.109, 0.043)], quadril = Vector3(0, 0.95, 0.26), pe = Vector3(0.17, 0.5, 0.22), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [3.5, 1.5, 1.2, [1.0, 0.7, 1.05, 0.6]],
		curva = 1.35, escapes = [
		{nome = "MotoGP", info = "De corrida: a mais forte no asfalto e a melhor nas curvas rápidas", vel = 380.0, zero_cem = 2.4, ronco = "", volume = 1.4, brilho = 1.0}]},
	zx6r = {nome = "Kawasaki Ninja ZX-6R 636 (remap)", preco = 62000, manopla = [Vector3(-0.2819, 0.8534, -0.4234), Vector3(0.915, 0, -0.404)], cc = 636, modelo = "zx6r", rpm = [1300.0, 16500.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		painel_imagem = {textura = "zx6r_Image_12.png", recorte = "zx6r_lcd.png", origem = Vector2i(3300, 3050), lado = 4096, digitos = "zx6r_digitos.png",
			espelho = true, elevar = 0.002, vel = Rect2i(235, 400, 120, 115), marcha = Rect2i(443, 576, 42, 58), fundo = Color8(167, 180, 170)}, quadril = Vector3(0, 0.95, 0.24), pe = Vector3(0.17, 0.48, 0.2), curvar = 0.1, agacha = 0.3, olho = 0.07, timbre = [5.5, 2.2, 0.9, [1.0, 0.8, 1.0, 0.75]], escapes = [
		{nome = "Remapeada", info = "636 cc sem limitador: grita até 16.500 giros", vel = 282.0, zero_cem = 3.1, ronco = "", volume = 1.2, brilho = 1.0}]},
	hilux = {nome = "Toyota Hilux 2.8 diesel", preco = 245000, cc = 2755, carro = true, visor = [Vector3(-0.375, 1.241, -0.853), Vector3(0.0, 0.208, 0.978), Vector2(0.120, 0.050)], modelo = "hilux", olho_carro = Vector3(0, -0.09, -0.26), rpm = [750.0, 4400.0], explosoes = [0.0, 0.25, 0.5, 0.75], marchas = 6, fixo = true,
		capota = 200.0, timbre = [1.6, 0.8, 1.6, [1.0, 0.9, 0.95, 0.85]], escapes = [
		{nome = "Original", info = "Turbodiesel com chip de potência", vel = 195.0, zero_cem = 9.0, ronco = "", volume = 0.8, brilho = 0.45}]},
	caminhao = {nome = "Caminhão Volvo FH (cavalo mecânico)", preco = 520000, cc = 12800, carro = true, modelo = "caminhao",
		visor = [Vector3(-0.55, 2.09, -3.08), Vector3(0.0, 0.6, 0.8), Vector2(0.3, 0.1)], rpm = [600.0, 2300.0],
		explosoes = [0.0, 0.1667, 0.3333, 0.5, 0.6667, 0.8333], marchas = 6, fixo = true, capota = 200.0,
		timbre = [8.0, 3.0, 0.35, [1.0, 0.93, 1.0, 0.9, 1.0, 0.96]], escapes = [
		{nome = "Original", info = "Seis em linha turbodiesel, 540 cv", vel = 189.0, zero_cem = 22.0, ronco = "", volume = 0.0, brilho = 1.3}]},
	m4 = {nome = "BMW M4 GT3 EVO", preco = 3600000, sem_fipe = true, cc = 2993, carro = true, modelo = "m4",
		painel_imagem = {pasta = "carros", textura = "m4_Image_35.jpg", digitos = "m4_digitos.png", vel = Rect2i(94, 443, 12, 16), marcha = Rect2i(81, 462, 12, 16), fundo = Color8(2, 0, 0), vira = true}, olho_carro = Vector3(0, -0.08, -0.2), rpm = [1500.0, 7500.0], explosoes = [0.0, 0.1667, 0.3333, 0.5, 0.6667, 0.8333], marchas = 6, fixo = true,
		capota = 200.0, timbre = [4.0, 1.7, 0.9, [1.0, 0.9, 0.95, 0.9, 1.0, 0.85]], escapes = [
		{nome = "Corrida", info = "Seis em linha biturbo de GT3", vel = 300.0, zero_cem = 3.0, ronco = "", volume = 1.2, brilho = 0.9}]},
}
const MARCHAS_6 := [0.33, 0.48, 0.61, 0.73, 0.86, 1.0] # 6 marchas: fração da final em que cada uma corta

var velocidade := 0.0
var marcha := 1
var rpm := RPM_LENTA
var grau := 0.0 # + roda da frente no ar, - roda de trás no ar
var grau_metros := 0.0 # distância do grau atual
var recorde_grau := 0.0
var primeira_pessoa := true
var na_terra := false
var caido := false
var risco := 0.0 # 0 a 1: perto de cair (o HUD avisa)
var mundo: Node # scripts/mapa.gd: altura do chão, asfalto, batidas (null na garagem)
var escape := 0 # índice em ESCAPES
var vel_max := 33.0 # m/s sentado; vem do escape
var limitando := false # motor batendo no corte de giro
var cambio_manual := false # opção do menu: o jogador troca as marchas
var remoto := false # moto de outro jogador (multijogador): só mostra o estado que chega pela rede
var _alvo: Array = [] # último estado recebido (remoto)
var _alvo_visto: Array = [] # pra saber quando chegou um novo (a idade conta dali)
var _alvo_idade := 0.0
var _marchas := MARCHAS.duplicate()
var _queima := true # a explosão deste ciclo acontece (no corte de giro, algumas falham)
var _superman := false
var _s := 0.0 # quanto está deitado (0 a 1)
var _inclinacao := 0.0
var _giro := 0.0 # velocidade da curva (rad/s)
var _rampa := 0.0 # inclinação do chão (+ subida)
var _angulo_guidao := 0.0
var _derrapando := 0.0 # tempo com a curva pedindo mais do que o pneu segura
var _ar := 0.0 # altura acima do chão (pulo do quebra-molas)
var _vy := 0.0 # velocidade vertical no pulo (m/s)
var _tranco := 0.0 # 1 logo depois de pular o quebra-molas rápido, some em ~1,3 s: a moto sacode sem cair
var _lombada_antes := 0.0 # quebra-molas embaixo da roda da frente no quadro anterior
var _chao_antes := 0.0 # altura do chão embaixo da roda de trás no quadro anterior
var _degrau := 0.0 # degrau pequeno do chão ainda sendo amortecido
var _desvio := 0.0 # quebra-molas acima de 100 km/h: pra que lado (e quanto) ela sai do rumo no ar e ao pousar
var _voo_pos := Vector3.ZERO # piloto lançado (Queda.VOO): o quadril no mundo
var _voo_vel := Vector3.ZERO
var _voo_ang := 0.0 # cambalhotas (rad) em volta do eixo de lado
var _voo_rumo := 0.0
var _voo_escala := Vector3.ONE
var raspando := 0 # joelho no chão: -1 esquerdo, 1 direito, 0 nenhum
var _tempo_queda := 0.0
var _tipo_queda := Queda.CURVA
var _lado_queda := 1.0
var _vel_queda := 0.0
var _livre := 6.0 # espaço livre na frente quando caiu (o piloto não atravessa parede)
var _carga := 0.0 # quanto o acelerador está aberto, suavizado
var _ronco_leve: AudioStreamPlayer # escape com ronco_leve (Z900): a gravação andando de boa, pro acelerador pouco aberto
var _cortando := false
var _blip := 0.0 # reduziu: s da aceleradinha que iguala o giro (o "vrá" da reduzida)
var _estalo := 0.0 # logo depois da reduzida: o escape pipoca
var _pipoco_agora := false
var _pop_falta := 0 # amostras até a próxima falhada do pop and bang
var _falha_resto := 0 # explosões que ainda vão falhar nesta falhada
var _reforco := 0 # explosões fortes depois da falhada (o combustível que sobrou estourando)
var _soltou := 0.0 # s de acelerador fechado com giro alto (pop and bang)
## Pop and bang de remap: 0 a 1, quanto o escape estoura e estala ao fechar o acelerador. Só as grandes (e a R15, que
## sai de fábrica com o mapa "quente" e é a baixa cilindrada mais remapeada daqui); as de rua fraquinho, as de pista forte.
const POPS := {zx10r = 1.0, zx6r = 0.9, ducati = 0.9, mt09 = 0.85, s1000rr = 0.8, motogp = 0.7, cbr1000 = 0.6, z900 = 0.6,
	h2r = 0.5, cbr600 = 0.5, r15 = 0.45, gsx = 0.35, xj6 = 0.3, gs = 0.3, africa = 0.25}
var _orbita := 0.0 # giro da câmera de 3ª pessoa em volta da moto (mouse no PC ou arrastando o dedo na tela)
var _olhar := Vector2.ZERO # 1ª pessoa no PC: giro livre da cabeça (x = rumo, y = cima/baixo)
var _cam_atraso := 0.0 # a câmera de 3ª pessoa demora um pouco pra acompanhar a virada (fica liso, não preso na moto)
var _rumo_antes := 0.0
var _corpo_lado := 0.0 # -1..1: quanto o piloto saiu do banco pro lado da curva
var _base_tp: Transform3D
var _pipoco := 0.0 # volume da gravação do módulo (sobe rápido ao cortar giro, some ao soltar)
var _fase := 0.0
var _fase_assobio := 0.0
var _filtro := 0.0 # passa-baixa da saída
var _r1a := 0.0 # as duas ressonâncias do escapamento: saída anterior (a) e a de antes (b) de cada uma
var _r1b := 0.0
var _r2a := 0.0
var _r2b := 0.0
var _pulso := 0 # amostras que faltam do pulso de pressão da explosão atual
var _amp_pulso := 0.0
var _choque := 0.0 # ruído da combustão, só no instante da explosão
var _cil_antes := -1
var _som: AudioStreamGeneratorPlayback
var _de_re := false # apertou o freio com a moto parada: pés no chão, empurrando pra trás enquanto segura
var _pes := 0.0 # 0 nas pedaleiras, 1 no chão (parado ou de ré)
var _passo := 0.0 # passada dos pés empurrando de ré
var _ronco_longe: AudioStreamPlayer3D # moto de outro jogador: o ronco dela, ouvido de onde ela está
var moto_nome := "cg160" # chave em MOTOS
var _moto: Dictionary = MOTOS.cg160
var _fumaca: CPUParticles3D
var _poeira: CPUParticles3D
var _sombra_blob: MeshInstance3D
var _rpm_lenta := RPM_LENTA
var _rpm_max := RPM_MAX
var _explosoes := [0.0]
var _eixo := EIXO_DIRECAO
var _cabeca := CABECA_DIRECAO
var _contato_tras := CONTATO_TRAS
var _contato_frente := CONTATO_FRENTE
var _tem_superman := true
var _partes_cg: Array[Node3D] = [] # peças da CG (escondidas quando é outra moto)
var _rodas_cg: Array[Node3D] = []
var _base_cg := {} # posições originais das mãos e da câmera na CG
var _pecas_modelo: Array[Node] = [] # peças da outra moto, postas no lugar das da CG
var ligada := true # motor ligado: desce, ele desliga; montou, tem que apertar o botão de ligar (tecla L)
var aviso_ligar := 0.0 # segundos restantes do aviso "Você deve ligar a moto antes" (HUD/Grau, lido em scripts/pontos.gd)
var parada := false # o jogador desceu (scripts/a_pe.gd): no descanso, sem piloto, sem ler os controles
var _quadril := Vector3(0, 0.86, 0.2) # onde o quadril do piloto fica (no banco), em Visual
var sem_gasolina := false # tanque vazio (scripts/gasolina.gd): o motor morre, só anda no embalo
var acelerador := 0.0 # quanto está acelerando (o consumo de gasolina sobe com ele)
var travada := false # no grid esperando a largada (scripts/corrida.gd): o motor ronca, mas não anda
var carro := false # modo carro (MOTOS[...].carro): sem inclinar, sem grau, sem superman, sem cair
var _ganho := GANHO_SUPERMAN
var _visor: Node3D # km/h e marcha em cima do visor do modelo
var _visor_vel: Label3D
var _visor_marcha: Label3D
var _tft: Array[MeshInstance3D] = [] # S 1000 RR: segmentos da barra de giro (scripts/moto.gd _montar_tft)
var _tft_cores: Array = [] # [apagado, azul, vermelho]; no redondo: [preto, vermelho]
var _ponteiro: Node3D # CBR 1000 (_montar_redondo)
var _olho := Vector3.ZERO # onde fica a câmera de 1ª pessoa na cabeça, antes do acerto
var ajuste := {mao = Vector3.ZERO, banco = Vector3.ZERO, painel = Vector3.ZERO} # desta moto (ver AJUSTE)
static var _bancos := {} # moto -> altura do banco embaixo do quadril (medida na malha uma vez)
var _lcd: Array = [] # GSX: por dígito (unidade, dezena, centena), {segmento: MeshInstance3D}
var _lcd_marcha := {} # R15: os segmentos do dígito da marcha
var _tela_img: Image # Streetfighter: a imagem da tela sem o "0" e o "N", e a que vai pra textura
var _tela_tex: ImageTexture
var _tela_brilho: ImageTexture # Ducati: a luz própria da tela (só o retângulo painel_imagem.tela)
var _brilho_img: Image
var _tela_digitos: Image
var _painel_mostrado := "" # o que o painel do modelo já mostra (só redesenha quando muda)
var _painel_espera := 0.0
var _cam_fp: Camera3D # câmera de 1ª pessoa: na cabeça do piloto, ou no banco do motorista do carro
var _rodas_frente: Array[Node3D] = [] # carro: as que esterçam
var _volante: Node3D
var _eixo_volante := Vector3.BACK
var _giro_rodas := 0.0 # carro: ângulo acumulado das rodas girando
var _rodando := 0.0 # carro: tempo ainda saindo de lado depois de bater
var _entre := 1.31 # entre-eixos (m): a rampa e a curva do carro
var _forca := 3.929 # aceleração: dv/dt = _forca * (1 - (v / (_folga * final))²)
var _folga := 1.3176

@onready var visual: Node3D = $Visual
@onready var direcao: Node3D = $Visual/Direcao
@onready var piloto: Node3D = $Visual/Piloto
@onready var maos: Array[Node3D] = [$Visual/Direcao/MaoE, $Visual/Direcao/MaoD]
@onready var camera_fp: Camera3D = $Visual/Piloto/Quadril/Tronco/Cabeca/CameraFP
@onready var camera_tp: Camera3D = $CameraTP
@onready var rodas: Array[Node3D] = [$Visual/Direcao/RodaFrente, $Visual/RodaTras]
@onready var faiscas: Array[CPUParticles3D] = [$Visual/Piloto/FaiscaE, $Visual/Piloto/FaiscaD]
@onready var ronco: AudioStreamPlayer = $Ronco


func _ready() -> void:
	if remoto:
		trocar_escape(0)
		ronco.stop()
		$Motor.stream = null
		set_process_unhandled_input(false)
		_ronco_longe = AudioStreamPlayer3D.new()
		_ronco_longe.unit_size = 7.0
		_ronco_longe.max_distance = 110.0
		_ronco_longe.volume_db = -4.0
		add_child(_ronco_longe)
		_trocar_ronco_longe()
		return
	var gerador := AudioStreamGenerator.new()
	gerador.mix_rate = TAXA_SOM
	gerador.buffer_length = 0.1
	$Motor.stream = gerador
	$Motor.play()
	_som = $Motor.get_stream_playback()
	var cfg := ConfigFile.new()
	cfg.load(GARAGEM)
	var escolhida: String = cfg.get_value("moto", "modelo", "cg160")
	trocar_moto(escolhida if tem(escolhida) else "cg160") # só anda na que comprou
	trocar_escape(cfg.get_value("moto", "escape_" + moto_nome, cfg.get_value("moto", "escape", 0) if moto_nome == "cg160" else 0))
	var opcoes := ConfigFile.new()
	opcoes.load(OPCOES)
	cambio_manual = opcoes.get_value("controle", "cambio", "auto") == "manual"
	_base_tp = camera_tp.transform
	_aplicar_camera()
	_criar_particulas()
	if preload("res://scripts/opcoes.gd").valor("sombras") == "nenhuma":
		_criar_sombra_blob() # sem sombra real (presets baixo/médio): mancha escura barata que assenta a moto no chão


## Sombra falsa: um quad radial escuro no chão (1 draw call), só para a moto do jogador.
func _criar_sombra_blob() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.0, 0.0, 0.0, 0.5))
	grad.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 48
	tex.height = 48
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color.WHITE
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var quad := QuadMesh.new()
	quad.size = Vector2(1.15, 2.35)
	quad.material = mat
	_sombra_blob = MeshInstance3D.new()
	_sombra_blob.name = "SombraBlob"
	_sombra_blob.mesh = quad
	_sombra_blob.rotation.x = -PI * 0.5
	_sombra_blob.position = Vector3(0.0, 0.045, 0.15)
	_sombra_blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sombra_blob.visible = false
	add_child(_sombra_blob)


## Fumaça leve do escape e poeira na terra: dois CPUParticles3D pequenos, sem luz nem textura em disco.
func _criar_particulas() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 32
	tex.height = 32
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.material = mat
	_fumaca = CPUParticles3D.new()
	_fumaca.name = "Fumaca"
	_fumaca.amount = 10
	_fumaca.lifetime = 0.7
	_fumaca.local_coords = false
	_fumaca.mesh = quad
	_fumaca.direction = Vector3(0.0, 0.45, 1.0)
	_fumaca.spread = 16.0
	_fumaca.gravity = Vector3(0.0, 0.35, 0.0)
	_fumaca.initial_velocity_min = 0.5
	_fumaca.initial_velocity_max = 1.1
	_fumaca.scale_amount_min = 0.07
	_fumaca.scale_amount_max = 0.16
	_fumaca.color = Color(0.8, 0.8, 0.82, 0.3)
	_fumaca.position = Vector3(0.21, 0.44, 0.74)
	_fumaca.emitting = false
	visual.add_child(_fumaca)
	_poeira = CPUParticles3D.new()
	_poeira.name = "Poeira"
	_poeira.amount = 8
	_poeira.lifetime = 0.55
	_poeira.local_coords = false
	_poeira.mesh = quad
	_poeira.direction = Vector3(0.0, 0.4, 1.0)
	_poeira.spread = 24.0
	_poeira.gravity = Vector3(0.0, 0.25, 0.0)
	_poeira.initial_velocity_min = 0.3
	_poeira.initial_velocity_max = 0.9
	_poeira.scale_amount_min = 0.14
	_poeira.scale_amount_max = 0.28
	_poeira.color = Color(0.72, 0.6, 0.45, 0.32)
	_poeira.position = Vector3(0.0, 0.1, 0.55)
	_poeira.emitting = false
	visual.add_child(_poeira)


func _atualizar_particulas(acel: float, cortando: bool) -> void:
	if _fumaca == null:
		return
	var na_moto := not carro and not caido
	if _sombra_blob != null:
		_sombra_blob.visible = not caido and not primeira_pessoa
	_fumaca.emitting = na_moto and ligada
	if _fumaca.emitting:
		_fumaca.speed_scale = 0.75 + 0.65 * acel
		var boca := visual.get_node_or_null("EscapeDore" if _esc().get("modelo", "") == "EscapeDore" and visual.get_node_or_null("EscapeDore") != null and visual.get_node("EscapeDore").visible else "EscapeOriginal")
		if boca != null:
			_fumaca.position = boca.position + Vector3(0.16, 0.36, 0.5)
	_poeira.emitting = na_moto and na_terra and absf(velocidade) > 4.0


## Se o jogador já comprou essa moto na garagem (a CG 160 todo mundo tem).
static func tem(nome: String) -> bool:
	if nome == "cg160" or GRATIS:
		return true
	var cfg := ConfigFile.new()
	cfg.load(GARAGEM)
	return cfg.get_value("dono", nome, false)


## Cavalaria (cv) original de cada uma.
const CV := {cg160 = 15, bros = 14, africa = 102, gsx = 92, z900 = 125, mt09 = 119, xj6 = 77, ducati = 208, s1000rr = 210,
	gs = 125, twister = 25, cbr1000 = 217, h2r = 310, zx10r = 213, r15 = 18, cbr600 = 120, concept = 48, motogp = 290,
	zx6r = 136, hilux = 224, caminhao = 540, m4 = 590}


## Cavalaria com o escape `i` (aproximada: cresce junto com a final que ele dá).
static func cv(nome: String, i := 0) -> int:
	var e: Array = MOTOS[nome].escapes
	return roundi(CV[nome] * e[i].vel / e[0].vel)


## km/h da final da moto (o escape mais rápido que ela tem).
static func final_kmh(nome: String) -> float:
	var f := 0.0
	for e: Dictionary in MOTOS[nome].escapes:
		f = maxf(f, e.vel)
	return f


func _escapes() -> Array:
	return _moto.escapes


func _esc() -> Dictionary:
	return _moto.escapes[escape]


## Troca a moto: a CG (160 ou 150, pintada) vem na cena; as outras são postas no lugar das peças dela.
func trocar_moto(nome: String) -> void:
	if not MOTOS.has(nome):
		nome = "cg160"
	moto_nome = nome
	_moto = MOTOS[nome]
	_ler_ajuste()
	if _partes_cg.is_empty(): # a primeira vez: guarda o que é da CG
		for n in visual.get_children():
			if n is MeshInstance3D or n.name in [&"RodaTras", &"EscapeOriginal", &"EscapeDore"]:
				_partes_cg.append(n)
		for n in direcao.get_children():
			if not n.name in [&"MaoE", &"MaoD"]:
				_partes_cg.append(n)
		_rodas_cg = rodas.duplicate()
		_base_cg = {maos = [maos[0].position, maos[1].position]}
	for n in _pecas_modelo:
		n.queue_free()
	_pecas_modelo.clear()
	if _visor:
		_visor.queue_free()
		_visor = null
	_lcd.clear()
	_tft.clear()
	_tft_cores = []
	_ponteiro = null
	_lcd_marcha = {}
	_tela_img = null
	_painel_mostrado = ""
	var cg: bool = not _moto.has("modelo")
	for n in _partes_cg:
		n.visible = cg
	_rpm_lenta = _moto.get("rpm", [RPM_LENTA, RPM_MAX])[0]
	_rpm_max = _moto.get("rpm", [RPM_LENTA, RPM_MAX])[1]
	_explosoes = _moto.get("explosoes", [0.0])
	carro = _moto.get("carro", false)
	_tem_superman = _moto.cc <= 400 and not carro and _moto.get("superman", true)
	_ganho = _moto.get("ganho_superman", GANHO_SUPERMAN)
	_cam_fp = camera_fp
	_rodas_frente.clear()
	_volante = null
	_entre = 1.31
	piloto.visible = not carro
	piloto.punho = 0.0 # troca de veículo (inclusive carro): punho normal, sem acelerador aberto
	for mao in maos:
		mao.visible = not carro
	if not _base_cg.has("tp"):
		_base_cg.tp = camera_tp.transform
	camera_tp.transform = Transform3D(Basis.looking_at(Vector3(0, -1.5, -7.5)), Vector3(0, 2.7, 7.6)) if carro else _base_cg.tp
	_base_tp = camera_tp.transform
	_marchas.resize(_moto.get("marchas", 5))
	if not _base_cg.has("olho"):
		_base_cg.olho = camera_fp.position
	_olho = _base_cg.olho + OLHO_ATRAS + Vector3(0, _moto.get("olho", 0.0), 0)
	camera_fp.position = _olho
	if cg:
		rodas = _rodas_cg.duplicate()
		_eixo = EIXO_DIRECAO
		_cabeca = CABECA_DIRECAO
		_contato_tras = CONTATO_TRAS
		_contato_frente = CONTATO_FRENTE
		raio_roda = 0.31
		for i in 2:
			maos[i].transform = Transform3D(Basis(), _base_cg.maos[i])
		_por_manoplas()
		_por_visor(_moto.visor)
		_sentar()
		_pintar_cg(_moto.get("cor", Color.TRANSPARENT))
		return
	var pasta := "carros" if carro else "motos"
	var dados: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://modelos/%s/%s.json" % [pasta, _moto.modelo]))
	var modelo: Node3D = load("res://modelos/%s/%s.glb" % [pasta, _moto.modelo]).instantiate()
	var mats := []
	for mi: MeshInstance3D in modelo.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			mats.append(mi.get_active_material(s))
	# tudo transparente é defeito da exportação (ZX-6R): na ordem de desenho, peças sumiam atrás das outras
	if mats.all(func(m) -> bool: return m is BaseMaterial3D and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED):
		for m: BaseMaterial3D in mats:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var novas := {}
	for parte in modelo.get_children():
		modelo.remove_child(parte)
		for n in [parte] + parte.find_children("*", "", true, false):
			n.owner = null # deixa de ser da cena do glb (senão o Godot avisa a cada peça)
		novas[String(parte.name)] = parte
		(direcao if parte.name in [&"Direcao", &"RodaFrente"] else visual).add_child(parte)
		_pecas_modelo.append(parte)
	modelo.free()
	var v3 := func(a: Array) -> Vector3: return Vector3(a[0], a[1], a[2])
	if carro:
		_montar_carro(novas, dados, v3)
		return
	if _moto.has("painel_na_direcao"):
		_pra_direcao(novas.Corpo, _moto.painel_na_direcao)
	rodas = [novas.RodaFrente, novas.RodaTras]
	_eixo = v3.call(dados.eixo_direcao).normalized()
	_cabeca = v3.call(dados.ponto_direcao)
	_contato_tras = Vector3(0, 0, dados.entre_eixos * 0.5)
	_contato_frente = Vector3(0, 0, -dados.entre_eixos * 0.5)
	raio_roda = dados.raio_tras
	for i in 2:
		maos[i].transform = Transform3D(Basis(), v3.call(dados.maos[i]))
	_por_manoplas()
	if _moto.has("painel_lcd"):
		_montar_lcd(novas.Corpo)
	elif _moto.has("painel_segmentos"):
		_montar_segmentos(novas.Corpo)
	elif _moto.has("painel_imagem"):
		_montar_tela_imagem()
	else:
		_por_visor(_moto.visor, _moto.get("visor_corpo", false))
	_sentar()


## Peças do painel que o modelo deixou no corpo (a tela da Streetfighter): superfícies `indices` da malha do corpo
## vão pra uma malha na direção, pra virar junto com o guidão.
func _pra_direcao(corpo: Node3D, indices: Array) -> void:
	var mi: MeshInstance3D = corpo if corpo is MeshInstance3D else corpo.find_children("*", "MeshInstance3D", true, false)[0]
	var velha: Mesh = mi.mesh
	var fica := ArrayMesh.new()
	var vai := ArrayMesh.new()
	for i in velha.get_surface_count():
		var destino := vai if i in indices else fica
		destino.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, velha.surface_get_arrays(i))
		destino.surface_set_material(destino.get_surface_count() - 1, velha.surface_get_material(i))
	mi.mesh = fica
	var painel := MeshInstance3D.new()
	painel.name = "PainelNaDirecao"
	painel.mesh = vai
	direcao.add_child(painel)
	painel.global_transform = mi.global_transform
	_pecas_modelo.append(painel)


## Carro: as peças ficam todas no corpo (a direção é das rodas da frente e do volante); câmera no banco do motorista
## e a velocidade no quadro de instrumentos dele.
func _montar_carro(novas: Dictionary, dados: Dictionary, v3: Callable) -> void:
	for nome in ["Direcao", "RodaFrente"]: # o que tinha ido pra direção da moto volta pro corpo
		if novas.has(nome):
			novas[nome].reparent(visual, false)
	rodas = [novas.RodaFE, novas.RodaFD, novas.RodaTE, novas.RodaTD]
	_rodas_frente = [novas.RodaFE, novas.RodaFD]
	_volante = novas.get("Volante") # o caminhão não tem (o modelo não tem cabine por dentro)
	if _volante:
		_eixo_volante = v3.call(dados.eixo_volante).normalized()
	_entre = dados.entre_eixos
	_eixo = Vector3.UP
	_cabeca = Vector3.ZERO
	_contato_tras = Vector3(0, 0, _entre * 0.5)
	_contato_frente = Vector3(0, 0, -_entre * 0.5)
	raio_roda = dados.raio
	var cam := Camera3D.new()
	cam.name = "CameraCarro"
	cam.position = v3.call(dados.olho) + _moto.get("olho_carro", Vector3.ZERO)
	cam.near = 0.03
	visual.add_child(cam)
	_pecas_modelo.append(cam)
	_cam_fp = cam
	if _moto.has("painel_imagem"): # nos dígitos apagados da própria tela do painel
		_montar_tela_imagem()
	else: # no quadro de instrumentos (medido no tools/carros_jogador.py, acertado à mão), deitado 12° pro motorista
		_por_visor(_moto.visor, true)


## Meio e ângulo das manoplas (MOTOS.manopla, lado esquerdo; o direito é espelhado), medidos nas fotos de cima de
## cada guidão (o ponto do .json da moto cai no manete): x da mão ao longo da manopla, apontando pra direita.
func _por_manoplas() -> void:
	if not _moto.has("manopla"):
		return
	var c: Vector3 = _moto.manopla[0]
	var u: Vector3 = (_moto.manopla[1] as Vector3).normalized()
	for i in 2:
		var espelho := Vector3(-1, 1, 1) if i == 1 else Vector3.ONE
		var eixo := u * Vector3(1, 1, -1) if i == 1 else u # espelhado no x: pra direita continua +x
		maos[i].transform = Transform3D(Basis(eixo, Vector3.UP, eixo.cross(Vector3.UP)), (c + ajuste.mao) * espelho)


## Senta o piloto em cima do banco desta moto: a altura vem da própria malha (o ponto mais alto do banco embaixo do
## quadril); pra frente/trás, pés e o quanto deita vêm de MOTOS.
func _sentar() -> void:
	var q: Vector3 = _moto.get("quadril", Vector3(0, 0.86, 0.2))
	if not _bancos.has(moto_nome):
		var banco := -INF
		for mi: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not mi.is_visible_in_tree() or piloto.is_ancestor_of(mi) or direcao.is_ancestor_of(mi):
				continue
			var xf := visual.global_transform.affine_inverse() * mi.global_transform
			for sup in mi.mesh.get_surface_count():
				for v: Vector3 in mi.mesh.surface_get_arrays(sup)[Mesh.ARRAY_VERTEX]:
					var p := xf * v
					if absf(p.x) < 0.05 and absf(p.z - q.z) < 0.03 and p.y < 1.05: # acima disso é farol/painel, não banco
						banco = maxf(banco, p.y)
		_bancos[moto_nome] = banco
	if _bancos[moto_nome] > 0.3:
		q.y = _bancos[moto_nome] + SENTADO
	_quadril = q
	piloto.ajustar(q - Vector3(0, 0.86, 0.2), _moto.get("pe", Vector3(0.15, 0.39, 0.1)), _moto.get("curvar", 0.0))


func _ler_ajuste() -> void:
	var meu := ConfigFile.new() # o que o jogador acertou no editor de ajuste (scripts/ajuste_editor.gd) vale por cima
	if EDITOR_AJUSTE: # sem o editor, vale só o AJUSTE do código (fixo pra todo mundo)
		meu.load("user://ajuste.cfg")
	for k: String in ajuste:
		ajuste[k] = meu.get_value(moto_nome, k, AJUSTE.get(moto_nome, {}).get(k, Vector3.ZERO))


## Números (km/h grande e a marcha do lado) deitados no visor do painel do modelo, claros com contorno escuro:
## dá pra ler qualquer que seja a cor do visor. v: [centro, normal, largura e altura]; no_corpo: não vira com o guidão.
func _por_visor(v: Array, no_corpo := false) -> void:
	var z: Vector3 = (v[1] as Vector3).normalized() # pra fora do visor, pro piloto
	var x := (Vector3.RIGHT - z * z.x).normalized()
	var tam: Vector2 = v[2]
	_visor = Node3D.new()
	_visor.basis = Basis(x, z.cross(x), z)
	_visor.position = v[0] + z * 0.003 + ajuste.painel
	(visual if no_corpo else direcao).add_child(_visor)
	# "199" tem que caber à esquerda da marcha: um dígito tem ~0,6 da altura de largura, e cabem 3 em 70% do visor
	var alto := minf(tam.y * 0.8, tam.x * 0.7 / 1.8)
	_visor_vel = _numero(alto, Vector3(tam.x * 0.22, 0, 0))
	_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_visor_marcha = _numero(alto * 0.65, Vector3(tam.x * 0.27, -alto * 0.1, 0))
	_visor_marcha.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_visor_marcha.modulate = Color(0.55, 1.0, 0.55)
	_visor_marcha.visible = not _moto.get("visor_sem_marcha", false)
	if _moto.get("tft", false):
		_montar_tft(tam)
	if _moto.has("visor_lcd"): # Concept: no lugar dos números pintados na textura (apagados em concept_lcd.jpg), com a cara do LCD
		var l: Dictionary = _moto.visor_lcd
		for par: Array in [[_visor_vel, l.vel], [_visor_marcha, l.marcha]]:
			var n: Label3D = par[0]
			n.position = Vector3(par[1].x, par[1].y, 0)
			n.pixel_size = par[1].z / 64.0
			n.outline_size = 0
			n.modulate = Color(0.12, 0.17, 0.35)
		var original: Texture2D = load("res://modelos/motos/" + l.textura[0])
		var limpa: Texture2D = load("res://modelos/motos/" + l.textura[1])
		for mi: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(i) as StandardMaterial3D
				if mat and mat.albedo_texture and mat.albedo_texture.resource_path == original.resource_path:
					var copia: StandardMaterial3D = mat.duplicate()
					copia.albedo_texture = limpa
					mi.set_surface_override_material(i, copia)


## Tela TFT (S 1000 RR, como a de verdade): fundo escuro, km/h grande em cima à esquerda, marcha embaixo e a barra de
## giro azul subindo em curva pra direita (o fim é vermelho). No corte de giro a barra inteira pisca vermelha.
## tft = "cbr": a tela da Honda, clara, com o giro em arco por cima dos km/h (riscos pretos, fim vermelho).
func _montar_tft(tam: Vector2) -> void:
	if _moto.tft is String and _moto.tft == "redondo":
		_montar_redondo(tam)
		return
	var cbr: bool = _moto.tft is String and _moto.tft == "cbr"
	var z900: bool = _moto.tft is String and _moto.tft == "z900" # preta, giro branco subindo da esquerda, km/h grande à direita
	var mt09: bool = _moto.tft is String and _moto.tft == "mt09" # preta, giro laranja cheio (área) subindo, km/h no meio
	var fundo := MeshInstance3D.new()
	fundo.mesh = QuadMesh.new()
	fundo.mesh.size = tam
	fundo.material_override = _cor_tft(Color(0.82, 0.86, 0.85) if cbr else Color(0.015, 0.02, 0.03))
	fundo.position.z = -0.0008
	_visor.add_child(fundo)
	_tft_cores = [_cor_tft(Color(0.72, 0.75, 0.75)), _cor_tft(Color(0.08, 0.08, 0.1)), _cor_tft(Color(0.85, 0.1, 0.08))] if cbr \
		else [_cor_tft(Color(0.1, 0.12, 0.16)), _cor_tft(Color(0.92, 0.92, 0.95) if z900 else (Color(1.0, 0.5, 0.1) if mt09 else Color(0.15, 0.55, 1.0))), _cor_tft(Color(1.0, 0.15, 0.1))]
	# como na de verdade: sobe rápido no começo e vai deitando até a direita (e engrossa no caminho)
	var curva := func(t: float) -> Vector2: return Vector2(lerpf(-0.14, 0.46, t) * tam.x, lerpf(-0.4, 0.22, 1.0 - pow(1.0 - t, 2.2)) * tam.y)
	if mt09: # só o x conta (a altura é feita no laço): a tela toda de largura
		curva = func(t: float) -> Vector2: return Vector2(lerpf(-0.46, 0.46, t) * tam.x, 0.0)
	if z900: # do canto de baixo à esquerda, sobe e corre por cima até a direita
		curva = func(t: float) -> Vector2: return Vector2(lerpf(-0.36, 0.47, t) * tam.x, lerpf(-0.4, 0.34, 1.0 - pow(1.0 - t, 2.5)) * tam.y)
	if cbr: # do meio da esquerda, sobe e corre pela borda de cima
		curva = func(t: float) -> Vector2: return Vector2(lerpf(-0.36, 0.46, t) * tam.x, lerpf(-0.02, 0.4, 1.0 - pow(1.0 - t, 3.0)) * tam.y)
	var n := 28
	for i in n:
		var a: Vector2 = curva.call(float(i) / n)
		var b: Vector2 = curva.call(float(i + 1) / n)
		var seg := MeshInstance3D.new()
		seg.mesh = QuadMesh.new()
		if mt09: # coluna cheia: de uma linha de baixo que sobe devagar até a curva (a faixa engrossa pra direita)
			var t := (i + 0.5) / n
			var cima := lerpf(-0.12, 0.42, 1.0 - pow(1.0 - t, 2.2)) * tam.y
			var baixo := lerpf(-0.16, 0.1, t) * tam.y
			seg.mesh.size = Vector2((b.x - a.x) * 0.82, cima - baixo)
			seg.position = Vector3((a.x + b.x) * 0.5, (cima + baixo) * 0.5, 0)
			_visor.add_child(seg)
			_tft.append(seg)
			continue
		seg.mesh.size = Vector2(a.distance_to(b) * 0.7, tam.y * 0.11) if cbr else Vector2(a.distance_to(b) * 1.02, tam.y * lerpf(0.06, 0.2, float(i) / n))
		seg.position = Vector3((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, 0)
		seg.rotation.z = (b - a).angle()
		_visor.add_child(seg)
		_tft.append(seg)
	_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_visor_vel.pixel_size = tam.y * 0.55 / 64.0
	_visor_vel.position = Vector3(-0.46 * tam.x, 0.18 * tam.y, 0)
	_visor_vel.outline_size = 0
	_visor_marcha.pixel_size = tam.y * 0.38 / 64.0
	_visor_marcha.position = Vector3(-0.44 * tam.x, -0.25 * tam.y, 0)
	_visor_marcha.outline_size = 0
	_visor_marcha.modulate = Color(0.85, 0.95, 1.0)
	if mt09: # km/h grande no meio embaixo da faixa, marcha à direita
		_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_visor_vel.pixel_size = tam.y * 0.42 / 64.0
		_visor_vel.position = Vector3(-0.05 * tam.x, -0.22 * tam.y, 0)
		_visor_vel.modulate = Color.WHITE
		_visor_marcha.pixel_size = tam.y * 0.3 / 64.0
		_visor_marcha.position = Vector3(0.3 * tam.x, -0.34 * tam.y, 0)
		_visor_marcha.modulate = Color.WHITE
		var un := _numero(tam.y * 0.08, Vector3(0.2 * tam.x, -0.3 * tam.y, 0))
		un.text = "km/h"
		un.outline_size = 0
	if z900: # marcha em cima à esquerda, km/h grande embaixo à direita
		_visor_marcha.pixel_size = tam.y * 0.6 / 64.0
		_visor_marcha.position = Vector3(-0.44 * tam.x, 0.1 * tam.y, 0)
		_visor_marcha.modulate = Color.WHITE
		_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_visor_vel.pixel_size = tam.y * 0.7 / 64.0
		_visor_vel.position = Vector3(0.38 * tam.x, -0.1 * tam.y, 0)
		_visor_vel.modulate = Color.WHITE
		var un := _numero(tam.y * 0.16, Vector3(0.44 * tam.x, -0.32 * tam.y, 0))
		un.text = "km/h"
		un.outline_size = 0
	if cbr: # km/h grande preto no meio, marcha à esquerda embaixo do começo do arco
		_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_visor_vel.pixel_size = tam.y * 0.6 / 64.0
		_visor_vel.position = Vector3(0.3 * tam.x, -0.1 * tam.y, 0)
		_visor_marcha.pixel_size = tam.y * 0.32 / 64.0
		_visor_marcha.position = Vector3(-0.38 * tam.x, -0.22 * tam.y, 0)
		for l in [_visor_vel, _visor_marcha]: l.modulate = Color(0.05, 0.05, 0.07)
		var un := _numero(tam.y * 0.13, Vector3(0.4 * tam.x, -0.26 * tam.y, 0))
		un.text = "km/h"
		un.outline_size = 0
		un.modulate = Color(0.1, 0.1, 0.12)


## tft = "redondo" (CBR 1000RR-R): conta-giros redondo branco à esquerda com ponteiro vermelho e a faixa vermelha no
## fim, marcha no miolo, km/h grande à direita. No corte a escala inteira pisca vermelha.
func _montar_redondo(tam: Vector2) -> void:
	var quad := func(tamanho: Vector2, cor: Color, onde: Vector3, pai: Node3D) -> MeshInstance3D:
		var q := MeshInstance3D.new()
		q.mesh = QuadMesh.new()
		q.mesh.size = tamanho
		q.material_override = _cor_tft(cor)
		q.position = onde
		pai.add_child(q)
		return q
	quad.call(tam, Color(0.03, 0.035, 0.045), Vector3(0, 0, -0.0012), _visor)
	var c := Vector3(-0.27 * tam.x, 0, 0)
	var raio := tam.y * 0.44
	var disco := MeshInstance3D.new() # o mostrador branco
	disco.mesh = CylinderMesh.new()
	disco.mesh.top_radius = raio
	disco.mesh.bottom_radius = raio
	disco.mesh.height = 0.0001
	disco.material_override = _cor_tft(Color(0.92, 0.93, 0.94))
	disco.position = c + Vector3(0, 0, -0.0008)
	disco.rotation.x = PI / 2
	_visor.add_child(disco)
	quad.call(Vector2(0.4 * tam.x, 0.7 * tam.y), Color(0.92, 0.93, 0.94), Vector3(0.24 * tam.x, -0.05 * tam.y, -0.0008), _visor) # fundo do km/h
	_tft_cores = [_cor_tft(Color(0.15, 0.15, 0.18)), _cor_tft(Color(0.85, 0.12, 0.1))]
	var n := 36
	for i in n + 1:
		var a := _angulo_redondo(float(i) / n)
		var grande := i % 3 == 0
		var t: MeshInstance3D = quad.call(Vector2(raio * (0.2 if grande else 0.11), raio * 0.05), Color.WHITE, c + Vector3(cos(a), sin(a), 0) * raio * (0.85 if grande else 0.89), _visor)
		t.rotation.z = a
		_tft.append(t)
	_ponteiro = Node3D.new()
	_ponteiro.position = c
	_visor.add_child(_ponteiro)
	quad.call(Vector2(raio * 0.9, raio * 0.07), Color(0.9, 0.1, 0.08), Vector3(raio * 0.45, 0, 0.0002), _ponteiro)
	disco = disco.duplicate() # miolo branco com a marcha, por cima do ponteiro
	disco.mesh = disco.mesh.duplicate()
	disco.mesh.top_radius = raio * 0.32
	disco.mesh.bottom_radius = raio * 0.32
	disco.material_override = _cor_tft(Color(0.98, 0.98, 0.98))
	disco.position = c + Vector3(0, 0, 0.0004)
	_visor.add_child(disco)
	for l in [_visor_vel, _visor_marcha]:
		l.outline_size = 0
		l.modulate = Color(0.05, 0.05, 0.07)
	_visor_marcha.pixel_size = raio * 0.5 / 64.0
	_visor_marcha.position = c + Vector3(0, 0, 0.0008)
	_visor_vel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_visor_vel.pixel_size = tam.y * 0.42 / 64.0
	_visor_vel.position = Vector3(0.4 * tam.x, -0.02 * tam.y, 0)
	var un := _numero(tam.y * 0.1, Vector3(0.36 * tam.x, -0.3 * tam.y, 0))
	un.text = "km/h"
	un.outline_size = 0
	un.modulate = Color(0.1, 0.1, 0.12)


## do começo da escala (embaixo à esquerda) ao fim (embaixo à direita), passando por cima
func _angulo_redondo(t: float) -> float:
	return deg_to_rad(225.0 - 270.0 * t)


func _cor_tft(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _numero(altura: float, onde: Vector3) -> Label3D:
	var l := Label3D.new()
	l.font_size = 64
	l.outline_size = 10
	l.pixel_size = altura / 64.0
	l.modulate = Color(0.85, 0.95, 1.0)
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = onde
	l.double_sided = false
	l.shaded = false
	l.no_depth_test = _moto.get("visor_por_cima", false) # H2R: o visor fica atrás do para-brisa escuro
	_visor.add_child(l)
	return l


## km/h e marcha: no visor (números por cima), nos segmentos de LCD (GSX) ou na imagem da tela (Streetfighter).
func _atualizar_painel(delta: float, acel: float) -> void:
	var vel := str(mini(roundi(absf(velocidade) * 3.6), 999))
	var m := "R" if velocidade < -0.05 else ("N" if velocidade < 0.3 and acel == 0.0 else str(marcha))
	if _ponteiro: # CBR 1000: o ponteiro mostra o giro; a escala é preta com o fim vermelho e pisca vermelha no corte
		var giro := clampf((rpm - _rpm_lenta) / (_rpm_max - _rpm_lenta), 0.0, 1.0)
		_ponteiro.rotation.z = _angulo_redondo(giro)
		var piscando := limitando and Time.get_ticks_msec() / 70 % 2 == 0
		for i in _tft.size():
			_tft[i].material_override = _tft_cores[1 if piscando or i >= _tft.size() * 0.8 else 0]
	elif not _tft.is_empty():
		var acesos := roundi(clampf((rpm - _rpm_lenta) / (_rpm_max - _rpm_lenta), 0.0, 1.0) * _tft.size())
		var pisca := limitando and Time.get_ticks_msec() / 70 % 2 == 0
		for i in _tft.size():
			if _tft_cores.is_empty(): # LCD da R15: o traço do próprio modelo acende ou apaga; no corte, pisca tudo
				_tft[i].visible = i < acesos and not pisca
			else:
				_tft[i].material_override = _tft_cores[2 if pisca or (i < acesos and i >= _tft.size() - 4) else (1 if i < acesos else 0)]
	if _visor:
		_visor_vel.text = vel
		_visor_marcha.text = m
		return
	_painel_espera -= delta
	if vel + m == _painel_mostrado or _painel_espera > 0.0:
		return
	_painel_mostrado = vel + m
	if not _lcd.is_empty():
		for d in _lcd.size():
			var c := vel[vel.length() - 1 - d] if d < vel.length() else ""
			for seg: String in _lcd[d]:
				_lcd[d][seg].visible = seg in SEGMENTOS.get(c, "")
		for seg: String in _lcd_marcha:
			_lcd_marcha[seg].visible = seg in SEGMENTOS.get(m, "")
	elif _tela_img:
		_painel_espera = 0.1 # a tela de verdade também atualiza umas 10 vezes por segundo: a textura não sobe a cada quadro
		_desenhar_tela(vel, m)


const SEGMENTOS := {"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc",
	"7": "abc", "8": "abcdefg", "9": "abcdfg", "N": "ceg", "R": "eg"} # n e r minúsculos, como no LCD de verdade


## GSX: tira o "0" de peças 3D do painel e põe no lugar 3 dígitos de 7 segmentos com o mesmo material.
func _montar_lcd(corpo: MeshInstance3D) -> void:
	var p: Dictionary = _moto.painel_lcd
	var n: Vector3 = (p.normal as Vector3).normalized()
	var u := (Vector3.RIGHT - n * n.x).normalized()
	var v := n.cross(u) # pra cima na tela
	var tam: Vector2 = p.digito
	var material: Material
	var malha := ArrayMesh.new()
	for i in corpo.mesh.get_surface_count():
		var arr := corpo.mesh.surface_get_arrays(i)
		var mat := corpo.mesh.surface_get_material(i)
		if mat and mat.resource_name == p.material:
			material = mat
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
			var fica := PackedInt32Array()
			for t in range(0, idx.size(), 3):
				var q: Vector3 = corpo.transform * ((vs[idx[t]] + vs[idx[t + 1]] + vs[idx[t + 2]]) / 3.0) - p.centro
				var em_v := q.dot(v)
				if absf(q.dot(u)) < tam.x * 0.5 + 0.003 and em_v < tam.y * 0.5 + 0.002 and em_v > -tam.y * 0.5 - 0.004 and absf(q.dot(n)) < 0.006:
					continue # triângulo do "0" que vem no modelo
				fica.append_array([idx[t], idx[t + 1], idx[t + 2]])
			arr[Mesh.ARRAY_INDEX] = fica
		malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		malha.surface_set_material(i, mat)
	corpo.mesh = malha
	var raiz := Node3D.new()
	raiz.transform = Transform3D(Basis(u, v, n), p.centro + n * 0.0012) # acima da tela rosa (ela não é bem plana)
	visual.add_child(raiz)
	_pecas_modelo.append(raiz)
	var t := tam.x * 0.2 # grossura do segmento
	var deitado := BoxMesh.new()
	deitado.size = Vector3(tam.x - t, t, 0.0015)
	var em_pe := BoxMesh.new()
	em_pe.size = Vector3(t, tam.y * 0.5 - t * 0.5, 0.0015)
	var onde := {a = Vector2(0, 0.5), g = Vector2(0, 0), d = Vector2(0, -0.5), f = Vector2(-0.5, 0.25), b = Vector2(0.5, 0.25),
		e = Vector2(-0.5, -0.25), c = Vector2(0.5, -0.25)}
	for d in 3: # unidade no lugar do "0", dezena e centena à esquerda
		var segs := {}
		for seg: String in onde:
			var mi := MeshInstance3D.new()
			mi.mesh = deitado if seg in "agd" else em_pe
			mi.material_override = material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var o: Vector2 = onde[seg]
			mi.position = Vector3(o.x * (tam.x - t) - d * p.passo, o.y * (tam.y - t), 0)
			raiz.add_child(mi)
			segs[seg] = mi
		_lcd.append(segs)


## R15: os dígitos de 7 segmentos que já vêm no painel (triângulos do material do LCD dentro de cada retângulo de
## p.digitos, no plano da tela) saem da malha e viram uma peça por segmento, acesa conforme a velocidade e a marcha.
## Cada segmento é um pedaço solto da malha; o meio dele (endireitado do itálico) diz qual dos 7 ele é.
func _montar_segmentos(corpo: MeshInstance3D) -> void:
	var p: Dictionary = _moto.painel_segmentos
	var n: Vector3 = (p.normal as Vector3).normalized()
	var u := (Vector3.RIGHT - n * n.x).normalized()
	var v := n.cross(u)
	var onde := {a = Vector2(0.5, 1), g = Vector2(0.5, 0.5), d = Vector2(0.5, 0), f = Vector2(0, 0.75), b = Vector2(1, 0.75),
		e = Vector2(0, 0.25), c = Vector2(1, 0.25)}
	var digitos: Array = p.digitos
	var pecas := [] # por dígito: {segmento: [PackedVector3Array vértices, normais, uvs]}
	for i in digitos.size() + 1: # + os traços do giro
		pecas.append({})
	var malha := ArrayMesh.new()
	for sup in corpo.mesh.get_surface_count():
		var arr := corpo.mesh.surface_get_arrays(sup)
		var mat := corpo.mesh.surface_get_material(sup)
		if mat and mat.resource_name == p.material:
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
			var fica := PackedInt32Array()
			var tris := [] # [dígito, índice do 1º vértice]
			var giro := {} # traço do giro (posição ao longo da barra) -> índices dos 1ºs vértices
			for t in range(0, idx.size(), 3):
				var q: Vector3 = corpo.transform * ((vs[idx[t]] + vs[idx[t + 1]] + vs[idx[t + 2]]) / 3.0) - p.centro
				var dentro := -1
				for i in digitos.size():
					if absf(q.dot(n)) < 0.02 and (digitos[i] as Rect2).has_point(Vector2(q.dot(u), q.dot(v))):
						dentro = i
				var traco := _traco_giro(p, Vector2(q.dot(u), q.dot(v))) if absf(q.dot(n)) < 0.02 else -1
				if traco >= 0 and dentro < 0:
					giro.get_or_add(traco, []).append(t)
				elif dentro < 0:
					fica.append_array([idx[t], idx[t + 1], idx[t + 2]])
				else:
					tris.append([dentro, t])
			arr[Mesh.ARRAY_INDEX] = fica
			for k: int in giro: # cada traço vira uma peça própria, pra acender com o giro
				var peca: Array = pecas[digitos.size()].get_or_add(k, [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), mat])
				for t: int in giro[k]:
					for w in 3:
						var j: int = idx[t + w]
						peca[0].append(vs[j])
						peca[1].append(arr[Mesh.ARRAY_NORMAL][j] if arr[Mesh.ARRAY_NORMAL] != null else n)
						peca[2].append(arr[Mesh.ARRAY_TEX_UV][j] if arr[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
			# pedaços soltos: triângulos que dividem vértice (pela posição) são do mesmo segmento
			var dono := {} # posição -> pedaço
			var pai := range(tris.size())
			var raiz := func(x: int) -> int:
				while pai[x] != x:
					x = pai[x]
				return x
			for k in tris.size():
				for w in 3:
					var chave := vs[idx[tris[k][1] + w]].snapped(Vector3.ONE * 0.00001)
					if dono.has(chave):
						pai[raiz.call(k)] = raiz.call(dono[chave])
					else:
						dono[chave] = k
			var grupos := {}
			for k in tris.size():
				grupos.get_or_add(raiz.call(k), []).append(k)
			for g: Array in grupos.values():
				var i: int = tris[g[0]][0]
				var r: Rect2 = digitos[i]
				var meio := Vector2.ZERO
				for k: int in g:
					var t: int = tris[k][1]
					var q: Vector3 = corpo.transform * ((vs[idx[t]] + vs[idx[t + 1]] + vs[idx[t + 2]]) / 3.0) - p.centro
					meio += Vector2(q.dot(u), q.dot(v)) / g.size()
				var y := (meio.y - r.position.y) / r.size.y
				var x: float = (meio.x - p.inclina * (meio.y - r.get_center().y) - r.position.x) / r.size.x
				var seg := "a"
				if r.size.x < r.size.y * 0.5: # só cabe o "1" (a centena): é o b em cima ou o c embaixo
					seg = "b" if y > 0.5 else "c"
				else:
					seg = _segmento_mais_perto(onde, Vector2(x, y))
				var peca: Array = pecas[i].get_or_add(seg, [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), mat])
				for k: int in g:
					for w in 3:
						var j: int = idx[tris[k][1] + w]
						peca[0].append(vs[j])
						peca[1].append(arr[Mesh.ARRAY_NORMAL][j] if arr[Mesh.ARRAY_NORMAL] != null else n)
						peca[2].append(arr[Mesh.ARRAY_TEX_UV][j] if arr[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
		malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		malha.surface_set_material(sup, mat)
	corpo.mesh = malha
	for i in pecas.size():
		var segs := {}
		var chaves: Array = pecas[i].keys()
		chaves.sort()
		for seg in chaves:
			var dados := []
			dados.resize(Mesh.ARRAY_MAX)
			dados[Mesh.ARRAY_VERTEX] = pecas[i][seg][0]
			dados[Mesh.ARRAY_NORMAL] = pecas[i][seg][1]
			dados[Mesh.ARRAY_TEX_UV] = pecas[i][seg][2]
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, dados)
			m.surface_set_material(0, pecas[i][seg][3])
			var mi := MeshInstance3D.new()
			mi.mesh = m
			mi.transform = corpo.transform
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			corpo.get_parent().add_child(mi)
			_pecas_modelo.append(mi)
			segs[seg] = mi
			if i == digitos.size():
				_tft.append(mi)
		if i == digitos.size():
			pass
		elif i < 3:
			_lcd.append(segs) # unidade, dezena, centena
		else:
			_lcd_marcha = segs


## R15: em que traço da barra de giro do LCD cai o ponto (-1: fora dela). A barra é a linha de baixo dos traços
## (painel_segmentos.giro), eles têm 5 mm de altura e 3,3 mm de um pro outro.
func _traco_giro(p: Dictionary, q: Vector2) -> int:
	if not p.has("giro"):
		return -1
	var linha: Array = p.giro
	for k in linha.size() - 1:
		var a: Vector2 = linha[k]
		var b: Vector2 = linha[k + 1]
		if q.x >= a.x and q.x < b.x:
			var baixo := lerpf(a.y, b.y, (q.x - a.x) / (b.x - a.x))
			return floori((q.x - (linha[0] as Vector2).x) / 0.0033) if q.y > baixo - 0.0022 and q.y < baixo + 0.006 else -1
	return -1


func _segmento_mais_perto(onde: Dictionary, q: Vector2) -> String:
	var seg := "a"
	for s2: String in onde:
		if (onde[s2] as Vector2).distance_to(q) < (onde[seg] as Vector2).distance_to(q):
			seg = s2
	return seg


## Streetfighter e M4: apaga os dígitos da imagem da tela; a cópia vai pra todas as peças que usam essa imagem.
func _montar_tela_imagem() -> void:
	var p: Dictionary = _moto.painel_imagem
	var pasta := "res://modelos/%s/" % p.get("pasta", "motos")
	var original: Texture2D = load(pasta + p.textura)
	if p.has("recorte"):
		_montar_recorte(p, pasta, original)
		return
	_tela_img = original.get_image()
	if _tela_img.is_compressed():
		_tela_img.decompress()
	_tela_img.clear_mipmaps() # senão de longe ainda aparecia o "0" antigo (mipmaps velhos)
	_tela_img.convert(Image.FORMAT_RGBA8)
	var fundo: Color = p.fundo
	if p.has("tela"): # Ducati: a foto da tela é cinza e lavada; mais contraste (fundo claro, números pretos) pra não ficar apagada
		var r := _tela_img.get_region(p.tela)
		r.adjust_bcs(1.0, 2.4, 1.3)
		_tela_img.blit_rect(r, Rect2i(Vector2i.ZERO, r.get_size()), p.tela.position)
		fundo = _tela_img.get_pixelv(p.vel.position + Vector2i(1, 1)) # o cinza do fundo depois do contraste
	_tela_img.fill_rect(_area_vel(p), fundo)
	_tela_img.fill_rect(p.marcha, fundo)
	_tela_tex = ImageTexture.create_from_image(_tela_img)
	_tela_brilho = null
	if p.has("tela"): # a tela acende (luz própria); o resto da textura (botões, carenagem) continua só pintado
		_brilho_img = Image.create(_tela_img.get_width(), _tela_img.get_height(), false, Image.FORMAT_RGBA8)
		_brilho_img.fill(Color.BLACK)
		_brilho_img.blit_rect(_tela_img, p.tela, p.tela.position)
		_tela_brilho = ImageTexture.create_from_image(_brilho_img)
	_tela_digitos = (load(pasta + p.get("digitos", "ducati_digitos.png")) as Texture2D).get_image()
	if _tela_digitos.is_compressed():
		_tela_digitos.decompress()
	_tela_digitos.convert(Image.FORMAT_RGBA8)
	if p.get("vira", false): # a tela da M4 está de cabeça pra baixo na imagem: os dígitos também
		var y := 0
		for alto: int in [p.vel.size.y, p.marcha.size.y]:
			var linha := _tela_digitos.get_region(Rect2i(0, y, _tela_digitos.get_width(), alto))
			linha.flip_y()
			_tela_digitos.blit_rect(linha, Rect2i(Vector2i.ZERO, linha.get_size()), Vector2i(0, y))
			y += alto
	for parte in _pecas_modelo:
		for mi: MeshInstance3D in [parte] + parte.find_children("*", "MeshInstance3D", true, false) if parte is MeshInstance3D else parte.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(i) as StandardMaterial3D
				if mat and mat.albedo_texture and mat.albedo_texture.resource_path == original.resource_path:
					var copia: StandardMaterial3D = mat.duplicate()
					copia.albedo_texture = _tela_tex
					if _tela_brilho:
						copia.emission_enabled = true
						copia.emission = Color.WHITE
						copia.emission_texture = _tela_brilho
						copia.emission_energy_multiplier = 0.25
					mi.set_surface_override_material(i, copia)


## ZX-6R: a tela está numa textura de adesivos de 4096 px (no jogo vai reduzida); os triângulos dela viram uma superfície
## à parte, com o recorte do LCD em resolução cheia (p.recorte, que começa em p.origem da textura de p.lado px).
func _montar_recorte(p: Dictionary, pasta: String, original: Texture2D) -> void:
	_tela_img = (load(pasta + p.recorte) as Texture2D).get_image()
	if _tela_img.is_compressed():
		_tela_img.decompress()
	_tela_img.clear_mipmaps()
	_tela_img.convert(Image.FORMAT_RGBA8)
	_tela_img.fill_rect(_area_vel(p), p.fundo)
	_tela_img.fill_rect(p.marcha, p.fundo)
	_tela_tex = ImageTexture.create_from_image(_tela_img)
	_tela_digitos = (load(pasta + p.digitos) as Texture2D).get_image()
	if _tela_digitos.is_compressed():
		_tela_digitos.decompress()
	_tela_digitos.convert(Image.FORMAT_RGBA8)
	var lado := float(p.lado)
	var o: Vector2 = Vector2(p.origem) / lado # o recorte em UV
	var t: Vector2 = Vector2(_tela_img.get_size()) / lado
	for parte in _pecas_modelo:
		for mi: MeshInstance3D in [parte] + parte.find_children("*", "MeshInstance3D", true, false) if parte is MeshInstance3D else parte.find_children("*", "MeshInstance3D", true, false):
			var malha := ArrayMesh.new()
			var achou := false
			for i in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(i)
				var mat := mi.mesh.surface_get_material(i)
				var std := mat as StandardMaterial3D
				if not (std and std.albedo_texture and std.albedo_texture.resource_path == original.resource_path):
					malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
					malha.surface_set_material(malha.get_surface_count() - 1, mat)
					continue
				var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(uv.size()))
				var fora := PackedInt32Array()
				var tela := PackedInt32Array()
				for k in range(0, idx.size(), 3): # triângulo com o meio dentro do recorte (menos 30 px de folga): é da tela
					var c: Vector2 = (uv[idx[k]] + uv[idx[k + 1]] + uv[idx[k + 2]]) / 3.0 - o
					var dentro := c.x > 30.0 / lado and c.y > 30.0 / lado and c.x < t.x - 30.0 / lado and c.y < t.y - 30.0 / lado
					(tela if dentro else fora).append_array([idx[k], idx[k + 1], idx[k + 2]])
				arr[Mesh.ARRAY_INDEX] = fora
				malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				malha.surface_set_material(malha.get_surface_count() - 1, mat)
				if tela.is_empty():
					continue
				achou = true
				arr[Mesh.ARRAY_INDEX] = tela
				if p.has("elevar"): # a tela fica afundada atrás da moldura do painel: sai um pouco pra fora (só ela)
					var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					for k in vs.size():
						vs[k] += ns[k] * float(p.elevar)
					arr[Mesh.ARRAY_VERTEX] = vs
				malha.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				var copia: StandardMaterial3D = std.duplicate()
				copia.albedo_texture = _tela_tex
				for prop in ["normal_texture", "roughness_texture", "metallic_texture", "emission_texture", "ao_texture"]:
					copia.set(prop, null) # mapas da textura grande: com o UV do recorte sairiam errados
				copia.normal_enabled = false
				copia.texture_repeat = false
				copia.cull_mode = BaseMaterial3D.CULL_DISABLED # o adesivo da tela veio com a face virada (no Sketchfab tudo é dos dois lados)
				copia.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # tela com luz de fundo (e a normal virada deixava ela preta)
				copia.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED # transparente, a tela sumia atrás da carenagem (ordem de desenho)
				copia.uv1_scale = Vector3(1.0 / t.x, 1.0 / t.y, 1.0)
				copia.uv1_offset = Vector3(-o.x / t.x, -o.y / t.y, 0.0)
				malha.surface_set_material(malha.get_surface_count() - 1, copia)
			if achou:
				mi.mesh = malha


## Onde vão até 3 dígitos da velocidade: o do "0" e mais dois à esquerda.
func _area_vel(p: Dictionary) -> Rect2i:
	var r: Rect2i = p.vel
	if p.get("espelho", false): # textura espelhada (ZX-6R): dezena e centena ficam à direita do "0"
		return Rect2i(r.position.x, r.position.y, r.size.x * 3, r.size.y)
	return Rect2i(r.position.x - 2 * r.size.x, r.position.y, r.size.x * 3, r.size.y)


func _desenhar_tela(vel: String, m: String) -> void:
	var p: Dictionary = _moto.painel_imagem
	var img := _tela_img.duplicate() as Image
	var r: Rect2i = p.vel
	for i in vel.length(): # alinhado à direita, terminando onde ficava o "0"
		var c := int(vel[vel.length() - 1 - i])
		img.blend_rect(_tela_digitos, Rect2i(c * r.size.x, 0, r.size.x, r.size.y), r.position + Vector2i(i * r.size.x * (1 if p.get("espelho", false) else -1), 0))
	var g: Rect2i = p.marcha
	img.blend_rect(_tela_digitos, Rect2i(maxi("RN123456".find(m), 0) * g.size.x, r.size.y, g.size.x, g.size.y), g.position)
	_tela_tex.update(img)
	if _tela_brilho:
		_brilho_img.blit_rect(img, p.tela, p.tela.position)
		_tela_brilho.update(_brilho_img)


## CG 150: a mesma moto da 160, na cor dela (as peças pintadas são as de material "tinta").
func _pintar_cg(cor: Color) -> void:
	for mi in visual.find_children("*", "MeshInstance3D", true, false):
		if not String(mi.name).contains("tinta"):
			continue
		if cor.a == 0.0:
			mi.material_override = null
		else:
			var m: StandardMaterial3D = (mi.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
			m.albedo_color = cor
			mi.material_override = m


func trocar_escape(i: int) -> void:
	escape = clampi(i, 0, _escapes().size() - 1)
	var e: Dictionary = _esc()
	var topo: float = e.vel / 3.6
	# com superman, a final é deitado; sem (motos grandes), sentado e abaixado
	vel_max = topo / (1.0 + (_ganho if _tem_superman else (0.0 if carro else 0.03)))
	for k in _marchas.size():
		_marchas[k] = (MARCHAS[k] / MARCHAS[-1] if _marchas.size() == 5 else MARCHAS_6[k]) * topo
	_folga = e.get("folga", 1.3)
	_forca = e.get("forca", 0.0)
	if not e.has("forca"): # força que dá o 0-100 pedido: t = c/(2F) ln((c+v)/(c-v)), com c = 1,3 x a final
		var c := _folga * topo
		_forca = c / (2.0 * e.zero_cem) * log((c + 27.78) / (c - 27.78))
	ronco.stream = load(e.ronco) if e.ronco != "" else (load(e.lenta) if e.has("lenta") else null)
	if ronco.stream:
		ronco.stream.loop = true
		ronco.volume_db = -80.0 # começa mudo: _encher_som acerta o volume (senão o loop gravado no corte toca alto no carregamento)
		ronco.play()
	if e.has("ronco_leve") and not remoto:
		if not _ronco_leve:
			_ronco_leve = AudioStreamPlayer.new()
			_ronco_leve.bus = ronco.bus
			add_child(_ronco_leve)
		_ronco_leve.stream = load(e.ronco_leve)
		_ronco_leve.stream.loop = true
		_ronco_leve.volume_db = -80.0
		_ronco_leve.play()
	elif _ronco_leve:
		_ronco_leve.stop()
	for nome in ["EscapeOriginal", "EscapeDore"]:
		visual.get_node(nome).visible = nome == e.get("modelo", "") and not _moto.has("modelo")


## Rodas girando com a velocidade; na moto o guidão vira em volta do eixo da direção, no carro as rodas da frente
## esterçam e o volante gira na coluna.
func _rodas_e_direcao(delta: float) -> void:
	if not carro:
		for roda in rodas:
			roda.rotate_x(-velocidade / raio_roda * delta)
		var giro_guidao := Basis(_eixo, _angulo_guidao)
		direcao.transform = Transform3D(giro_guidao, _cabeca - giro_guidao * _cabeca)
		return
	_giro_rodas = wrapf(_giro_rodas - velocidade / raio_roda * delta, -PI, PI)
	for roda in rodas:
		var esterco := _angulo_guidao if roda in _rodas_frente else 0.0
		roda.basis = Basis(Vector3.UP, esterco) * Basis(Vector3.RIGHT, _giro_rodas)
	if _volante:
		_volante.basis = Basis(_eixo_volante, _angulo_guidao * VOLTAS_VOLANTE)


## Desceu (true) ou subiu de novo: parada no descanso lateral, sem o piloto.
func estacionar(sim: bool) -> void:
	parada = sim
	if sim:
		piloto.punho = 0.0
		if mundo != null:
			ligada = false
	velocidade = 0.0
	_superman = false
	_s = 0.0
	mostrar_piloto(not sim)
	_inclinacao = 0.12 if sim and not carro else 0.0
	_pose_da_moto()
	if not sim:
		_aplicar_camera()


func mostrar_piloto(sim: bool) -> void:
	piloto.visible = sim
	for mao in maos:
		mao.visible = sim and not carro


## Dá pra ir alguém na garupa? (carro não; a MotoGP não tem banco atrás)
func tem_garupa() -> bool:
	return not carro and _moto.get("garupa", true)


## Onde fica o nó de quem vai na garupa (scripts/pessoa.gd sentado): atrás do piloto, um pouco mais alto.
func banco_garupa() -> Transform3D:
	var quadril := _quadril + Vector3(0, 0.0, 0.36)
	return visual.global_transform * Transform3D(Basis.IDENTITY, quadril - Vector3(0, preload("res://scripts/pessoa.gd").QUADRIL_SENTADO, 0))


## Estado pra mandar pros outros jogadores (scripts/rede.gd).
func estado() -> Array:
	var voo := [_voo_pos, _voo_rumo, _voo_ang] if caido and _tipo_queda == Queda.VOO else [] # piloto lançado: os outros veem voar
	return [position, rotation.y, _rampa, _inclinacao, grau, _angulo_guidao, velocidade, _s, escape, caido, moto_nome, voo]


## Moto de outro jogador: chega devagar no último estado recebido (a rede manda 20x por segundo).
func _seguir_rede(delta: float) -> void:
	if _alvo.is_empty():
		return
	var k := 1.0 - exp(-12.0 * delta)
	if not is_same(_alvo, _alvo_visto):
		_alvo_visto = _alvo
		_alvo_idade = 0.0
	_alvo_idade += delta
	# chega 20x por segundo: entre um e outro, continua andando na direção e velocidade que veio (sem ficar
	# atrás nem dar trancos); se parar de chegar, para de adivinhar depois de 0,25 s
	var previsto: Vector3 = _alvo[0] - Basis(Vector3.UP, _alvo[1]).z * float(_alvo[6]) * minf(_alvo_idade + 0.05, 0.25)
	if position.distance_to(previsto) > 15.0:
		position = previsto # caiu e voltou pra pista: pula
	position = position.lerp(previsto, k)
	rotation.y = lerp_angle(rotation.y, _alvo[1], k)
	_rampa = lerpf(_rampa, _alvo[2], k)
	_inclinacao = lerpf(_inclinacao, _alvo[3], k)
	grau = lerpf(grau, _alvo[4], k)
	_angulo_guidao = lerpf(_angulo_guidao, _alvo[5], k)
	velocidade = _alvo[6]
	_s = _alvo[7]
	if _alvo.size() > 10 and _alvo[10] != moto_nome:
		trocar_moto(_alvo[10])
		trocar_escape(int(_alvo[8]))
		_trocar_ronco_longe()
	if int(_alvo[8]) != escape:
		trocar_escape(int(_alvo[8]))
		ronco.stop()
		_trocar_ronco_longe()
	# ronco: giro pela velocidade e marcha (as gravações são no corte de giro)
	var m := _marchas.size() - 1
	for i in _marchas.size():
		if absf(velocidade) < _marchas[i]:
			m = i
			break
	_ronco_longe.pitch_scale = clampf(absf(velocidade) / _marchas[m], _rpm_lenta / _rpm_max, 1.0)
	_pes = move_toward(_pes, 1.0 if absf(velocidade) < 0.6 else 0.0, 4.0 * delta)
	_passo += absf(velocidade) * delta * 4.0 if velocidade < 0.0 else 0.0
	_pose_da_moto()
	_rodas_e_direcao(delta)
	var voo: Array = _alvo[11] if _alvo.size() > 11 and _alvo[11] is Array else []
	if not voo.is_empty() and not carro: # o outro bateu e voou: o boneco dele sai da moto e voa igual
		if not piloto.top_level:
			_voo_escala = piloto.global_transform.basis.get_scale()
			_voo_pos = voo[0]
			piloto.top_level = true
		_voo_pos = _voo_pos.lerp(voo[0], k)
		_voo_rumo = voo[1]
		_voo_ang = lerp_angle(_voo_ang, voo[2], k)
		_por_piloto_voando()
		piloto.posar(0.0, 0.0, true)
	elif not carro:
		if piloto.top_level:
			piloto.top_level = false
			piloto.transform = Transform3D()
		_corpo_lado = move_toward(_corpo_lado, clampf((absf(_inclinacao) - 0.1) / 0.35, 0.0, 1.0) * -signf(_inclinacao), 2.5 * delta)
		piloto.posar(smoothstep(11.0, 30.0, velocidade) * (1.0 - _s), _s, bool(_alvo[9]), _corpo_lado, _pes, _passo) # joga o corpo na curva como o local


func _trocar_ronco_longe() -> void:
	var arquivo: String = _esc().ronco
	if arquivo == "": # só sintetizado: o loop mais parecido (Dore e monocilíndricas: o mais grosso gravado)
		arquivo = "res://sons/africa.wav" if _explosoes.size() == 2 else ("res://sons/quatro.wav" if _explosoes.size() >= 3 else "res://sons/sem_filtro.ogg")
	_ronco_longe.stream = load(arquivo)
	if _ronco_longe.stream is AudioStreamOggVorbis: # os .wav já vêm em loop pela importação
		_ronco_longe.stream.loop = true
	_ronco_longe.play()


func _process(delta: float) -> void:
	if remoto:
		_seguir_rede(delta)
		return
	if parada:
		return
	aviso_ligar = maxf(aviso_ligar - delta, 0.0)
	if Input.is_action_just_pressed("camera"):
		primeira_pessoa = not primeira_pessoa
		_orbita = 0.0
		_olhar = Vector2.ZERO
		_aplicar_camera()
	if InputMap.has_action("ligar_moto") and Input.is_action_just_pressed("ligar_moto") and not caido:
		ligada = not ligada
		if ligada:
			aviso_ligar = 0.0
			rpm = _rpm_lenta * 1.8 # a partida: o giro sobe e cai pra lenta
	if mundo != null:
		_cam_atraso = clampf(_cam_atraso - wrapf(rotation.y - _rumo_antes, -PI, PI), -0.5, 0.5)
		_cam_atraso *= exp(-3.5 * delta)
		_rumo_antes = rotation.y
		camera_tp.transform = Transform3D(Basis(Vector3.UP, _orbita + _cam_atraso), Vector3.ZERO) * _base_tp
	# corte de giro: segurando o botão, a embreagem fica puxada e o motor sobe solto até o limite
	var cortando := Input.is_action_pressed("cortar_giro") and not caido
	_cortando = cortando
	if cambio_manual and not caido:
		if Input.is_action_just_pressed("marcha_cima"):
			marcha = mini(marcha + 1, _marchas.size())
		if Input.is_action_just_pressed("marcha_baixo") and marcha > 1 and velocidade < _marchas[marcha - 2] * 1.25:
			marcha -= 1 # passou um pouco do corte da de baixo: entra, o giro bate no limite e o motor segura a moto
			_reduziu()
	var acel := 0.0
	if mundo == null:
		pass # garagem: só o motor ligado
	elif caido:
		_cair(delta)
	else:
		if not ligada and aviso_ligar <= 0.0 and (Input.is_action_just_pressed("acelerar") or Input.get_action_strength("acelerar") > 0.0):
			aviso_ligar = 2.0
		acel = 0.0 if sem_gasolina or not ligada else Input.get_action_strength("acelerar")
		acelerador = acel
		if travada:
			velocidade = 0.0
		else:
			_pilotar(delta, 0.0 if cortando else acel)

	_rodas_e_direcao(delta)
	_atualizar_particulas(acel, cortando)

	# câmbio automático: primeira marcha cujo limite ainda não foi passado; giro proporcional à velocidade
	if not cambio_manual:
		var antes := marcha
		marcha = _marchas.size()
		for i in _marchas.size():
			if velocidade < _marchas[i]:
				marcha = i + 1
				break
		if marcha < antes and velocidade > 3.0 and (Input.get_action_strength("frear") > 0.0 or acel == 0.0):
			_reduziu() # freando ou de acelerador fechado: reduz com a aceleradinha e os pipocos
	var rpm_rodas := clampf(_rpm_max * velocidade / _marchas[marcha - 1], _rpm_lenta, _rpm_max)
	_blip -= delta
	_estalo -= delta
	_soltou = _soltou + delta if acel < 0.05 and not cortando and rpm > _rpm_max * 0.35 and velocidade > 5.0 else 0.0
	if cortando:
		rpm = move_toward(rpm, _rpm_max, 14000.0 * delta)
	elif _blip > 0.0: # aceleradinha da reduzida: o giro passa um pouco do das rodas e volta
		rpm = move_toward(rpm, minf(rpm_rodas * 1.12 + 500.0, _rpm_max), 30000.0 * delta)
	else:
		rpm = maxf(move_toward(rpm, rpm_rodas, 9000.0 * delta), rpm_rodas) # soltou: o giro cai até o das rodas
	limitando = rpm >= _rpm_max - 1.0 # 5ª no talo deitado, ou cortando giro
	_carga = lerpf(_carga, 1.0 if cortando or _blip > 0.12 else acel, 1.0 - exp(-10.0 * delta))
	if not ligada:
		rpm = 0.0
	_atualizar_painel(delta, acel)

	# câmeras: a cabeça compensa metade da inclinação; deitado, olha o painel e a pista por cima dele
	var rapidez := velocidade / vel_max
	var compensa_pitch := 0.0
	var compensa_altura := 0.0
	if _cam_fp == camera_fp and not caido:
		var deitado := 1.0 - _s
		var agachar_fp: float = smoothstep(11.0, 30.0, velocidade) * float(_moto.get("agacha", 1.0))
		var curvar_fp: float = _moto.get("curvar", 0.0)
		var esportiva_fp := clampf(curvar_fp / 0.1, 0.0, 1.0)
		var acelerando := maxf(piloto.mexer, 0.0) * deitado # frear levanta o tronco: não precisa compensar
		compensa_pitch = CAM_FP_MEXER_PITCH * acelerando + CAM_FP_AGACHAR_PITCH * agachar_fp * deitado + CAM_FP_CURVAR_PITCH * curvar_fp * deitado
		compensa_altura = CAM_FP_MEXER_ALTURA * acelerando + CAM_FP_AGACHAR_ALTURA * agachar_fp * deitado + CAM_FP_ESPORTIVA_ALTURA * esportiva_fp * deitado
	_cam_fp.rotation = Vector3(-0.09, 0, 0) if carro else Vector3(clampf(lerpf(-0.47, -0.18, _s) + compensa_pitch + _olhar.y, -1.05, 0.55), _olhar.x, -_inclinacao * 0.5)
	if _cam_fp == camera_fp: # a vista do piloto com o acerto do banco (o corpo fica sentado no banco de verdade)
		var vista: Vector3 = ajuste.banco + Vector3(0, 0, _moto.get("olho_atras", 0.0))
		camera_fp.position = _olho + camera_fp.get_parent().global_basis.inverse() * (visual.global_basis * (vista * (1.0 - _s) + Vector3(0, compensa_altura, 0))) # deitado: a vista vai com a cabeça até o painel
	_cam_fp.v_offset = (0.0015 + 0.002 * _carga) * (3.0 if na_terra else 1.0) * (0.4 if carro else 1.0) * sin(Time.get_ticks_msec() * rpm / 60000.0 * TAU) # motor tremendo
	var emocao := 1.0 if _moto.cc <= 300 and not carro else 0.6 # moto pequena: a sensação de velocidade compensa a falta dela
	_cam_fp.fov = lerpf(70.0, 82.0, rapidez) if carro else lerpf(80.0, 80.0 + 18.0 * emocao, rapidez)
	camera_tp.fov = lerpf(65.0, 65.0 + 22.0 * emocao, rapidez)
	var t := Time.get_ticks_msec() * 0.001 # vento batendo: a câmera treme com a velocidade (mais na moto pequena)
	var vento := smoothstep(0.35, 1.0, rapidez) * emocao
	camera_tp.v_offset = 0.035 * vento * sin(t * 23.0) * sin(t * 3.7)
	camera_tp.h_offset = 0.025 * vento * sin(t * 17.0 + 1.0) * sin(t * 2.3)
	_cam_fp.h_offset = 0.006 * vento * sin(t * 19.0) * sin(t * 2.9)
	_encher_som(delta)
	$Motor.volume_db = 0.0 if ligada else -80.0 # desligada: só o silêncio (o som continua sendo gerado, sem estalo ao ligar)
	if not ligada:
		ronco.volume_db = -80.0
		if _ronco_leve:
			_ronco_leve.volume_db = -80.0


func _reduziu() -> void:
	_blip = 0.22
	_estalo = 0.7


func _pilotar(delta: float, acel: float) -> void:
	if Input.is_action_just_pressed("superman") and _tem_superman: # moto grande (acima de 400 cc) não tem superman
		_superman = not _superman
	_s = move_toward(_s, 1.0 if _superman else 0.0, 2.5 * delta)

	# velocidade: quanto mais abaixado, menos resistência do ar; na terra, bem menos
	var frear := Input.get_action_strength("frear")
	var agachar: float = 0.0 if carro else smoothstep(11.0, 30.0, velocidade) * (1.0 - _s) * _moto.get("agacha", 1.0)
	# ré: apertou o freio com a moto parada; enquanto segurar, o piloto põe os pés no chão e empurra pra trás
	# no carro é como câmbio automático: parado e segurando o freio, já engata a ré (a moto precisa apertar de novo)
	var pede_re := Input.get_action_strength("frear") > 0.0 if carro else Input.is_action_just_pressed("frear")
	if pede_re and absf(velocidade) < 0.1 and _ar <= 0.0 and Input.get_action_strength("acelerar") == 0.0:
		_de_re = true
	if frear == 0.0 or acel > 0.0:
		_de_re = false
	if _de_re or velocidade < 0.0:
		var re := RE_CARRO if carro else RE_MAX # o carro dá ré no motor; a moto, empurrada com os pés
		var quer := -re * frear if _de_re else 0.0 # soltou ou acelerou: para de ré antes de ir pra frente
		velocidade = move_toward(velocidade, quer, (3.0 if carro else 1.0 if _de_re else 4.0) * delta)
		_passo += -velocidade * delta * 4.0
	else:
		var teto := vel_max * (1.0 + _ganho * _s + 0.03 * agachar) * (TERRA if na_terra else 1.0)
		var vel_lim := INF # só o corte de giro trava; a final é o ar segurando (abaixo)
		var antes := velocidade
		var e: Dictionary = _esc()
		var c: float = _folga * e.vel / 3.6
		# perto da final o ar cresce rápido (v^8): os últimos km/h demoram, e na descida passa um pouco
		var forca: float = acel * _forca * ((1.0 - pow(velocidade / c, 2.0)) - (1.0 - pow(teto / c, 2.0)) * pow(velocidade / teto, 8.0))
		var t := Time.get_ticks_msec() * 0.001 # rajadas de vento: no talo a velocidade não fica parada (uns 1 a 5 km/h)
		forca += (sin(t * 0.43) + 0.6 * sin(t * 1.17 + 2.0) + 0.4 * sin(t * 2.9 + 4.0)) * 0.35 * smoothstep(0.6, 0.95, velocidade / teto)
		if cambio_manual:
			var corte: float = _marchas[marcha - 1]
			if marcha > 1: # marcha alta em giro baixo: o motor quase não puxa (trocando no corte, puxa tudo)
				forca *= clampf(0.3 + 1.4 * velocidade / corte, 0.3, 1.0)
			vel_lim = minf(vel_lim, corte)
		velocidade += forca * delta
		if velocidade > vel_lim:
			velocidade = maxf(vel_lim, antes - (5.0 if cambio_manual and _estalo > -1.5 else 1.5) * delta) # reduzida: freio motor; saiu do superman, corte de giro ou desceu embalado: volta devagar
		var solto := atrito * (3.0 if na_terra else 1.0) if acel == 0.0 else 0.0
		velocidade -= (frear * freio + solto) * delta
		velocidade -= 9.8 * sin(_rampa) * 0.7 * delta # subida segura, descida embala
		velocidade = clampf(velocidade, 0.0, vel_max * (1.0 + _ganho) * 1.12) # descida longa embala além da final
	_pes = move_toward(_pes, 1.0 if absf(velocidade) < 0.6 or _de_re else 0.0, 4.0 * delta) # parado: pés no chão

	# grau: segurar pra trás vai empinando (mais rápido acelerando); soltar ou frear faz a frente descer.
	# RL (grau de frente): empurrar levanta a traseira freando. Passou do ponto, cai.
	var puxar := 0.0 if carro else Input.get_action_strength("grau_tras") * (1.0 - _s)
	var empurrar := 0.0 if carro else Input.get_action_strength("grau_frente")
	if grau > 0.0 or (puxar > 0.0 and velocidade > 3.0):
		# segurando, ela sobe até o ponto de equilíbrio e fica lá balançando (dá pra andar muito tempo de grau);
		# acelerando ela vai mais alto, perto de virar. Soltar desce; frear desce rápido.
		var balanco := 0.06 * sin(Time.get_ticks_msec() * 0.0023) * sin(Time.get_ticks_msec() * 0.0007 + 1.0)
		var alvo := (GRAU_EQUILIBRIO + 0.22 * acel + balanco) * puxar if velocidade > 3.0 else 0.0
		var rapidez := puxar * (0.5 + 0.9 * acel) if alvo > grau else 0.9 * (1.0 - puxar) + 0.3 + frear * 2.0
		grau = maxf(move_toward(grau, alvo, rapidez * delta), 0.0)
	elif grau < 0.0 or (empurrar > 0.0 and velocidade > 5.0):
		var sobe_rl := empurrar * 0.9 if velocidade > 1.0 else 0.0
		grau = minf(grau - (sobe_rl - (1.0 - empurrar) * 1.2) * delta, 0.0)
		velocidade = maxf(velocidade - freio * 0.6 * empurrar * delta, 0.0)
	var nervosa: float = _moto.get("nervosa", 0.0)
	if nervosa > 0.0 and acel > 0.7 and velocidade > 3.0 and velocidade < 35.0 and not _de_re:
		grau += 0.3 * nervosa * acel * delta # força demais: a frente sobe sozinha acelerando forte (segure com o RL)
	if grau > 0.17:
		grau_metros += velocidade * delta
	elif grau < 0.05:
		recorde_grau = maxf(recorde_grau, grau_metros)
		grau_metros = 0.0

	# curva: a moto vira de verdade; a inclinação vem da própria curva (tangente = velocidade * giro / g)
	var lado := Input.get_axis("esquerda", "direita")
	if carro:
		piloto.punho = 0.0 # carro não tem punho de acelerador (o piloto nem aparece)
		_dirigir(delta, lado, frear)
		return
	# o giro máximo é o que dá INCLINACAO_MAX nessa velocidade; deitado (superman) faz curva melhor e responde mais rápido
	var esportiva := not _tem_superman
	var pede := (0.72 if na_terra else (INCLINACAO_ESPORTIVA if esportiva else INCLINACAO_MAX)) + 0.08 * _s # na terra abre a curva em vez de deitar
	var curva := lerpf(1.0, _moto.get("curva", 1.0), smoothstep(20.0, 45.0, velocidade)) # MotoGP: fecha mais e entra mais rápido nas curvas de alta
	var giro_max := minf(giro_lento, 9.8 * tan(pede) * curva / maxf(velocidade, 1.0))
	var giro_alvo := -lado * giro_max * clampf(velocidade / 3.0, -0.5, 1.0) # de ré, a frente vai pro outro lado
	if _ar > 0.0:
		giro_alvo *= 0.15 # no ar, virar o guidão não faz a moto virar
	_giro = lerpf(_giro, giro_alvo, 1.0 - exp(-(5.0 + 4.0 * _s + (4.0 if esportiva else 0.0)) * (1.0 + 0.6 * nervosa) * curva * delta)) # esportiva: entra na curva mais rápido
	var balanco := nervosa * (0.015 if esportiva else 0.06) * smoothstep(120.0 / 3.6, 200.0 / 3.6, velocidade) * _sacudida(8.3) # a frente sacode só bem no alto
	rotation.y += (_giro + _desvio * _tranco + balanco) * delta # quebra-molas no alto: sai um pouco do rumo, suave
	var antes := position
	_andar(delta)
	var bico := position - basis.z * (0.75 if velocidade >= 0.0 else -1.0) # roda da frente (de ré, a rabeta)
	if mundo.bateu(bico.x, bico.z) or _varreu(antes, 0.75 if velocidade >= 0.0 else -1.0):
		if velocidade > 4.0:
			if mundo.transito != null: # se bateu numa moto do trânsito, ela cai também
				mundo.transito.derrubar_em(bico.x, bico.z, -basis.z)
			var num_carro: bool = mundo.transito != null and mundo.transito.bateu(bico.x, bico.z)
			_voar(-basis.z, velocidade, num_carro) # bateu de frente: o piloto voa por cima do guidão (do carro, por cima dele)
			velocidade = 0.0
			position += basis.z * 0.3 # quica pra trás
			return
		position += basis.z * 0.1 * (1.0 if velocidade >= 0.0 else -1.0) # devagar: só para
		velocidade = 0.0

	var aderencia := ADERENCIA_TERRA if na_terra else (ADERENCIA_ESPORTIVA if esportiva else ADERENCIA)
	var precisa := atan(velocidade * _giro / 9.8)
	precisa += signf(precisa) * frear * (0.1 if esportiva else 0.3) * smoothstep(0.5, 0.9, absf(precisa)) # frear deitado na curva desequilibra (esportiva: freio de pista, aguenta trail braking)
	_derrapando = _derrapando + delta if absf(precisa) > aderencia else maxf(_derrapando - delta, 0.0)
	var suave := 1.0 - exp(-6.0 * delta)
	_inclinacao = lerpf(_inclinacao, clampf(precisa, -aderencia - 0.1, aderencia + 0.1), suave)
	_angulo_guidao = lerpf(_angulo_guidao, -lado * lerpf(0.35, 0.04, clampf(velocidade / 8.0, 0.0, 1.0)), suave) # parado vira muito, rápido quase nada
	_inclinacao += _desvio * 0.5 * _tranco * delta * 6.0 # e deita um pouco pro lado que desviou (corrige sozinha)
	_angulo_guidao += _desvio * 0.3 * _tranco
	_tranco = maxf(_tranco - delta / 1.3, 0.0)
	_pose_da_moto()
	raspando = -int(signf(_inclinacao)) if absf(_inclinacao) > JOELHO and velocidade > 8.0 and _s < 0.5 else 0
	# sai do banco pra dentro da curva (como piloto de verdade: o corpo deita mais que a moto); vai e volta suave
	_corpo_lado = move_toward(_corpo_lado, clampf((absf(_inclinacao) - 0.1) / 0.35, 0.0, 1.0) * -signf(_inclinacao), 2.5 * delta)
	var joelho := _corpo_lado
	piloto.mexer = lerpf(piloto.mexer, acel - frear, 1.0 - exp(-4.0 * delta)) # acelerando abaixa, freando levanta
	piloto.empinado = maxf(grau, 0.0)
	# no pulo do quebra-molas (3ª pessoa) o piloto sai do banco: em pé nas pedaleiras, as mãos no guidão
	piloto.levantar = lerpf(piloto.levantar, 0.0 if primeira_pessoa else clampf(_ar * 0.45 + maxf(_vy, 0.0) * 0.03, 0.0, 0.24), 1.0 - exp(-12.0 * delta))
	piloto.punho = lerpf(piloto.punho, Input.get_action_strength("acelerar"), 1.0 - exp(-12.0 * delta)) # moto: gira o punho direito junto com o botão; soltou, volta ao normal
	piloto.posar(agachar, _s, false, joelho, _pes, _passo)
	for i in 2:
		faiscas[i].position = piloto.joelhos[i]
		faiscas[i].emitting = raspando == (i * 2 - 1)

	risco = maxf(clampf((grau - 1.3) / (GRAU_QUEDA - 1.3), 0.0, 1.0), maxf(clampf((-grau - 0.3) / (-RL_QUEDA - 0.3), 0.0, 1.0), _derrapando / (0.9 if esportiva else 0.5)))
	if grau > GRAU_QUEDA:
		_comecar_queda(Queda.GRAU)
	elif grau < RL_QUEDA:
		_comecar_queda(Queda.RL)
	elif _derrapando > (0.9 if esportiva else 0.5): # esportiva: dá tempo de corrigir a escorregada
		_comecar_queda(Queda.CURVA)


## Carro: o giro vem do esterço (bicicleta: v·tan(esterço)/entre-eixos), limitado pelo que o pneu segura de lado;
## a carroceria só rola um pouco na curva. Batendo em parede ou em outro veículo não capota: perde velocidade e sai
## rodando de lado por um tempo (moto do trânsito que ele acerta cai).
## Andou mais que a espessura de um muro no quadro: confere o caminho inteiro da ponta (`frente` m à frente do centro);
## bateu no meio, volta pra antes da parede. Senão, rápido, a moto pulava o muro sem bater.
func _varreu(antes: Vector3, frente: float) -> bool:
	var de := antes - basis.z * frente
	var ate := position - basis.z * frente
	var n := int(de.distance_to(ate) / 0.2)
	for k in range(1, n):
		var q := de.lerp(ate, float(k) / n)
		if mundo.bateu(q.x, q.z):
			position = antes.lerp(position, float(k - 1) / n)
			return true
	return false


func _dirigir(delta: float, lado: float, frear: float) -> void:
	var v := absf(velocidade)
	var aderencia := 0.55 if na_terra else 0.95 # g de lado
	var esterco_max := lerpf(ESTERCO, 0.07, clampf(v / 40.0, 0.0, 1.0)) # rápido, o volante pede pouco
	var giro_max := minf(v * tan(esterco_max) / _entre, 9.8 * aderencia / maxf(v, 1.0))
	var controle := 1.0 - clampf(_rodando, 0.0, 1.0) * 0.8 # rodando depois da batida, o volante quase não manda
	var giro_alvo := -lado * giro_max * signf(velocidade) * controle
	if _ar > 0.0:
		giro_alvo = 0.0 # no ar as rodas não seguram
	var k := 1.0 - exp(-(2.5 if _rodando > 0.0 else 6.0) * delta)
	_giro = lerpf(_giro, giro_alvo, k)
	_rodando = maxf(_rodando - delta, 0.0)
	rotation.y += _giro * delta
	var antes := position
	_andar(delta)
	_angulo_guidao = lerpf(_angulo_guidao, -lado * esterco_max, 1.0 - exp(-8.0 * delta))
	for lateral: float in [-0.75, 0.0, 0.75]: # para-choque: no meio e nos cantos
		var bico := position - basis.z * (_entre * 0.5 + 1.0) * (1.0 if velocidade >= 0.0 else -1.0) + basis.x * lateral
		if not mundo.bateu(bico.x, bico.z) and not (lateral == 0.0 and _varreu(antes, (_entre * 0.5 + 1.0) * signf(velocidade))):
			continue
		var veiculo: bool = mundo.transito != null and mundo.transito.bateu(bico.x, bico.z)
		if veiculo:
			mundo.transito.derrubar_em(bico.x, bico.z, -basis.z)
		if v > 6.0: # forte: quica pra trás e sai rodando pro lado da batida
			velocidade *= 0.55 if veiculo else -0.15
			_giro = (-signf(lateral) if lateral != 0.0 else (1.0 if randf() < 0.5 else -1.0)) * clampf(v / 12.0, 0.6, 2.2)
			_rodando = clampf(v / 20.0, 0.4, 1.6)
		else:
			velocidade = 0.0
		position += basis.z * 0.25 * (1.0 if velocidade >= 0.0 else -1.0)
		break
	var precisa := atan(velocidade * _giro / 9.8)
	_inclinacao = lerpf(_inclinacao, -precisa * 0.04, 1.0 - exp(-4.0 * delta)) # a carroceria rola pra fora da curva
	_derrapando = 0.0
	risco = 0.0
	raspando = 0
	_pose_da_moto()


## Anda pra frente e encaixa as rodas no chão (a altura embaixo de cada roda dá a rampa).
func _andar(delta: float) -> void:
	var frente := -basis.z
	position += frente * velocidade * delta
	position = mundo.limitar(position)
	var h_tras: float = mundo.altura(position.x - frente.x * _contato_tras.z, position.z - frente.z * _contato_tras.z)
	var h_frente: float = mundo.altura(position.x + frente.x * _contato_tras.z, position.z + frente.z * _contato_tras.z)
	_rampa = atan2(h_frente - h_tras, _entre)
	var lombada: float = mundo.lombada_em(position.x + frente.x * _contato_tras.z, position.z + frente.z * _contato_tras.z)
	if lombada > 0.03 and _lombada_antes <= 0.03 and _ar <= 0.0:
		_pular_lombada()
	_lombada_antes = lombada
	if _ar > 0.0 or _vy > 0.0:
		_vy -= 9.8 * delta
		_ar += _vy * delta
		_rampa += clampf(_vy * 0.05, -0.12, 0.15) # no ar: sobe de frente e desce de frente
		if _ar <= 0.0:
			_ar = 0.0
			_vy = 0.0
	# degrauzinho entre um pedaço de chão e outro (emenda de via, meio-fio): em vez de pular de uma vez (dava a
	# tremedeira), a diferença some em poucos quadros; ladeira não é afetada (só salto maior que a rampa explica)
	var salto := h_tras - _chao_antes
	if delta > 0.0 and absf(salto) > 0.05 + absf(velocidade) * delta * 0.35 and absf(salto) < 0.4:
		_degrau -= salto
	_degrau = move_toward(_degrau, 0.0, 2.5 * delta)
	_chao_antes = h_tras
	position.y = h_tras + _degrau + _ar
	na_terra = mundo.na_terra(position.x, position.z)


## Passou no quebra-molas: nunca cai (moto nem carro). Pula mais alto quanto mais rápido (estilo GTA: ~0,5 m a
## 60 km/h, ~1,5 m a 150); acima de 100 km/h perde um pouco o controle: sai do rumo e deita pro lado, suave, e corrige.
func _pular_lombada() -> void:
	var kmh := velocidade * 3.6
	var minimo := 15.0 if carro else 25.0
	if kmh <= minimo:
		return
	_vy = minf((0.3 if carro else 0.5) + (kmh - minimo) * (0.035 if carro else 0.045), 6.0)
	if kmh > 60.0:
		velocidade = maxf(velocidade - 4.0 / 3.6, 0.0)
	_tranco = clampf((kmh - 100.0) / 80.0, 0.0, 0.9)
	_desvio = randf_range(0.4, 1.0) * (1.0 if randf() < 0.5 else -1.0) * (0.25 if carro else 0.35)


## Vai e volta entre -1 e 1 (`hz` vezes por segundo), pro balanço do tranco.
func _sacudida(hz: float) -> float:
	return sin(Time.get_ticks_msec() * 0.001 * hz)


## Rampa e inclinação giram em volta da roda de trás; o grau, em volta da roda que fica no chão.
## No carro a rolagem (curva, capotando) é em volta do meio da carroceria.
func _pose_da_moto() -> void:
	if carro:
		var rampa := Basis(Vector3.RIGHT, _rampa)
		var rolar := Basis(Vector3.BACK, _inclinacao + _desvio * 0.15 * _tranco)
		var meio := Vector3(0, 0.9, 0)
		visual.transform = Transform3D(rampa, _contato_tras - rampa * _contato_tras) * Transform3D(rolar, meio - rolar * meio)
		return
	var chao := Basis.from_euler(Vector3(_rampa, 0, _inclinacao))
	var pivo := _contato_tras if grau >= 0.0 else _contato_frente
	var empinar := Basis(Vector3.RIGHT, grau)
	visual.transform = Transform3D(chao, _contato_tras - chao * _contato_tras) * Transform3D(empinar, pivo - empinar * pivo)


## Quanto o piloto está deitado no superman (0 a 1).
func deitado() -> float:
	return _s


## Um veículo (viatura) acertou a moto, a `v` m/s em relação a ela: cai; o carro leva o tranco e roda.
func atropelar(v: float, de_lado: float) -> void:
	if caido or parada or travada or remoto or v < 3.5:
		return
	if carro:
		velocidade *= 0.75
		_giro += de_lado * clampf(v / 14.0, 0.3, 1.5)
		_rodando = clampf(v / 20.0, 0.3, 1.2)
		return
	_inclinacao = 0.1 * de_lado # tomba pro lado do empurrão
	_voar((basis.x * de_lado - basis.z * 0.4), v * 0.7, false) # o piloto é jogado pro lado da pancada


var queda_extra := 0.0 # com a polícia perto demora mais pra levantar (scripts/policia.gd)


func _comecar_queda(tipo: Queda) -> void:
	caido = true
	piloto.punho = 0.0
	risco = 0.0
	_tempo_queda = 0.0
	_tipo_queda = tipo
	_lado_queda = signf(_inclinacao) if absf(_inclinacao) > 0.05 else (1.0 if randf() < 0.5 else -1.0)
	_vel_queda = velocidade
	# até onde o piloto pode ser jogado sem entrar em parede, tronco ou poste
	_livre = 6.0
	var d := 0.5
	while d <= 6.5:
		var p := position - basis.z * d - basis.x * _lado_queda * 1.2 * (d / 6.5)
		if mundo.bateu(p.x, p.z):
			_livre = maxf(d - 1.2, 0.0)
			break
		d += 0.5
	_superman = false
	_s = 0.0
	grau_metros = 0.0 # grau que termina no chão não vale recorde
	for mao in maos:
		mao.visible = false
	_aplicar_camera()


## Queda: a moto tomba e arrasta até parar; o piloto rola pelo chão. Depois volta pra estrada.
## O carro só cai capotando: decola do quebra-molas, dá duas voltas de lado no ar e no chão e para.
func _cair(delta: float) -> void:
	_tempo_queda += delta
	if carro:
		velocidade = maxf(velocidade - 9.0 * delta, 0.0)
		rotation.y += _giro * delta
		var adiante := position - basis.z * (velocidade * delta + _entre * 0.5 + 1.0)
		if mundo.bateu(adiante.x, adiante.z):
			velocidade = 0.0
		_andar(delta)
		var t := clampf(_tempo_queda / 1.8, 0.0, 1.0)
		_inclinacao = _lado_queda * TAU * 2.0 * (1.0 - (1.0 - t) * (1.0 - t))
		_pose_da_moto()
		if _tempo_queda > TEMPO_QUEDA + queda_extra:
			_levantar()
		return
	velocidade = maxf(velocidade - 7.0 * delta, 0.0) # arrastando no chão
	_giro = lerpf(_giro, 0.0, 1.0 - exp(-3.0 * delta))
	rotation.y += _giro * delta
	var adiante := position - basis.z * (velocidade * delta + 0.9)
	if mundo.bateu(adiante.x, adiante.z):
		velocidade = 0.0 # arrastando, parou na parede
	_andar(delta)
	var no_comeco := _tempo_queda < 0.35
	var alvo_grau := 0.0
	if no_comeco and _tipo_queda == Queda.GRAU:
		alvo_grau = 1.9 # termina de virar pra trás
	elif no_comeco and _tipo_queda == Queda.RL:
		alvo_grau = -0.9 # capota pra frente
	grau = move_toward(grau, alvo_grau, 4.0 * delta)
	_inclinacao = move_toward(_inclinacao, _lado_queda * 1.45, (0.0 if _tempo_queda < 0.25 else 3.0) * delta)
	_angulo_guidao = move_toward(_angulo_guidao, _lado_queda * 0.5, delta)
	_pose_da_moto()

	if _tipo_queda == Queda.VOO:
		_piloto_voando(delta)
		if _tempo_queda > TEMPO_QUEDA + queda_extra:
			_levantar()
		return
	# piloto: sai rolando pra frente e pra fora e fica deitado no chão (sem se machucar: levanta e volta)
	var voo := 1.0 - exp(-_tempo_queda * 2.5)
	var quadril := Vector3(0, 0.9, 0.2)
	var rolar := Basis(Vector3.RIGHT, -(1.4 + TAU * 2.0 * voo))
	var longe := minf(minf(_vel_queda * 0.3, 6.0), _livre)
	var desloc := Vector3(-_lado_queda * 1.2 * minf(longe / 3.0, 1.0), -0.75, -longe) * voo
	var no_chao := Transform3D(rolar, quadril + desloc - rolar * quadril)
	piloto.transform = visual.transform.affine_inverse() * no_chao
	piloto.posar(0.0, 0.0, true)
	raspando = 0
	for f in faiscas:
		f.emitting = false

	if _tempo_queda > TEMPO_QUEDA + queda_extra:
		_levantar()


## Lança o piloto (estilo GTA SA): sai do banco na direção `dir`, alto o bastante pra passar por cima de um carro
## se `por_cima`; o resto (gravidade, parede, quicar, rolar) é em _piloto_voando. A moto cai do jeito de sempre.
func _voar(dir: Vector3, v: float, por_cima: bool) -> void:
	_comecar_queda(Queda.VOO)
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_voo_pos = piloto.global_transform * Vector3(0, 0.9, 0.2) # o quadril
	_voo_escala = piloto.global_transform.basis.get_scale()
	_voo_vel = dir * minf(v * 0.4, 11.0) + Vector3.UP * ((5.0 + minf(v * 0.05, 2.0)) if por_cima else (2.4 + minf(v * 0.08, 2.6)))
	_voo_ang = 0.0
	_voo_rumo = atan2(-dir.x, -dir.z)
	piloto.top_level = true # sai da moto: anda pelo mundo sozinho até levantar


## Piloto lançado: cai com a gravidade, bate em parede (volta um pouco e escorrega por ela), quica no chão e rola até
## parar deitado. Dá cambalhota no ar; no chão, gira conforme rola.
func _piloto_voando(delta: float) -> void:
	_voo_vel.y -= 9.8 * delta
	var prox := _voo_pos + _voo_vel * delta
	if mundo.fixo(prox.x, prox.z) and prox.y < mundo.altura(prox.x, prox.z) + 3.0:
		_voo_vel.x *= -0.15 # bateu na parede: perde tudo e desce rente a ela
		_voo_vel.z *= -0.15
		prox = _voo_pos + _voo_vel * delta
	var chao: float = mundo.altura(prox.x, prox.z) + 0.15
	var no_chao := prox.y <= chao
	if no_chao:
		prox.y = chao
		_voo_vel.y = -_voo_vel.y * 0.3 if _voo_vel.y < -3.0 else 0.0 # quica uma vez
		var atrito := exp(-2.2 * delta) # rolando e arrastando
		_voo_vel.x *= atrito
		_voo_vel.z *= atrito
	_voo_pos = prox
	var horiz := Vector2(_voo_vel.x, _voo_vel.z).length()
	if no_chao and horiz < 0.7: # parou: deita de bruços e fica
		var alvo := 1.4 + TAU * roundf((_voo_ang - 1.4) / TAU)
		_voo_ang = move_toward(_voo_ang, alvo, 4.0 * delta)
	else:
		_voo_ang += (6.5 if not no_chao else horiz / 0.45) * delta
	_por_piloto_voando()
	piloto.posar(0.0, 0.0, true)
	if _voo_pos.distance_to(camera_tp.global_position) > 0.5:
		camera_tp.look_at(_voo_pos) # a câmera fica com a moto, mas olha o piloto voando
	raspando = 0
	for f in faiscas:
		f.emitting = false


## O piloto no ar ou rolando no chão (posição do quadril, rumo e cambalhota): o meu, ou o de outro jogador (rede).
func _por_piloto_voando() -> void:
	var b := Basis(Vector3.UP, _voo_rumo) * Basis(Vector3.RIGHT, -_voo_ang)
	piloto.global_transform = Transform3D(b * Basis.from_scale(_voo_escala), _voo_pos - b * (Vector3(0, 0.9, 0.2) * _voo_escala))


func _levantar() -> void:
	por_em(mundo.voltar_pra_pista(position, -basis.z))


## Põe a moto parada nesse lugar, em pé e com tudo zerado (voltar pra pista, grid da largada).
func por_em(lugar: Transform3D) -> void:
	transform = lugar
	velocidade = 0.0
	marcha = 1
	grau = 0.0
	_inclinacao = 0.0
	_giro = 0.0
	_derrapando = 0.0
	_angulo_guidao = 0.0
	_ar = 0.0
	_vy = 0.0
	_tranco = 0.0
	_desvio = 0.0
	piloto.top_level = false
	piloto.levantar = 0.0
	_degrau = 0.0
	_chao_antes = position.y
	_rodando = 0.0
	_de_re = false
	caido = false
	piloto.transform = Transform3D()
	for mao in maos:
		mao.visible = not carro
	_andar(0.0)
	_pose_da_moto()
	_aplicar_camera()


## 3ª pessoa: arrastar o dedo na parte de cima/meio da tela (longe dos botões) gira a câmera 360° em volta da moto;
## no PC o mouse preso gira a câmera (na 1ª pessoa, olha livre ao redor). No PC com o cursor solto (menu/UI), o botão
## direito arrastando também gira.
func _unhandled_input(evento: InputEvent) -> void:
	if mundo == null:
		return
	var mouse_preso := not OS.has_feature("mobile") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if evento is InputEventMouseMotion and mouse_preso:
		if primeira_pessoa:
			_olhar.x = wrapf(_olhar.x - evento.relative.x * 0.006, -PI, PI)
			_olhar.y = clampf(_olhar.y - evento.relative.y * 0.004, -0.55, 0.55)
		else:
			_orbita = wrapf(_orbita - evento.relative.x * 0.01, -PI, PI)
		return
	if primeira_pessoa:
		return
	var tela := get_viewport().get_visible_rect().size
	if evento is InputEventScreenDrag and evento.position.y < tela.y * 0.62 and evento.position.x > 260.0 and evento.position.x < tela.x - 300.0:
		_orbita = wrapf(_orbita - evento.relative.x * 0.01, -PI, PI)
	elif evento is InputEventMouseMotion and evento.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_orbita = wrapf(_orbita - evento.relative.x * 0.01, -PI, PI)


func _aplicar_camera() -> void:
	var fp := primeira_pessoa and not caido # caindo, a câmera sai da cabeça do piloto
	(_cam_fp if fp else camera_tp).make_current()
	# em 1ª pessoa, cabeça, cabelo, óculos e camisa (tronco e mangas) ficariam na frente da câmera: só fazem sombra;
	# antebraços, mãos e pernas continuam
	var modo := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if fp else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for parte: GeometryInstance3D in piloto.partes_fp():
		parte.cast_shadow = modo


## Motor de 1 cilindro, 4 tempos: uma explosão a cada 2 voltas do virabrequim (sintetizado, é o ronco do Dore).
## Os outros escapes misturam no giro alto a gravação deles (tom proporcional ao giro); o módulo pipoca no corte.
func _encher_som(delta: float) -> void:
	var e: Dictionary = _esc()
	var gravado := smoothstep(2500.0, 4500.0, rpm) if ronco.stream else 0.0 # cedo e rápido: a troca não fica no meio do giro
	var some_motor := gravado # quanto o motor sintetizado abaixa pra gravação entrar
	if e.has("lenta"): # lenta gravada (cold start): na lenta no lugar do sintetizado; acelerando fica por baixo dele
		gravado = 1.0 - smoothstep(1800.0, 3000.0, rpm) # (dá o corpo na saída) e sai cedo: esticada, ela assobia
		some_motor = gravado * (1.0 - _carga) * 1.25 # na lenta o sintetizado quase some (só a gravação)
	if e.get("so_no_corte", false):
		_pipoco = move_toward(_pipoco, 1.0 if _cortando and rpm > 7000.0 else 0.0, delta * (12.0 if _cortando else 6.0))
		gravado = _pipoco
		some_motor = 0.0
	ronco.pitch_scale = clampf(rpm / _rpm_lenta, 1.0, 1.5) if e.has("lenta") else maxf(rpm / _rpm_max, 0.15) # a lenta foi gravada na lenta
	ronco.volume_db = linear_to_db(maxf(gravado * (0.3 if e.has("lenta") else 0.4 + 0.6 * _carga) * e.volume, 0.0001))
	if _ronco_leve and _ronco_leve.playing: # de boa: a gravação leve entra mais cedo e some conforme o acelerador abre
		var leve := smoothstep(2000.0, 4500.0, rpm) * (1.0 - _carga)
		ronco.volume_db = linear_to_db(maxf(gravado * _carga * e.volume, 0.0001))
		_ronco_leve.pitch_scale = ronco.pitch_scale
		_ronco_leve.volume_db = linear_to_db(maxf(leve * 0.7 * e.volume, 0.0001))
		some_motor = maxf(some_motor * _carga, leve)

	var passo := rpm / 120.0 / TAXA_SOM
	var timbre: Array = _moto.get("timbre", [5.0, 2.0, 0.6, [1.0]])
	# cada explosão é um pulso curto de pressão que faz soar o escapamento: duas ressonâncias (o corpo grave do ronco e o
	# rasgado, que aparece no giro alto), um passa-baixa que abre com o giro e um pouco de ruído só no instante da
	# explosão. timbre: [largura das ressonâncias, altura do corpo (x 90 Hz), ruído da explosão, força de cada cilindro]
	var abre := rpm / _rpm_max
	var f1: float = 90.0 * timbre[1]
	var banda: float = 28.0 * timbre[0]
	var r1 := exp(-PI * banda / TAXA_SOM)
	var c1 := 2.0 * r1 * cos(TAU * f1 / TAXA_SOM)
	var r2 := exp(-PI * banda * 1.6 / TAXA_SOM)
	var c2 := 2.0 * r2 * cos(TAU * f1 * 3.2 / TAXA_SOM)
	var g2: float = (0.35 + 0.8 * abre) * e.brilho
	var direto: float = 0.6 * (0.3 + 0.7 * abre) * e.brilho # o pulso cheio de harmônicos passando direto: o ronco não fica abafado
	var corte := 1.0 - exp(-TAU * minf(1200.0 + 5500.0 * abre * e.brilho, 7000.0) / TAXA_SOM)
	var taxa := maxf(rpm / 120.0 * _explosoes.size(), 1.0) # explosões por segundo: mais explosões, mais energia
	var volume: float = 1.2 * pow(taxa / 40.0, 0.15) / sqrt(taxa) * (0.6 + 0.4 * _carga) * e.volume * (1.0 - minf(some_motor, 1.0)) # com a gravação tocando, o sintetizado sai todo: senão são 2 roncos
	var largura := int(0.001 * TAXA_SOM)
	var corte_duro := limitando and (marcha >= _marchas.size() or _cortando) # nas outras marchas o giro só encosta no limite
	var assobio: float = _moto.get("assobio", 0.0)
	var pops: float = 0.0 if carro else e.get("pops", POPS.get(moto_nome, 0.0))
	for i in _som.get_frames_available():
		_fase += passo
		if _fase >= 1.0:
			_fase -= 1.0
			_cil_antes = -1
			_queima = not corte_duro or randf() > 0.35 # no corte, a injeção falha algumas explosões
			if _estalo > 0.0 and _blip <= 0.0 and randf() < 0.3: # depois da reduzida, com o acelerador fechado: pipoco
				_pipoco_agora = true
		var cil := 0
		for k in _explosoes.size():
			if _explosoes[k] <= _fase:
				cil = k
		if cil != _cil_antes: # explodiu: começa o pulso (cada uma um pouco diferente, como no motor de verdade)
			_cil_antes = cil
			_pulso = largura
			var forca_cil: float = timbre[3][cil] if cil < timbre[3].size() else 1.0
			_amp_pulso = forca_cil * (0.55 + 0.45 * _carga) * randf_range(0.92, 1.08) * (1.0 if _queima else 0.1)
			_choque = 0.25 * timbre[2] * _amp_pulso
			if pops > 0.0:
				_pop_and_bang(pops)
			if _pipoco_agora: # combustível queimando no escape: estalo seco, mais forte que a explosão
				_pipoco_agora = false
				_amp_pulso = 1.4
				_choque = 0.6 + 0.3 * timbre[2]
		if pops > 0.0:
			_pop_falta -= 1
		var x := _choque * randf_range(-1.0, 1.0)
		_choque *= 0.993
		if _pulso > 0:
			x += _amp_pulso * sin(PI * float(largura - _pulso) / largura)
			_pulso -= 1
		var y1: float = c1 * _r1a - r1 * r1 * _r1b + x
		var y2: float = c2 * _r2a - r2 * r2 * _r2b + x
		_r1b = _r1a
		_r1a = y1
		_r2b = _r2a
		_r2a = y2
		_filtro += (y1 * (1.0 - r1) * 4.0 + y2 * (1.0 - r2) * 4.0 * g2 + x * direto - _filtro) * corte
		var amostra := _filtro * volume
		if assobio > 0.0: # compressor da H2R: o rotor gira ~9x o motor, um apito que sobe com o giro e com o acelerador
			_fase_assobio = fmod(_fase_assobio + rpm * 0.16 / TAXA_SOM, 1.0)
			amostra += sin(TAU * _fase_assobio) * assobio * (0.05 + 0.2 * _carga) * rpm / _rpm_max
		_som.push_frame(Vector2.ONE * tanh(amostra)) # satura macio: as mais barulhentas passam de 1


## Pop and bang (escape remapeado), chamado a cada explosão. Olhando a onda do vídeo de referência: não é um estalo à
## parte, é o próprio ronco gaguejando com o acelerador fechado. De 60 a 150 ms, 2 a 5 explosões seguidas somem
## (o combustível não queima no cilindro) e as 1-2 seguintes voltam mais fortes (ele queima no escape). Por isso sai
## grave, no timbre da moto. Logo que solta, gagueja mais; depois rareia junto com o giro.
func _pop_and_bang(pops: float) -> void:
	if not (_soltou > 0.04 and _soltou < 3.5 and rpm > _rpm_max * 0.3):
		_falha_resto = 0
		_reforco = 0
		return
	if _falha_resto > 0:
		_amp_pulso *= 0.05
		_falha_resto -= 1
		if _falha_resto == 0:
			_reforco = randi_range(1, 2)
	elif _reforco > 0:
		var tiro: float = _esc().get("tiro", 1.0)
		_amp_pulso *= (1.3 + 0.7 * pops * randf()) * tiro
		_reforco -= 1
		if tiro > 1.0: # estouro de verdade: o barulho da explosão no escape passa pelo filtro grave do ronco
			_choque = maxf(_choque, 0.5 * tiro)
	elif _pop_falta <= 0:
		_falha_resto = randi_range(2, 2 + int(3.0 * pops))
		var por_segundo := (0.3 + 0.7 * pops) * lerpf(14.0, 4.0, clampf(_soltou / 2.5, 0.0, 1.0))
		_pop_falta = int(TAXA_SOM * maxf(0.05, -log(maxf(randf(), 0.001)) / por_segundo))


## Jogo pausado (tela de carregamento, mapa grande): o motor e o ronco gravado param junto; senão o loop gravado
## no corte de giro ficava tocando sozinho.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		var parado := what == NOTIFICATION_PAUSED
		ronco.stream_paused = parado
		$Motor.stream_paused = parado
