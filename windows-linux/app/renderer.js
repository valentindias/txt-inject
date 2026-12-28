// TXT-INJECT pour Windows et Linux : état de l'application et interface. Portage de App/{Modele,Interface}.swift.
'use strict';
const { ipcRenderer, webUtils } = require('electron');
const fs = require('fs'), path = require('path');
const { pathToFileURL } = require('url');
const M = require('./moteur.js'), D = require('./dessin.js'), Auto = require('./auto.js');
const { t, LANGUES, langue, choisir, jeuLangue } = require('./langues.js');
const { layoutPage, drawTeletext, TT_RGB } = require('./rendu.js');
const { LiaisonPi, valide, MODELES, aide, reconnaitre } = require('./liaison.js');
const { hex, parite, ligne, copie } = M, { Pinceau } = D, $ = (id) => document.getElementById(id);
const maj = (s) => (langue() === 'de' ? s : M.sansAccent(s)).toUpperCase();

const C = ['var(--cyan)', 'var(--green)', 'var(--yellow)', 'var(--magenta)', 'var(--red)'];
const m = {
  onglet: 1, sortie: 'simulation', messageSortie: '', essaiPi: '', enLiaison: false, lignes: 16, duree: 8, nom: 'TXT-INJECT', horloge: true,
  source: 'barres', nomVideo: '', muet: true, exclues: new Set(), origine: {}, journal: [],
  diffusion: false, debut: 0, trames: 0, lignesEmises: 16, page: 0x100, iSous: 0, saisie: '', reveler: false,
  curseur: { r: 1, c: 0 }, outil: 'curseur', couleur: 7, texte: '', taille: 1, image: null, nomImage: '', reg: { style: 'dessin', grandeur: 17, luminosite: 0, inverser: false },
  pose: null, info: '', creation: null, numeroVoulu: '', liens: ['', '', '', ''], annulations: [],
  sousTitres: [], nomSRT: '', sousTitre: null, volet: 'auto', auto: Auto.defauts(), etatAuto: {},
  adressePi: localStorage.adressePi || '', modelePi: MODELES[localStorage.modelePi] ? localStorage.modelePi : 'quatre',
};
const service = new M.Service(), recepteur = new M.Recepteur();
let emetteur = null, liaison = null, minuterie = null, aEnregistrer = false, fichierSession = null, trait = null, glisse = null, clignote = true;
const donneesAuto = {}, essaiAuto = {}, enCours = new Set(), pagesAuto = {};

// ---------- Journal ----------
/** `f` est relue dans chaque langue : changer de langue retraduit aussi le journal. */
function noter(f, erreur = false) { m.journal.push({ date: new Date(), f, erreur }); if (m.journal.length > 300) m.journal.shift(); if (m.onglet === 4) rendrePane(); }

// ---------- Pages ----------
const numeros = () => service.numeros, sous = (n) => service.sous(n);
const courante = () => { const l = sous(m.page); return l[Math.min(m.iSous, l.length - 1)] || null; };
const nomOrigine = (o = '') => (o === '#auto' ? t('Automatique') : o === '#demo' ? t('Démo') : o === '#editeur' ? t('Éditeur') : o.startsWith('#copie') ? t('Copie de {0}', o.slice(6)) : o);
function titre(n) {
  const p = sous(n)[0]; if (!p) return '';
  for (const r of M.cles(p.rangees)) {
    let dessin = false; const { ttChar } = require('./rendu.js');
    const s = p.rangees[r].map((o) => { const c = o & 0x7F; if (c < 0x20) { if (c < 8) dessin = false; else if (c >= 0x11 && c <= 0x17) dessin = true; return ' '; } return dessin ? ' ' : ttChar(c, p.jeu); }).join('').split(' ').filter(Boolean).join(' ');
    if ((s.match(/\p{L}/gu) || []).length >= 3) return s;
  }
  return t('(sans texte)');
}
function charger(nom, octets) {
  const s = new M.Service();
  try { s.charger(nom === '#demo' ? 'demo.tti' : nom, octets); } catch { noter(() => t('{0} : fichier illisible ou format non pris en charge (.t42 ou .tti).', nomOrigine(nom)), true); return; }
  if (!s.nombre) { noter(() => t('{0} : aucune page trouvée.', nomOrigine(nom)), true); return; }
  for (const [n, l] of s.pages) { for (const p of l.values()) service.ajouter(p); m.origine[n] = nom; }
  const k = s.pages.size; noter(() => t('{0} : {1} pages ajoutées.', nomOrigine(nom), k));
  if (!service.pages.has(m.page)) aller(numeros()[0] ?? 0x100);
  pagesChangees();
}
function chargerFichier(f) { try { charger(path.basename(f), fs.readFileSync(f)); } catch { noter(() => t('{0} : fichier illisible ou format non pris en charge (.t42 ou .tti).', path.basename(f)), true); } }
async function ouvrirPages() {
  const r = await ipcRenderer.invoke('ouvrir', { properties: ['openFile', 'multiSelections'], filters: [{ name: '.t42 / .tti', extensions: ['t42', 'tti', 'ttix'] }] });
  if (!r.canceled) r.filePaths.forEach(chargerFichier);
}
async function enregistrer() {
  const r = await ipcRenderer.invoke('enregistrer', { defaultPath: t('mes-pages.tti'), filters: [{ name: '.tti', extensions: ['tti'] }] });
  if (r.canceled) return; const n = path.basename(r.filePath);
  try { fs.writeFileSync(r.filePath, service.exporterTTI()); noter(() => t('Pages enregistrées : {0}', n)); } catch (e) { noter(() => t('Enregistrement impossible : {0}', e.message), true); }
}
async function toutRetirer() {
  if (!await ipcRenderer.invoke('confirmer', { message: t('Retirer les {0} pages ?', numeros().length), detail: t('Les pages non enregistrées dans un fichier seront perdues.'), buttons: [t('Annuler'), t('Retirer')] })) return;
  numeros().forEach((n) => service.supprimer(n)); m.exclues.clear(); m.origine = {}; m.sousTitres = []; m.nomSRT = ''; m.sousTitre = null;
  for (const x of Auto.TYPES) { m.auto[x].actif = false; delete pagesAuto[x]; delete m.etatAuto[x]; }
  aller(0x100); pagesChangees();
}
function retirer(n) {
  for (const x of Auto.TYPES) if (pagesAuto[x] === n) { m.auto[x].actif = false; delete pagesAuto[x]; delete m.etatAuto[x]; }
  if (n === 0x888) { m.sousTitres = []; m.nomSRT = ''; m.sousTitre = null; }
  service.supprimer(n); m.exclues.delete(n); delete m.origine[n];
  noter(() => t("Page {0} retirée de la liste (le fichier d'origine n'est pas touché).", hex(n)));
  if (n === m.page) aller(numeros()[0] ?? 0x100); pagesChangees();
}
function pagesChangees() { aEnregistrer = true; emetteur?.actualiser(service.sans(m.exclues)); rendre(); }
function aller(n, i = 0) {
  Object.assign(m, { page: n, iSous: i, saisie: '', info: '', curseur: { r: 1, c: 0 }, annulations: [], pose: null, creation: null });
  recepteur.demander(n); lireLiens(); rendre();
}
function pas(d) { const l = numeros(); if (l.length) aller(l[(Math.max(0, l.indexOf(m.page)) + d + l.length) % l.length]); }
function pasSous(d) { const k = sous(m.page).length; if (k > 1) aller(m.page, (m.iSous + d + k) % k); }
function numeroLibre() {
  if (!service.pages.has(m.page)) return m.page; let n = m.page;
  do { n++; if ((n & 0xF) > 9) n = (n & 0xFF0) + 0x10; if ((n & 0xF0) > 0x90) n = (n & 0xF00) + 0x100; if (n > 0x899) n = 0x100; } while (service.pages.has(n) && n !== m.page);
  return n;
}
const numeroValide = (s) => { const n = /^[1-8]\d\d$/.test(s) ? parseInt(s, 16) : 0; return n || null; };
function numeroChoisi() {
  const n = numeroValide(m.numeroVoulu);
  return !n ? [null, t('Choisis un numéro de 100 à 899.')] : service.pages.has(n) ? [null, t('La page {0} existe déjà.', m.numeroVoulu)] : [n, ''];
}
function proposerPage(c) { m.numeroVoulu = hex(numeroLibre()); m.creation = c; rendre(); $('numero')?.select(); }
function validerCreation() {
  const [n] = numeroChoisi(); if (!n) return;
  if (m.creation === 'vierge') { service.ajouter(M.nouvelle(n, { jeu: jeuLangue() })); m.origine[n] = '#editeur'; aller(n); noter(() => t('Page {0} créée.', hex(n))); }
  else {
    const source = m.page, i = m.iSous;
    for (const a of sous(source)) {
      const p = copie(a), mag = a.numero >> 8, x = p.extras[27 * 16]; p.numero = n;
      if (mag !== n >> 8) {                                         // les liens sont codés par rapport au magazine de la page
        for (const k of M.cles(p.extras)) if (k >> 4 === 27) delete p.extras[k];
        if (x?.length === 40) p.extras[27 * 16] = M.Service.fastext(M.Service.liens(x, mag), n >> 8);
      }
      if (p.entete) {                                               // en-tête capturé : remplace l'ancien numéro par le nouveau
        const s = p.entete.map((o) => String.fromCharCode(o & 0x7F)).join(''), k = s.indexOf(hex(source));
        if (k >= 0) { p.entete = [...p.entete]; [...hex(n)].forEach((ch, q) => { p.entete[k + q] = parite(ch.charCodeAt(0)); }); }
      }
      service.ajouter(p);
    }
    m.origine[n] = '#copie' + hex(source); aller(n, i); noter(() => t('Page {0} dupliquée en {1}.', hex(source), hex(n)));
  }
  pagesChangees();
}
function nouvelleSousPage() {
  const l = sous(m.page); if (!l.length) return; let p = copie(l[l.length - 1]);
  if (l.length === 1 && p.code === 0) { service.supprimer(m.page); p.code = 1; service.ajouter(p); p = copie(p); }
  p.code++; if ((p.code & 0xF) > 9) p.code = (p.code & 0xF0) + 0x10;
  service.ajouter(p); aller(m.page, l.length); pagesChangees();
}

