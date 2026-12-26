# Corta trechos estáveis das gravações de example/ronco/ e transforma em loops sem emenda (sons/*.ogg).
# Todas as gravações são da moto no corte de giro (~79 Hz de explosões = ~9500 rpm num monocilíndrico 4 tempos);
# scripts/moto.gd toca o loop com o tom proporcional ao giro.
# Rodar: converter cada mp3 com  ffmpeg -i example/ronco/X.mp3 -ac 1 -ar 44100 <pasta>/X_44.wav  (espaço vira _)
#        e depois  python3 tools/fazer_roncos.py <pasta>
import sys, subprocess, os
import numpy as np, scipy.io.wavfile as wav

PASTA = sys.argv[1]
SAIDA = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "sons")
CORTES = {  # saída: (arquivo, início s, fim s)
    "original": ("original_corte-giro_44.wav", 0.15, 1.25),
    "sem_filtro": ("sem_filtro2_44.wav", 0.8, 2.1),
    "althon": ("althon_44.wav", 0.02, 3.1),  # o clipe inteiro: o ronco do Dore + Althon com os pipocos do módulo
}
CRUZ = 0.08  # s de mistura entre o fim e o começo do loop

for nome, (arq, a, b) in CORTES.items():
    sr, x = wav.read(os.path.join(PASTA, arq))
    x = x.astype(np.float32) / 32768.0
    i0, i1, n = int(a * sr), int(b * sr), int(CRUZ * sr)
    trecho = x[i0:i1 + n].copy()
    corpo = trecho[:len(trecho) - n]
    rampa = np.linspace(0.0, 1.0, n, dtype=np.float32)
    corpo[:n] = corpo[:n] * rampa + trecho[-n:] * (1.0 - rampa)  # o fim continua no começo
    corpo /= max(np.abs(corpo).max(), 1e-6) / 0.9
    tmp = os.path.join(PASTA, nome + "_loop.wav")
    wav.write(tmp, sr, (corpo * 32767).astype(np.int16))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", "5",
                    os.path.join(SAIDA, nome + ".ogg")], check=True)
    print(nome, len(corpo) / sr, "s")
