// Essais du moteur Windows/Linux face aux résultats de l'app Mac (voir moteur.sh).
'use strict';
const fs = require('fs'), A = '../app/';
const M = require(A + 'moteur.js'), D = require(A + 'dessin.js'), { layoutPage } = require(A + 'rendu.js'), L = require(A + 'langues.js'), Auto = require(A + 'auto.js');
const ref = JSON.parse(fs.readFileSync(process.argv[2])), demo = fs.readFileSync(process.argv[3]);
let ok = true; const c = (n, v, d = '') => { ok &&= !!v; console.log(v ? '✓' : '✗', n, v ? '' : d); };
const eg = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const tous = (n, l, f) => { const r = l.filter((x, i) => !f(x, i)); c(`${n} (${l.length})`, !r.length, `${r.length} écarts, premier : ${(JSON.stringify(r[0]) || "").slice(0, 700)}`); };
const plat = (g) => g.flatMap((l) => l.map((x) => [x.ch, x.fg, x.bg, +x.mosaic, +x.separated, +x.flash, +x.conceal, +x.dh, +x.hidden]));
tous('mise en page', ref.aspect, (x) => eg(plat(layoutPage({ rows: x.rangees }, '   P123')), x.cases));
const P = D.Pinceau, li = (x) => (x ? x.ligne : null);
tous('frappe en couleur', ref.pinceau, (x) => { const e = P.ecrire(x.l, x.c, [0x41], x.v || 7); return eg([e.ligne, e.colonne], x.ecrire); });
tous('effets', ref.pinceau, (x) => eg(li(P.effet(x.l, x.c, x.e)), x.effet));
tous('recolorer un mot', ref.pinceau, (x) => eg(li(P.texte(x.l, x.r, x.c, x.v || 7)), x.texte));
tous('fond de ligne', ref.pinceau, (x) => eg(li(P.fond(x.l, x.r, x.v)), x.fond));
tous('peindre', ref.pinceau, (x) => {                                       // plusieurs suites de codes se valent : on compare le résultat
  const p = P.peindre(x.l, x.r, Object.fromEntries(x.cases.map((k) => [k, x.v]))); if ((p ? +p.exact : -1) !== x.exact) return false;
  if (!p || !p.exact) return true;
  const a = D.aspect(x.l, x.r), b = D.aspect(p.ligne, x.r);
  return x.cases.every((k) => P.lettre(a[k]) || (x.v ? b[k].fg === x.v && b[k].ch !== 0x20 : b[k].ch === 0x20)) && a.every((y, k) => !P.lettre(y) || eg(y, b[k]));
});
tous('gomme', ref.pinceau, (x) => { const n = P.gommer(x.l, x.r, x.cases); return !n || x.cases.every((k) => D.aspect(n, x.r)[k].ch === 0x20); });
tous('texte en cinq tailles', ref.texte, (x) => { const o = D.poserTexte(x.t, x.s, x.v, x.g, x.r, x.c, x.jeu); return eg(o.rangees, Object.fromEntries(M.cles(x.x).map((k) => [k, x.x[k]]))) && o.complet === x.complet; });
const erreur = (l, r, x, y, seule) => {                                     // écart entre une ligne affichée et l'image voulue
  const g = D.aspect(l, r); let s = 0;
  for (let k = 0; k < x.l; k++) for (let q = 0; q < 6; q++) { const e = g[6 + k], v = e.ch !== 0x20 && e.ch & D.BITS[q] ? e.fg : e.bg, i = ((y * 3 + (q >> 1)) * x.l * 2 + k * 2 + (q % 2)) * 3; for (let w = 0; w < 3; w++) s += (x.points[i + w] - (seule ? +(v > 0) : (v >> w) & 1)) ** 2 * [0.8, 1.2, 0.6][w]; }
  return s;
};
tous('image en mosaïque', ref.image, (x) => {
  const st = ['dessin', 'photo', 'uneCouleur'][x.style], o = D.poserImage({ l: x.l, h: x.h, points: Float32Array.from(x.points) }, { style: st, couleur: 3 }, {}, 5, 6);
  return [0, 2, 3].every((y) => Math.abs(erreur(o[5 + y], 5 + y, x, y, x.style === 2) - erreur(x.x[5 + y], 5 + y, x, y, x.style === 2)) < 0.3);
});
const ouvrir = () => { const s = new M.Service(); s.charger('demo.tti', demo); return s; };
const emission = (aligne, lignes, horloge) => {
  const s = ouvrir(); for (let k = 1; k <= 3; k++) s.ajouter(M.nouvelle(0x250, { code: k, rangees: { 3: M.ligne(M.coder(`Sous-page ${k}`, 4)) } }));
  const e = new M.Emetteur(s, lignes); Object.assign(e, { aligne, horloge, dureeSousPage: 60 }); let q = 0; e.maintenant = () => new Date(1798400000000 + q * 20);
  return Array.from({ length: 400 }, (_, k) => { q = k; if (k === 200) { const p = M.copie(s.page(0x100, 0)); p.rangees[9] = M.ligne(M.coder('Modifié', 4)); e.remplacer(p); } return Buffer.from(e.trameSuivante().flat()).toString('hex'); });
};
[[true, 16, true], [false, 16, true], [true, 4, false]].forEach((a, i) => tous(`paquets émis, réglage ${i + 1}`, emission(...a), (x, k) => x === ref.emission[i][k]));
c('fichier .tti identique', ouvrir().exporterTTI() === ref.tti);
{ const s = new M.Service(); s.charger('x.tti', Buffer.from(ref.tti)); c('.tti relu sans perte', s.exporterTTI() === ref.tti);
  const e = new M.Emetteur(ouvrir(), 16), o = []; for (let i = 0; i < 1500; i++) o.push(...e.trameSuivante().flat());
  const u = new M.Service(); u.charger('x.t42', Uint8Array.from(o)); const a = ouvrir(); c('.t42 relu : mêmes pages', a.numeros.every((n) => a.sous(n).every((p) => eg(p.rangees, u.page(n, p.code)?.rangees)))); 
  const R = new M.Recepteur(); for (let i = 0; i < o.length; i += 42) R.lire(o.slice(i, i + 42)); c('récepteur : page 100', R.recue && eg(R.rangees, a.page(0x100, 0).rangees)); }
