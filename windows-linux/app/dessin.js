// Outils de l'éditeur : pinceau, gomme, fonds, effets, texte en plusieurs tailles, images en mosaïque.
// Portage de App/{Colorier,Ecriture,ImageTeletexte}.swift.
'use strict';
const { coder, ligne: avecParite, car, sansAccent, NAT } = require('./moteur.js');
const { layoutPage } = require('./rendu.js');
const GLYPHES = require('./glyphes.json');            // lettres relues sur 6 × 10 points (outils/glyphes.swift)

const BITS = [0x01, 0x02, 0x04, 0x08, 0x10, 0x40];
const VIDE = Array(40).fill(0x20);
const visible = (o) => o > 0x20;
const estCouleur = (o) => o < 0x08 || (o >= 0x10 && o <= 0x17);
const lettre = (c) => !c.mosaic && c.ch !== 0x20 && c.ch !== 0x7F;             // 0x7F : pavé plein
const memes = (a, b) => a.ch === b.ch && a.fg === b.fg && a.bg === b.bg && a.mosaic === b.mosaic && a.separated === b.separated && a.flash === b.flash && a.conceal === b.conceal && a.dh === b.dh && a.hidden === b.hidden;
const net = (l) => (l || VIDE).map((o) => o & 0x7F);
const dernier = (l, fin, f) => { for (let i = fin - 1; i >= 0; i--) if (f(l[i])) return i; return -1; };
const premier = (l, debut, f) => { for (let i = debut; i < l.length; i++) if (f(l[i])) return i; return -1; };

/** Code de couleur en vigueur à la colonne `c` (0x00-0x07 texte, 0x10-0x17 mosaïque). */
const codeA = (l, c) => { const i = dernier(l, c, estCouleur); return i < 0 ? 0x07 : l[i]; };
function aspect(l, r) { const rows = Array(25).fill(VIDE); rows[r] = l; return layoutPage({ rows }, '')[r]; }
const decaler = (l, n) => (l.slice(40 - n).every((o) => o === 0x20) ? [...Array(n).fill(0x20), ...l.slice(0, 40 - n)] : null);

