// TXT-INJECT pour Windows et Linux — processus principal : fenêtre, dialogues, téléchargements.
// Toute la logique est dans la page (renderer.js).
'use strict';
const { app, BrowserWindow, ipcMain, dialog, Menu, screen } = require('electron');
const path = require('path');

let win;
if (!app.requestSingleInstanceLock()) app.exit(0);                // deux fenêtres écriraient la même session
app.on('second-instance', () => { if (win) { if (win.isMinimized()) win.restore(); win.focus(); } });
app.whenReady().then(() => {
  Menu.setApplicationMenu(null);
  const z = screen.getPrimaryDisplay().workAreaSize;
  win = new BrowserWindow({
    width: Math.min(1280, z.width), height: Math.min(960, z.height), minWidth: Math.min(1200, z.width), minHeight: Math.min(700, z.height),
    backgroundColor: '#000000', title: 'TXT-INJECT', show: false, icon: path.join(__dirname, 'icon.png'),
    webPreferences: { nodeIntegration: true, contextIsolation: false, backgroundThrottling: false, spellcheck: false },
  });
  // la page a accès aux fichiers : elle ne charge jamais rien d'autre qu'elle-même
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', (e) => e.preventDefault());
  win.once('ready-to-show', () => win.show());
  win.loadFile(path.join(__dirname, 'index.html'));
});
app.on('window-all-closed', () => app.quit());

ipcMain.handle('dossier', () => app.getPath('userData'));
ipcMain.handle('langue', () => app.getLocale());
ipcMain.handle('ouvrir', (_e, o) => dialog.showOpenDialog(win, o));
ipcMain.handle('enregistrer', (_e, o) => dialog.showSaveDialog(win, o));
ipcMain.handle('confirmer', async (_e, o) => (await dialog.showMessageBox(win, { type: 'warning', cancelId: 0, defaultId: 0, noLink: true, ...o })).response === 1);
ipcMain.handle('telecharger', async (_e, u) => {
  if (new URL(u).protocol !== 'https:') return null;
  const r = await fetch(u, { headers: { 'User-Agent': 'TXT-INJECT' }, signal: AbortSignal.timeout(30000) });
  return r.status === 200 ? new Uint8Array(await r.arrayBuffer()) : null;
});
