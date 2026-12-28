// Mise en page (attributs ETS 300 706) et dessin d'une page sur un <canvas>. Repris de TXT-DIRECT.
'use strict';
const { NAT, NAT_POS } = require('./moteur.js');
function ttChar(b, national) { const i = NAT_POS.indexOf(b); return i >= 0 ? (NAT[national] || NAT[0])[i] : String.fromCharCode(b); }

/** Applique les attributs d'espacement d'une page. `prefix` remplit les colonnes 0–7 de la rangée 0. */
function layoutPage(d, prefix) {
  const cell = () => ({ ch: 0x20, fg: 7, bg: 0, mosaic: false, separated: false, flash: false, conceal: false, dh: false, hidden: false });
  const grid = Array.from({ length: 25 }, () => Array.from({ length: 40 }, cell));
  let r = 0;
  while (r < 25) {
    const row = Uint8Array.from(d.rows[r]);
    if (r === 0) for (let i = 0; i < 8; i++) row[i] = i < prefix.length ? prefix.charCodeAt(i) : 0x20;
    let fg = 7, bg = 0, mosaic = false, sep = false, flash = false, conceal = false, dh = false, hold = false;
    let held = 0x20, heldSep = false, rowHasDH = false;
    for (let c = 0; c < 40; c++) {
      const b = row[c] & 0x7F;
      switch (b) {                       // « Set-At »
        case 0x09: flash = false; break;
        case 0x0C: if (dh) held = 0x20; dh = false; break;
        case 0x18: conceal = true; break;
        case 0x19: sep = false; break;
        case 0x1A: sep = true; break;
        case 0x1C: bg = 0; break;
        case 0x1D: bg = fg; break;
        case 0x1E: hold = true; break;
      }
      const ce = { ch: 0x20, fg, bg, mosaic: false, separated: false, flash, conceal, dh, hidden: false };
      if (b < 0x20) {
        if (hold && mosaic && held !== 0x20) { ce.ch = held; ce.mosaic = true; ce.separated = heldSep; }
      } else if (mosaic && (b & 0x20)) {
        ce.ch = b; ce.mosaic = true; ce.separated = sep; held = b; heldSep = sep;
      } else ce.ch = b;
      grid[r][c] = ce;
      if (b <= 0x07) { fg = b; if (mosaic) held = 0x20; mosaic = false; conceal = false; }         // « Set-After »
      else if (b === 0x08) flash = true;
      else if (b === 0x0D) { if (r > 0 && r < 23) { if (!dh) held = 0x20; dh = true; rowHasDH = true; } }
      else if (b >= 0x10 && b <= 0x17) { fg = b - 0x10; mosaic = true; conceal = false; }
      else if (b === 0x1F) hold = false;
    }
    if (rowHasDH) {
      for (let c = 0; c < 40; c++) grid[r + 1][c] = { ...cell(), bg: grid[r][c].bg, hidden: true };
      r += 2;
    } else r++;
  }
  return grid;
}

let metrics = null;
function fontMetrics(ctx) {
  if (metrics) return metrics;
  ctx.save();
  ctx.font = '100px Bedstead, monospace';
  const t = ctx.measureText('M');
  ctx.restore();
  const m = { adv: t.width || 60, asc: t.fontBoundingBoxAscent || 80, desc: t.fontBoundingBoxDescent || 20 };
  if (document.fonts && document.fonts.check('100px Bedstead')) metrics = m;   // ne garder qu'une fois la police chargée
  return m;
}

const TT_RGB = ['#000', '#f00', '#0f0', '#ff0', '#00f', '#f0f', '#0ff', '#fff'];

/** Dessine une grille 40 × 25 sur un contexte 2D (police Bedstead chargée par la page). */
function drawTeletext(ctx, w, h, grid, national, reveal, flashOn, transparent = false) {
  const cw = w / 40, ch = h / 25;
  ctx.clearRect(0, 0, w, h);
  if (!transparent) { ctx.fillStyle = '#000'; ctx.fillRect(0, 0, w, h); }
  if (!grid) return;
  for (let r = 0; r < 25; r++) for (let c = 0; c < 40; c++) {
    const bg = grid[r][c].bg;
    if (!bg) continue;
    ctx.fillStyle = TT_RGB[bg];
    ctx.fillRect(Math.floor(c * cw), Math.floor(r * ch), Math.ceil(cw) + 1, Math.ceil(ch) + 1);
  }
  const bits = [0x01, 0x02, 0x04, 0x08, 0x10, 0x40], ys = [0, 0.3, 0.7, 1.0];
  ctx.textBaseline = 'alphabetic';
  for (let r = 0; r < 25; r++) for (let c = 0; c < 40; c++) {
    const e = grid[r][c];
    if (e.hidden || e.ch === 0x20) continue;
    if (e.flash && !flashOn) continue;
    if (e.conceal && !reveal) continue;
    const x = c * cw, y = r * ch, hh = e.dh ? ch * 2 : ch;
    ctx.fillStyle = TT_RGB[e.fg];
    if (e.mosaic) {
      for (let i = 0; i < 6; i++) if (e.ch & bits[i]) {
        let bx = x + (i % 2) * cw / 2, bw = cw / 2, by = y + ys[i >> 1] * hh, bh = (ys[(i >> 1) + 1] - ys[i >> 1]) * hh;
        if (e.separated) { bx += cw / 6; bw -= cw / 6; bh -= hh / 10; } else { bw += 0.4; bh += 0.4; }
        ctx.fillRect(bx, by, bw, bh);
      }
    } else if (e.ch === 0x7F) {
      ctx.fillRect(x, y, cw + 0.4, hh + 0.4);
    } else {
      // comme sur Mac : la case = chasse × (hampe + jambage) de la police, étirée pour remplir la cellule
      const m = fontMetrics(ctx);
      ctx.save();
      ctx.translate(x, y);
      ctx.scale(cw / m.adv, hh / (m.asc + m.desc));
      ctx.font = '100px Bedstead, monospace';
      ctx.fillText(ttChar(e.ch, national), 0, m.asc);
      ctx.restore();
    }
  }
}

module.exports = { layoutPage, drawTeletext, ttChar, TT_RGB };
