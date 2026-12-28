// Pages remplies toutes seules : actualités et sport (RSS), météo (Open-Meteo), programmes TV (XMLTV).
// Portage de App/ContenuAuto.swift. `obtenir(url)` renvoie les octets d'une adresse https.
'use strict';
const { coder, ligne, car, sansAccent, nouvelle, Service, jour, heure } = require('./moteur.js');
const { jeuPour } = require('./dessin.js');
const { t, langue, jeuLangue } = require('./langues.js');

const TYPES = ['actualites', 'meteo', 'programmes', 'sport'];
const nom = (x) => t({ actualites: 'Actualités', meteo: 'Météo', programmes: 'Programmes', sport: 'Sport' }[x]);
const invite = (x) => (x === 'meteo' ? t('Ville') : x === 'programmes' ? 'https://… (XMLTV)' : 'https://… (RSS)');
const delai = (x) => ({ programmes: 360, meteo: 30 }[x] || 10);            // minutes entre deux téléchargements
const defauts = () => ({ actualites: { actif: false, numero: '110', source: 'https://www.francetvinfo.fr/titres.rss' }, meteo: { actif: false, numero: '120', source: '' },
  programmes: { actif: false, numero: '130', source: 'https://xmltvfr.fr/xmltv/xmltv_tnt.xml' }, sport: { actif: false, numero: '140', source: 'https://www.francetvinfo.fr/sports.rss' } });
const vide = () => new Error(t('rien trouvé à cette adresse'));