const Pinceau = {
  visible, lettre, enMosaique: (l, c) => codeA(l, c) >= 0x10,
  /** Écrit des octets dans la couleur voulue ; le code se loge dans la case d'avant si elle est libre. */
  ecrire(l, c, octets, voulu) {
    const n = [...l], ancien = codeA(l, c); let d = c;
    if (ancien !== voulu) { if (c > 0 && (l[c - 1] === 0x20 || estCouleur(l[c - 1]))) n[c - 1] = voulu; else if (c < 39) { n[c] = voulu; d = c + 1; } }
    octets.forEach((o, i) => { if (d + i < 40) n[d + i] = o; });
    const fin = d + octets.length;                                    // rend sa couleur à la suite de la ligne
    if (ancien !== voulu && fin < 40) { const s = premier(n, fin, (o) => o !== 0x20); if (s > fin && !estCouleur(n[s])) n[s - 1] = ancien; }
    return { ligne: n, colonne: d };
  },
  /** Met ou retire un effet juste avant le mot. null = pas de place. */
  effet(l, c, o) {
    const n = [...l], m = this.mot(l, c);
    if (!m) {                                                         // case vide : la frappe continue juste après le code
      if (n[c] === o) { n[c] = 0x20; return { ligne: n, decalage: 0 }; }
      if (c > 0 && n[c - 1] === o) { n[c - 1] = 0x20; return { ligne: n, decalage: -1 }; }
      n[c] = o; return { ligne: n, decalage: 1 };
    }
    const a = m[0], debut = dernier(l, a, visible) + 1, p = l.slice(debut, a).indexOf(o);
    if (p >= 0) { n[debut + p] = 0x20; return { ligne: n, decalage: 0 }; }
    if (a > 0 && l[a - 1] === 0x20) { n[a - 1] = o; return { ligne: n, decalage: 0 }; }
    if (l[39] !== 0x20) return null;
    n.pop(); n.splice(a, 0, o); return { ligne: n, decalage: 1 };
  },
  /** Colonnes [début, fin] du mot contenant `c`. */
  mot(l, c) {
    if (!visible(l[c])) return null;
    let a = c, b = c; while (a > 0 && visible(l[a - 1])) a--; while (b < 39 && visible(l[b + 1])) b++;
    return [a, b];
  },
  texte(origine, r, colonne, couleur) {
    for (let d = 0; d <= 1; d++) {
      const l = decaler(origine, d), m = l && colonne + d < 40 ? this.mot(l, colonne + d) : null; if (!m) return null;
      const [a, b] = m, avant = aspect(l, r);
      const bon = (n) => { const y = aspect(n, r); return avant.every((x0, c) => { const x = c >= a && c <= b ? { ...x0, fg: couleur } : x0; return x.bg === y[c].bg && ((x.ch === 0x20 && y[c].ch === 0x20) || memes(x, y[c])); }); };
      if (bon(l)) return { ligne: l, decalage: d };
      const debut = dernier(l, a, visible) + 1, voulu = couleur | (codeA(l, a) & 0x10), avantMot = [];
      for (let i = a - 1; i >= debut; i--) avantMot.push(i);
      const s = premier(l, b + 1, visible), suivant = s < 0 ? 40 : s;
      for (const p of [...avantMot.filter((i) => estCouleur(l[i])), ...avantMot.filter((i) => l[i] === 0x20)]) {
        const n = [...l]; n[p] = voulu;
        if (bon(n)) return { ligne: n, decalage: d };
        for (let q = b + 1; q < suivant; q++) if (n[q] === 0x20) { const k = [...n]; k[q] = codeA(l, q); if (bon(k)) return { ligne: k, decalage: d }; }
      }
    }
    return null;
  },
  /** Fond de toute la ligne ; couleur 0 = sans fond. */
  fond(origine, r, couleur) {
    for (let d = 0; d <= 3; d++) {
      const l = decaler(origine, d); if (!l) return null;
      const avant = aspect(l, r), p = premier(l, 0, visible);
      if (p >= 0 && p < 2) continue;
      const n = [...l]; n[0] = couleur || 0x20; n[1] = couleur ? 0x1D : 0x20;
      const essais = [n];
      for (let q = 2; q < p; q++) if (l[q] === 0x20 || estCouleur(l[q]) || l[q] === 0x1D) { const k = [...n]; k[q] = codeA(l, p); essais.push(k); }
      for (const k of essais) {
        const y = aspect(k, r);
        if (avant.every((x, c) => (c === 0 || y[c].bg === couleur) && ((x.ch === 0x20 && y[c].ch === 0x20) || memes({ ...x, bg: y[c].bg }, y[c])))) return { ligne: k, decalage: d };
      }
    }
    return null;
  },
  /** Peint des cases (colonne → couleur, 0 = effacer) avec des mosaïques. Les lettres ne changent jamais.
   *  Cherche la suite de codes la plus proche du dessin voulu ; `exact` est faux si une case a dû être sacrifiée. */
  peindre(l, r, cases) {
    const avant = aspect(l, r), SPECIAUX = [0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D];
    const debut = dernier(l, 40, (o) => SPECIAUX.includes(o)) + 1, visees = Object.keys(cases).map(Number);
    if (debut >= 40 || !visees.some((c) => c >= debut)) return null;
    const voulu = avant.map((c) => (c.ch === 0x7F ? { ...c, mosaic: true } : { ...c }));
    for (const c of visees) if (!lettre(avant[c])) {
      if (cases[c] === 0) { voulu[c].ch = 0x20; voulu[c].mosaic = false; }
      else { voulu[c].ch = avant[c].mosaic && avant[c].ch !== 0x20 ? avant[c].ch : 0x7F; voulu[c].mosaic = true; voulu[c].fg = cases[c]; }
    }
    // état : mosaïque | couleur << 1 | maintien << 4 | mosaïque tenue << 5
    const pas = (e, o) => {
      let mo = e & 1, fg = (e >> 1) & 7, ma = (e >> 4) & 1, tenu = e >> 5, ch = o, m = false; const fgVu = fg;
      if (o < 0x20) {
        if (o === 0x1E) ma = 1;
        m = !!(ma && mo && tenu !== 0x20); ch = m ? tenu : 0x20;
        if (o < 0x08) { fg = o; if (mo) tenu = 0x20; mo = 0; } else if (o >= 0x10 && o <= 0x17) { fg = o - 0x10; mo = 1; } else if (o === 0x1F) ma = 0;
      } else if (mo && o & 0x20) { m = true; tenu = o; }
      return { ch, m, fg: fgVu, suite: mo | (fg << 1) | (ma << 4) | (tenu << 5) };
    };
    let e0 = (7 << 1) | (0x20 << 5); for (let c = 0; c < debut; c++) e0 = pas(e0, l[c]).suite;
    const CODES = [1, 2, 3, 4, 5, 6, 7, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x1E, 0x1F], tables = [];
    let front = new Map([[e0, { cout: 0 }]]);
    for (let c = debut; c < 40; c++) {
      const t = new Map(), v = voulu[c], lv = lettre(v), cible = cases[c] !== undefined, octets = [...CODES, 0x20, ...(v.ch === 0x20 ? [] : [v.ch])];
      for (const [e, { cout }] of front) for (const o of octets) {
        const x = pas(e, o), videVu = x.ch === 0x20; let k = 0;
        if (lv) { if (x.ch !== v.ch || x.m || x.fg !== v.fg) k = 1e6; }
        else if (videVu !== (v.ch === 0x20)) k = cible ? 6000 : 3000;
        else if (!videVu && (x.ch !== v.ch || x.fg !== v.fg || !x.m)) k = cible ? 5000 : 1200;
        if (!lv && !videVu && !x.m && x.ch !== 0x7F) k = 1e6;          // un dessin ne devient jamais un caractère
        if (o !== l[c]) k++;
        const y = t.get(x.suite); if (!y || cout + k < y.cout) t.set(x.suite, { cout: cout + k, avant: e, octet: o });
      }
      tables.push(t); front = t;
    }
    let fin = null, total = Infinity; for (const [e, x] of front) if (x.cout < total) { total = x.cout; fin = e; }
    if (total >= 1e6) return null;
    const n = [...l]; for (let i = tables.length - 1; i >= 0; i--) { const x = tables[i].get(fin); n[debut + i] = x.octet; fin = x.avant; }
    const apres = aspect(n, r);
    if (!avant.every((x, c) => !lettre(x) || memes(x, apres[c]))) return null;
    return { ligne: n, exact: total < 1000 && visees.every((c) => c >= debut) };
  },
  /** Gomme : vide les cases, lettres comprises. null = ligne entièrement vide, à supprimer. */
  gommer(l, r, colonnes) {
    let n = [...l]; const avant = aspect(l, r);
    for (const c of colonnes) if (lettre(avant[c])) n[c] = 0x20;
    if (colonnes.some((c) => !lettre(avant[c]) && avant[c].ch !== 0x20)) {
      const p = this.peindre(n, r, Object.fromEntries(colonnes.map((c) => [c, 0]))); if (p) n = p.ligne;
      const reste = aspect(n, r); for (const c of colonnes) if (reste[c].ch !== 0x20 && n[c] >= 0x20) n[c] = 0x20;
    }
    return aspect(n, r).every((x) => x.ch === 0x20 && x.bg === 0) ? null : n;
  },
};

