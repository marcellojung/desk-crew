'use strict'
// 화면이 쓸 수 있는 것만 골라 내줍니다
const { contextBridge, ipcRenderer } = require('electron')

const call = name => (...values) => ipcRenderer.invoke(name, ...values)
const listen = name => action => { ipcRenderer.on(name, (_, value) => action(value)) }

contextBridge.exposeInMainWorld('crew', {
  imageBase: 'crew://image/',
  state: call('state'), onState: listen('state'), select: call('select'),
  openChat: call('chat:open'), send: call('chat:send'), stop: call('chat:stop'), reset: call('chat:reset'), copy: call('copy'), openSource: call('source:open'),
  startDrag: call('shelf:drag'), drop: call('shelf:drop'), openMenu: call('shelf:menu'),
  openSettings: call('settings:open'), loadSettings: call('settings:load'), saveSettings: call('settings:save'), setDirty: call('settings:dirty'), examples: call('settings:examples'),
  choosePack: call('settings:pack'), openCharacters: call('settings:characters'),
  onSelectSettings: listen('settings:select'), onReloadSettings: listen('settings:reload'), onSaveSettings: listen('settings:save'),
  reportSaved: isSaved => ipcRenderer.send('settings:saved', isSaved),
  addFolders: call('references:add'), scanFolder: call('references:scan'), folderNames: call('references:names'), showFolder: call('references:show'),
})
