"""Relit le signal de TXT-INJECT avec le décodeur de TXT-DIRECT et compare les paquets.
Lancer avec tests/lancer.sh."""
import subprocess, sys, os, collections
import numpy as np
from scipy.ndimage import gaussian_filter1d
RACINE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTIL = RACINE + '/build/txt-inject'
DECODEUR = '/Applications/TXT-DIRECT.app/Contents/Resources/decoder/teletext'
DEMO = RACINE + '/exemples/demo.tti'
HAM = [0x15,0x02,0x49,0x5E,0x64,0x73,0x38,0x2F,0xD0,0xC7,0x8C,0x9B,0xA1,0xB6,0xFD,0xEA]
N = 100
ok = True
def controle(nom, vrai, detail=''):
    global ok; ok &= bool(vrai); print('✓' if vrai else '✗', nom, detail)
def emettre(sortie, *plus):
    return subprocess.run([OUTIL, 'emettre', DEMO, '--date', '1798459200', '--duree', '0', '--trames', str(N), '--sortie', sortie, *plus], capture_output=True, check=True).stdout
def paquets(b): return [b[i:i+42] for i in range(0, len(b) - 41, 42)]
def rangee(p):
    a, b = HAM.index(p[0]), HAM.index(p[1]); return (a & 7) or 8, a >> 3 | b << 1

t42 = emettre('t42'); tous = paquets(t42)
controle('débit : 16 paquets par trame', len(t42) == N * 16 * 42)
# Une rangée ne doit jamais partager la trame de son en-tête, même si le Pi décale les blocs.
def fautes(l, decalage):
    n = 0
    for t in range(decalage, len(l), 16):
        vus = set()
        for p in l[t:t+16]:
            m, r = rangee(p)
            if r == 0: vus.add(m)
            elif r < 29 and m in vus: n += 1
    return n
controle('délai en-tête → rangées, pour les 16 décalages possibles', sum(fautes(tous, d) for d in range(16)) == 0)
corps = [p for p in tous if 1 <= rangee(p)[1] <= 24]
controle('parité impaire des rangées', all(bin(o).count('1') & 1 for p in corps for o in p[2:]))

vbi = np.frombuffer(emettre('vbi'), np.uint8)
controle('taille du .vbi', vbi.size == N * 18 * 1440)
rng = np.random.default_rng(1)
def degrade(flou, bruit):
    x = vbi.reshape(-1, 1440).astype(np.float32)
    if flou: x = gaussian_filter1d(x, flou, axis=1)
    return np.clip(x + rng.normal(0, bruit, x.shape), 0, 255).astype(np.uint8).tobytes()
tous_vbi = paquets(emettre('t42', '--aligne'))
controle('délai respecté en sortie alignée', fautes(tous_vbi, 0) == 0)
attendu = collections.Counter(tous_vbi)
cas = [('signal propre', vbi.tobytes(), 1.0), ('signal flou et bruité', degrade(1.5, 6), 0.98)]
jobs = [(n, s, subprocess.Popen([DECODEUR, 'deconvolve', '-c', 'cx231xx', '-M', 'viterbi', '-t', '2', '--no-progress', '-'],
         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE), d) for n, d, s in cas]
import threading
res = {}
def lire(n, p, d): res[n] = p.communicate(d)
ths = [threading.Thread(target=lire, args=(n, p, d)) for n, s, p, d in jobs]
[t.start() for t in ths]; [t.join() for t in ths]
for n, seuil, p, _ in jobs:
    out, err = res[n]
    lus = collections.Counter(paquets(out)); bons = sum((lus & attendu).values())
    controle(f'{n} relu par TXT-DIRECT', p.returncode == 0 and bons >= seuil * len(tous), f'({bons}/{len(tous)} paquets identiques, {sum(lus.values())} lus)')
    if p.returncode: print(err.decode()[-600:])
# Aller-retour : un .t42 relu puis réémis garde les mêmes rangées.
f = RACINE + '/build/aller-retour.t42'; open(f, 'wb').write(t42)
r2 = paquets(subprocess.run([OUTIL, 'emettre', f, '--date', '1798459200', '--duree', '0', '--trames', str(N)], capture_output=True, check=True).stdout)
controle('.t42 rouvert et réémis à l’identique', {p for p in r2 if 1 <= rangee(p)[1] <= 28} == {p for p in tous if 1 <= rangee(p)[1] <= 28})
sys.exit(0 if ok else 1)
