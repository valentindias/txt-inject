// Envoi des paquets au Raspberry Pi par ssh. Portage de LiaisonPi (App/Sorties.swift) et de App/ModelePi.swift.
'use strict';
const { spawn } = require('child_process');
const { t } = require('./langues.js');

/** Le Pi donne son modèle, puis dit s'il peut émettre. */
const VERIFICATION = `M=$(tr -d '\\0' < /proc/device-tree/model); echo "TXT-INJECT-MODELE:$M"; case "$M" in *'Pi 5'*|*'Pi 400'*|*'Pi 500'*|*'Module 5'*) exit 5;; esac; test -x ~/raspi-teletext/teletext || exit 3; sudo -n true 2>/dev/null || exit 4; echo TXT-INJECT-PRET`;
/** utilisateur@adresse, sans rien qui puisse passer pour une option de ssh. */
const valide = (a) => /^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.:-]*$/.test(a);

const MODELES = { un: 'Pi 1 (A+ / B / B+)', deux: 'Pi 2 B', trois: 'Pi 3 (A+ / B / B+)', quatre: 'Pi 4 B', zero: 'Pi Zero / Zero W', zero2: 'Pi Zero 2 W' };
/** Prise à utiliser et système à installer. */
function aide(m) {
  const jack = t('jack 3,5 mm');
  const prise = m === 'un' ? t('prise RCA jaune (A, B) ou {0} (A+, B+)', jack) : m === 'zero' ? t('contacts « TV » à souder') : m === 'zero2' ? t('contacts à souder sous la carte') : jack;
  return `${prise} · Raspberry Pi OS Lite (${['un', 'deux', 'zero'].includes(m) ? '32-bit' : '64-bit'})` + (m === 'un' ? t(' · 512 Mo minimum') : '');
}
/** D'après le nom que le Pi donne lui-même, par exemple « Raspberry Pi 3 Model B Plus Rev 1.3 ». */
const reconnaitre = (n) => [['Pi Zero 2', 'zero2'], ['Pi Zero', 'zero'], ['Pi 2 Model', 'deux'], ['Pi 3 Model', 'trois'], ['Pi 4 Model', 'quatre'], ['Pi Model', 'un']].find(([x]) => n.includes(x))?.[1] || null;

/** Les raisons sont des fonctions : le journal les relit dans chaque langue. */
function raison(code, detail, connectee) {
  if (connectee) return () => t("la liaison avec le Pi s'est interrompue");
  if (code === 3) return () => t("raspi-teletext n'est pas installé sur le Pi (voir pi/installer.sh)");
  if (code === 4) return () => t('sudo demande un mot de passe sur le Pi');
  if (detail.includes('Permission denied')) return () => t('le Pi refuse la connexion : clé SSH à installer (ssh-copy-id)');
  return () => t('Pi injoignable') + (detail ? ` (${detail})` : '');
}

class LiaisonPi {
  /** `suivi('prete')`, puis `suivi('finie', raison)`. `essai` : vérifie seulement que le Pi est prêt. */
  constructor(adresse, { essai = false, ssh = 'ssh', suivi }) {
    this.recu = ''; this.prete = false; this.arret = false; let erreurs = '', fini = false;
    const finir = (r) => { if (!fini && !this.arret) { fini = true; suivi('finie', r); } };
    const p = (this.p = spawn(ssh, ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '-o', 'ServerAliveInterval=3', '-o', 'ServerAliveCountMax=3', '-o', 'StrictHostKeyChecking=accept-new',
      adresse, VERIFICATION + (essai ? '' : '; exec sudo -n ~/raspi-teletext/teletext -')], { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] }));
    p.stdin.on('error', () => {});                                  // connexion coupée : traitée à la fermeture
    p.stdout.on('data', (d) => { if (this.prete) return; this.recu += d; if (this.recu.includes('TXT-INJECT-PRET')) { this.prete = true; if (!essai && !this.arret) suivi('prete'); } });
    p.stderr.on('data', (d) => { erreurs = (erreurs + d).slice(-4000); });
    p.on('error', (e) => finir(e.code === 'ENOENT' ? () => t('ssh est introuvable sur cet ordinateur (client OpenSSH à installer)') : () => e.message));
    p.on('close', (code) => {
      if (essai && this.prete && !this.arret) { fini = true; suivi('prete'); return; }
      const m = this.modele;
      finir(code === 5 && !this.prete ? () => t('{0} : modèle non compatible, prends un Pi 1 à 4 ou un Zero', m) : raison(code, erreurs.trim().split(/\r?\n/).pop(), this.prete));
    });
    if (essai) p.stdin.end();
  }
  get modele() { return this.recu.split('\n').find((l) => l.startsWith('TXT-INJECT-MODELE:'))?.slice(18).trim() || ''; }
  /** Faux si le Pi ne suit plus (plus de 5 secondes en attente). */
  envoyer(paquets) { this.p.stdin.write(Buffer.from(paquets.flat())); return this.p.stdin.writableLength < 42 * 16 * 50 * 5; }
  fermer() { this.arret = true; this.p.stdin.end(); this.p.kill(); }
}
module.exports = { LiaisonPi, valide, MODELES, aide, reconnaitre };
