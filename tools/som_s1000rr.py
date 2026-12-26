# Gera sons/s1000rr.ogg: o ronco da BMW S 1000 RR de um vídeo escolhido pelo dono do jogo (yt-dlp -x --audio-format
# wav -> <pasta>/<id>.wav), um trecho estável em loop, com o tom levado pro corte de giro (14.600 rpm), como os outros
# roncos gravados (scripts/moto.gd toca com tom = giro / corte).
# Atual: youtube.com/shorts/1nclwEoqNPA, 11,5 a 15,5 s, a linha forte é a volta do virabrequim (giro / 60).
# Antes: youtube.com/shorts/lmybiJq5mjM, 5,0 a 6,1 s, explosões (giro / 30), banda 280-400 Hz.
# Lenta fria (cold start, toca sem acelerar): ZNFtTYkJs6g 11,5 a 17,5 s, explosões a ~72 Hz, sem mudar o tom:
#   python3 tools/som_s1000rr.py sons <pasta> ZNFtTYkJs6g 11.5 17.5 50 100 30 s1000rr_lenta 0
# uso: python3 tools/som_s1000rr.py sons <pasta> [id inicio fim hz_min hz_max hz_por_giro [nome giro_alvo (0 = mesmo)]]
import numpy as np, wave, subprocess, sys
S = 48000; O = sys.argv[1]; W = sys.argv[2]
ID, INI, FIM, BMIN, BMAX, DIV, NOME, ALVO = (sys.argv[3:] + ["1nclwEoqNPA", "11.5", "15.5", "150", "260", "60", "s1000rr", "14600"][len(sys.argv[3:]):])
w = wave.open(W + '/' + ID + '.wav')
x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).reshape(-1, w.getnchannels()).mean(1) / 32768.0
s = x[int(float(INI) * S):int(float(FIM) * S)]
f = np.fft.rfftfreq(len(s), 1 / S); a = np.abs(np.fft.rfft(s * np.hanning(len(s))))
m = (f > float(BMIN)) & (f < float(BMAX)); f0 = f[m][np.argmax(a[m])]
giro = f0 * float(DIV)
assert 1000 < giro < 14600, giro
print("linha forte %.0f Hz = %.0f rpm" % (f0, giro))
n = int(0.35 * S); env = np.sqrt(np.convolve(s * s, np.ones(n) / n, 'same')) + 1e-4; s = s / env * env.mean() # sem balançar
n = int(0.3 * S); r = np.linspace(0, 1, n); out = s[:-n].copy(); out[:n] = out[:n] * r + s[-n:] * (1 - r) # emenda do loop
out = out / np.abs(out).max() * 0.7
t = W + '/' + NOME + '.wav'; ww = wave.open(t, 'w'); ww.setnchannels(1); ww.setsampwidth(2); ww.setframerate(S)
ww.writeframes((out * 32767).astype(np.int16).tobytes()); ww.close()
k = float(ALVO) / giro if float(ALVO) > 0 else 1.0
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', t, '-af', 'asetrate=%d,aresample=%d' % (S * k, S), '-c:a', 'libvorbis', '-q:a', '5', O + '/' + NOME + '.ogg'], check=True)