// ---------- Texte en plusieurs tailles : 0 normale, 1 haute, 2 grande, 3 très grande, 4 géante ----------
const PETITES = { A: '25755', B: '65656', C: '34443', D: '65556', E: '74647', F: '74644', G: '34553', H: '55755', I: '72227', J: '11152', K: '55655', L: '44447', M: '57755', N: '65555', O: '25552', P: '65644', Q: '25573', R: '65655', S: '34216', T: '72222',
  U: '55557', V: '55552', W: '55775', X: '55255', Y: '55222', Z: '71247', 0: '75557', 1: '26227', 2: '61247', 3: '61216', 4: '55711', 5: '74616', 6: '34757', 7: '71222', 8: '75757', 9: '75716',
  '.': '00002', ',': '00024', ':': '02020', ';': '02024', '!': '22202', '?': '61202', '-': '00700', '–': '00700', '+': '02720', '=': '07070', '/': '11244', "'": '22000', '’': '22000', '"': '55000', '(': '12221', ')': '42224', '%': '51245', '*': '05250', '#': '57575', '€': '34643', '&': '25257', '°': '25200' };
function points(c, t) {
  if (t === 2) {
    const base = sansAccent(c).toUpperCase()[0] || c, g = PETITES[c] ?? PETITES[base] ?? (c === ' ' ? '00000' : PETITES['?']);
    return [...[...g].map((x) => [!!(x & 4), !!(x & 2), !!(x & 1), false]), [false, false, false, false]];
  }
  const g = GLYPHES[c], k = t === 4 ? 2 : 1;                                  // 10 lignes de 6 points
  return Array.from({ length: 10 * k }, (_, y) => Array.from({ length: 6 * k }, (_, x) => !!g && !!((g[Math.floor(y / k)] >> (5 - Math.floor(x / k))) & 1)));
}
function couper(texte, largeur) {
  const o = [];
  for (const mot of texte.split(' ').filter(Boolean)) {
    let m = car(mot);
    if (o.length && o[o.length - 1].length + 1 + m.length <= largeur) { o[o.length - 1].push(' ', ...m); continue; }
    while (m.length > largeur) { o.push(m.slice(0, largeur)); m = m.slice(largeur); }
    o.push(m);
  }
  return o;
}
const coul = (o) => (o >= 1 && o <= 7) || (o >= 0x11 && o <= 0x17);
/** Rangées modifiées (codes 7 bits) ; `complet` est faux si tout ne tient pas. */
function poserTexte(texte, taille, couleur, rangees, r, c, jeu) {
  const teinte = couleur || 7, codes = taille === 0 ? [teinte] : taille === 1 ? [0x0D, teinte] : [0x10 + teinte], large = [1, 1, 2, 3, 6][taille];
  const composer = (x0) => {
    if (x0 + large > 40) return { contenu: {}, complet: false };
    const lignes = couper(texte, Math.floor((40 - x0) / large)), o = {}; let y = r, haut = 0, bas = 5;
    if (taille > 2) { const v = [...new Set(car(texte))].flatMap((ch) => points(ch, taille).flatMap((l, i) => (l.includes(true) ? [i] : []))); haut = v.length ? Math.min(...v) : 0; bas = v.length ? Math.max(...v) : 0; }
    const h = taille === 0 ? 1 : taille === 1 ? 2 : Math.floor((bas - haut) / 3) + 1;
    for (const l of lignes) {
      if (y + h - 1 > 23) return { contenu: o, complet: false };
      if (taille < 2) o[y] = coder(l.join(''), jeu);
      else {
        const g = l.map((ch) => points(ch, taille));
        for (let k = 0; k < h; k++) o[y + k] = g.flatMap((p) => Array.from({ length: large }, (_, q) => BITS.reduce((b, bit, n) => { const yy = haut + k * 3 + (n >> 1); return yy <= bas && p[yy][q * 2 + (n % 2)] ? b | bit : b; }, 0x20)));
      }
      y += h;
    }
    return { contenu: o, complet: true };
  };
  let x0 = Math.max(c, codes.length), t = composer(x0);
  if (Object.keys(t.contenu).some((n) => net(rangees[n]).slice(x0 - codes.length, Math.max(x0 - codes.length, Math.min(c, x0))).some((o) => o !== 0x20))) { x0 = c + codes.length; t = composer(x0); }
  const o = {};
  for (const n of Object.keys(t.contenu)) {
    const avant = net(rangees[n]), l = [...avant], contenu = t.contenu[n], fin = x0 + contenu.length;
    l.splice(x0 - codes.length, codes.length, ...codes); l.splice(x0, contenu.length, ...contenu);
    const i = premier(avant, fin, (b) => b !== 0x20);                         // ce qui suit retrouve sa taille et sa couleur
    if (i >= 0) {
      const reprise = taille === 1 ? [0x0C] : [];
      if (!coul(avant[i])) { const k = dernier(avant, fin, coul); reprise.push(k < 0 ? 7 : avant[k]); }
      reprise.forEach((b, k) => { if (fin + k < 40) l[fin + k] = b; });
    }
    o[n] = l;
  }
  return { rangees: o, complet: t.complet };
}
/** Jeu de caractères qui contient le plus de lettres accentuées du texte ; à égalité, celui proposé. */
function jeuPour(texte, defaut) {
  const s = car(texte).filter((c) => c.codePointAt(0) > 127), n = (j) => s.filter((c) => NAT[j].includes(c)).length;
  return [4, 1, 5, 3, 2, 6, 0].reduce((a, b) => (n(b) > n(a) ? b : a), defaut);
}

