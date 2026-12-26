# opencode.md — Contexto e regras deste projeto

## Regras obrigatórias (ler antes de qualquer ação)
- NÃO escrever, editar, mover ou apagar nenhum arquivo do projeto sem permissão explícita do usuário.
- Antes de qualquer alteração permitida, fazer backup do arquivo original fora do projeto (preferencialmente em `/home/gabrielrc/godot/backups_jogonorte/<data_hora>_antes_<assunto>/`, mantendo o caminho relativo, ou em `/tmp/opencode/backups/jogonorte/` com data no nome).
- Não rodar comandos destrutivos, não commitar, não fazer push e não rodar `git init` sem pedido explícito.
- Não mexer nas pastas pesadas/ignoradas (`build/`, `android/`, `example/`, `models/`, `prints/`, `screens_play/`, `key/`, `.godot/`) nem no `tools/osm/` além do necessário.
- Sempre informar ao usuário o que foi feito e onde está o backup.

## Estado atual (2026-12-25)
- Última alteração autorizada: inverter o sentido do repouso do punho direito — agora fica rotacionado para o lado OPOSTO ao giro da aceleração (punho pra cima/levantado) e a aceleração traz a mão de volta ao neutro, em vez de torcer para o mesmo lado. Arquivos alterados nesta etapa: `scripts/piloto.gd` e `opencode.md`.
- Em `scripts/piloto.gd`: `const GIRO_BASE := -0.4` (rad, ~-23°: repouso rotacionado ao contrário da aceleração), `const GIRO_PUNHO := 0.4` (rad, ~23°: ao acelerar gira de volta ao neutro, total 0 no acelerador todo), `const PUNHO_CENTRO := 1.0` (centro da mão sempre preso na manopla; pulso acompanha o giro) e `const TORCAO_BRACO := 0.22`. Em `_na_manopla(1)`: `base = Basis(eixo, GIRO_BASE) * mao`, `girada = Basis(eixo, GIRO_BASE + GIRO_PUNHO * punho) * mao`, `mao = girada`, `alvo = (centro - base * p[2]).lerp(centro - girada * p[2], PUNHO_CENTRO)` (com 1.0 fica `centro - girada * p[2]`, mão sempre centrada na manopla). Em `posar`, depois de `_membro`, `RightForeArm` recebe `_torcer(..., TORCAO_BRACO * punho)` antes de `_por` na mão. Só mão/braço direito em motos; carros e o resto ficam iguais. IMPORTANTE: no teste visual do usuário o giro positivo em repouso (`GIRO_BASE > 0`) deixava a mão ABAIXADA/torta; o levantado é o giro NEGATIVO (`GIRO_BASE < 0`), com a aceleração somando positivo para voltar ao neutro.
- `scripts/moto.gd` não foi alterado nesta etapa: continua atualizando `piloto.punho` em `_pilotar` (suavizado por `1 - exp(-12 * delta)`), zerando no ramo `if carro:` e em `trocar_moto`, `estacionar(true)` e `_comecar_queda`.
- Backup dos arquivos mexidos nesta etapa (estado anterior, com `GIRO_BASE = 0.4` e `GIRO_PUNHO = 0.14`): `/home/gabrielrc/godot/backups_jogonorte/20261225_222157_antes_punho_invertido/` — `scripts/piloto.gd` e `opencode.md`.
- Sintaxe validada com Godot 4.7.2 Flatpak (`--check-only`, exit 0) em `scripts/piloto.gd`; teste de poses com `cg160`, `bros`, `zx10r`, `motogp` e `hilux` rodou sem erros. Capturas em 1ª pessoa e de lado conferidas: em repouso a mão direita fica mais alta/rotacionada pra cima que a esquerda e ao acelerar volta a fechar na manopla. Falta teste visual em jogo.
- Alteração anterior (tentativa com giro positivo em repouso: `GIRO_BASE = 0.4`, `GIRO_PUNHO = 0.14`, rejeitada pelo usuário por abaixar/torcer mais o punho): `scripts/piloto.gd` e `opencode.md`. Backup: `/home/gabrielrc/godot/backups_jogonorte/20261225_221326_antes_punho_bem_levantado/` — `scripts/piloto.gd` e `opencode.md`.
- Alteração anterior (primeiro giro do punho direito, 0.7 rad em torno do eixo da manopla, sem pivô dividido nem torção do antebraço): `scripts/piloto.gd`, `scripts/moto.gd` e `opencode.md`, com `piloto.punho` suavizado em `moto.gd` (zerado em carros, troca de veículo, estacionar e queda). Backup: `/home/gabrielrc/godot/backups_jogonorte/20261225_213542_antes_punho_moto/` — `scripts/moto.gd`, `scripts/piloto.gd`, `scripts/pontos.gd` e `opencode.md`.
- Sintaxe validada com Godot 4.7.2 Flatpak (`--check-only`) em `scripts/moto.gd` e `scripts/piloto.gd` (exit 0). Falta teste visual em jogo.
- Alteração anterior (aviso "Você deve ligar a moto antes"): `scripts/moto.gd` (`aviso_ligar`, timer de 2 s, só em jogo/montado/sem queda; limpo ao ligar) e `scripts/pontos.gd` (`AVISO_LIGAR` exibido no `HUD/Grau`, fonte `Titulo`/NotoSans-Bold 44, topo central; prioridade sobre combo/risco, não sobre "CAIU!"). Backup anterior pronto para voltar antes do aviso: `/home/gabrielrc/godot/backups_jogonorte/20261225_212438_antes_aviso_ligar_moto/` (`scripts/moto.gd`, `scripts/pontos.gd`, `opencode.md`; o `scripts/piloto.gd` original está no backup `20261225_213542_antes_punho_moto`).
- Alteração anterior à do aviso: correção da câmera de 1ª pessoa em `scripts/moto.gd` (constantes `CAM_FP_*`; compensação de pitch/altura por `piloto.mexer`, `agacha` e `curvar`, fade por `(1 - _s)`). Backup: `/home/gabrielrc/godot/backups_jogonorte/20261225_211402_antes_camera_esportiva/`.
- `opencode.md` e `.gitignore` foram criados/atualizados na primeira etapa; backup do `.gitignore` anterior: `/tmp/opencode/backups/jogonorte/.gitignore.2026-12-25.bak`.
- O diretório é um repositório Git no branch `main`, remoto `origin` = `git@github.com:gabrielrodriguesYT/rolejanuaria.git` (SSH autenticado como `gabrielrodriguesYT`). O primeiro push falhou com `GH007: Your push would publish a private email address`; corrigido usando `user.name = gabrielrodriguesYT` e `user.email = 207249891+gabrielrodriguesYT@users.noreply.github.com` no config local, amendando o `first commit` e criando o commit `Câmera em 1ª pessoa, aviso para ligar a moto e ajustes do punho`; `main` enviado com sucesso ao GitHub. `.gitignore` exclui `.godot/`, `build/`, `android/`, `key/`, `models/`, `prints/`, `screens_play/`, `play/`, `example/` e temporários.

