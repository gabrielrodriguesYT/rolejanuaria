# Gera sons/xj6.ogg: o ronco da Yamaha XJ6F de youtube.com/shorts/tAQv7IS4Ugk (escolhido pelo dono do jogo;
# yt-dlp -x --audio-format wav -> <pasta>/tAQv7IS4Ugk.wav). De 0,15 a 3,2 s ela puxa numa marcha (explosões de ~210 a
# ~340 Hz, 4 em linha: giro / 30); o tom é achatado (o tempo anda na proporção da frequência) pra virar um loop
# estável, levado pro corte de giro (12.000 rpm = 400 Hz), como os outros roncos gravados (scripts/moto.gd).
# Serve pras outras também (mesma linha forte = explosões, giro / 30):
#   ZX-10R: youtube.com/shorts/BmN6Kqpvh4s, uma marcha de 3,4 a 4,7 s:  ... BmN6Kqpvh4s 3.4 4.7 410 zx10r 450
#   CBR 1000RR-R: youtube.com/shorts/KyN4ekpJdE4, de 3 a 5,6 s:          ... KyN4ekpJdE4 3.0 5.6 330 cbr1000 483
#   Z900 forte: youtube.com/shorts/135kGUUl3E8, uma marcha de 9 a 11 s:  ... 135kGUUl3E8 9.0 11.0 365 z900 383
#   Z900 de boa (pouco acelerador): youtube.com/shorts/yGzLNnEdLRY, 10 a 13,5 s, ~3.300 rpm; segue a 3ª harmônica
#   (330 Hz, a mais limpa), daí o corte vezes 3; o tom sobe 3,5x, então o passa-baixa sobe junto:
#                                            ... yGzLNnEdLRY 10.0 13.5 330 z900_leve 1149 8750
#   MT-09 (3 cilindros): youtube.com/shorts/3WDFBz3VP10, a puxada em 1 marcha de 0,6 a 1,95 s; segue a linha de 2x a
#   volta do virabrequim (giro / 30). A puxada de 0,6 a 1,95 s ficou horrível (o tom mudava 70%: muito esticado); agora
#   o trecho logo depois da troca, quase parado (289 -> 324 Hz), sem abafar: ... 3WDFBz3VP10 2.3 3.15 289 mt09 367 16000
# uso: python3 tools/som_xj6.py sons <pasta> [id inicio fim hz_no_inicio nome hz_no_corte [passa_baixa_hz]]
import numpy as np, wave, subprocess, sys
S = 48000; O = sys.argv[1]; W = sys.argv[2]
ID, INI, FIM, F0, NOME, ALVO, PB = (sys.argv[3:] + ["tAQv7IS4Ugk", "0.15", "3.2", "210", "xj6", "400", "2500"][len(sys.argv[3:]):])
w = wave.open(W + '/' + ID + '.wav')
x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).reshape(-1, w.getnchannels()).mean(1) / 32768.0
s = x[int(float(INI) * S):int(float(FIM) * S)]
# frequência das explosões a cada 50 ms (pico entre 170 e 400 Hz, seguindo o anterior)
N = 8192; passo = int(0.05 * S); tempos = []; fs = []; f0 = float(F0)
for i in range(0, len(s) - N, passo):
    a = np.abs(np.fft.rfft(s[i:i + N] * np.hanning(N), 4 * N)); f = np.fft.rfftfreq(4 * N, 1 / S)
    m = (f > f0 * 0.9) & (f < f0 * 1.12); f0 = f[m][np.argmax(a[m])]
    tempos.append(i + N / 2); fs.append(f0)
fs = np.array(fs); print("explosões de %.0f a %.0f Hz" % (fs[0], fs[-1]))
assert abs(fs[0] / float(F0) - 1) < 0.1 and fs[-1] >= fs[0] * 0.95 and fs.max() < fs[0] * 1.8, fs # seguiu a mesma linha
fr = fs.mean()
fa = np.interp(np.arange(len(s)), tempos, fs)
pos = np.cumsum(fa / fr) # tempo novo: onde a frequência está alta, o trecho estica (tom fica fr)
pos -= pos[0]
s = np.interp(np.arange(0, pos[-1]), pos, s)
n = int(0.35 * S); env = np.sqrt(np.convolve(s * s, np.ones(n) / n, 'same')) + 1e-4; s = s / env * env.mean() # sem balançar
n = int(min(0.3, len(s) / S / 5) * S); r = np.linspace(0, 1, n); out = s[:-n].copy(); out[:n] = out[:n] * r + s[-n:] * (1 - r) # emenda do loop
out = out / np.abs(out).max() * 0.7
t = W + '/' + NOME + '.wav'; ww = wave.open(t, 'w'); ww.setnchannels(1); ww.setsampwidth(2); ww.setframerate(S)
ww.writeframes((out * 32767).astype(np.int16).tobytes()); ww.close()
k = float(ALVO) / fr
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', t, '-af', 'asetrate=%d,aresample=%d,lowpass=f=%s,lowpass=f=%s' % (S * k, S, PB, PB), '-c:a', 'libvorbis', '-q:a', '5', O + '/' + NOME + '.ogg'], check=True)