/** Texte simple, avec des caractères que le télétexte connaît. */
function propre(s) {
  s = s.replace(/<[^>]+>/g, ' ');
  for (const [a, b] of [['’', "'"], ['‘', "'"], ['“', '"'], ['”', '"'], ['„', '"'], ['«', '"'], ['»', '"'], ['…', '...'], ['–', '-'], ['—', '-'], ['œ', 'oe'], ['Œ', 'Oe'], ['æ', 'ae'], ['€', ' euros'], ['°C', ' C'], ['°', ''],
    ['\u00A0', ' '], ['\u202F', ' '], ['&amp;', '&'], ['&quot;', '"'], ['&#039;', "'"], ['&nbsp;', ' ']]) s = s.replaceAll(a, b);
  return s.normalize('NFC').split(/\s+/).filter(Boolean).join(' ');
}
function xml(octets) {
  const debut = Buffer.from(octets.subarray(0, 200)).toString('latin1'), m = /encoding=["']([\w-]+)["']/.exec(debut);
  let texte; try { texte = new TextDecoder(m ? m[1] : 'utf-8').decode(octets); } catch { texte = new TextDecoder().decode(octets); }
  return new DOMParser().parseFromString(texte.trim(), 'text/xml');
}
const enfant = (e, n) => [...e.children].find((x) => x.localName === n);
function rss(octets) {
  const d = xml(octets), titre = (e) => { const x = enfant(e, 'title'); return x ? propre(x.textContent) : ''; };
  const tete = [...d.getElementsByTagName('*')].find((e) => e.localName === 'channel' || e.localName === 'feed');
  const titres = [...d.getElementsByTagName('*')].filter((e) => e.localName === 'item' || e.localName === 'entry').map(titre).filter(Boolean).slice(0, 40);
  return { nom: tete ? titre(tete) : '', titres };
}
function dateXMLTV(s) {
  const m = /^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d) ([+-])(\d\d)(\d\d)$/.exec((s || '').trim()); if (!m) return null;
  return new Date(Date.UTC(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +m[6]) - (m[7] === '-' ? -1 : 1) * (m[8] * 60 + +m[9]) * 60000);
}
/** Émissions de la veille au lendemain, dans l'ordre des chaînes du fichier. */
function xmltv(octets, autour) {
  const d = xml(octets), noms = new Map(), o = [];
  for (const c of d.getElementsByTagName('channel')) { const n = enfant(c, 'display-name'); if (n) noms.set(c.getAttribute('id') || '', { nom: propre(n.textContent), rang: noms.size }); }
  for (const p of d.getElementsByTagName('programme')) {
    const debut = dateXMLTV(p.getAttribute('start')), ti = enfant(p, 'title'); if (!debut || !ti || Math.abs(debut - autour) >= 36 * 3600e3) continue;
    const c = p.getAttribute('channel'), x = noms.get(c), titre = propre(ti.textContent);
    if (titre) o.push({ chaine: x ? x.nom : c, rang: x ? x.rang : 9999, titre, debut, fin: dateXMLTV(p.getAttribute('stop')) || new Date(+debut + 3600e3) });
  }
  return o.sort((a, b) => a.rang - b.rang || a.debut - b.debut);
}
async function lire(type, source, obtenir) {
  const s = source.trim();
  if (!s) throw new Error(t(type === 'meteo' ? 'indique une ville' : 'indique une adresse'));
  const json = async (u) => JSON.parse(new TextDecoder().decode(await obtenir(u)));
  if (type === 'meteo') {
    const l = (await json('https://geocoding-api.open-meteo.com/v1/search?' + new URLSearchParams({ name: s, count: 1, language: langue() }))).results?.[0];
    if (!l) throw new Error(t('ville introuvable'));
    return { meteo: lireMeteo(await json('https://api.open-meteo.com/v1/forecast?' + new URLSearchParams({ latitude: l.latitude, longitude: l.longitude, current: 'temperature_2m,weather_code,wind_speed_10m',
      daily: 'weather_code,temperature_2m_max,temperature_2m_min', timezone: 'auto', forecast_days: 6 })), l.name) };
  }
  if (!/^https:\/\//i.test(s)) throw new Error(t("l'adresse doit commencer par https://"));
  const o = await obtenir(s);
  if (type === 'programmes') { const e = xmltv(o, new Date()); if (!e.length) throw vide(); return { emissions: e }; }
  const r = rss(o); if (!r.titres.length) throw vide(); return r;
}
function lireMeteo(r, ville) {
  const j = r.daily; if (!j || !r.current) throw vide();
  return { ville, maintenant: { t: r.current.temperature_2m, code: r.current.weather_code, vent: r.current.wind_speed_10m },
    jours: j.time.map((date, i) => ({ date, code: j.weather_code[i], mini: j.temperature_2m_min[i], maxi: j.temperature_2m_max[i] })).filter((x) => x.mini != null && x.maxi != null) };
}

// ---------- Mise en page ----------
function couper(texte, l) {
  const o = [];
  for (const mot of texte.split(' ').filter(Boolean)) {
    let m = car(mot);
    if (o.length && car(o[o.length - 1]).length + 1 + m.length <= l) { o[o.length - 1] += ' ' + m.join(''); continue; }
    while (m.length > l) { o.push(m.slice(0, l).join('')); m = m.slice(l); }
    o.push(m.join(''));
  }
  return o;
}
const colonne = (s, l) => { const c = car(s); return c.length > l ? c.slice(0, l - 1).join('') + '.' : s.normalize('NFC') + ' '.repeat(l - c.length); };
const arrondi = (x) => String(Math.sign(x) * Math.round(Math.abs(x)) || 0);
const COULEURS_LIENS = [0x01, 0x02, 0x03, 0x06];

/** Une page par bloc de rangées ; rangée = liste de [couleur, texte]. */
function pages(numero, titre, blocs, pied, liens) {
  const jeu = jeuPour(titre + pied + blocs.flat(2).map((x) => x[1]).join('') + liens.map((l) => l.nom).join(''), jeuLangue()), k = blocs.length;
  return blocs.map((rangs, i) => {
    const p = nouvelle(numero, { code: k > 1 ? (Math.floor((i + 1) / 10) << 4) | ((i + 1) % 10) : 0, jeu }), n = k > 1 ? ` ${i + 1}/${k}` : '';
    p.rangees[1] = ligne([0x04, 0x1D, 0x03, 0x0D, ...coder(colonne(titre, 35 - n.length) + n, jeu)]);
    rangs.slice(0, 19).forEach((m, q) => { if (m.length) p.rangees[4 + q] = ligne(m.flatMap(([c, s]) => [c, ...coder(s, jeu)])); });
    p.rangees[23] = ligne([0x06, ...coder(pied, jeu)]);
    if (liens.length > 1) {
      const l = liens.slice(0, 4);
      p.rangees[24] = ligne(l.flatMap((x, q) => [COULEURS_LIENS[q], ...coder(colonne(x.nom, 9), jeu)]));
      p.extras[27 * 16] = Service.fastext([...l.map((x) => x.numero), ...Array(4 - l.length).fill(0x8FF), 0x8FF, 0x100], numero >> 8);
    }
    return p;
  });
}
const titrePage = (type) => (langue() === 'de' ? nom(type) : sansAccent(nom(type))).toUpperCase();

function composer(type, d, numero, liens, maj, maintenant) {
  const h = heure(maj, false);
  if (d.titres) {
    const blocs = [[]];
    for (const [i, x] of d.titres.entries()) {
      const l = couper(x, 39).slice(0, 4).map((s) => [[i % 2 ? 6 : 7, s]]);
      if (blocs[blocs.length - 1].length + l.length > 19) { if (blocs.length === 4) break; blocs.push([]); }
      blocs[blocs.length - 1].push(...l, []);
    }
    return pages(numero, titrePage(type), blocs, `${car(d.nom).slice(0, 30).join('')} - ${h}`, liens);
  }
  if (d.meteo) {
    const m = d.meteo, r = [[[3, m.ville]], [], [[7, `${t('Maintenant')} : ${arrondi(m.maintenant.t)} C, ${ciel(m.maintenant.code).toLowerCase()}`]], [[7, `${t('Vent')} : ${arrondi(m.maintenant.vent)} km/h`]], [],
      [[2, colonne('', 27) + colonne('Min', 5) + 'Max']]];
    for (const j of m.jours) r.push([[3, colonne(jour(new Date(j.date + 'T12:00:00')), 7)], [7, colonne(ciel(j.code), 18)], [6, colonne(arrondi(j.mini), 4)], [1, arrondi(j.maxi) + ' C']], []);
    return pages(numero, titrePage(type), [r], `Open-Meteo.com - ${h}`, liens);
  }
  const tableau = (titre, x) => {
    const r = x.map((e) => [[6, colonne(e.chaine, 12)], [3, heure(e.debut, false)], [7, colonne(e.titre, 20)]]), o = [];
    for (let i = 0; i < r.length; i += 17) o.push([[[2, titre]], [], ...r.slice(i, i + 17)]);
    return o;
  };
  const a = (H, M) => { const x = new Date(maintenant); x.setHours(H, M, 0, 0); return x; }, h0 = a(20, 40), h1 = a(22, 0), vues = new Set();
  // ce soir : première émission d'au moins 35 minutes qui commence entre 20 h 40 et 22 h
  const soir = d.emissions.filter((e) => e.debut >= h0 && e.debut < h1 && e.fin - e.debut >= 2100e3 && !vues.has(e.chaine) && vues.add(e.chaine));
  const b = [...tableau(t('En ce moment'), d.emissions.filter((e) => e.debut <= maintenant && maintenant < e.fin)), ...tableau(t('Ce soir'), soir)];
  return b.length ? pages(numero, titrePage(type), b, `XMLTV - ${h}`, liens) : [];
}
/** Codes météo de l'OMM. */
function ciel(c) {
  const e = (a, b) => c >= a && c <= b;
  const s = c === 0 ? 'Ensoleillé' : e(1, 2) ? 'Éclaircies' : c === 3 ? 'Couvert' : c === 45 || c === 48 ? 'Brouillard' : e(51, 57) ? 'Bruine' : c === 61 || c === 63 ? 'Pluie' : c === 65 ? 'Forte pluie'
    : e(66, 67) ? 'Pluie verglaçante' : e(71, 77) || e(85, 86) ? 'Neige' : e(80, 82) ? 'Averses' : e(95, 99) ? 'Orages' : null;
  return s ? t(s) : '-';
}
module.exports = { TYPES, nom, invite, delai, defauts, vide, lire, lireMeteo, rss, xmltv, composer, colonne, COULEURS_LIENS };
