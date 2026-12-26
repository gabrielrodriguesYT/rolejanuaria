extends RefCounted
## Onde ficam os saves do progresso (dinheiro, motos, gasolina, recorde, trabalho, posição, autódromo):
## user:// no offline; user://servidores/<ID>/ dentro de um servidor oficial online (scripts/rede.gd troca a pasta).
## Assim o progresso de cada servidor é só dele e nunca mistura com o offline.

const ARQUIVOS := ["carteira.cfg", "garagem.cfg", "gasolina.cfg", "recorde.cfg", "trabalho.cfg", "posicao.cfg", "autodromo.cfg"]
static var pasta := "user://"