// ---------- Diffusion ----------
const sortiePrete = () => m.sortie === 'simulation' || valide(m.adressePi), nomSortie = () => (m.sortie === 'simulation' ? t('Simulation') : 'Raspberry Pi');
function demarrer() {
  if (!sortiePrete() || m.diffusion) return;
  m.messageSortie = ''; const pi = m.sortie === 'raspberry', lignes = pi ? 16 : m.lignes;
  emetteur = new M.Emetteur(service.sans(m.exclues), lignes); Object.assign(emetteur, { nom: m.nom, horloge: m.horloge, dureeSousPage: m.duree * 50, aligne: !pi });
  recepteur.vider(); recepteur.demande = m.page;
  Object.assign(m, { lignesEmises: lignes, trames: 0, debut: Date.now(), diffusion: true, sousTitre: null, enLiaison: pi });
  const n = numeros().length - m.exclues.size;
  if (pi) {
    noter(() => t('Diffusion vers {0} : {1} pages, {2} lignes par trame.', 'Raspberry Pi', n, lignes));
    liaison = new LiaisonPi(m.adressePi, { ssh: process.env.TXI_SSH || 'ssh', suivi: (e, r) => {
      if (!m.diffusion) return;
      if (e === 'prete') { m.enLiaison = false; m.debut = Date.now(); m.trames = 0; const x = retenirModele(liaison); noter(() => t('{0} connecté.', x)); if (m.source === 'video') lireVideo(); rendre(); }
      else { arreter(); echec(r); }
    } });
  } else noter(() => t('Diffusion simulée démarrée : {0} pages, {1} lignes par trame.', n, lignes));
  if (!pi) lireVideo(); minuterie = setInterval(avancer, 100); rendre();
}
function lireVideo() { if (m.source === 'video') { $('video').currentTime = 0; $('video').play().catch(() => {}); } }
function arreter() {
  if (!m.diffusion) return;
  clearInterval(minuterie); m.diffusion = m.enLiaison = false; emetteur = null; liaison?.fermer(); liaison = null; $('video').pause();
  const d = duree((Date.now() - m.debut) / 1000); noter(() => t('Diffusion arrêtée après {0}.', d));
  $('vbi').getContext('2d').clearRect(0, 0, 720, 36); rendre();
}
function echec(r) { m.messageSortie = r; noter(() => `Raspberry Pi : ${r()}`, true); rendre(); }
function retenirModele(l) { const n = l?.modele || '', v = reconnaitre(n); if (v) { m.modelePi = v; localStorage.modelePi = v; } return n || 'Raspberry Pi'; }
function essayerPi() {
  if (!valide(m.adressePi)) { m.essaiPi = () => t('Adresse attendue : utilisateur@adresse'); rendrePane(); return; }
  m.essaiPi = () => t('Essai…'); rendrePane();
  const l = new LiaisonPi(m.adressePi, { essai: true, ssh: process.env.TXI_SSH || 'ssh', suivi: (e, r) => { const n = e === 'prete' ? retenirModele(l) : ''; m.essaiPi = e === 'prete' ? () => t('{0} : prêt.', n) : r; rendrePane(); } });
}
function avancer() {
  if (!m.diffusion || m.enLiaison) return;
  majSousTitre();
  const voulu = Math.floor((Date.now() - m.debut) / 20) + (liaison ? 25 : 0), n = Math.min(50, voulu - m.trames); if (n <= 0) return;   // rattrapage limité à une seconde
  const dernieres = [];
  for (let k = 0; k < n; k++) {
    const q = emetteur.trameSuivante(); q.forEach((x) => recepteur.lire(x));
    if (liaison && !liaison.envoyer(q)) { arreter(); echec(() => t("la liaison avec le Pi s'est interrompue")); return; }
    if (k >= n - 2) dernieres.push(q);
  }
  m.trames = voulu;
  if (dernieres.length === 2 && Math.floor(m.trames / 5) % 2 === 0) dessinerVBI(dernieres);
  if (m.onglet !== 2) dessinerPage(); rendreTitreTT(); rendrePied();
}
/** Vraies lignes du signal : 18 par trame (la première et la dernière sont vides). */
function dessinerVBI(tr) {
  const x = $('vbi').getContext('2d'), d = x.createImageData(720, 36); d.data.fill(255); let y = 0;
  for (const q of tr) for (let i = -1; i < 17; i++, y++) { const l = q[i] ? M.Signal.rendre(q[i]) : null; for (let k = 0; k < 720; k++) d.data.fill(l ? l[k] : 16, (y * 720 + k) * 4, (y * 720 + k) * 4 + 3); }
  x.putImageData(d, 0, 0);
}
function cycle() { return numeros().filter((n) => !m.exclues.has(n)).reduce((s, n) => { const p = sous(n)[0]; return s + 1 + M.cles(p.rangees).length + M.cles(p.extras).length; }, 0) / ((m.diffusion ? m.lignesEmises : m.lignes) * 50); }
const duree = (s) => { const n = Math.max(0, Math.floor(s)); return [n / 3600, (n / 60) % 60, n % 60].map((x) => String(Math.floor(x)).padStart(2, '0')).join(':'); };

// ---------- Écran ----------
function cellules() {
  let rangees, entete, jeu;
  if (m.diffusion && m.onglet !== 2) ({ rangees, entete, jeu } = recepteur);
  else { const p = courante(); if (!p) return null; rangees = p.rangees; jeu = p.jeu; entete = M.texteEntete(p, m.nom, m.horloge, new Date()); }
  const rows = [[...Array(8).fill(0x20), ...entete]]; for (let i = 1; i <= 24; i++) rows.push(rangees[i] || Array(40).fill(0x20));
  return { cells: layoutPage({ rows }, '   P' + (m.saisie ? m.saisie.padEnd(3, '-') : hex(m.page))), jeu };
}
function dessinerPage() {
  const e = cellules(), ed = m.onglet === 2, k = $('cur').style;
  drawTeletext($('tt').getContext('2d'), 960, 720, e?.cells, e?.jeu ?? 4, m.reveler || ed, ed || clignote);
  $('ttVide').textContent = e ? '' : t("Page {0} absente.\n\nTape un autre numéro\nou crée-la dans l'éditeur.", hex(m.page));
  const z = glisse && m.outil !== 'curseur' ? { r1: Math.min(glisse.a.r, glisse.b.r), r2: Math.max(glisse.a.r, glisse.b.r), c1: m.outil === 'fond' ? 0 : Math.min(glisse.a.c, glisse.b.c), c2: m.outil === 'fond' ? 39 : Math.max(glisse.a.c, glisse.b.c) }
    : m.outil === 'curseur' ? { r1: m.curseur.r, r2: m.curseur.r, c1: m.curseur.c, c2: m.curseur.c } : null;
  k.display = ed && e && z ? 'block' : 'none';
  if (z) Object.assign(k, { left: z.c1 * 2.5 + '%', top: z.r1 * 4 + '%', width: (z.c2 - z.c1 + 1) * 2.5 + '%', height: (z.r2 - z.r1 + 1) * 4 + '%' });
  $('ecran').style.cursor = ed && m.outil !== 'curseur' ? 'crosshair' : 'default';
}