const quand = new Date(1798401600000);
for (const l of Object.keys(L.LANGUES)) {
  L.choisir(l); M.jourDe(l);
  tous(`dates (${l})`, ref.dates[l].map((x, i) => [M.jour(new Date(+quand + i * 864e5), true), x]), ([a, b]) => a === b);
  const liens = ['actualites', 'meteo'].map((x, i) => ({ numero: [0x110, 0x120][i], nom: Auto.nom(x) }));
  const d = [['actualites', { nom: 'Le Journal – à la une', titres: Array.from({ length: 30 }, (_, i) => `Titre numéro ${i} : l'été sera chaud, d'après les prévisions de la météo nationale`) }],
    ['meteo', { meteo: { ville: 'Paris', maintenant: { t: 6.5, code: 63, vent: 12.5 }, jours: [0, 2, 3, 45, 55, 61].map((code, i) => ({ date: `2026-12-${28 + (i % 3)}`, code, mini: -2.5 + i, maxi: 7.4 + i })) } }],
    ['programmes', { emissions: Array.from({ length: 40 }, (_, i) => ({ chaine: `Chaîne ${i}`, titre: `Le grand film du soir numéro ${i}`, debut: new Date(+quand - 6e5), fin: new Date(+quand + 36e5) })) }]];
  tous(`pages automatiques (${l})`, d, ([ty, x], i) => { const p = Auto.composer(ty, x, 0x110, liens, quand, quand); return p.length === ref.autos[l][i].length && p.every((q, k) => { const r = ref.autos[l][i][k]; return q.code === r.code && q.jeu === r.jeu && ['rangees', 'extras'].every((z) => M.cles(r[z]).every((n) => eg(q[z][n], r[z][n])) && M.cles(q[z]).length === M.cles(r[z]).length); }); });
}
// chaque texte de l'interface existe dans les cinq langues
const src = ['renderer.js', 'auto.js', 'liaison.js'].filter((f) => fs.existsSync(__dirname + '/' + A + f)).map((f) => fs.readFileSync(__dirname + '/' + A + f, 'utf8')).join('\n');
const cles = [...src.matchAll(/\bt\((?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")/g)].map((m) => (m[1] ?? m[2]).replace(/\\n/g, '\n').replace(/\\(.)/g, '$1'));
tous('textes traduits', [...new Set(cles)], (k) => (L.TEXTES[k] || L.PROPRES[k] || []).length === 4);
process.exit(ok ? 0 : 1);
