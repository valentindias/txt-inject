// Moteur télétexte : codage des octets, pages (.t42, .tti), ordre d'émission des paquets.
// Portage de Sources/{Codage,Pages,Emetteur}.swift ; les essais comparent les deux octet par octet.
'use strict';
const HAM = [0x15, 0x02, 0x49, 0x5E, 0x64, 0x73, 0x38, 0x2F, 0xD0, 0xC7, 0x8C, 0x9B, 0xA1, 0xB6, 0xFD, 0xEA];
const bits1 = (x) => { let n = 0; for (; x; x >>= 1) n += x & 1; return n; };
const ham = (v) => HAM[v & 15];
const UNHAM = Array.from({ length: 256 }, (_, b) => HAM.findIndex((c) => bits1(c ^ b) <= 1));
/** Décodage Hamming 8/4 avec correction d'un bit ; -1 si l'octet est irrécupérable. */
const unham = (b) => UNHAM[b];
const PAR = Array.from({ length: 256 }, (_, b) => (bits1(b & 0x7F) & 1 ? b & 0x7F : (b & 0x7F) | 0x80));
const parite = (b) => PAR[b & 0xFF];
const adresse = (mag, r) => [ham((mag & 7) | ((r & 1) << 3)), ham(r >> 1)];

const NAT_POS = [0x23, 0x24, 0x40, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60, 0x7B, 0x7C, 0x7D, 0x7E];
const NAT = ['£$@←½→↑#―¼‖¾÷', '#$§ÄÖÜ^_°äöüß', '#¤ÉÄÖÅÜ_éäöåü', '£$é°ç→↑#ùàòèì', 'éïàëêùî#èâôûç', 'ç$¡áéíóú¿üñèà', '#ůčťžýířéáěúš'].map((s) => [...s]);
const car = (s) => [...s.normalize('NFC')];
const sansAccent = (s) => s.normalize('NFD').replace(/\p{M}/gu, '');

/** Texte → codes 7 bits. Un accent absent du jeu choisi perd son accent ; sinon « ? ». */
function coder(texte, jeu) {
  const table = NAT[jeu] || NAT[0];
  const un = (c) => {
    const i = table.indexOf(c); if (i >= 0) return NAT_POS[i];
    const a = c.codePointAt(0); return a < 0x7F && !NAT_POS.includes(a) ? a : null;
  };
  return car(texte).map((c) => {
    const b = un(c); if (b != null) return b;
    if (c === '’') return 0x27;
    const nu = [...sansAccent(c)]; return nu.length === 1 ? un(nu[0]) ?? 0x3F : 0x3F;
  });
}
/** Exactement `n` colonnes, complétées par des espaces, avec parité. */
const ligne = (codes, n = 40) => Array.from({ length: n }, (_, i) => parite(i < codes.length ? codes[i] : 0x20));
const hex = (n, w = 3) => n.toString(16).toUpperCase().padStart(w, '0');

const nouvelle = (numero, plus = {}) => ({ numero, code: 0, jeu: 4, options: 0, entete: null, rangees: {}, extras: {}, ...plus });
/** Copie indépendante. Les rangées elles-mêmes ne sont jamais modifiées sur place, seulement remplacées. */
const copie = (p) => ({ ...p, rangees: { ...p.rangees }, extras: { ...p.extras } });
const cles = (o) => Object.keys(o).map(Number).sort((a, b) => a - b);

class Service {
  constructor() { this.pages = new Map(); }
  get nombre() { let n = 0; for (const s of this.pages.values()) n += s.size; return n; }
  ajouter(p) { if (!this.pages.has(p.numero)) this.pages.set(p.numero, new Map()); this.pages.get(p.numero).set(p.code, p); }
  get numeros() { return [...this.pages.keys()].sort((a, b) => a - b); }
  sous(n) { const s = this.pages.get(n); return s ? [...s.keys()].sort((a, b) => a - b).map((k) => s.get(k)) : []; }
  page(n, code) { return this.pages.get(n)?.get(code); }
  liste(mag) { return this.numeros.filter((n) => n >> 8 === mag).map((n) => this.sous(n)); }
  supprimer(n) { this.pages.delete(n); }
  sans(exclues) { const s = new Service(); for (const [n, l] of this.pages) if (!exclues.has(n)) s.pages.set(n, new Map(l)); return s; }