// ---------- Éditeur ----------
const rangee = (r) => D.net(courante()?.rangees[r]);
function retenir(p) { m.annulations.push(p); if (m.annulations.length > 200) m.annulations.shift(); }
function poser(p) { aEnregistrer = true; service.ajouter(p); emetteur?.remplacer(p); dessinerPage(); }
function modifier(f) { const a = courante(); if (!a) return; m.pose = null; retenir(a); const p = copie(a); f(p); poser(p); }
function annuler() { m.pose = null; const p = m.annulations.pop(); if (p) { poser(p); lireLiens(); } rendre(); }
function poserLigne(r, codes) { modifier((p) => { p.rangees[r] = codes.map(parite); }); }
function ecrire(codes, avance = true) { const { r, c } = m.curseur, l = rangee(r); codes.forEach((o, i) => { if (c + i < 40) l[c + i] = o; }); poserLigne(r, l); if (avance) m.curseur.c = Math.min(39, c + codes.length); }
function placerCurseur(p) {
  m.curseur = { ...p }; m.info = '';
  const e = m.outil === 'curseur' && cellules()?.cells[p.r]; if (!e) return;       // la palette prend la couleur du texte désigné
  const x = [p.c, p.c - 1].find((k) => k >= 0 && e[k].ch !== 0x20 && !e[k].hidden); if (x != null && e[x].fg) m.couleur = e[x].fg;
}
function choisirCouleur(i) {
  m.info = ''; m.couleur = i;
  if (m.outil === 'curseur') { if (Pinceau.mot(rangee(m.curseur.r), m.curseur.c)) colorier(m.curseur, m.curseur); else m.info = t('Couleur prête : tape ton texte'); }
  recomposer(); rendre();
}
function taper(octets) {
  m.info = ''; const { r, c } = m.curseur;
  if (octets.length === 1 && octets[0] === 0x20) { ecrire(octets); return; }
  const x = Pinceau.ecrire(rangee(r), c, octets, m.couleur || 7); poserLigne(r, x.ligne); m.curseur.c = Math.min(39, x.colonne + octets.length);
}
function basculerEffet(o) {
  m.outil = 'curseur'; const { r, c } = m.curseur, x = Pinceau.effet(rangee(r), c, o);
  if (!x) m.info = t("Ligne pleine : pas de case libre pour l'effet"); else { poserLigne(r, x.ligne); m.curseur.c = Math.min(39, c + x.decalage); } rendre();
}
const octetPave = () => { const l = rangee(m.curseur.r), o = l[m.curseur.c]; return Pinceau.enMosaique(l, m.curseur.c) && o & 0x20 ? o : 0x20; };
function basculerPave(i) { const { r, c } = m.curseur, x = Pinceau.ecrire(rangee(r), c, [(octetPave() ^ D.BITS[i]) | 0x20], 0x10 | (m.couleur || 7)); poserLigne(r, x.ligne); m.curseur.c = x.colonne; rendre(); }
function aideEditeur() {
  return m.info || t({ curseur: 'Clique une case, choisis une couleur, puis tape', peindre: 'Clique ou glisse pour peindre ; clique un mot pour le recolorer', fond: 'Clique une ligne pour colorier son fond',
    ecrit: 'Écris ton texte en bas, puis clique où le poser', image: 'Choisis une image en bas à droite', gomme: 'Clique ou glisse pour effacer textes et dessins' }[m.outil]);
}
const double = (p, r) => !!p?.rangees[r]?.some((o) => (o & 0x7F) === 0x0D);
/** La moitié basse d'un texte double hauteur appartient à la ligne du dessus. */
const rangeeReelle = (r) => (r > 1 && r < 24 && double(courante(), r - 1) ? r - 1 : r);
function poserTexte(p) {
  if (!m.texte.trim()) { m.info = t("Écris d'abord ton texte en bas à droite"); return; }
  const d = m.pose?.depart || courante(); if (!d) return; if (!m.pose) retenir(d);
  m.pose = { depart: d, r: Math.min(23, p.r > 1 && double(d, p.r - 1) ? p.r + 1 : p.r), c: p.c }; recomposer();
}
function recomposer() {
  const x = m.pose; if (!x) return; const q = copie(x.depart); let complet = true;
  if (m.outil === 'image') {
    if (!m.image) return; const g = { ...m.reg, couleur: m.couleur }, { l, h } = tailleImage(), k = new OffscreenCanvas(l * 2, h * 3), c = k.getContext('2d');
    c.fillStyle = '#000'; c.fillRect(0, 0, l * 2, h * 3); c.imageSmoothingQuality = 'high'; c.drawImage(m.image, 0, 0, l * 2, h * 3);
    const o = D.poserImage(D.preparerImage(c.getImageData(0, 0, l * 2, h * 3).data, l, h, g), g, q.rangees, x.r, x.c); for (const n in o) q.rangees[n] = o[n].map(parite);
  } else { const o = D.poserTexte(m.texte, m.taille, m.couleur, q.rangees, x.r, x.c, q.jeu); for (const n in o.rangees) q.rangees[n] = o.rangees[n].map(parite); complet = o.complet; }
  poser(q); m.info = t(complet ? 'Glisse pour déplacer ; Entrée pour terminer' : 'Tout ne tient pas : monte le texte ou réduis la taille'); rendreTitreTT();
}
const tailleImage = () => D.tailleImage(m.image.width, m.image.height, m.reg.grandeur);
async function ouvrirImage() {
  const r = await ipcRenderer.invoke('ouvrir', { properties: ['openFile'], filters: [{ name: 'Images', extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'avif'] }] });
  if (!r.canceled) await poserImage(r.filePaths[0]);
}
async function poserImage(f) {
  if (!courante()) return; const n = path.basename(f); let i;
  try { i = await createImageBitmap(new Blob([fs.readFileSync(f)])); const k = 1200 / Math.max(i.width, i.height); if (k < 1) i = await createImageBitmap(i, { resizeWidth: Math.max(1, Math.round(i.width * k)), resizeHeight: Math.max(1, Math.round(i.height * k)), resizeQuality: 'high' }); }
  catch { noter(() => t('{0} : image illisible.', n), true); m.info = t('Image illisible'); rendre(); return; }
  if (m.outil !== 'image') { changerOutil('image'); if (!m.couleur) m.couleur = 7; }
  m.creation = null; m.image = i; m.nomImage = n; deplacerImage({ r: 12, c: 20 }); rendre();
}
function deplacerImage(p) {
  const d = m.pose?.depart || courante(); if (!m.image || !d) return; if (!m.pose) retenir(d);
  const s = tailleImage(), r = Math.min(24 - s.h, Math.max(1, p.r - (s.h >> 1))), c = Math.min(40 - s.l, Math.max(1, p.c - (s.l >> 1)));
  m.pose = { depart: d, r: r > 1 && double(d, r - 1) ? Math.min(24 - s.h, r + 1) : r, c }; recomposer();
}
function terminerTexte() { if (!m.pose) poserTexte(m.curseur); else { m.pose = null; m.texte = ''; m.info = ''; } rendre(); }
function changerOutil(o) { m.outil = o; m.pose = null; m.info = ''; if (o !== 'image') m.image = null; if (o !== 'peindre' && o !== 'fond' && !m.couleur) m.couleur = 7; rendre(); }

/** Vrai si un clic ici peint des cases ; faux s'il vise un mot, à recolorer en entier. */
function commencerTrait(p) {
  const d = courante(); if (!d || (m.outil !== 'peindre' && m.outil !== 'gomme')) return false;
  const r = rangeeReelle(p.r); if (m.outil === 'peindre' && Pinceau.lettre(cellules().cells[r][p.c])) return false;
  trait = { depart: d, cases: {}, derniere: { r, c: p.c } }; retenir(d); suivreTrait(p); return true;
}
function suivreTrait(p) {
  const a = trait.derniere, b = { r: rangeeReelle(p.r), c: p.c }, n = Math.max(Math.abs(b.r - a.r), Math.abs(b.c - a.c));
  for (let i = 0; i <= n; i++) { const f = n ? i / n : 0; (trait.cases[Math.round(a.r + f * (b.r - a.r))] ||= {})[Math.round(a.c + f * (b.c - a.c))] = m.couleur; }
  trait.derniere = b; const q = copie(trait.depart); let exact = true;
  for (const r of M.cles(trait.cases)) {
    const l = D.net(trait.depart.rangees[r]);
    if (m.outil === 'gomme') { if (!trait.depart.rangees[r]) continue; const g = Pinceau.gommer(l, r, M.cles(trait.cases[r])); if (g) q.rangees[r] = g.map(parite); else delete q.rangees[r]; }
    else { const x = Pinceau.peindre(l, r, trait.cases[r]); if (x) { q.rangees[r] = x.ligne.map(parite); exact &&= x.exact; } else exact = false; }
  }
  poser(q);
  m.info = m.outil === 'gomme' ? (JSON.stringify(q.rangees) === JSON.stringify(trait.depart.rangees) ? '' : t('Effacé')) : t(!exact ? 'Peint au plus proche : il manque une case pour un code couleur' : m.couleur ? 'Peint' : 'Effacé');
}
function finirTrait() { if (JSON.stringify(trait.depart.rangees) === JSON.stringify(courante()?.rangees)) m.annulations.pop(); trait = null; }
/** Recolore des mots ou des fonds de ligne, d'une case à une autre. */
function colorier(a, b) {
  const p = courante(); if (!p) return;
  if (m.outil === 'peindre' && !m.couleur) { m.info = t('Le noir efface les dessins, pas le texte'); return; }
  const rangs = new Set(); for (let r = Math.min(a.r, b.r); r <= Math.max(a.r, b.r); r++) rangs.add(rangeeReelle(r));
  const neuves = {}; let refus = 0, decale = false, vu = false;
  for (const r of rangs) {
    const depart = rangee(r); let l = depart;
    if (m.outil === 'fond') { vu = true; const n = Pinceau.fond(l, r, m.couleur); if (n) { l = n.ligne; decale ||= n.decalage > 0; } else refus++; }
    else for (let c = Math.min(a.c, b.c), fin = Math.max(a.c, b.c); c <= Math.min(39, fin);) {
      const mot = Pinceau.mot(l, c); if (!mot) { c++; continue; }
      vu = true; let suite = mot[1] + 1; const n = Pinceau.texte(l, r, c, m.couleur);
      if (n) { l = n.ligne; suite += n.decalage; fin += n.decalage; decale ||= n.decalage > 0; } else refus++; c = suite;
    }
    if (l.some((o, i) => o !== depart[i])) neuves[r] = l.map(parite);
  }
  if (Object.keys(neuves).length) modifier((q) => Object.assign(q.rangees, neuves));
  m.info = t(!vu ? 'Rien à colorier ici : clique sur un mot' : refus ? 'Pas de case libre pour la couleur : ajoute un espace avant' : decale ? 'Colorié ; texte décalé pour loger la couleur' : Object.keys(neuves).length ? 'Colorié' : 'Déjà de cette couleur');
}