// ---------- Images : 2 × 3 points par case, 8 couleurs, deux au plus par case ----------
const GRANDEURS = [6, 11, 17, 23];
function tailleImage(largeur, hauteur, g) {
  const a = (largeur / Math.max(1, hauteur)) * 1.2; let h = g, l = a * h; if (l > 39) { l = 39; h = l / a; }
  return { l: Math.min(39, Math.max(1, Math.round(l))), h: Math.min(23, Math.max(1, Math.round(h))) };
}
/** `rgba` : pixels déjà réduits à (l × 2) × (h × 3). Style : dessin, photo ou uneCouleur. */
function preparerImage(rgba, l, h, reg) {
  const w = l * 2, k = h * 3, p = new Float32Array(w * k * 3), n = w * k;
  for (let i = 0; i < n; i++) for (let q = 0; q < 3; q++) p[i * 3 + q] = rgba[i * 4 + q] / 255;
  const gris = (i) => p[i * 3] * 0.3 + p[i * 3 + 1] * 0.59 + p[i * 3 + 2] * 0.11;
  if (reg.style === 'uneCouleur') for (let i = 0; i < n; i++) p.fill(gris(i), i * 3, i * 3 + 3);
  if (reg.style !== 'dessin') {                                               // étire les niveaux
    const s = Float32Array.from({ length: n }, (_, i) => (p[i * 3] + p[i * 3 + 1] + p[i * 3 + 2]) / 3).sort(), d = Math.floor(n / 50), bas = s[d], haut = s[n - 1 - d];
    if (haut - bas > 0.1) for (let i = 0; i < p.length; i++) p[i] = (p[i] - bas) / (haut - bas);
  }
  const BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  for (let y = 0; y < k; y++) for (let x = 0; x < w; x++) {
    const i = y * w + x;
    if (reg.inverser) for (let q = 0; q < 3; q++) p[i * 3 + q] = 1 - p[i * 3 + q];
    if (reg.style === 'photo') { const m = gris(i); for (let q = 0; q < 3; q++) p[i * 3 + q] = m + (p[i * 3 + q] - m) * 1.5; }
    const plus = reg.luminosite * 0.5 + (reg.style === 'dessin' ? 0 : (BAYER[(y & 3) * 4 + (x & 3)] / 15 - 0.5) * (reg.style === 'photo' ? 0.55 : 0.8));
    for (let q = 0; q < 3; q++) p[i * 3 + q] = Math.min(1, Math.max(0, p[i * 3 + q] + plus));
  }
  return { l, h, points: p };
}
// état : mosaïque | fg << 1 | bg << 4 | maintien << 7 | tenue << 8
const etatImage = (mo, fg, bg, ma, tenu) => mo | (fg << 1) | (bg << 4) | (ma << 7) | (tenu << 8);
function ligneImage(im, y, reg, depart, queue) {
  const n = 1 + im.l + queue, seule = reg.style === 'uneCouleur', teintes = seule ? [reg.couleur || 7] : [1, 2, 3, 4, 5, 6, 7], ecart = new Float32Array(n * 48), POIDS = [0.8, 1.2, 0.6];
  for (let c = 0; c < n; c++) for (let q = 0; q < 6; q++) {
    const dedans = c >= 1 && c <= im.l, i = ((y * 3 + (q >> 1)) * im.l * 2 + (c - 1) * 2 + (q % 2)) * 3;
    for (let k = 0; k < 8; k++) { let s = 0; for (let v = 0; v < 3; v++) { const d = (dedans ? im.points[i + v] : 0) - (seule ? (k ? 1 : 0) : (k >> v) & 1); s += d * d * POIDS[v]; } ecart[c * 48 + q * 8 + k] = s; }
  }
  const cout = (c, motif, fg, bg) => { let s = 0; for (let q = 0; q < 6; q++) s += ecart[c * 48 + q * 8 + (motif & BITS[q] ? fg : bg)]; return s; };
  if (seule && ((depart >> 1) & 7) !== teintes[0]) depart &= ~1;
  const tables = []; let front = new Map([[depart, { cout: 0 }]]);
  for (let c = 0; c < n; c++) {
    let t = new Map();
    const essai = (de, s, vers, o, k) => { const x = t.get(vers); if (!x || x.cout > s + k) t.set(vers, { cout: s + k, avant: de, octet: o }); };
    for (const [e, { cout: s }] of front) {
      const mo = e & 1, fg = (e >> 1) & 7, bg = (e >> 4) & 7, ma = (e >> 7) & 1, tenu = e >> 8, montre = ma && mo ? tenu : 0x20, ici = cout(c, montre, fg, bg) + 0.002;
      for (const f of teintes) if (!mo || f !== fg) essai(e, s, etatImage(1, f, bg, ma, tenu), 0x10 + f, ici);
      if (!mo) { essai(e, s, e, 0x20, cout(c, 0x20, fg, bg)); continue; }
      if (!ma) essai(e, s, etatImage(1, fg, bg, 1, tenu), 0x1E, cout(c, tenu, fg, bg) + 0.002);
      if (!seule) {
        if (bg !== fg) essai(e, s, etatImage(1, fg, fg, ma, tenu), 0x1D, cout(c, montre, fg, fg) + 0.002);
        if (bg) essai(e, s, etatImage(1, fg, 0, ma, tenu), 0x1C, cout(c, montre, fg, 0) + 0.002);
      }
      let m = 0x20; if (fg !== bg) for (let q = 0; q < 6; q++) if (ecart[c * 48 + q * 8 + fg] < ecart[c * 48 + q * 8 + bg]) m |= BITS[q];
      essai(e, s, etatImage(1, fg, bg, ma, m), m, cout(c, m, fg, bg));
    }
    if (t.size > 160) { const lim = Float64Array.from(t.values(), (x) => x.cout).sort()[160]; t = new Map([...t].filter(([, x]) => x.cout <= lim)); }
    tables.push(t); front = t;
  }
  let fin = null, mini = Infinity;
  for (const [e, x] of front) if ((queue === 0 || (((e >> 4) & 7) === 0 && e >> 8 === 0x20)) && x.cout < mini) { mini = x.cout; fin = e; }
  if (fin == null) return { octets: Array(n).fill(0x20), fin: depart };
  const o = Array(n); let e = fin; for (let c = n - 1; c >= 0; c--) { const x = tables[c].get(e); o[c] = x.octet; e = x.avant; }
  return { octets: o, fin };
}
/** Rangées modifiées (codes 7 bits), coin haut gauche en (r, c). Le texte voisin est gardé, sauf sur une ligne à effets. */
function poserImage(im, reg, rangees, r, c) {
  const y0 = Math.min(24 - im.h, Math.max(1, r)), x0 = Math.min(40 - im.l, Math.max(1, c)), sortie = {};
  for (let y = 0; y < im.h; y++) {
    let l = net(rangees[y0 + y]); if (l.some((o) => o < 0x20 && !coul(o))) l = [...VIDE];
    const avant = [...l], etat = (n) => { const k = dernier(avant, n, coul); return k < 0 ? [0, 7] : [avant[k] > 0x10 ? 1 : 0, avant[k] & 7]; };
    const debut = x0 - 1, x = ligneImage(im, y, reg, etatImage(...etat(debut), 0, 0, 0x20), Math.min(3, 40 - x0 - im.l));
    l.splice(debut, x.octets.length, ...x.octets);
    const k = debut + x.octets.length, i = premier(avant, k, (o) => o !== 0x20);
    if (i >= 0) {
      const reprise = (x.fin >> 7) & 1 ? [0x1F] : [];
      if (!coul(avant[i])) { const [mo, fg] = etat(k); reprise.push(mo ? 0x10 + fg : fg); }
      reprise.forEach((o, q) => { if (k + q < 40) l[k + q] = o; });
    }
    sortie[y0 + y] = l;
  }
  return sortie;
}
module.exports = { BITS, Pinceau, aspect, net, avecParite, poserTexte, jeuPour, GRANDEURS, tailleImage, preparerImage, poserImage };