  exporterTTI() {
    const l = ['DE,TXT-INJECT'];
    for (let m = 1; m <= 8; m++) for (const sous of this.liste(m)) sous.forEach((p, i) => {
      l.push(`PN,${hex(p.numero)}${String(sous.length > 1 ? Math.min(i + 1, 99) : 0).padStart(2, '0')}`, `SC,${hex(p.code, 4)}`, `RE,${p.jeu}`, `PS,${hex(0x8000 | p.options, 4)}`);
      for (const r of cles(p.rangees)) l.push(`OL,${r},` + p.rangees[r].map((o) => { const c = o & 0x7F; return c < 0x20 ? '\x1B' + String.fromCharCode(c + 0x40) : String.fromCharCode(c); }).join(''));
      if (p.extras[27 * 16]) l.push('FL,' + Service.liens(p.extras[27 * 16], m).map((n) => hex(n, 1)).join(','));
    });
    return l.join('\n') + '\n';
  }
  /** Paquet X/27/0 : liens des touches rouge, verte, jaune, bleue, puis index. */
  static fastext(liens, mag) {
    const o = [ham(0)];
    for (let i = 0; i < 6; i++) {
      let n = i < liens.length ? liens[i] : 0x8FF; if (n < 0x100) n = 0x8FF;
      const rel = ((n >> 8) ^ mag) & 7;
      o.push(ham(n), ham(n >> 4), ham(0xF), ham(7 | ((rel & 1) << 3)), ham(0xF), ham(3 | ((rel >> 1) << 2)));
    }
    return [...o, ham(0xF), 0, 0];
  }
  static liens(o, mag) {
    return [0, 1, 2, 3, 4, 5].map((i) => {
      const h = o.slice(1 + i * 6, 7 + i * 6).map((b) => (unham(b) < 0 ? 15 : unham(b)));
      const m = (mag ^ ((h[3] >> 3) | ((h[5] >> 2) << 1))) & 7;
      return ((m || 8) << 8) | (h[1] << 4) | h[0];
    });
  }
  /** `octets` : contenu du fichier. */
  charger(nom, octets) {
    if (/\.t42$/i.test(nom)) this.lireT42(octets); else if (/\.ttix?$/i.test(nom)) this.lireTTI(octets); else throw new Error('format');
  }
  lireT42(o) {
    const enCours = {}, faux = (l) => l.reduce((n, b) => n + (bits1(b) & 1 ? 0 : 1), 0);
    const ranger = (mag) => {
      const p = enCours[mag]; delete enCours[mag];
      if (!p || !cles(p.rangees).length) return;
      const f = copie(this.page(p.numero, p.code) || p);         // une répétition incomplète complète la copie déjà connue
      for (const r of cles(p.rangees)) if (!f.rangees[r] || faux(p.rangees[r]) <= faux(f.rangees[r])) f.rangees[r] = p.rangees[r];
      Object.assign(f.extras, p.extras); this.ajouter(f);
    };
    for (let i = 0; i + 42 <= o.length; i += 42) {
      const q = Array.from(o.subarray(i, i + 42)), a = unham(q[0]), b = unham(q[1]);
      if (a < 0 || b < 0) continue;
      const mag = (a & 7) || 8, r = (a >> 3) | (b << 1);
      if (r === 0) {
        ranger(mag);
        const h = q.slice(2, 10).map(unham);
        if (h.includes(-1) || !(h[0] < 10 || h[1] < 15) || (h[0] === 15 && h[1] === 15)) continue;
        enCours[mag] = nouvelle((mag << 8) | (h[1] << 4) | h[0], { ...enTeteLu(h), options: (h[5] >> 2) | (h[6] << 2), entete: q.slice(10) });
      } else if (r <= 24) { if (enCours[mag]) enCours[mag].rangees[r] = q.slice(2); }
      else if (r >= 26 && r <= 28 && unham(q[2]) >= 0 && enCours[mag]) enCours[mag].extras[r * 16 + unham(q[2])] = q.slice(2);
    }
    for (let m = 1; m <= 8; m++) ranger(m);
  }
  lireTTI(o) {
    const b = Buffer.from(o); let texte;
    try { texte = new TextDecoder('utf-8', { fatal: true }).decode(b); } catch { texte = b.toString('latin1'); }
    const seize = (v) => (/^[0-9a-f]+$/i.test(v) ? parseInt(v, 16) : null), dix = (v) => (/^\d+$/.test(v) ? parseInt(v, 10) : null);
    let p = null, jeu = 4;
    for (const l of texte.split(/\r\n|[\n\r\x0B\x0C\x85\u2028\u2029]/)) {
      const v = l.indexOf(','); if (v < 0) continue;
      const cle = l.slice(0, v), val = l.slice(v + 1); let n;
      switch (cle) {
        case 'PN': {
          if (p) this.ajouter(p);
          p = null; n = seize(val); if (n == null) break;
          const numero = val.length > 3 ? n >> 8 : n;
          if (numero >= 0x100 && numero <= 0x8FE && (numero & 0xFF) !== 0xFF) p = nouvelle(numero, { code: val.length > 3 ? n & 0xFF : 0, jeu });
          break;
        }
        case 'SC': n = seize(val); if (p && n != null) p.code = n & 0x3F7F; break;
        case 'RE': n = dix(val); if (n != null && n < 8) { jeu = n; if (p) p.jeu = n; } break;
        case 'PS': n = seize(val); if (p && n != null) { p.options = n & 0x3F; if (n & 0x380) p.jeu = (((n >> 9) & 1) << 2) | (((n >> 8) & 1) << 1) | ((n >> 7) & 1); } break;
        case 'OL': {
          const s = val.indexOf(','), r = dix(val.slice(0, s)); if (s < 0 || !p || r == null) break;
          if (r >= 1 && r <= 24) p.rangees[r] = ligne(Service.codesTTI(val.slice(s + 1), p.jeu));
          break;
        }
        case 'FL': if (p) p.extras[27 * 16] = Service.fastext(val.split(',').filter(Boolean).map((x) => seize(x) ?? 0x8FF), p.numero >> 8); break;
      }
    }
    if (p) this.ajouter(p);
  }
  static codesTTI(s, jeu) {
    const r = []; let echap = false;
    for (const c of s) {
      const u = c.codePointAt(0);
      if (echap) { r.push(u & 0x1F); echap = false; } else if (u === 0x1B) echap = true;
      else if (u < 0x20 || (u >= 0x80 && u < 0xA0)) r.push(u & 0x1F);
      else if (u <= 0x7F) r.push(u); else r.push(...coder(c, jeu));
    }
    return r;
  }
}
/** Sous-code et jeu de caractères d'après les 8 octets décodés d'un en-tête. */
const enTeteLu = (h) => ({ code: h[2] | ((h[3] & 7) << 4) | (h[4] << 8) | ((h[5] & 3) << 12), jeu: (((h[7] >> 1) & 1) << 2) | (((h[7] >> 2) & 1) << 1) | (h[7] >> 3) });