// ---------- Fastext ----------
function lireLiens() { const p = courante(), x = p?.extras[27 * 16]; m.liens = x?.length === 40 ? M.Service.liens(x, p.numero >> 8).slice(0, 4).map((n) => ((n & 0xFF) === 0xFF ? '' : hex(n))) : ['', '', '', '']; }
function validerLiens() { const l = m.liens.map((x) => numeroValide(x) ?? 0x8FF); modifier((p) => { p.extras[27 * 16] = M.Service.fastext([...l, 0x8FF, 0x100], p.numero >> 8); }); lireLiens(); rendre(); }
/** Pages proposées pour les liens vides : l'accueil, puis les pages qui suivent celle-ci, en boucle. */
function pagesALier() { const l = numeros().filter((n) => n !== m.page && n !== 0x888 && !m.exclues.has(n)), s = l.filter((n) => n !== 0x100); return [...l.filter((n) => n === 0x100), ...s.filter((n) => n > m.page), ...s.filter((n) => n < m.page)]; }
function nomLien(n) { if (n === 0x100) return t('Accueil'); if (!sous(n).length) return hex(n); const s = titre(n).replace(/ \d+\/\d+$/, ''); return s.startsWith('(') ? hex(n) : s; }
function remplirLiens() {
  const l = m.liens.map(numeroValide), libres = pagesALier().filter((n) => !l.includes(n)); if (!courante()) return;
  for (let i = 0; i < 4; i++) if (l[i] == null && libres.length) l[i] = libres.shift();
  modifier((p) => { p.extras[27 * 16] = M.Service.fastext([...l.map((n) => n ?? 0x8FF), 0x8FF, 0x100], p.numero >> 8); p.rangees[24] = ligne(l.flatMap((n, i) => [Auto.COULEURS_LIENS[i], ...M.coder(Auto.colonne(n ? nomLien(n) : '', 9), p.jeu)])); });
  lireLiens(); rendre();
}

// ---------- Sous-titres ----------
async function ouvrirSRT() { const r = await ipcRenderer.invoke('ouvrir', { properties: ['openFile'], filters: [{ name: '.srt', extensions: ['srt'] }] }); if (!r.canceled) lireSRT(r.filePaths[0]); }
function lireSRT(f) {
  let s; const n = path.basename(f);
  try { const b = fs.readFileSync(f); try { s = new TextDecoder('utf-8', { fatal: true }).decode(b); } catch { s = new TextDecoder('windows-1252').decode(b); } } catch { noter(() => t('Sous-titres illisibles.'), true); return; }
  const sec = (x) => { const p = x.trim().replace(',', '.').split(':').map((y) => parseFloat(y.slice(0, 6))); return p.length === 3 && p.every((y) => y >= 0) ? p[0] * 3600 + p[1] * 60 + p[2] : null; };
  const l = s.replace(/\r\n?/g, '\n').split(/\n\n+/).flatMap((b) => {
    const x = b.split('\n').filter(Boolean), i = x.findIndex((y) => y.includes('-->')); if (i < 0) return [];
    const [a, z] = x[i].split('-->').map(sec); return a == null || z == null ? [] : [{ debut: a, fin: z, lignes: x.slice(i + 1).map((y) => y.replace(/<[^>]+>/g, '')) }];
  });
  if (!l.length) { m.sousTitres = []; m.nomSRT = ''; noter(() => t('{0} : aucun sous-titre trouvé.', n), true); rendre(); return; }
  m.sousTitres = l; m.nomSRT = n; m.volet = 'srt'; m.sousTitre = null; service.supprimer(0x888);
  service.ajouter(M.nouvelle(0x888, { jeu: D.jeuPour(s, jeuLangue()), options: 0b10, rangees: { 24: ligne([]) } })); m.origine[0x888] = n;      // C6 : sous-titres
  noter(() => t('{0} : {1} sous-titres, page 888.', n, l.length)); pagesChangees();
}
/** Deux lignes de 34 colonnes au plus, en double hauteur dans un cadre (codes 0B / 0A). */
function rangeesSousTitre(l, jeu) {
  let o = [];
  for (const partie of l) { o.push(''); for (const mot of partie.split(' ').filter(Boolean)) { const d = o[o.length - 1]; if (d.length + mot.length + 1 <= 34) o[o.length - 1] = d ? d + ' ' + mot : mot; else o.push(mot); } }
  o = o.filter(Boolean).slice(0, 2);
  return Object.fromEntries(o.map((s, i) => { const c = M.coder(s, jeu).slice(0, 34); return [o.length === 1 ? 22 : 20 + i * 2, ligne([...Array((36 - c.length) >> 1).fill(0x20), 0x0D, 0x0B, 0x0B, ...c, 0x0A])]; }));
}
function majSousTitre() {
  const p = service.page(0x888, 0); if (!m.sousTitres.length || !p) return;
  const s = (Date.now() - m.debut) / 1000, i = m.sousTitres.findIndex((x) => x.debut <= s && s < x.fin), k = i < 0 ? null : i; if (k === m.sousTitre) return;
  m.sousTitre = k; poser({ ...copie(p), rangees: k == null ? { 24: ligne([]) } : rangeesSousTitre(m.sousTitres[k].lignes, p.jeu) }); if (m.onglet === 3) rendrePane();
}

// ---------- Contenu automatique ----------
const obtenir = async (u) => { let o; try { o = await ipcRenderer.invoke('telecharger', u); } catch { throw new Error(t('le site a refusé la demande')); } if (!o) throw new Error(t('le site a refusé la demande')); return o; };
function actualiserAuto() {
  for (const x of Auto.TYPES) {
    const c = m.auto[x]; if (!c.actif) { enleverAuto(x); continue; }
    if ((!essaiAuto[x] || Date.now() - essaiAuto[x] > (donneesAuto[x] ? Auto.delai(x) : 1) * 60e3) && !enCours.has(x)) {
      enCours.add(x); essaiAuto[x] = Date.now(); const source = c.source; if (!donneesAuto[x]) m.etatAuto[x] = { f: () => t('chargement…') };
      Auto.lire(x, source, obtenir).then((d) => [d], (e) => [null, e]).then(([d, e]) => {
        enCours.delete(x); if (!c.actif) return; if (c.source !== source) { delete essaiAuto[x]; return; }
        if (d) { donneesAuto[x] = { d, date: new Date() }; composerAuto(x); }
        else { const s = e instanceof SyntaxError ? Auto.vide().message : e.message; if (m.etatAuto[x]?.brut !== s) noter(() => `${Auto.nom(x)} : ${s}`, true); m.etatAuto[x] = { f: () => s, brut: s, erreur: true }; }
        if (m.onglet === 3) rendrePane();
      });
    } else if (donneesAuto[x]) composerAuto(x);                    // « en ce moment » change sans télécharger
  }
}
function relancerAuto(x) { delete donneesAuto[x]; delete essaiAuto[x]; delete m.etatAuto[x]; aEnregistrer = true; actualiserAuto(); rendrePane(); }
function composerAuto(x) {
  const { d, date } = donneesAuto[x], c = m.auto[x], n = numeroValide(c.numero), refus = (f) => { m.etatAuto[x] = { f, erreur: true }; };
  if (!n) return refus(() => t('numéro de 100 à 899'));
  if (pagesAuto[x] && pagesAuto[x] !== n) enleverAuto(x);
  if (service.pages.has(n) && (m.origine[n] !== '#auto' || Auto.TYPES.some((y) => y !== x && pagesAuto[y] === n))) return refus(() => t('la page {0} est déjà prise', c.numero));
  const liens = Auto.TYPES.filter((y) => m.auto[y].actif && numeroValide(m.auto[y].numero)).map((y) => ({ numero: numeroValide(m.auto[y].numero), nom: Auto.nom(y) }));
  const l = Auto.composer(x, d, n, liens, date, new Date()); if (!l.length) return refus(() => Auto.vide().message);
  const avant = sous(n), cle = (p) => JSON.stringify([p.rangees, p.extras, p.jeu]);
  if (avant.length === l.length && avant.every((a, i) => a.code === l[i].code)) l.forEach((p, i) => { if (cle(avant[i]) !== cle(p)) poser(p); });
  else { service.supprimer(n); l.forEach((p) => service.ajouter(p)); if (m.page === n) m.iSous = 0; m.origine[n] = '#auto'; pagesAuto[x] = n; pagesChangees(); }
  m.origine[n] = '#auto'; pagesAuto[x] = n; m.etatAuto[x] = { f: () => t('à jour, {0}', M.heure(date, false)) };
}
function enleverAuto(x) {
  const n = pagesAuto[x]; if (n == null) return; delete pagesAuto[x]; delete m.etatAuto[x]; if (m.origine[n] !== '#auto') return;
  service.supprimer(n); delete m.origine[n]; m.exclues.delete(n); if (n === m.page) aller(numeros()[0] ?? 0x100); pagesChangees();
}

