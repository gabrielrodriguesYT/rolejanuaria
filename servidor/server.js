// Servidor online do Rolê Januária: lista de servidores + repasse das mensagens entre quem está no mesmo servidor.
// Não roda o jogo e ninguém é dono: aqui mesmo saem o número e o apelido de cada um (mensagem "gente").
// Dois jeitos de rodar (sem dependências, WebSocket feito aqui mesmo): `node server.js`; PORT vem do ambiente.
//   - o do jogo (Render): os servidores oficiais, que guardam o progresso (Upstash);
//   - o de um jogador, na hospedagem dele (Render, Oracle, Hostinger...): com NOME no ambiente vira um servidor só,
//     configurado por NOME, SENHA (vazio = público), MAX (2 a 10) e CIDADE (januaria, bonito ou maria). Não salva progresso.
//   GET /salas            -> [{id, nome, senha, jogadores, max, cidade, oficial}]
//   WebSocket /           -> texto JSON pra entrar/criar; binário = pacotes do jogo:
//     do jogador: [i32 alvo][resto]   (alvo 0 = todos, >0 = só ele, <0 = todos menos -alvo)
//     pro jogador: [i32 de][resto]
"use strict";
const http = require("http");
const crypto = require("crypto");

const VERSAO = 2; // muda quando o protocolo muda: jogo velho não entra
const CIDADES = ["januaria", "bonito", "maria"];
// servidores do jogo: sempre na lista
const OFICIAIS = [
	["JAN1", "Januária · Oficial 1", "januaria"],
	["JAN2", "Januária · Oficial 2", "januaria"],
	["BON1", "Bonito de Minas · Oficial", "bonito"],
	["MAR1", "Maria da Cruz · Oficial", "maria"],
];

// progresso nas salas oficiais (cada servidor oficial tem o seu; as criadas não salvam):
// Upstash Redis pela API REST (UPSTASH_REDIS_REST_URL e _TOKEN nas variáveis do Render); sem elas, só na memória
const DB_URL = process.env.UPSTASH_REDIS_REST_URL;
const DB_TOKEN = process.env.UPSTASH_REDIS_REST_TOKEN;
const ARQUIVOS = ["carteira.cfg", "garagem.cfg", "gasolina.cfg", "recorde.cfg", "trabalho.cfg", "posicao.cfg", "autodromo.cfg"]; // scripts/perfil.gd
const memoria = new Map();
async function db(cmd) {
	if (!DB_URL) {
		if (cmd[0] === "GET") return memoria.get(cmd[1]) ?? null;
		memoria.set(cmd[1], cmd[2]);
		return "OK";
	}
	const r = await fetch(DB_URL, { method: "POST", headers: { Authorization: "Bearer " + DB_TOKEN }, body: JSON.stringify(cmd) });
	if (!r.ok) throw new Error("banco: " + r.status);
	return (await r.json()).result;
}
// a chave secreta do jogador (gerada no celular) vira o nome da conta; o servidor nunca guarda a chave em si
function conta(chave) {
	return typeof chave === "string" && /^[0-9a-f]{32}$/.test(chave) ? crypto.createHash("sha256").update(chave).digest("hex").slice(0, 32) : "";
}

const salas = new Map(); // id -> {id, nome, senha, max, cidade, oficial, gente: Map(idPeer -> conexão)}
if (process.env.NOME) { // servidor de jogador
	const e = process.env;
	salas.set("SERV", { id: "SERV", nome: texto(e.NOME, 28), senha: texto(e.SENHA || "", 20), max: Math.min(10, Math.max(2, Math.floor(Number(e.MAX) || 10))),
		cidade: CIDADES.includes(e.CIDADE) ? e.CIDADE : "januaria", oficial: false, gente: new Map() });
} else for (const [id, nome, cidade] of OFICIAIS) salas.set(id, { id, nome, senha: "", max: 10, cidade, oficial: true, gente: new Map() });

function lista() {
	return [...salas.values()].map((s) => ({ id: s.id, nome: s.nome, senha: s.senha !== "", jogadores: s.gente.size, max: s.max, cidade: s.cidade, oficial: s.oficial }));
}

function texto(v, max) {
	return typeof v === "string" ? v.trim().slice(0, max) : "";
}

// ---------- WebSocket mínimo (RFC 6455) ----------