// ---------- Dates, dans la langue choisie ----------
const LOCALES = { fr: 'fr-FR', en: 'en-GB', pt: 'pt-PT', es: 'es-ES', de: 'de-DE', it: 'it-IT' };
let langueDates = 'fr';
const formats = {};
const deux = (n) => String(n).padStart(2, '0');
const heure = (d, secondes = true) => deux(d.getHours()) + ':' + deux(d.getMinutes()) + (secondes ? ':' + deux(d.getSeconds()) : '');
/** « lun 28 » ou « lun 28 déc ». */
function jour(d, mois = false) {
  const f = (formats[langueDates] ||= { j: new Intl.DateTimeFormat(LOCALES[langueDates], { weekday: 'short' }), m: new Intl.DateTimeFormat(LOCALES[langueDates], langueDates === 'de' ? { day: 'numeric', month: 'short' } : { month: 'short' }) });
  const net = (s) => s.replace(/\./g, '');
  const nomMois = () => net(f.m.formatToParts(d).find((x) => x.type === 'month').value).replace('Sept', langueDates === 'en' ? 'Sep' : 'Sept');
  return [...net(f.j.format(d))].slice(0, 3).join('') + ' ' + deux(d.getDate()) + (mois ? ' ' + nomMois() : '');
}
const complete = (s, n) => [...s].slice(0, n).join('').padEnd(n);