// ---------- Session ----------
function enregistrerSession() {
  if (!aEnregistrer || !fichierSession) return; aEnregistrer = false;
  const s = { pages: numeros().flatMap(sous), exclues: [...m.exclues], origine: m.origine, nom: m.nom, horloge: m.horloge, lignes: m.lignes, duree: m.duree, source: m.source === 'video' ? 'barres' : m.source, sortie: m.sortie, auto: m.auto, page: m.page };
  try { fs.mkdirSync(path.dirname(fichierSession), { recursive: true }); fs.writeFileSync(fichierSession + '.tmp', JSON.stringify(s)); fs.renameSync(fichierSession + '.tmp', fichierSession); }
  catch (e) { noter(() => t('Sauvegarde automatique impossible : {0}', e.message), true); }
}
function reprendreSession() {
  let brut; try { brut = fs.readFileSync(fichierSession, 'utf8'); } catch { return false; }
  try {
    const s = JSON.parse(brut); if (!Array.isArray(s.pages) || !s.pages.every((p) => p.numero && p.rangees && p.extras)) throw new Error();
    s.pages.forEach((p) => service.ajouter(p)); m.exclues = new Set(s.exclues); for (const k of ['origine', 'nom', 'horloge', 'lignes', 'duree', 'source', 'sortie']) if (s[k] != null) m[k] = s[k];
    for (const x of Auto.TYPES) { if (s.auto?.[x]) m.auto[x] = s.auto[x]; const n = numeroValide(m.auto[x].numero); if (n && m.origine[n] === '#auto') pagesAuto[x] = n; }
    aller(service.pages.has(s.page) ? s.page : numeros()[0] ?? 0x100); const n = numeros().length; noter(() => t('Session précédente reprise : {0} pages.', n)); return true;
  } catch { try { fs.renameSync(fichierSession, fichierSession.replace(/\.json$/, `.illisible-${Math.floor(Date.now() / 1000)}.json`)); } catch {} noter(() => t('Session précédente illisible, mise de côté.'), true); return false; }
}

// ---------- Image ----------
function dessinerMire() {
  const x = $('mire').getContext('2d'), W = 768, H = 576; x.fillStyle = '#000'; x.fillRect(0, 0, W, H);
  if (m.source === 'barres') {
    ['#fff', '#bfbf00', '#00bfbf', '#00bf00', '#bf00bf', '#bf0000', '#0000bf', '#000'].forEach((c, i) => { x.fillStyle = c; x.fillRect(i * W / 8, 0, W / 8, H); });
    x.font = '32px Bedstead'; const w = x.measureText(' TXT-INJECT ').width; x.fillStyle = '#000'; x.fillRect((W - w) / 2, H / 2 - 26, w, 52); x.fillStyle = '#fff'; x.textBaseline = 'middle'; x.fillText(' TXT-INJECT ', (W - w) / 2, H / 2);
  } else if (m.source === 'grille') {
    x.strokeStyle = '#fff'; x.lineWidth = 1.5; x.beginPath(); for (let i = 0; i <= 16; i++) { x.moveTo(i * W / 16, 0); x.lineTo(i * W / 16, H); } for (let i = 0; i <= 12; i++) { x.moveTo(0, i * H / 12); x.lineTo(W, i * H / 12); }
    x.moveTo(W / 2 + H * 5 / 12, H / 2); x.arc(W / 2, H / 2, H * 5 / 12, 0, 7); x.stroke();
  }
  $('video').style.display = m.source === 'video' && m.nomVideo ? 'block' : 'none'; $('videoVide').textContent = m.source === 'video' && !m.nomVideo ? t("Choisis un fichier dans l'onglet 1.") : '';
}
function changerSource(s) { if (m.source === 'video' && s !== 'video') $('video').pause(); m.source = s; aEnregistrer = true; if (m.diffusion && !m.enLiaison && s === 'video') lireVideo(); rendre(); }
async function ouvrirVideo() {
  const r = await ipcRenderer.invoke('ouvrir', { properties: ['openFile'], filters: [{ name: 'Vidéo', extensions: ['mp4', 'm4v', 'mov', 'webm', 'mkv', 'ogv'] }] }); if (!r.canceled) choisirVideo(r.filePaths[0]);
}
function choisirVideo(f) { const n = path.basename(f); m.nomVideo = n; $('video').src = pathToFileURL(f).href; noter(() => t('Vidéo choisie : {0}', n)); changerSource('video'); }