function enviar(c, dados, binario) {
	if (c.fechado) return;
	const corpo = binario ? dados : Buffer.from(dados, "utf8");
	let cab;
	if (corpo.length < 126) cab = Buffer.from([binario ? 0x82 : 0x81, corpo.length]);
	else if (corpo.length < 65536) { cab = Buffer.alloc(4); cab[0] = binario ? 0x82 : 0x81; cab[1] = 126; cab.writeUInt16BE(corpo.length, 2); }
	else { cab = Buffer.alloc(10); cab[0] = binario ? 0x82 : 0x81; cab[1] = 127; cab.writeBigUInt64BE(BigInt(corpo.length), 2); }
	c.sock.write(Buffer.concat([cab, corpo]));
}

function fechar(c, codigo, motivo) {
	if (c.fechado) return;
	const m = Buffer.from(motivo || "", "utf8");
	const corpo = Buffer.alloc(2 + m.length);
	corpo.writeUInt16BE(codigo, 0);
	m.copy(corpo, 2);
	c.sock.write(Buffer.concat([Buffer.from([0x88, corpo.length]), corpo]));
	c.fechado = true;
	c.sock.end();
	sair(c);
}

function ler(c, pedaco) {
	c.buf = Buffer.concat([c.buf, pedaco]);
	for (;;) {
		if (c.buf.length < 2) return;
		const op = c.buf[0] & 0x0f;
		const fim = (c.buf[0] & 0x80) !== 0;
		let tam = c.buf[1] & 0x7f;
		let p = 2;
		if (tam === 126) { if (c.buf.length < 4) return; tam = c.buf.readUInt16BE(2); p = 4; }
		else if (tam === 127) { if (c.buf.length < 10) return; tam = Number(c.buf.readBigUInt64BE(2)); p = 10; }
		if (tam > 1 << 20) return fechar(c, 1009, "grande demais");
		const mascarado = (c.buf[1] & 0x80) !== 0;
		const m = mascarado ? 4 : 0;
		if (c.buf.length < p + m + tam) return;
		const dados = Buffer.from(c.buf.subarray(p + m, p + m + tam));
		if (mascarado) for (let i = 0; i < tam; i++) dados[i] ^= c.buf[p + (i & 3)];
		c.buf = c.buf.subarray(p + m + tam);
		if (op === 0x8) return fechar(c, 1000, "");
		if (op === 0x9) { c.sock.write(Buffer.concat([Buffer.from([0x8a, dados.length]), dados])); continue; } // ping -> pong
		if (op === 0xa) continue;
		if (op === 0x1 || op === 0x2) { c.partes = [dados]; c.opPartes = op; }
		else if (op === 0x0 && c.partes) c.partes.push(dados);
		else continue;
		if (!fim) continue;
		const msg = Buffer.concat(c.partes);
		const eraTexto = c.opPartes === 0x1;
		c.partes = null;
		if (eraTexto) controle(c, msg.toString("utf8")).catch((e) => console.error(e));
		else pacote(c, msg);
	}
}

// ---------- salas ----------

async function controle(c, txt) {
	let m;
	try { m = JSON.parse(txt); } catch { return fechar(c, 4000, "mensagem inválida"); }
	if (c.sala) return m.t === "salvar" ? salvar(c, m) : undefined;
	if (c.entrando) return;
	if (m.versao !== VERSAO) return erro(c, "Versão do jogo diferente do servidor: atualize o jogo.");
	if (m.t !== "entrar") return fechar(c, 4000, "mensagem inválida");
	const s = salas.get(texto(m.id, 8).toUpperCase());
	if (!s) return erro(c, "Esse servidor não existe mais.");
	if (s.senha && texto(m.senha, 20) !== s.senha) return erro(c, "Senha errada.");
	if (s.gente.size >= s.max) return erro(c, "O servidor está cheio.");
	let progresso = null;
	if (s.oficial) { // servidor de jogar todo dia: precisa da conta e traz o progresso dela
		c.conta = conta(m.chave);
		if (!c.conta) return erro(c, "Conta inválida: crie um apelido de novo.");
		for (const o of [...s.gente.values()]) if (o.conta === c.conta) fechar(o, 4003, "entrou de novo"); // conexão velha (caiu o sinal, saiu e voltou): a nova vale
		c.entrando = true;
		try { progresso = JSON.parse((await db(["GET", "prog:" + s.id + ":" + c.conta])) || "{}"); }
		catch (e) { console.error(e); return erro(c, "O banco de dados do servidor não respondeu. Tente de novo."); }
		finally { c.entrando = false; }
		if (c.fechado) return;
		if (s.gente.size >= s.max) return erro(c, "O servidor está cheio.");
		await db(["SET", "nome:" + c.conta, texto(m.apelido, 16)]).catch(() => {});
	}
	// ninguém é dono (id 1): cada um, um número aleatório como o do ENet; e o número na partida, o menor livre
	let eu;
	do eu = crypto.randomInt(2, 2147483647); while (s.gente.has(eu));
	c.sala = s;
	c.eu = eu;
	const usados = new Set([...s.gente.values()].map(o => o.numero));
	c.numero = 1;
	while (usados.has(c.numero)) c.numero++;
	c.apelido = texto(m.apelido, 16);
	enviar(c, JSON.stringify({ t: "ok", eu, outros: [...s.gente.keys()], progresso, sala: { id: s.id, nome: s.nome, max: s.max, cidade: s.cidade, oficial: s.oficial } }));
	for (const o of s.gente.values()) enviar(o, JSON.stringify({ t: "entrou", id: eu }));
	s.gente.set(eu, c);
	gente(s);
}