## Visão geral do projeto
- **Jogo:** Rolê Januária — jogo de moto/grau ambientado em Januária-MG, com mapa baseado em dados reais (OSM, Microsoft Building Footprints, Copernicus DEM, ESA WorldCover, Overture Maps).
- **Engine:** Godot 4.7 (Mobile), GDScript. `project.godot` define dois autoloads: `Carregamento` (`cenas/carregamento.tscn`) e `Rede` (`scripts/rede.gd`).
- **Cenas principais:** `cenas/main_menu.tscn`, `carregamento.tscn`, `jogo.scn` (cena principal gerada), `moto.scn`, `garagem.tscn`, `opcoes.tscn`, `multijogador.tscn`, `creditos.tscn`.
- **Scripts centrais:** `scripts/moto.gd` (física/pilotagem/grau, ~117 KB), `scripts/mapa.gd` (~85 KB), `scripts/mapa_tela.gd`, `scripts/casa.gd`, `scripts/transito.gd`, `scripts/trabalhos.gd`, `scripts/jogo.gd`, `scripts/policia.gd`, `scripts/campus_if.gd`, `scripts/marcos.gd`, `scripts/edificios.gd`, `scripts/corrida.gd`, `scripts/multijogador.gd`, `scripts/rede.gd`, `scripts/garagem.gd`, `scripts/opcoes.gd`, `scripts/piloto.gd`, `scripts/pessoa.gd`, `scripts/a_pe.gd`, `scripts/carteira.gd`, `scripts/gasolina.gd`, entre outros.
- **Menu raiz:** `main_menu.gd` na raiz do projeto.
- **Multijogador:** LAN/Wi-Fi local (`scripts/rede.gd`, `scripts/multijogador.gd`, `scripts/rede_online.gd`) e servidor online Node.js em `servidor/` (`server.js`, sem dependências, `node server.js`, variáveis `NOME`, `SENHA`, `MAX`, `CIDADE`, `PORT`; deploy via Render em `render.yaml`).

