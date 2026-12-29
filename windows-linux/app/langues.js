// Langues : textes repris de l'app Mac (langues.json, produit par outils/extraire-langues.py) et textes propres à cette version.
'use strict';
const TEXTES = require('./langues.json');
const PROPRES = {
  'Aucun matériel · tout reste sur cet ordinateur': ['No hardware · everything stays on this computer', 'Sem equipamento · tudo fica neste computador', 'Sin equipo · todo se queda en este ordenador', 'Keine Hardware · alles bleibt auf diesem Computer', 'Nessun hardware · tutto resta su questo computer'],
  "Heure de l'ordinateur dans l'en-tête": ['Computer time in the header', 'Hora do computador no cabeçalho', 'Hora del ordenador en la cabecera', 'Uhrzeit des Computers in der Kopfzeile', "Ora del computer nell'intestazione"],
  "L'image reste sur l'ordinateur : le Pi reçoit seulement le télétexte.": ['The picture stays on the computer: the Pi only receives the teletext.', 'A imagem fica no computador: o Pi só recebe o teletexto.', 'La imagen se queda en el ordenador: el Pi solo recibe el teletexto.', 'Das Bild bleibt auf dem Computer: Der Pi erhält nur den Videotext.', "L'immagine resta sul computer: il Pi riceve solo il teletext."],
  'La sortie UltraStudio (SDI) et les sources NDI existent seulement sur Mac.': ['UltraStudio (SDI) output and NDI sources are only available on Mac.', 'A saída UltraStudio (SDI) e as fontes NDI só existem no Mac.', 'La salida UltraStudio (SDI) y las fuentes NDI solo existen en Mac.', 'UltraStudio-Ausgabe (SDI) und NDI-Quellen gibt es nur auf dem Mac.', "L'uscita UltraStudio (SDI) e le sorgenti NDI esistono solo su Mac."],
  "ssh est introuvable sur cet ordinateur (client OpenSSH à installer)": ['ssh was not found on this computer (install the OpenSSH client)', 'o ssh não foi encontrado neste computador (instalar o cliente OpenSSH)', 'no se encuentra ssh en este ordenador (instala el cliente OpenSSH)', 'ssh wurde auf diesem Computer nicht gefunden (OpenSSH-Client installieren)', 'ssh non è stato trovato su questo computer (installa il client OpenSSH)'],
  'Vidéo illisible : {0}': ['Unreadable video: {0}', 'Vídeo ilegível: {0}', 'Vídeo ilegible: {0}', 'Video nicht lesbar: {0}', 'Video illeggibile: {0}'],
};
const LANGUES = { fr: 'Français', en: 'English', pt: 'Português', es: 'Español', de: 'Deutsch', it: 'Italiano' }, ORDRE = Object.keys(LANGUES);
let courante = 'fr';
const manquants = new Set();                         // textes sans traduction, relevés par les essais
/** Texte dans la langue choisie ; {0}, {1}… sont remplacés par les valeurs. */
function t(cle, ...v) {
  const x = TEXTES[cle] || PROPRES[cle];
  if (!x) manquants.add(cle);
  const s = courante === 'fr' || !x ? cle : x[ORDRE.indexOf(courante) - 1];
  return s.replace(/\{(\d)\}/g, (_, i) => v[i]);
}
module.exports = { t, manquants, LANGUES, PROPRES, TEXTES, langue: () => courante, choisir: (l) => { courante = LANGUES[l] ? l : 'en'; },
  jeuLangue: () => ({ en: 0, de: 1, it: 3, fr: 4, pt: 5, es: 5 }[courante]) };