/** Ordonne les pages en paquets, trame par trame : magazines en parallèle, sous-pages en rotation. */
class Emetteur {
  constructor(service, lignesParTrame = 16) {
    Object.assign(this, { lignesParTrame, horloge: true, nom: 'TXT-INJECT', aligne: false, dureeSousPage: 400, maintenant: () => new Date(), tour: 0, trame: 0 });
    this.actualiser(service);
  }
  actualiser(s) {
    this.mags = new Map();
    for (let m = 1; m <= 8; m++) { const l = s.liste(m); if (l.length) this.mags.set(m, { pages: l, iPage: 0, tours: l.map(() => 0), depuis: l.map(() => null), file: [], attente: 2 }); }
    this.premiere = s.numeros[0] ?? 0x100;
  }
  /** Remplace une page déjà en émission et la fait passer en premier (édition, sous-titres). */
  remplacer(p) {
    const g = this.mags.get(p.numero >> 8); if (!g) return;
    const i = g.pages.findIndex((s) => s[0].numero === p.numero), k = i < 0 ? -1 : g.pages[i].findIndex((x) => x.code === p.code);
    if (k < 0) return;
    g.pages[i][k] = p; g.tours[i] = k; g.depuis[i] = null; g.iPage = i;
  }
  /** Paquets d'une trame (1/50 s), 42 octets chacun. */
  trameSuivante() {
    for (const g of this.mags.values()) g.attente = Math.max(0, g.attente - 1);
    const r = [], ordre = [...this.mags.keys()];
    if (this.trame % 50 === 0) r.push(this.paquet830());
    this.trame++;
    while (r.length < this.lignesParTrame) {
      let emis = false;
      for (let k = 0; k < ordre.length; k++) {
        const m = ordre[this.tour % ordre.length]; this.tour++;
        if (this.mags.get(m).attente > 0) continue;
        r.push(this.suivant(m)); emis = true; break;
      }
      if (!emis) r.push(this.remplissage());
    }
    return r;
  }
  suivant(m) {
    const g = this.mags.get(m);
    if (g.file.length) return g.file.shift();
    const i = g.iPage, sous = g.pages[i];
    if (sous.length > 1 && g.depuis[i] != null && this.trame - g.depuis[i] >= this.dureeSousPage) { g.tours[i] = (g.tours[i] + 1) % sous.length; g.depuis[i] = null; }
    const p = sous[g.tours[i]], neuve = g.depuis[i] == null;
    if (neuve) g.depuis[i] = this.trame;
    g.iPage = (g.iPage + 1) % g.pages.length;
    g.file = [...cles(p.extras).map((k) => [...adresse(m, k >> 4), ...p.extras[k]]), ...cles(p.rangees).map((k) => [...adresse(m, k), ...p.rangees[k]])];
    g.attente = this.aligne ? 1 : 2;
    return this.entete(p, neuve);
  }
  entete(p, efface) {
    const c = p.code, j = p.jeu, d = this.maintenant();
    const h = [p.numero, p.numero >> 4, c, ((c >> 4) & 7) | (efface ? 8 : 0), c >> 8, ((c >> 12) & 3) | ((p.options & 3) << 2), p.options >> 2,
      (((j >> 2) & 1) << 1) | (((j >> 1) & 1) << 2) | ((j & 1) << 3)];
    return [...adresse(p.numero >> 8, 0), ...h.map(ham), ...texteEntete(p, this.nom, this.horloge, d)];
  }
  /** En-tête de page FF dans un magazine libre ; à défaut, paquet 31, ignoré des téléviseurs. */
  remplissage() {
    for (let m = 1; m <= 8; m++) if (!this.mags.has(m)) return [...adresse(m, 0), ...[0xF, 0xF, 0xF, 7, 0xF, 3, 0, 0].map(ham), ...ligne([], 32)];
    return [...adresse(8, 31), ...Array(40).fill(ham(0))];
  }
  /** Paquet 8/30 format 1 : page d'accueil, date et heure, nom du service. */
  paquet830() {
    const d = this.maintenant(), s = Math.floor(d.getTime() / 1000), h = s % 86400;
    const bcd = (n, k) => [...String(n).padStart(k, '0')].map((x) => +x + 1);
    const j = bcd(Math.floor(s / 86400) + 40587, 5), u = [...bcd(Math.floor(h / 3600), 2), ...bcd(Math.floor(h / 60) % 60, 2), ...bcd(h % 60, 2)];
    const demi = Math.trunc(-d.getTimezoneOffset() / 30), P = this.premiere, m = (P >> 8) & 7;
    return [...adresse(8, 30), ham(0), ham(P), ham(P >> 4), ham(0xF), ham(7 | ((m & 1) << 3)), ham(0xF), ham(3 | ((m >> 1) << 2)),
      0, 0, 0x81 | (Math.abs(demi) << 1) | (demi < 0 ? 0x40 : 0), 0xF0 | j[0], (j[1] << 4) | j[2], (j[3] << 4) | j[4],
      (u[0] << 4) | u[1], (u[2] << 4) | u[3], (u[4] << 4) | u[5], 0, 0, 0, 0, ...ligne(coder(this.nom, 0), 20)];
  }
}
/** 32 caractères d'en-tête : ceux de la page captée, sinon nom du service, numéro et date ; l'heure à la fin. */
function texteEntete(p, nom, horloge, d) {
  const t = [...(p.entete || ligne(coder(complete(` ${nom} `, 13) + hex(p.numero) + ' ' + jour(d, !horloge), p.jeu), 32))];
  if (horloge) t.splice(24, 8, ...ligne(coder(heure(d), 0), 8));
  return t;
}

