// Essais de l'interface dans Electron, avec de vrais événements souris et clavier.
//   electron tests/interface.js <dossier de travail> <partie>      (captures d'écran dans ce dossier)
// Parties indépendantes : editeur, sorties, langues, reseau.
'use strict';
const { app, dialog } = require('electron'), path = require('path'), fs = require('fs'), D = path.resolve(process.argv[2]), PARTIE = process.argv[3];
app.setPath('userData', path.join(D, 'profil'));
fs.mkdirSync(D, { recursive: true }); fs.rmSync(path.join(D, 'profil'), { recursive: true, force: true });
process.env.TXI_SSH = path.join(__dirname, '../../tests/faux-ssh.sh'); process.env.TXI_PAQUETS = path.join(D, 'paquets.t42');
let ok = true, aOuvrir = []; const c = (n, v, d = '') => { ok &&= !!v; console.log(v ? '✓' : '✗', n, v ? '' : d); }, dors = (n) => new Promise((r) => setTimeout(r, n));
dialog.showOpenDialog = async () => ({ canceled: false, filePaths: aOuvrir });
dialog.showSaveDialog = async () => ({ canceled: false, filePath: path.join(D, 'sortie.tti') });
dialog.showMessageBox = async () => ({ response: 1 });
fs.writeFileSync(path.join(D, 'essai.srt'), '1\r\n00:00:00,500 --> 00:00:09,000\r\n<i>Bonjour à tous</i>\r\nDeuxième ligne\r\n');
app.on('browser-window-created', async (_e, w) => {
  const p = w.webContents, js = (s) => p.executeJavaScript(s), erreurs = [];
  p.on('console-message', (x) => { if (x.level === 'error' || x.level === 'warning') erreurs.push(x.message); });
  const photo = async (n) => { await dors(150); fs.writeFileSync(path.join(D, n + '.png'), (await p.capturePage()).toPNG()); };
  const case_ = async (r, k) => js(`(()=>{const b=document.getElementById('tt').getBoundingClientRect();return {x:Math.round(b.left+(${k}+.5)*b.width/40),y:Math.round(b.top+(${r}+.5)*b.height/25)}})()`);
  const souris = async (a, b = a) => { const s = await case_(...a), f = await case_(...b); p.sendInputEvent({ type: 'mouseDown', button: 'left', clickCount: 1, ...s }); if (a !== b) p.sendInputEvent({ type: 'mouseMove', button: 'left', modifiers: ['leftButtonDown'], ...f }); await dors(60); p.sendInputEvent({ type: 'mouseUp', button: 'left', clickCount: 1, ...f }); await dors(120); };
  const touche = async (k, modifiers = []) => { p.sendInputEvent({ type: 'keyDown', keyCode: k, modifiers }); if (k.length === 1 && !modifiers.length) p.sendInputEvent({ type: 'char', keyCode: k }); p.sendInputEvent({ type: 'keyUp', keyCode: k, modifiers }); await dors(25); };
  const taper = async (s) => { for (const x of s) await touche(x); };
  /** Clique sur le bouton qui porte ce texte. */
  const bouton = async (s) => { const q = await js(`(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.textContent===${JSON.stringify(s)}||x.title===${JSON.stringify(s)});if(!b||b.disabled)return null;b.scrollIntoView({block:'nearest'});const r=b.getBoundingClientRect();return {x:Math.round(r.left+r.width/2),y:Math.round(r.top+r.height/2)}})()`); if (!q) { c('bouton ' + s, false, 'absent ou inactif'); return; } p.sendInputEvent({ type: 'mouseDown', button: 'left', clickCount: 1, ...q }); p.sendInputEvent({ type: 'mouseUp', button: 'left', clickCount: 1, ...q }); await dors(130); };
  const onglet = (n) => js(`document.querySelectorAll('.tab')[${n - 1}].click()`), case1 = (r, k) => js(`(()=>{const x=cellules().cells[${r}][${k}];return [x.ch,x.fg,x.bg,x.mosaic]})()`);
  try {
    for (let i = 0; i < 100 && !(await js('document.body?.dataset.pret === "1"').catch(() => false)); i++) await dors(100);
    await js("changerLangue('fr')"); c('démo chargée', await js('numeros().length > 1')); await photo('1-sortie');
    await bouton('► DIFFUSER'); await dors(1500); c('simulation : page 100 reçue', await js('m.diffusion && recepteur.recue && m.trames > 50')); await photo('1-diffusion');
    if (PARTIE === 'editeur') { await onglet(2); await bouton('+ PAGE'); await photo('2-creation'); await js("document.getElementById('numero').select()"); await taper('345'); await touche('Return'); c('page 345 créée, vide', await js('m.page===0x345 && Object.keys(courante().rangees).length===0'));
    await souris([5, 4]); await bouton('Rouge'); await taper('Bonjour'); c('frappe en rouge', (await js("cellules().cells[5].map(x=>String.fromCharCode(x.ch)).join('').trim()")) .toLowerCase() === 'bonjour' && (await case1(5, 5))[1] === 1);
    await souris([5, 6]); await bouton('Bleu'); c('mot recoloré en bleu', (await case1(5, 6))[1] === 4);
    await bouton('COLORIER'); await bouton('Jaune'); await souris([10, 8], [12, 20]); const pe = await case1(11, 14); c('trait de pinceau jaune', pe[3] && pe[1] === 3, JSON.stringify(pe));
    await bouton('GOMME'); await souris([10, 6], [10, 12]); c('gomme', (await case1(10, 8))[0] === 0x20); await bouton('ANNULER'); c('annuler la gomme', (await case1(10, 8))[0] !== 0x20);
    await bouton('FOND'); await bouton('Vert'); await souris([7, 10]); c('fond vert', (await case1(7, 20))[2] === 2);
    await bouton('TEXTE'); await js("document.getElementById('texte').focus()"); await taper('Salut'); await bouton('GEANT'); await souris([14, 3]); const g1 = await js('JSON.stringify(m.pose&&[m.pose.r,m.pose.c])'); await souris([15, 5]); c('texte géant posé puis déplacé', g1 === '[14,3]' && await js('m.pose.r===15')); await photo('2-texte'); await bouton('TERMINER');
    await bouton('CURSEUR'); await souris([3, 10]); await bouton('DOUBLE'); await taper('Haut'); c('double hauteur', await js("courante().rangees[3].some(o=>(o&127)===13)")); await bouton('REMPLIR'); c('Fastext rempli', await js("m.liens[0]==='100' && !!courante().rangees[24]"));
    aOuvrir = [path.join(__dirname, '../app/icon.png')]; await onglet(2); await bouton('DUPLIQUER'); await js("document.getElementById('numero').select()"); await taper('400'); await touche('Return');
    c('copie en 400', await js("m.page===0x400 && m.origine[0x400]==='#copie345' && M.Service.liens(courante().extras[432],4)[0]===0x100")); await bouton('IMAGE…'); await dors(500); c('image posée', await js("m.outil==='image' && !!m.pose")); await photo('2-image'); await bouton('PHOTO'); await bouton('TERMINER');
    }
    if (PARTIE === 'sorties') {
    aOuvrir = [path.join(D, 'essai.srt')]; await onglet(3); await bouton('SOUS-TITRES'); await bouton('CHOISIR UN .SRT…'); await dors(200); await bouton('VOIR LA PAGE 888'); c('sous-titres chargés', await js('m.sousTitres.length===1'));
    await bouton('■ ARRETER'); await bouton('► DIFFUSER'); await dors(1600); c('sous-titre affiché', (await js("cellules().cells.map(l=>l.map(x=>x.ch>32?String.fromCharCode(x.ch):' ').join('')).join('|')")).includes('Bonjour'), await js("cellules().cells.map(l=>l.map(x=>x.ch>32?String.fromCharCode(x.ch):' ').join('')).join('|')")); await photo('3-teletexte'); await bouton('■ ARRETER');
    await bouton('ENREGISTRER TOUT…'); c('fichier .tti enregistré', fs.readFileSync(path.join(D, 'sortie.tti'), 'utf8').includes('PN,10000'));
    await onglet(5); await js("document.getElementById('adresse').focus()"); await js("m.adressePi='pi@cinq';essayerPi()"); await dors(900); c('Pi 5 refusé', (await js('m.essaiPi()')).includes('non compatible'), await js('m.essaiPi()'));
    await js("m.adressePi='pi@trois';essayerPi()"); await dors(900); c('Pi 3 reconnu', await js("m.modelePi==='trois' && m.essaiPi().includes('prêt')")); await photo('5-parametres');
    await js("m.sortie='raspberry';rendre();demarrer()"); await dors(2000); c('diffusion vers le Pi (simulé)', await js('m.diffusion && !m.enLiaison')); await js('arreter()'); await dors(400);
    const q = fs.readFileSync(process.env.TXI_PAQUETS); c('paquets reçus par le Pi', q.length > 42 * 16 * 50 && q.length % 42 === 0, q.length);
    await js("m.adressePi='pi@refus';demarrer()"); await dors(900); c('refus expliqué', !(await js('m.diffusion')) && (await js('m.messageSortie()')).includes('clé SSH')); await js("m.adressePi='pi@coupe';demarrer()"); await dors(1800); c('coupure expliquée', (await js('m.messageSortie()')).includes('interrompue'));
    }
    if (PARTIE === 'reseau') { await js("m.auto.meteo.source='Paris';for(const x of Auto.TYPES)m.auto[x].actif=true;actualiserAuto()"); await onglet(3); await js("m.volet='auto';rendrePane()"); await dors(12000); c('pages automatiques', await js('Object.keys(pagesAuto).length===4'), await js('JSON.stringify(Object.entries(m.etatAuto).map(([k,v])=>[k,v.f()]))')); await js('aller(0x120)'); await photo('3-meteo'); }
    if (PARTIE === 'langues') {
    for (const l of ['en', 'pt', 'es', 'de', 'it']) { await js(`changerLangue('${l}')`); for (let i = 1; i <= 5; i++) { await onglet(i); for (const z of i === 2 ? ['peindre', 'ecrit', 'gomme', 'fond', 'curseur'] : [0]) { if (z) await js(`changerOutil('${z}')`); const d = await js("[...document.querySelectorAll('#pane .row')].filter(x=>x.scrollWidth>x.clientWidth+1).map(x=>x.textContent)"); if (d.length) c(`place suffisante (${l}, onglet ${i})`, false, JSON.stringify(d)); } await photo(`${l}-${i}`); } }
    const man = await js("[...require('./langues.js').manquants]"); c('tous les textes sont traduits', !man.length, JSON.stringify(man));
    }
    await js("changerLangue('fr');aEnregistrer=true;enregistrerSession()"); const n = await js('numeros().length'); await js('localStorage.setItem("x",1);0'); p.reload(); await dors(1500); c('session reprise', (await js('numeros().length')) === n && await js("m.page!==undefined && m.journal.some(l=>l.f().startsWith('Session précédente'))"));
    w.setSize(1200, 700); await dors(300); await onglet(2); await photo('petit');
    c('aucune erreur dans la console', !erreurs.length, erreurs.slice(0, 4).join('\n'));
  } catch (e) { c('scénario', false, e.stack); console.log(erreurs.slice(0, 5)); }
  console.log(ok ? 'TOUT PASSE' : 'ÉCHECS'); app.exit(ok ? 0 : 1);
});
require(process.env.TXI_APP || '../app/main.js');                  // TXI_APP : app.asar/main.js d'un paquet construit