// ---------- Interface ----------
/** Élément : e('div.classe', { attribut, onclick… }, enfants…) ; les textes ne sont jamais lus comme du HTML. */
function e(type, a = {}, ...enfants) {
  const [n, ...cl] = type.split('.'), x = document.createElement(n || 'div'); if (cl.length) x.className = cl.join(' ');
  for (const [k, v] of Object.entries(a)) { if (k.startsWith('on')) x[k] = v; else if (k === 'style') x.style.cssText = v; else if (k in x && k !== 'list') x[k] = v; else if (v != null && v !== false) x.setAttribute(k, v); }
  x.append(...enfants.flat(Infinity).filter((y) => y != null && y !== false)); return x;
}
const btn = (s, f, coul = 'cyan', plus = {}) => e('button.btn', { onclick: f, ...plus, style: `--b:var(--${coul});${/red|blue|panel/.test(coul) ? 'color:#fff;' : ''}${plus.style || ''}` }, maj(s));
const lbl = (s, coul, fg = '#000') => e('span.lbl', { style: `background:var(--${coul});color:${fg}` }, maj(s));
const hint = (s, c) => e('div.hint', { style: c ? `color:${c}` : '' }, s), h = (s) => e('div.h', {}, maj(s));
const choix = (valeur, options, f, plus = {}) => e('span.choice', {}, options.map(([v, s]) => e('button.btn' + (v === valeur ? '.on' : ''), { onclick: () => f(v), ...plus, 'aria-pressed': v === valeur }, maj(s))));
const coche = (on, s, f) => e('button.check', { onclick: () => f(!on), role: 'checkbox', 'aria-checked': on, 'aria-label': s || null }, e('span.box' + (on ? '.on' : '')), s);
const champ = (id, v, f, { entree, echap, ...a } = {}) => e('input', { type: 'text', id, value: v, spellcheck: false, oninput: (x) => f(x.target.value), ...a, onkeydown: (x) => { if (x.key === 'Enter') { if (entree) entree(); else x.target.blur(); } if (x.key === 'Escape') { echap?.(); x.target.blur(); } } });
const menu = (id, v, options, f, a = {}) => e('select', { id, onchange: (x) => f(x.target.value), ...a }, options.map(([k, s]) => e('option', { value: k, selected: k === v }, s)));
/** Remplace le contenu d'une zone sans perdre la saisie en cours. */
function remplir(id, ...enfants) {
  const z = $(id), a = document.activeElement, garde = a && a.id && z.contains(a) ? [a.id, a.selectionStart, a.selectionEnd] : null, haut = z.scrollTop;
  z.replaceChildren(...enfants.flat(Infinity).filter((x) => x != null && x !== false)); z.scrollTop = haut;
  if (garde) { const n = $(garde[0]); if (n) { n.focus(); if (garde[1] != null && n.setSelectionRange) n.setSelectionRange(garde[1], garde[2]); } }
}
function rendre() { document.documentElement.lang = langue(); rendreTete(); rendreBarre(); dessinerMire(); rendreTitreTT(); rendreTelecommande(); rendreOnglets(); rendrePane(); rendrePied(); dessinerPage(); }
function rendreTete() {
  const d = new Date();
  remplir('hdr', e('span', { style: m.saisie ? 'color:var(--yellow)' : '' }, 'P' + (m.saisie ? m.saisie.padEnd(3, '-') : hex(m.page))), e('span', { style: 'color:var(--cyan)' }, '  TXT-INJECT  '), hex(m.page),
    m.diffusion && e('span', { style: 'color:var(--red)' }, t(m.sortie === 'simulation' ? '  ● SIMULATION' : '  ● ANTENNE')), e('span.sp'), maj(M.jour(d, true)) + ' ', e('span', { style: 'color:var(--yellow)' }, M.heure(d)));
}
function rendreBarre() {
  const pret = sortiePrete(), msg = m.messageSortie ? m.messageSortie() : m.sortie === 'simulation' ? t("Simulation : pour découvrir l'app sans matériel") : 'Raspberry Pi' + (pret ? '' : ' : ' + t("indique son adresse dans l'onglet 5"));
  remplir('rec', m.diffusion
    ? [btn(t('■ ARRETER'), arreter, 'red', { style: 'font-size:16px;padding:6px 12px' }), e('span', { style: `font-size:15px;color:var(--${m.enLiaison ? 'yellow' : 'red'})` }, t(m.sortie === 'simulation' ? '● DIFFUSION SIMULEE' : m.enLiaison ? 'CONNEXION…' : '● EN DIFFUSION')), m.sortie !== 'simulation' && e('span.dim', {}, nomSortie())]
    : [btn(t('► DIFFUSER'), demarrer, 'green', { disabled: !pret, style: 'font-size:16px;padding:6px 12px' }), e('span.un', { style: `color:var(--${m.messageSortie || !pret ? 'yellow' : 'dim'})` }, msg)]);
  remplir('imgTitre', lbl(t('IMAGE'), 'blue', '#fff'), e('span.un', {}, m.source === 'video' ? m.nomVideo : t({ barres: 'Mire à barres', grille: 'Grille', noir: 'Noir' }[m.source])), e('span.sp'),
    m.source === 'video' && btn(t(m.muet ? 'SON COUPE' : 'SON'), () => { m.muet = !m.muet; $('video').muted = m.muet; rendreBarre(); }, m.muet ? 'red' : 'green'));
}
function rendreTitreTT() {
  const ed = m.onglet === 2, l = sous(m.page), i = m.diffusion && !ed ? Math.max(0, l.findIndex((p) => p.code === recepteur.code)) : m.iSous;
  const cle = [ed, m.diffusion, recepteur.recue, l.length, i, langue(), ed && aideEditeur()].join(); if (rendreTitreTT.cle === cle) return; rendreTitreTT.cle = cle;
  remplir('ttTitre', lbl(t(ed ? 'EDITION' : 'TELETEXTE'), ed ? 'green' : 'yellow'), e('span.dim.un', { title: ed ? aideEditeur() : '' }, ed ? aideEditeur() : t(m.diffusion ? 'Reçu comme sur un téléviseur' : 'Aperçu')), e('span.sp'),
    m.diffusion && !ed && lbl(t(recepteur.recue ? 'RECUE' : 'RECHERCHE'), recepteur.recue ? 'green' : 'red', recepteur.recue ? '#000' : '#fff'), l.length > 1 && e('span', { style: 'color:var(--cyan)' }, `${i + 1}/${l.length}`));
}
function rendreTelecommande() {
  const off = { disabled: sous(m.page).length < 2 || (m.diffusion && m.onglet !== 2) };
  remplir('telecommande', btn('◄ P-', () => pas(-1), 'red'), btn('P+ ►', () => pas(1), 'green'), btn(t('◄ SOUS-P'), () => pasSous(-1), 'yellow', off), btn(t('SOUS-P ►'), () => pasSous(1), 'cyan', off), e('span.sp'),
    btn(t('?REVELER'), () => { m.reveler = !m.reveler; rendre(); }, m.reveler ? 'magenta' : 'panel'));
}
function rendreOnglets() {
  document.documentElement.style.setProperty('--c', C[m.onglet - 1]);
  remplir('tabs', ['Sortie / Image', 'Éditeur', 'Télétexte', 'Journal', 'Paramètres'].map((s, i) => e('button.tab' + (m.onglet === i + 1 ? '.on' : ''), { style: `--t:${C[i]}`, role: 'tab', 'aria-selected': m.onglet === i + 1, onclick: () => { m.onglet = i + 1; rendre(); $('pane').scrollTop = 0; } }, e('b', {}, String(i + 1)), maj(t(s)))));
}
function rendrePied() {
  const c = cycle(), s = (x) => x.toLocaleString(langue(), { minimumFractionDigits: 1, maximumFractionDigits: 1 }) + ' s', on = m.diffusion;
  remplir('foot', [['Sortie', m.sortie === 'simulation' ? 'SIMUL.' : 'RASPI', 'yellow'], ['Durée', on ? duree(m.trames / 50) : '—'], ['Trames', on ? m.trames : '—'], ['Paquets', on ? `${m.lignesEmises * 50} /s` : '—', on ? 'green' : 'white'], ['Pages', numeros().length - m.exclues.size], ['Cycle', c < 0.1 ? '< ' + s(0.1) : s(c), c > 25 ? 'yellow' : 'white']]
    .map(([l, v, k = 'white']) => e('span', {}, maj(t(l)), e('b', { style: `--v:var(--${k})` }, String(v)))));
}
function rendrePane() { remplir('pane', [ongletSortie, ongletEditeur, ongletTeletexte, ongletJournal, ongletParametres][m.onglet - 1]()); }