/** Reçoit les paquets comme un téléviseur : attend le passage de la page demandée. */
class Recepteur {
  constructor() { this.demande = 0x100; this.vider(); }
  vider() { Object.assign(this, { recue: false, capture: false, rangees: {}, entete: ligne([], 32), code: 0, jeu: 4 }); }
  demander(n) { if (n !== this.demande) { this.demande = n; this.recue = false; this.capture = false; this.rangees = {}; } }
  lire(q) {
    const a = unham(q[0]), b = unham(q[1]); if (a < 0 || b < 0) return;
    const mag = (a & 7) || 8, r = (a >> 3) | (b << 1);
    if (r === 0) {
      const h = q.slice(2, 10).map(unham); if (h.includes(-1)) return;
      const n = (mag << 8) | (h[1] << 4) | h[0];
      if ((n & 0xFF) !== 0xFF && (!this.recue || n === this.demande)) this.entete = q.slice(10);     // l'en-tête défile pendant la recherche
      if (n === this.demande) { if (h[3] & 8) this.rangees = {}; this.capture = this.recue = true; Object.assign(this, enTeteLu(h)); }
      else if (mag === this.demande >> 8) this.capture = false;
    } else if (this.capture && mag === this.demande >> 8 && r <= 24) this.rangees[r] = q.slice(2);
  }
}

/** Ligne vidéo SD (720 points à 13,5 MHz) d'un paquet, pour la bande « VBI ». */
const Signal = (() => {
  const debit = 6937500, noir = 16, haut = 16 + 0.66 * 219, origine = 12.2 - 132 / 13.5 - 14e6 / debit;
  const impulsion = (t) => {
    const b = 0.4; if (Math.abs(t) < 1e-9) return 1;
    const s = Math.sin(Math.PI * t) / (Math.PI * t), d = 1 - (2 * b * t) ** 2;
    return Math.abs(d) < 1e-9 ? (Math.PI / 4) * Math.sin(Math.PI / (2 * b)) / (Math.PI / (2 * b)) : s * Math.cos(Math.PI * b * t) / d;
  };
  const poids = Array.from({ length: 720 }, (_, n) => {
    const x = (n / 13.5 - origine) * debit / 1e6, c = Math.round(x), bas = Math.max(0, c - 6), fin = Math.min(359, c + 6), v = [];
    for (let i = bas; i <= fin; i++) v.push(impulsion(x - i));
    return { bas, v };
  });
  return { rendre(q) {
    const b = [0x55, 0x55, 0x27, ...q].flatMap((o) => [0, 1, 2, 3, 4, 5, 6, 7].map((k) => (o >> k) & 1));
    return poids.map((p) => { let v = 0; for (let k = 0; k < p.v.length; k++) if (b[p.bas + k]) v += p.v[k]; return Math.max(1, Math.min(254, Math.round(noir + (haut - noir) * v))); });
  } };
})();

module.exports = { ham, unham, parite, adresse, coder, ligne, hex, car, sansAccent, NAT, NAT_POS, nouvelle, copie, cles, Service, Emetteur, Recepteur, Signal, texteEntete, jour, heure,
  jourDe: (l) => { langueDates = l; } };