## Estrutura de pastas (o que é o quê)
- `cenas/` — cenas do jogo (inclui `moto.scn` ~6,5 MB e `jogo.scn`).
- `scripts/` — código GDScript do jogo.
- `shaders/` — shaders (`agua`, `parede`, `terreno`, `vento`).
- `sons/` — áudios do jogo (`.ogg`, `.wav`).
- `texturas/` — texturas (~16 MB).
- `dados/` — dados do mapa por cidade (`januaria/`, `bonito/`, `maria/`), logos e ícones (~45 MB).
- `modelos/` — modelos 3D **usados pelo jogo** (motos, carros, veículos, pessoas, piloto, armas, `cg160.glb`), ~203 MB. **Manter no Git.**
- `identidade/` — fontes, tema (`tema.tres`), imagens de UI (~3,4 MB).
- `addons/virtual_joystick_DX/` — plugin de joystick virtual.
- `servidor/` — servidor online Node.js + deploy Render.
- `tools/` — scripts Python/Blender e ferramentas Godot para gerar modelos, sons, mapas, ícones e tema. `tools/graphify-out/` é gerado e ignorado; em `tools/osm/` ficam dados pesados de origem (ignorados por extensão).
- `project.godot`, `export_presets.cfg`, `main_menu.gd`, `icon.svg`, ícones/banners e `descricao.txt` — arquivos de projeto e metadados da loja.

## Pastas pesadas / não versionar (já no `.gitignore`)
- `.godot/` (~1,9 GB) — cache/imports/credenciais do Godot.
- `android/` (~2,5 GB) — projeto Gradle/build Android gerado.
- `example/` (~1,1 GB) — referências e material de apoio, excluído do export.
- `build/` (~746 MB) — APKs/AABs exportados.
- `models/` (~356 MB) — biblioteca de modelos de origem/referência, excluída do export.
- `prints/` (~239 MB) — screenshots de desenvolvimento (já tem `.gdignore`).
- `screens_play/` (~6,9 MB) e `play/` (~3,5 MB) — imagens/screenshots de divulgação.
- `key/` — keystore de release (`godot_release.keystore`) — segredo, não versionar.
- `tools/osm/` — apenas os dados pesados (`.tif`, `.npy`, `.csv.gz`, `.bin`, `previa.png`); scripts e JSONs leves podem ser versionados.
- `*.zip`, `*.rar`, binários de export e caches (`__pycache__`, `node_modules`, `.gradle`, logs temporários).

## Exportação Android (referência em `export_presets.cfg`)
- Preset `Android`, pacote `com.rcleap.jornadajan`, nome `Rolê Januária`, versão `1.0` (code 7).
- `export_path="build/jogonorte32.aab"`, Gradle build ativado, `arm64-v8a` apenas.
- `exclude_filter="example/*, models/*, tools/osm/*, logo_512.png, banner_1024x500.png"`.
- Permissões relevantes: `internet`, `access_network_state`, `access_wifi_state`, `change_wifi_multicast_state`.
- Credenciais de export ficam em `.godot/export_credentials.cfg` (ignorado) e a keystore em `key/` (ignorada).

## Observações importantes
- `teste.gd` contém flags de teste `MOTOS_GRATIS := true` e `PISTOLA_GRATIS := true`; o próprio arquivo avisa que devem ser `false` antes de publicar na Play Store.
- `descricao.txt` contém os textos de loja do jogo.
- `build/` já tem exports antigos (`jogonorte3.apk`, `jogonorte3.aab`, `jogonorte32.aab`); não apagar sem permissão.
- O Godot precisa reimportar assets ao abrir se `.godot/` for removido (demora e consome espaço).