function ongletSortie() {
  const carte = (id, nom, detail, pret) => e('button.sortie' + (m.sortie === id ? '.on' : '') + (m.diffusion && m.sortie !== id ? '.off' : ''), { onclick: () => { if (m.diffusion) return; m.sortie = id; m.messageSortie = ''; aEnregistrer = true; rendre(); } },
    e('span.box' + (m.sortie === id ? '.on' : '')), e('span.col', { style: 'gap:4px' }, e('span.row', { style: 'font-size:16px' }, nom, lbl(t(pret ? 'PRET' : 'A REGLER'), pret ? 'green' : 'yellow')), e('span.dim.petit', {}, detail)));
  return e('div.cols', {}, e('div.col', { style: 'flex:1' }, h(t('Où envoyer le signal')), carte('simulation', t('Simulation'), t('Aucun matériel · tout reste sur cet ordinateur'), true), carte('raspberry', 'Raspberry Pi', t('Composite PAL · Pi 1 à 4 et Zero · réseau (SSH)'), valide(m.adressePi)),
    hint(t('La sortie UltraStudio (SDI) et les sources NDI existent seulement sur Mac.'))),
  e('div.col', { style: 'flex:1' }, h(t('Image envoyée avec le télétexte')), choix(m.source, [['barres', t('Barres')], ['grille', t('Grille')], ['noir', t('Noir')]], changerSource),
    e('div.row', {}, choix(m.source, [['video', t('Fichier vidéo')]], changerSource), btn(t('CHOISIR…'), ouvrirVideo, 'white'), e('span.dim.petit.un', {}, m.nomVideo || t('aucun fichier'))),
    hint(t('La vidéo démarre avec DIFFUSER et tourne en boucle.')), m.sortie === 'raspberry' && hint(t("L'image reste sur l'ordinateur : le Pi reçoit seulement le télétexte."))));
}
function ongletEditeur() {
  const vide = !courante(), off = { disabled: vide }, noms = ['Noir', 'Rouge', 'Vert', 'Jaune', 'Bleu', 'Magenta', 'Cyan', 'Blanc'];
  const sert = m.outil !== 'gomme' && (m.outil !== 'image' || m.reg.style === 'uneCouleur'), noir = m.outil === 'peindre' || m.outil === 'fond';
  const l = (s, ...x) => e('div.row' + (vide ? '.off' : ''), {}, e('span.t74', {}, s), x);
  const gauche = e('div.col', { style: 'width:640px;flex:none' },
    e('div.row', {}, btn(t('+ PAGE'), () => proposerPage('vierge'), 'green'), btn(t('DUPLIQUER'), () => proposerPage('copie'), 'green', off), btn(t('IMAGE…'), ouvrirImage, 'cyan', off), btn(t('+ SOUS-PAGE'), nouvelleSousPage, 'green', off), btn(t('ANNULER'), annuler, 'white', { disabled: !m.annulations.length }),
      btn(t('VIDER LA LIGNE'), () => { modifier((p) => { delete p.rangees[m.curseur.r]; }); m.curseur.c = 0; rendre(); }, 'red', off)),
    l(t('Souris'), choix(m.outil, [['curseur', t('Curseur')], ['peindre', t('Colorier')], ['fond', t('Fond')], ['ecrit', t('Texte')], ['gomme', t('Gomme')]], changerOutil)),
    l(t('Couleur'), [1, 2, 3, 4, 5, 6, 7, 0].map((i) => { const x = i === 0 ? t(m.outil === 'fond' ? 'Sans fond' : 'Effacer') : t(noms[i]); return e('button.coul' + (sert && m.couleur === i ? '.on' : '') + (!sert || (!i && !noir) ? '.off' : ''), { style: `background:${TT_RGB[i]}`, title: x, 'aria-label': x, onclick: () => choisirCouleur(i) }, i ? '' : '×'); })),
    l(t('Effets'), [['DOUBLE', 0x0D], ['CLIGNOTE', 0x08], ['MASQUE', 0x18]].map(([s, o]) => btn(t(s), () => basculerEffet(o), 'panel'))),
    l('Fastext', m.liens.map((v, i) => champ('lien' + i, v, (x) => { m.liens[i] = x; }, { maxLength: 3, placeholder: '---', entree: validerLiens, style: `width:58px;border-color:${['var(--red)', 'var(--green)', 'var(--yellow)', 'var(--cyan)'][i]}` })), btn(t('VALIDER'), validerLiens, 'panel'),
      btn(t('REMPLIR'), remplirLiens, 'green', { disabled: vide || !pagesALier().length, title: t('Complète les liens vides et écrit leurs noms sur la ligne 24') })));
  return e('div.cols', {}, gauche, e('div.col', { style: 'flex:1' }, m.creation ? panneauCreation() : e('div.col' + (vide ? '.off' : ''), {}, m.outil === 'ecrit' ? panneauTexte() : m.outil === 'image' ? panneauImage() : panneauPave())));
}
function panneauPave() {
  const o = octetPave();
  return [h(t('Pavé mosaïque')), e('div.row', { style: 'gap:14px;align-items:flex-start' }, e('div.pave', {}, D.BITS.map((b, i) => e('button', { onclick: () => basculerPave(i), 'aria-label': `${i + 1}`, style: o & b ? `background:${TT_RGB[m.couleur || 7]}` : '' }))),
    e('div.col', {}, t('Ligne {0} · colonne {1}', m.curseur.r, m.curseur.c), hint(t('Couleur : change le mot sous le curseur et le texte que tu tapes.')), hint(t('Pavé : dessine dans la case, avec la même couleur.')), hint(t('Effets : du mot sous le curseur à la fin de la ligne ; reclique pour enlever.'))))];
}
function panneauTexte() {
  const posee = { disabled: !m.pose };
  return [h(t('Texte à poser')), champ('texte', m.texte, (x) => { m.texte = x; recomposer(); }, { placeholder: t('Ton texte ici'), entree: terminerTexte }), choix(m.taille, ['Normal', 'Haut', 'Grand', 'Très grand', 'Géant'].map((s, i) => [i, t(s)]), (v) => { m.taille = v; recomposer(); rendre(); }),
    hint(t(['1 ligne de haut.', 'Double hauteur du télétexte, 2 lignes.', 'Capitales en mosaïque, 2 lignes, 19 lettres de large.', 'En mosaïque, 3 ou 4 lignes, 13 lettres de large.', 'En mosaïque, 5 à 7 lignes, 6 lettres de large.'][m.taille])),
    e('div.row', {}, btn(t('TERMINER'), terminerTexte, 'green', posee), btn(t('ENLEVER'), annuler, 'red', posee))];
}
function panneauImage() {
  const regler = (k) => (v) => { m.reg[k] = v; if (k === 'grandeur' && m.pose) { const s = tailleImage(); m.pose.r = Math.min(24 - s.h, m.pose.r); m.pose.c = Math.min(40 - s.l, m.pose.c); } recomposer(); if (k !== 'luminosite') rendre(); };
  return [e('div.row', {}, h(t('Image en télétexte')), e('span.dim.petit.un', {}, m.nomImage)), choix(m.reg.style, [['dessin', t('Dessin / logo')], ['photo', t('Photo')], ['uneCouleur', t('Une couleur')]], regler('style')), choix(m.reg.grandeur, D.GRANDEURS.map((g, i) => [g, t(['Petite', 'Moyenne', 'Grande', 'Page'][i])]), regler('grandeur')),
    e('div.row', {}, t('Luminosité'), e('input', { type: 'range', min: -1, max: 1, step: 0.05, value: m.reg.luminosite, id: 'lum', 'aria-label': t('Luminosité'), oninput: (x) => regler('luminosite')(+x.target.value) }), coche(m.reg.inverser, t('Inverser'), regler('inverser'))),
    e('div.row', {}, btn(t('TERMINER'), () => changerOutil('curseur'), 'green'), btn(t('ENLEVER'), () => { annuler(); changerOutil('curseur'); }, 'red', { disabled: !m.pose }), btn(t('AUTRE IMAGE…'), ouvrirImage, 'white'))];
}
function panneauCreation() {
  const c = m.creation === 'copie', [n, refus] = numeroChoisi(), fermer = () => { m.creation = null; rendre(); };
  return [h(c ? t('Dupliquer la page {0}', hex(m.page)) : t('Nouvelle page vierge')), e('div.row', {}, t('Numéro de la page'), champ('numero', m.numeroVoulu, (x) => { m.numeroVoulu = x; rendrePane(); }, { maxLength: 3, entree: validerCreation, echap: fermer, style: `width:64px;font-size:20px;color:var(--yellow);border-color:var(--${n ? 'green' : 'red'})` })),
    hint(refus || t(c ? 'Tout est copié : textes, couleurs, sous-pages et liens Fastext.' : 'Numéro libre. La page sera entièrement vide.'), refus ? 'var(--yellow)' : ''), e('div.row', {}, btn(t(c ? 'DUPLIQUER' : 'CREER'), validerCreation, 'green', { disabled: !n }), btn(t('FERMER'), fermer, 'panel'))];
}
function ongletTeletexte() {
  const l = numeros(), vide = { disabled: !l.length };
  const auto = Auto.TYPES.map((x) => {
    const c = m.auto[x], s = m.etatAuto[x], fini = () => { c.numero = $('num-' + x).value; const v = $('src-' + x).value, change = v !== c.source; c.source = v; aEnregistrer = true; if (change) relancerAuto(x); else { actualiserAuto(); rendrePane(); } };
    return e('div.col', { style: 'gap:2px' }, e('div.row', {}, e('span', { style: 'width:118px' }, coche(c.actif, Auto.nom(x), (v) => { c.actif = v; relancerAuto(x); })), champ('num-' + x, c.numero, () => {}, { maxLength: 3, onchange: fini, style: 'width:46px' }), champ('src-' + x, c.source, () => {}, { placeholder: Auto.invite(x), onchange: fini, style: 'width:178px' }), btn('↻', () => relancerAuto(x), 'panel', { disabled: !c.actif, 'aria-label': '↻' })),
      e('span.un', { style: `font-size:11px;min-height:13px;padding-left:22px;color:var(--${s?.erreur ? 'red' : 'green'})` }, s ? s.f() : ''));
  });
  const srt = [h(t('Sous-titres (page 888)')), e('div.row', {}, btn(t('CHOISIR UN .SRT…'), ouvrirSRT, 'yellow'), e('span.dim.petit.un', {}, m.nomSRT ? t('{0} · {1} sous-titres', m.nomSRT, m.sousTitres.length) : t('aucun fichier'))), m.nomSRT && e('div', {}, btn(t('VOIR LA PAGE 888'), () => aller(0x888), 'panel')),
    e('div', { style: 'color:var(--yellow)' }, m.sousTitre != null ? m.sousTitres[m.sousTitre].lignes.join(' / ') : m.diffusion && m.nomSRT ? t('(aucun sous-titre en ce moment)') : ''), hint(t('Le minutage commence quand tu cliques sur DIFFUSER.'))];
  return e('div.cols', {}, e('div.col', { style: 'flex:1' }, e('div.row', {}, btn(t('+ AJOUTER .T42 / .TTI…'), ouvrirPages, 'yellow'), btn(t('ENREGISTRER TOUT…'), enregistrer, 'white', vide), btn(t('TOUT RETIRER…'), toutRetirer, 'panel', { ...vide, style: 'color:var(--red)' }), e('span.dim.petit.un', {}, t('Case cochée = page diffusée'))),
    e('div', { id: 'liste' }, l.map((n) => { const k = sous(n).length, on = !m.exclues.has(n); return e('div.page' + (n === m.page ? '.on' : ''), {}, coche(on, '', () => { if (on) m.exclues.add(n); else m.exclues.delete(n); pagesChangees(); }),
      e('button.p', { onclick: () => aller(n) }, e('span', { style: 'font-size:16px;color:var(--yellow)' }, hex(n)), e('span.col', { style: 'gap:3px' }, e('span.un.petit', { style: on ? '' : 'color:var(--dim)' }, titre(n)), e('span.un.dim', { style: 'font-size:10px' }, nomOrigine(m.origine[n]) + (k > 1 ? t(' · {0} sous-pages', k) : '')))),
      e('button.x', { onclick: () => retirer(n), title: t('Retirer de la liste'), 'aria-label': t('Retirer de la liste') }, '×')); }))),
  e('div.col', { style: 'width:400px;flex:none;gap:6px' }, choix(m.volet, [['auto', t('Pages automatiques')], ['srt', t('Sous-titres')]], (v) => { m.volet = v; rendrePane(); }), m.volet === 'auto' ? auto : srt));
}
function ongletJournal() { return e('div', { id: 'log' }, [...m.journal].reverse().map((l) => e('div', {}, e('span', { style: 'color:var(--cyan);margin-right:10px' }, M.heure(l.date)), e('span', { style: l.erreur ? 'color:var(--red)' : '' }, l.f())))); }
function ongletParametres() {
  const reg = (s, ...x) => e('div.reg', {}, e('span', {}, s), x), change = (k, f) => (v) => { m[k] = v; aEnregistrer = true; f?.(v); rendre(); };
  return e('div.cols', {}, e('div.col', {}, h(t('Langue')), e('div.col', { style: 'gap:4px' }, Object.entries(LANGUES).map(([k, s]) => e('span.choice', {}, e('button.btn' + (k === langue() ? '.on' : ''), { style: 'width:120px;text-align:left', lang: k, onclick: () => { changerLangue(k); } }, M.sansAccent(s).toUpperCase()))))),
    e('div.col', { style: 'flex:1' }, h(t('Signal')), reg(t('Lignes par trame'), choix(m.lignes, [4, 8, 12, 16].map((n) => [n, String(n)]), change('lignes'), { disabled: m.diffusion })), reg(t('Sous-page affichée'), choix(m.duree, [4, 8, 15, 30].map((n) => [n, n + ' s']), change('duree', (v) => { if (emetteur) emetteur.dureeSousPage = v * 50; }))), hint(t("Moins de lignes : pages plus lentes à arriver. Se règle à l'arrêt."))),
    e('div.col', { style: 'flex:1.2' }, h(t('Service')), reg(t('Nom du service'), champ('nom', m.nom, (v) => { m.nom = v; aEnregistrer = true; if (emetteur) emetteur.nom = v; dessinerPage(); })),
      reg(t('Adresse du Pi'), champ('adresse', m.adressePi, (v) => { m.adressePi = v.trim(); localStorage.adressePi = m.adressePi; rendreBarre(); }, { placeholder: 'pi@192.168.1.50', disabled: m.diffusion }), btn(t('ESSAYER'), essayerPi, 'white', { disabled: m.diffusion })),
      reg(t('Modèle du Pi'), menu('modele', m.modelePi, Object.entries(MODELES), (v) => { m.modelePi = v; localStorage.modelePi = v; m.essaiPi = ''; rendrePane(); }, { disabled: m.diffusion })), hint(m.essaiPi ? m.essaiPi() : aide(m.modelePi), m.essaiPi ? 'var(--yellow)' : ''),
      coche(m.horloge, t("Heure de l'ordinateur dans l'en-tête"), change('horloge', (v) => { if (emetteur) emetteur.horloge = v; }))));
}
function changerLangue(l) { choisir(l); M.jourDe(langue()); localStorage.lang = langue(); m.info = ''; rendreTitreTT.cle = ''; for (const x of Auto.TYPES) if (donneesAuto[x] && m.auto[x].actif) composerAuto(x); rendre(); }

