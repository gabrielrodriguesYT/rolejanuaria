# Ronco em loop dos veículos do trânsito (scripts/transito.gd), sintetizado: o jogo só tem gravações da moto 160.
# Mesmo modelo do motor da moto do jogador (scripts/moto.gd _encher_som): pulsos de pressão fazendo soar o escapamento,
# sem ruído chiando por cima.
#   sons/carro.wav  - 4 cilindros a 3000 rpm (100 explosões/s), escape de carro popular
#   sons/africa.wav - bicilíndrico paralelo 270° (Africa Twin) a 6000 rpm: explosões desiguais (270°/450°), grave
#   sons/quatro.wav - 4 cilindros em linha de moto esportiva a 10000 rpm (333 explosões/s), agudo
# O jogo muda o tom (pitch) com o giro. O loop é exatamente periódico (filtro aplicado na FFT, circular), sem estalo.
# Rodar: python3 tools/sons_transito.py
import os
import wave
import numpy as np

TAXA = 22050
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rng = np.random.default_rng(3)


def pulsos(segundos, ciclos_por_s, fases, ganhos, decaimento, ruido):
    """Trem de explosões: em cada ciclo, um pulso curto de pressão (meio seno de 1,5 ms) em cada fase (0 a 1), com o
    ganho do cilindro dele e uma pitada de ruído só no instante da explosão (decaimento/ruido mantidos na assinatura)."""
    n = int(TAXA * segundos)
    x = np.zeros(n)
    ciclo = 1.0 / ciclos_por_s
    larg = max(int(0.001 * TAXA), 2)
    forma = np.sin(np.pi * np.arange(larg) / larg)
    choque = np.exp(-np.arange(int(0.012 * TAXA)) / (0.004 * TAXA))
    for c in range(int(segundos * ciclos_por_s)):
        for f, g in zip(fases, ganhos):
            i0 = int((c + f) * ciclo * TAXA)
            a = g * (1.0 + rng.normal(0, 0.05))
            m = min(n - i0, larg)
            x[i0:i0 + m] += a * forma[:m]
            m = min(n - i0, len(choque))
            x[i0:i0 + m] += 0.25 * ruido * a * choque[:m] * rng.uniform(-1, 1, m)
    return x


def filtrar(x, corpo, banda, abre):
    """O escapamento: duas ressonâncias (corpo grave em `corpo` Hz e o rasgado em 3,2x), o pulso direto e um passa-baixa que abre com o
    giro (0 a 1), aplicados na FFT: o resultado continua periódico (o loop não estala)."""
    X = np.fft.rfft(x)
    w = 2 * np.pi * np.fft.rfftfreq(len(x), 1.0 / TAXA) / TAXA
    z = np.exp(-1j * w)
    def ress(f, b):
        r = np.exp(-np.pi * b / TAXA)
        return (1 - r) * 4 / (1 - 2 * r * np.cos(2 * np.pi * f / TAXA) * z + r * r * z * z)
    a = 1 - np.exp(-2 * np.pi * min(1200 + 5500 * abre, 9000) / TAXA)
    h = (ress(corpo, banda) + (0.35 + 0.8 * abre) * ress(corpo * 3.2, banda * 1.6) + 0.6 * (0.3 + 0.7 * abre)) * a / (1 - (1 - a) * z)
    return np.fft.irfft(X * h, len(x))


def gravar(nome, x):
    x = x - x.mean()
    x = np.tanh(x / np.abs(x).max() * 1.2)  # satura de leve: encorpado sem rasgar
    x = (x / np.abs(x).max() * 0.85 * 32767).astype(np.int16)
    with wave.open(os.path.join(RAIZ, "sons", nome), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(TAXA)
        w.writeframes(x.tobytes())
    print(nome, len(x) / TAXA, "s")


# carro: 4 tempos, 4 cilindros, 3000 rpm = 25 ciclos/s, 4 explosões por ciclo (ordem 1-3-4-2, ganhos levemente diferentes)
carro = filtrar(pulsos(2.0, 25.0, [0.0, 0.25, 0.5, 0.75], [1.0, 0.86, 0.95, 0.8], 0, 0.5), 130.0, 110.0, 0.35)
gravar("carro.wav", carro)

# Africa Twin: 6000 rpm = 50 ciclos/s; virabrequim 270°: explosões em 0° e 270° de 720° (fases 0 e 0.375)
africa = filtrar(pulsos(2.0, 50.0, [0.0, 0.375], [1.0, 0.92], 0, 0.7), 135.0, 98.0, 0.75)
gravar("africa.wav", africa)

# esportiva 4 cilindros: 10000 rpm = 83,3 ciclos/s; 2 s = 166,7 ciclos -> usa 2,04 s (170 ciclos) pra fechar o loop
quatro = filtrar(pulsos(2.04, 83.3333, [0.0, 0.25, 0.5, 0.75], [1.0, 0.9, 0.95, 0.88], 0, 0.6), 180.0, 140.0, 0.8)
gravar("quatro.wav", quatro)
