#!/usr/bin/env python3
# Gera texturas/bloquete/cor.png e normal.png: piso de bloquete sextavado de concreto (pátios do IF e praças),
# 1024 px = 2 m, repetindo sem emenda. Cada peça com um tom um pouco diferente, borda chanfrada e junta de areia.
# Rodar: python3 tools/textura_bloquete.py
import os
import numpy as np
from PIL import Image
from scipy import spatial, ndimage

N = 1024
COLS, LINHAS = 8, 10  # peças por textura (8 x 10 = ~25 cm cada em 2 m)
rng = np.random.default_rng(3)
dx, dy = N / COLS, N / LINHAS
centros, tons = [], []
for j in range(LINHAS):
    for i in range(COLS):
        centros.append(((i + 0.5 * (j % 2)) * dx, (j + 0.5) * dy))
        tons.append(rng.normal(1.0, 0.035))
centros = np.array(centros)
tons = np.array(tons)
# cópias vizinhas pra repetir sem emenda
copias, tons_c = [], []
for ox in (-N, 0, N):
    for oy in (-N, 0, N):
        copias.append(centros + (ox, oy))
        tons_c.append(tons)
copias = np.concatenate(copias)
tons_c = np.concatenate(tons_c)
yy, xx = np.mgrid[0:N, 0:N]
pix = np.stack([xx.ravel() + 0.5, yy.ravel() + 0.5], 1)
d, idx = spatial.cKDTree(copias * (1.0, dx / dy)).query(pix * (1.0, dx / dy), k=2)
borda = ((d[:, 1] - d[:, 0]) * 0.5).reshape(N, N)  # distância até a junta (px)
tom = tons_c[idx[:, 0]].reshape(N, N)
# altura: junta funda, chanfro de ~8 px, topo com leve ruído
altura = np.clip(borda / 8.0, 0.0, 1.0)
ruido = ndimage.gaussian_filter(rng.normal(0, 1, (N, N)), 2, mode="wrap")
grao = ndimage.gaussian_filter(rng.normal(0, 1, (N, N)), 0.7, mode="wrap")
manchas = ndimage.gaussian_filter(rng.normal(0, 1, (N, N)), 60, mode="wrap")
manchas = manchas / (np.abs(manchas).max() + 1e-6)
h = altura + ruido * 0.02
cinza = np.array([0.58, 0.56, 0.53])
cor = cinza[None, None, :] * tom[..., None] * (1.0 + grao[..., None] * 0.05 + manchas[..., None] * 0.08)
areia = np.array([0.42, 0.38, 0.32])
junta = np.clip(1.0 - borda / 2.5, 0.0, 1.0)[..., None]
cor = cor * (0.75 + 0.25 * altura[..., None]) * (1 - junta) + areia * junta
pasta = os.path.join(os.path.dirname(__file__), "..", "texturas", "bloquete")
os.makedirs(pasta, exist_ok=True)
Image.fromarray((np.clip(cor, 0, 1) ** (1 / 1.0) * 255).astype(np.uint8)).save(os.path.join(pasta, "cor.png"))
gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 4.0
gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 4.0
nrm = np.stack([-gx, gy, np.ones_like(h)], -1)  # verde pra cima (OpenGL, como o Godot espera)
nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).save(os.path.join(pasta, "normal.png"))
print("ok:", os.path.abspath(pasta))