// todo mundo fica sabendo o número (1 a 10) e o apelido de cada um
function gente(s) {
	const numeros = {}, nomes = {};
	for (const [id, o] of s.gente) { numeros[id] = o.numero; nomes[id] = o.apelido; }
	const msg = JSON.stringify({ t: "gente", numeros, nomes });
	for (const o of s.gente.values()) enviar(o, msg);
}

// o jogo manda os saves do progresso de tempos em tempos (só os arquivos conhecidos, até 64 KB)
async function salvar(c, m) {
	const s = c.sala;
	if (!s.oficial || !c.conta || typeof m.arquivos !== "object" || m.arquivos === null) return;
	const limpo = {};
	let total = 0;
	for (const nome of ARQUIVOS) {
		if (typeof m.arquivos[nome] !== "string") continue;
		limpo[nome] = m.arquivos[nome];
		total += limpo[nome].length;
	}
	if (total > 65536) return;
	try {
		await db(["SET", "prog:" + s.id + ":" + c.conta, JSON.stringify(limpo)]);
		enviar(c, JSON.stringify({ t: "salvo", n: Number(m.n) || 0 })); // o jogo só dá por salvo quando chega isso
	} catch (e) { console.error(e); }
}

function erro(c, msg) {
	enviar(c, JSON.stringify({ t: "erro", msg }));
	setTimeout(() => fechar(c, 4001, ""), 300); // dá tempo do jogo ler o motivo
}

function pacote(c, msg) {
	const s = c.sala;
	if (!s || msg.length < 4) return;
	const alvo = msg.readInt32LE(0);
	msg.writeInt32LE(c.eu, 0); // pra quem recebe: de quem veio
	if (alvo > 0) { const o = s.gente.get(alvo); if (o) enviar(o, msg, true); return; }
	for (const [id, o] of s.gente) if (id !== c.eu && id !== -alvo) enviar(o, msg, true);
}

function sair(c) {
	const s = c.sala;
	if (!s) return;
	c.sala = null;
	s.gente.delete(c.eu);
	for (const o of s.gente.values()) enviar(o, JSON.stringify({ t: "saiu", id: c.eu }));
	gente(s);
}

// ---------- HTTP ----------

const servidor = http.createServer((req, res) => {
	res.setHeader("Access-Control-Allow-Origin", "*");
	if (req.url === "/salas") {
		res.writeHead(200, { "Content-Type": "application/json" });
		return res.end(JSON.stringify({ versao: VERSAO, salas: lista() }));
	}
	res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8" });
	res.end("Rolê Januária: servidor online no ar.\n");
});

servidor.on("upgrade", (req, sock) => {
	const chave = req.headers["sec-websocket-key"];
	if (!chave) return sock.destroy();
	const aceite = crypto.createHash("sha1").update(chave + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
	sock.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + aceite + "\r\n\r\n");
	sock.setNoDelay(true);
	const c = { sock, buf: Buffer.alloc(0), sala: null, eu: 0, fechado: false, partes: null };
	sock.on("data", (d) => ler(c, d));
	sock.on("close", () => { c.fechado = true; sair(c); });
	sock.on("error", () => { c.fechado = true; sair(c); });
});

const PORTA = Number(process.env.PORT) || 8080;
servidor.listen(PORTA, () => console.log("Rolê Januária online na porta " + PORTA));
