# Gera sons/caminhao_ronco, caminhao_marcha, turbo (apito da ré) e freio_ar.ogg. Ronco e marcha: trechos do vídeo
# youtube.com/watch?v=lnL3Oj99i6A escolhidos pelo dono do jogo (yt-dlp -x --audio-format wav -> <pasta>/c.wav).
# uso: python3 tools/sons_caminhao.py sons <pasta_do_c.wav>
import numpy as np, wave, subprocess, sys
S=48000; O=sys.argv[1]; W=sys.argv[2]
w=wave.open(W+'/c.wav'); x=np.frombuffer(w.readframes(w.getnframes()),dtype=np.int16).reshape(-1,w.getnchannels()).mean(1)/32768.0
def loop(s,cf=0.5):
    n=int(cf*S); r=np.linspace(0,1,n); out=s[:-n].copy(); out[:n]=out[:n]*r+s[-n:]*(1-r); return out
def normal(s,pico=0.7): return s/np.abs(s).max()*pico
def nivela(s,jan=0.35): # tira o sobe-e-desce de volume do trecho (o loop não "balança")
    n=int(jan*S); env=np.sqrt(np.convolve(s*s,np.ones(n)/n,'same'))+1e-4; return s/env*env.mean()
def grava(nome,s,filtro=""):
    t=W+'/'+nome+'.wav'; ww=wave.open(t,'w'); ww.setnchannels(1); ww.setsampwidth(2); ww.setframerate(S); ww.writeframes((np.clip(s,-1,1)*32767).astype(np.int16).tobytes()); ww.close()
    subprocess.run(['ffmpeg','-v','error','-y','-i',t]+(['-af',filtro] if filtro else [])+['-c:a','libvorbis','-q:a','5',O+'/'+nome+'.ogg'],check=True)
# ronco: 8-12 s do vídeo (explosões ~57 Hz: seis em linha a ~1150 giros)
grava('caminhao_ronco', normal(loop(nivela(x[8*S:12*S]))))
# troca de marcha: 18-19 s, com entrada e saída suaves
m=x[18*S:19*S].copy(); f=int(0.05*S); m[:f]*=np.linspace(0,1,f); m[-f:]*=np.linspace(1,0,f)
grava('caminhao_marcha', normal(m))
rng=np.random.default_rng(3)
# ré: apito (rotor) com chiado de ar; 2 s, ciclos inteiros pra emendar sem estalo
t=np.arange(2*S)/S
ap=np.sin(2*np.pi*1500*t)+0.35*np.sin(2*np.pi*3000*t)
ru=np.convolve(rng.standard_normal(len(t)),np.ones(6)/6,'same')
grava('turbo', normal(ap*0.6+ru*0.25,0.5), "bandpass=f=1800:w=1.2:t=q")
# freio a ar: o "pssshhh" da válvula (ataque rápido, cai em ~1 s)
t=np.arange(int(1.3*S))/S; env=np.minimum(t/0.02,1)*np.exp(-t/0.45)
grava('freio_ar', normal(rng.standard_normal(len(t))*env,0.8), "highpass=f=1500,lowpass=f=9000")