// ---------- Souris et clavier ----------
const position = (x) => { const b = $('tt').getBoundingClientRect(); return { r: Math.min(24, Math.max(1, Math.floor((x.clientY - b.top) / b.height * 25))), c: Math.min(39, Math.max(0, Math.floor((x.clientX - b.left) / b.width * 40))) }; };
$('ecran').addEventListener('pointerdown', (x) => {
  if (m.onglet !== 2 || x.button || !courante()) return; x.preventDefault(); document.activeElement?.blur(); $('ecran').setPointerCapture(x.pointerId);
  const p = position(x); glisse = { a: p, b: p, peint: commencerTrait(p) }; bouger(p, false);
});
function bouger(p, fin) {
  glisse.b = p;
  if (m.outil === 'curseur') placerCurseur(p); else if (m.outil === 'ecrit') poserTexte(p); else if (m.outil === 'image') deplacerImage(p); else if (glisse.peint) { if (!fin) suivreTrait(p); }
  dessinerPage(); rendreTitreTT();
}
$('ecran').addEventListener('pointermove', (x) => { if (!glisse) return; const p = position(x); if (p.r !== glisse.b.r || p.c !== glisse.b.c) bouger(p, false); });
for (const n of ['pointerup', 'pointercancel']) $('ecran').addEventListener(n, () => {
  if (!glisse) return; const g = glisse;
  if (g.peint) finirTrait(); else if (m.outil === 'peindre' || m.outil === 'fond') colorier(g.a, g.b);
  glisse = null; rendre();
});
const FLECHES = { ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1] };
document.addEventListener('keydown', (x) => {
  const cmd = (x.ctrlKey || x.metaKey) && !x.getModifierState('AltGraph'), champActif = /INPUT|SELECT/.test(document.activeElement?.tagName);
  if (cmd) {
    const f = { o: ouvrirPages, s: enregistrer, r: () => (m.diffusion ? null : demarrer()), '.': arreter, z: m.onglet === 2 && !champActif ? annuler : null }[x.key.toLowerCase()];
    if (f) { x.preventDefault(); f(); } else if (x.key.toLowerCase() === 'r') x.preventDefault(); return;
  }
  if (champActif || x.isComposing || (x.altKey && !x.getModifierState('AltGraph'))) return;
  if (document.activeElement?.tagName === 'BUTTON') { if (x.key === 'Tab') return; if ((x.key === 'Enter' || x.key === ' ') && document.activeElement.matches(':focus-visible')) return; }
  const f = FLECHES[x.key], lettre = [...x.key].length === 1 ? x.key : null, p = m.pose;
  if (m.onglet === 2 && courante() && !m.creation) {
    if (m.outil === 'image') { if (x.key === 'Enter') changerOutil('curseur'); else if (f && p) { const s = tailleImage(); deplacerImage({ r: p.r + (s.h >> 1) + f[0], c: p.c + (s.l >> 1) + f[1] }); } else return; }
    else if (m.outil === 'ecrit') {
      if (f) { if (!p) return; poserTexte({ r: Math.min(23, Math.max(1, p.r + f[0])), c: Math.min(39, Math.max(0, p.c + f[1])) }); } else if (x.key === 'Enter') terminerTexte();
      else if (x.key === 'Backspace') { m.texte = [...m.texte].slice(0, -1).join(''); recomposer(); } else if (lettre) { m.texte += lettre; recomposer(); } else return;
    } else if (f) placerCurseur({ r: Math.min(24, Math.max(1, m.curseur.r + f[0])), c: Math.min(39, Math.max(0, m.curseur.c + f[1])) });
    else if (x.key === 'Enter') { m.curseur = { r: Math.min(24, m.curseur.r + 1), c: 0 }; m.info = ''; }
    else if (x.key === 'Backspace') { if (m.curseur.c) { m.curseur.c--; ecrire([0x20], false); } } else if (x.key === 'Delete') ecrire([0x20], false);
    else if (lettre) taper(M.coder(lettre, courante().jeu)); else return;
    x.preventDefault(); rendre(); return;
  }
  if (f) { x.preventDefault(); if (f[0]) pas(-f[0]); else pasSous(f[1]); return; }
  if (/^\d$/.test(x.key)) { if (!m.saisie && /[09]/.test(x.key)) return; m.saisie += x.key; if (m.saisie.length === 3) aller(parseInt(m.saisie, 16)); else { rendreTete(); dessinerPage(); } }
  else if (x.key.toLowerCase() === 'r') { m.reveler = !m.reveler; rendre(); }
});
// fichiers déposés sur la fenêtre
document.addEventListener('dragover', (x) => x.preventDefault());
document.addEventListener('drop', (x) => { x.preventDefault(); for (const f of x.dataTransfer.files) { const c = webUtils.getPathForFile(f); if (/\.(t42|ttix?)$/i.test(c)) chargerFichier(c); else if (/\.srt$/i.test(c)) lireSRT(c); else if (f.type.startsWith('image/') && m.onglet === 2) poserImage(c); else if (f.type.startsWith('video/')) choisirVideo(c); } });

// ---------- Lancement ----------
(async () => {
  choisir(localStorage.lang || (await ipcRenderer.invoke('langue')).slice(0, 2)); M.jourDe(langue());
  fichierSession = path.join(await ipcRenderer.invoke('dossier'), 'session.json');
  $('video').muted = true; $('video').onerror = () => { const n = m.nomVideo; if (!n) return; noter(() => t('Vidéo illisible : {0}', n), true); m.nomVideo = ''; rendre(); };
  noter(() => t('Bienvenue dans TXT-INJECT. Aucun matériel nécessaire : choisis « Simulation » puis DIFFUSER.'));
  if (!reprendreSession()) charger('#demo', fs.readFileSync(path.join(__dirname, 'demo.tti')));
  aEnregistrer = false; await document.fonts.load('20px Bedstead'); rendre(); actualiserAuto();
  let s = 0; setInterval(() => { s++; rendreTete(); if (!m.diffusion && m.horloge) dessinerPage(); if (s % 3 === 0) enregistrerSession(); if (s % 10 === 0) actualiserAuto(); }, 1000);
  setInterval(() => { clignote = !clignote; if (m.onglet !== 2) dessinerPage(); }, 500);
  document.body.dataset.pret = '1';
})();
window.addEventListener('beforeunload', () => { enregistrerSession(); arreter(); });
