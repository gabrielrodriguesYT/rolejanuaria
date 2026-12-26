# Servidor do Rolê Januária

Servidor online para jogar o Rolê Januária com os amigos, igual servidor de Minecraft: fica ligado na sua hospedagem, sem precisar do seu celular.

## Como montar

1. Numa hospedagem com Node.js 18 ou mais novo (Render, Oracle, Hostinger, VPS...), coloque estes arquivos.
2. Comando para iniciar: `node server.js` (não precisa instalar nada).
3. Variáveis de ambiente (o jogo mostra elas prontas em **Criar servidor → Online → Copiar configuração**):

| Variável | O que é |
|---|---|
| `NOME` | Nome do servidor na lista |
| `SENHA` | Vazio = público; com senha = privado |
| `MAX` | Jogadores ao mesmo tempo (2 a 10) |
| `CIDADE` | `januaria`, `bonito` ou `maria` |
| `PORT` | Porta (a hospedagem costuma definir sozinha; padrão 8080) |

4. No jogo: **Adicionar servidor** com o endereço que a hospedagem deu (ex.: `meurole.onrender.com` ou `150.1.2.3:8080`).

No Render grátis o servidor dorme quando ninguém joga e acorda no primeiro acesso (uns 30–60 s).
Servidor de jogador não salva progresso.
