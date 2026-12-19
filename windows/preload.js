const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('audioDL', {
  getState: () => ipcRenderer.invoke('state:get'),
  onState: (callback) => {
    const listener = (_event, state) => callback(state);
    ipcRenderer.on('state', listener);
    return () => ipcRenderer.removeListener('state', listener);
  },
  addUrls: (text) => ipcRenderer.invoke('items:add', text),
  startAll: () => ipcRenderer.invoke('items:start'),
  stopAll: () => ipcRenderer.invoke('items:stopAll'),
  cancel: (id) => ipcRenderer.invoke('items:cancel', id),
  retry: (id) => ipcRenderer.invoke('items:retry', id),
  remove: (id) => ipcRenderer.invoke('items:remove', id),
  clearFinished: () => ipcRenderer.invoke('items:clearFinished'),
  chooseOutputDir: () => ipcRenderer.invoke('output:choose'),
  chooseCookiesFile: () => ipcRenderer.invoke('cookies:choose'),
  openOutputDir: () => ipcRenderer.invoke('output:open'),
  reveal: (filePath) => ipcRenderer.invoke('output:reveal', filePath),
  saveSettings: (patch) => ipcRenderer.invoke('settings:save', patch),
  autoTools: () => ipcRenderer.invoke('settings:autoTools'),
  checkTools: () => ipcRenderer.invoke('tools:check'),
  readClipboard: () => ipcRenderer.invoke('clipboard:read'),
  appInfo: () => ipcRenderer.invoke('app:info')
});
