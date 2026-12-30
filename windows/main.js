'use strict'
const { app, BrowserWindow, Menu, Tray, clipboard, dialog, ipcMain, nativeImage, nativeTheme, protocol, screen, shell } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const { Crew } = require('./core/crew')
const { loadJSON, saveJSON } = require('./core/files')
const { folderNames, addFolders } = require('./core/references')
const { work } = require('./core/work')
const layout = require('./core/shelf')

const isWindows = process.platform === 'win32'
// 윈도우가 아닌 곳은 개발용입니다. 맥 앱의 데이터와 섞이지 않게 다른 폴더를 씁니다.
const home = process.env.DESKCREW_HOME || path.join(app.getPath('appData'), isWindows ? 'DeskCrew' : 'DeskCrew-windows-dev')
const resources = app.isPackaged ? process.resourcesPath : path.join(__dirname, '..', 'Resources')
app.setPath('userData', path.join(home, 'browser'))
app.setAppUserModelId('local.deskcrew.windows')
nativeTheme.themeSource = 'dark'
protocol.registerSchemesAsPrivileged([{ scheme: 'crew', privileges: { standard: true, secure: true, supportFetchAPI: true } }])

const windows = {}

const crew = new Crew({
  home, resources,
  syncReferences: ({ folder, sources, onProgress }) => work({ job: 'sync', folder, sources }, onProgress),
  isOnScreen: () => windows.chat?.isFocused() === true,
})
crew.on('change', publish)

// MARK: 창으로 보내는 내용

const snapshot = () => ({ ...crew.snapshot(), shelf: { isFolded: shelf.isFolded, hovered: shelf.hovered } })

let publishing = null
/** 글자가 올 때마다 보내지 않고 모아서 보냅니다 */
function publish() {
  publishing ??= setTimeout(() => {
    publishing = null
    const state = snapshot()
    if (windows.chat?.isVisible()) windows.chat.webContents.send('state', state)
    const light = { ...state, staff: state.staff.map(({ messages, reply, ...rest }) => rest) }
    for (const name of ['shelf', 'settings']) windows[name]?.webContents.send('state', light)
    updateTray()
  }, 40)
}

function createWindow(name, options) {
  const window = new BrowserWindow({
    show: false, autoHideMenuBar: true, backgroundColor: '#29292c', icon: path.join(resources, 'AppIcon.png'), ...options,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), sandbox: true, contextIsolation: true, nodeIntegration: false, spellcheck: false },
  })
  windows[name] = window
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  window.webContents.on('will-navigate', event => event.preventDefault())
  window.on('closed', () => { delete windows[name] })
  window.ready = new Promise(resolve => window.once('ready-to-show', resolve))
  window.loadURL(`crew://ui/${name}.html`)
  return window
}

// MARK: 선반

const count = crew.conversations.length
const shelfFile = path.join(home, 'shelf.json')
const saved = loadJSON(shelfFile) ?? {}
const shelf = {
  autoFolds: saved.autoFolds !== false, isHidden: saved.isHidden === true, home: saved.home ?? null,
  isFolded: saved.autoFolds !== false, hovered: null, outsideSince: null, isMenuOpen: false, drag: null, isHeld: false, timer: null,
}
const saveShelf = () => { try { saveJSON(shelfFile, { autoFolds: shelf.autoFolds, isHidden: shelf.isHidden, home: shelf.home }) } catch {} }

function createShelf() {
  const window = createWindow('shelf', {
    ...layout.windowSize(count), title: 'Desk Crew 선반', frame: false, transparent: true, backgroundColor: '#00000000', hasShadow: false,
    thickFrame: false, roundedCorners: false, resizable: false, maximizable: false, minimizable: false, fullscreenable: false, skipTaskbar: true, focusable: false, alwaysOnTop: true,
  })
  window.setAlwaysOnTop(true, 'screen-saver')
  window.setIgnoreMouseEvents(true)
  window.ready.then(() => { if (!shelf.isHidden) showShelf() })
  for (const event of ['display-metrics-changed', 'display-added', 'display-removed']) screen.on(event, placeShelf)
}

/** 접은 선반이 놓이는 화면. 옮겨 둔 자리가 화면 밖이면 주 화면의 아래 가운데로. */
function placeShelf() {
  if (!windows.shelf) return
  const size = layout.windowSize(count), rect = layout.foldedRect(count)
  const center = place => ({ x: Math.round(place.x + rect.x + rect.width / 2), y: Math.round(place.y + rect.y + rect.height / 2) })
  const isVisible = place => screen.getAllDisplays().some(({ bounds }) => {
    const point = center(place)
    return point.x >= bounds.x && point.x < bounds.x + bounds.width && point.y >= bounds.y && point.y < bounds.y + bounds.height
  })
  if (!Number.isFinite(shelf.home?.x) || !Number.isFinite(shelf.home?.y) || !isVisible(shelf.home)) {
    const area = screen.getPrimaryDisplay().workArea
    shelf.home = { x: Math.round(area.x + (area.width - size.width) / 2), y: area.y + area.height - size.height }
  }
  const area = screen.getDisplayNearestPoint(center(shelf.home)).workArea
  // 화면 배율이 다르면 창 크기가 바뀌는 일이 있어 크기도 함께 정합니다
  windows.shelf.setBounds({ ...layout.settle(shelf.home, area, { count, isFolded: shelf.isFolded }), ...size })
}

function showShelf() {
  shelf.isHidden = false
  saveShelf()
  placeShelf()
  windows.shelf.showInactive()
  shelf.timer ??= setInterval(followPointer, 60)
  publish()
}

function hideShelf() {
  clearInterval(shelf.timer)
  Object.assign(shelf, { timer: null, isHidden: true, hovered: null, drag: null })
  saveShelf()
  windows.shelf.hide()
  publish()
}

function setFolded(isFolded) {
  shelf.outsideSince = null
  if (shelf.isFolded === isFolded) return
  Object.assign(shelf, { isFolded, hovered: null })
  placeShelf()
  publish()
}

/** 캐릭터나 선반 위에서만 마우스를 받고, 마우스가 떠나고 2초 뒤에 접습니다 */
function followPointer() {
  const window = windows.shelf
  if (!window || shelf.isHeld) return
  const mouse = screen.getCursorScreenPoint(), bounds = window.getBounds()
  if (shelf.drag) {
    const { start, origin } = shelf.drag
    if (Math.hypot(mouse.x - start.x, mouse.y - start.y) > 4) shelf.drag.isMoved = true
    if (shelf.drag.isMoved) window.setBounds({ ...layout.windowSize(count), x: origin.x + mouse.x - start.x, y: origin.y + mouse.y - start.y })
    return
  }
  const { isInside, hovered } = layout.hitTest({ x: mouse.x - bounds.x, y: mouse.y - bounds.y }, { count, isFolded: shelf.isFolded, hovered: shelf.hovered })
  if (shelf.isInside !== isInside) window.setIgnoreMouseEvents(!isInside)
  shelf.isInside = isInside
  if (hovered !== shelf.hovered) {
    shelf.hovered = hovered
    publish()
  }
  if (isInside || shelf.isMenuOpen || shelf.isFolded || !shelf.autoFolds) shelf.outsideSince = null
  else {
    shelf.outsideSince ??= Date.now()
    if (Date.now() - shelf.outsideSince >= 2000) setFolded(true)
  }
}

/** @param pressed 창 안에서 누른 자리. 이 부탁이 오는 사이에도 마우스가 움직이므로 지금 자리를 쓰지 않습니다. */
function startDrag(pressed) {
  const { x, y } = windows.shelf.getBounds()
  if (!Number.isFinite(pressed?.x) || !Number.isFinite(pressed?.y)) return
  shelf.drag = { start: { x: x + Math.round(pressed.x), y: y + Math.round(pressed.y) }, origin: { x, y }, isMoved: false }
  clearInterval(shelf.timer)
  shelf.timer = setInterval(followPointer, 16)
}

/** @returns 끌었으면 true, 제자리에서 눌렀다 뗐으면 false */
function endDrag() {
  if (shelf.drag) followPointer() // 놓은 자리까지 옮김
  const isMoved = shelf.drag?.isMoved === true
  shelf.drag = null
  clearInterval(shelf.timer)
  shelf.timer = setInterval(followPointer, 60)
  if (isMoved) {
    const { x, y } = windows.shelf.getBounds()
    shelf.home = { x, y }
    saveShelf()
    placeShelf()
  }
  return isMoved
}

// MARK: 메뉴

const packMenu = () => ({
  label: '캐릭터 세트',
  submenu: [
    { label: '기본 캐릭터', type: 'radio', checked: !crew.pack, click: () => choosePack(null) },
    ...crew.packs.map(({ name }) => ({ label: name.replaceAll('&', '&&'), type: 'radio', checked: crew.pack?.name === name, click: () => choosePack(name) })),
    { type: 'separator' },
    { label: '그림 폴더 열기…', click: openCharacterFolder },
  ],
})

const shelfMenu = () => Menu.buildFromTemplate([
  { label: '대화창 열기', click: () => openChat(crew.selected) },
  packMenu(),
  { label: '설정…', click: () => openSettings() },
  { type: 'separator' },
  { label: '선반 접기', click: () => setFolded(true) },
  { label: '자동으로 접기', type: 'checkbox', checked: shelf.autoFolds, click: ({ checked }) => { shelf.autoFolds = checked; saveShelf() } },
  { label: '선반 숨기기', click: hideShelf },
  { type: 'separator' },
  { label: 'Desk Crew 종료', click: () => app.quit() },
])

const statusNames = { ready: '대기 중', working: '업무 중', arrived: '답변 도착', failed: '확인 필요' }
let tray = null, trayLabel = null

const trayMenu = () => Menu.buildFromTemplate([
  ...crew.conversations.map(({ id, employee, status }) => ({ label: `${employee.name} · ${employee.role} (${statusNames[status]})`.replaceAll('&', '&&'), click: () => openChat(id) })),
  { type: 'separator' },
  packMenu(),
  { label: '설정…', click: () => openSettings() },
  shelf.isHidden ? { label: '선반 보이기', click: () => { showShelf(); setFolded(false) } } : { label: '선반 숨기기', click: hideShelf },
  { type: 'separator' },
  { label: 'Desk Crew 종료', click: () => app.quit() },
])

function updateTray() {
  if (!tray) return
  const label = JSON.stringify([crew.conversations.map(({ employee, status }) => [employee.name, employee.role, status]), crew.pack?.name, shelf.isHidden])
  if (label === trayLabel) return // 열린 메뉴가 까닭 없이 닫히지 않게
  trayLabel = label
  tray.setContextMenu(trayMenu())
}

function createTray() {
  tray = new Tray(nativeImage.createFromPath(path.join(resources, 'AppIcon.png')).resize({ width: 16, height: 16, quality: 'best' }))
  tray.setToolTip('Desk Crew')
  tray.on('click', () => { showShelf(); setFolded(false) })
  updateTray()
}

// MARK: 대화창과 설정 창

async function openChat(id) {
  crew.select(id)
  if (!windows.chat) {
    createWindow('chat', { width: 860, height: 620, minWidth: 640, minHeight: 440, title: 'Desk Crew' })
      .on('focus', () => crew.current.markSeen())
  }
  const window = windows.chat
  await window.ready
  if (window.isDestroyed()) return
  if (window.isMinimized()) window.restore()
  window.show()
  window.focus()
  crew.current.markSeen()
  publish()
}

const draft = { isDirty: false }
/** 설정 창을 열 때 처음 보일 직원 */
let settingsTarget = null

async function openSettings(id) {
  settingsTarget = crew.find(id) ? id : crew.selected
  if (!windows.settings) {
    const window = createWindow('settings', { width: 780, height: 720, minWidth: 680, minHeight: 480, title: 'Desk Crew 설정' })
    window.on('close', async event => {
      if (!draft.isDirty) return
      event.preventDefault()
      if (await confirmDiscard()) window.close()
    })
    window.on('closed', () => { draft.isDirty = false })
  } else if (id) windows.settings.webContents.send('settings:select', settingsTarget)
  const window = windows.settings
  await window.ready
  if (window.isDestroyed()) return
  if (window.isMinimized()) window.restore()
  window.show()
  window.focus()
}

/** 저장하지 않은 내용이 있으면 묻습니다. 닫거나 종료해도 되면 true. */
async function confirmDiscard() {
  const window = windows.settings
  if (!draft.isDirty || !window) return true
  window.show()
  const { response } = await dialog.showMessageBox(window, {
    type: 'question', message: '고친 내용을 저장할까요?', detail: '저장하지 않으면 고친 내용이 사라져요.', buttons: ['저장', '저장 안 함', '취소'], defaultId: 0, cancelId: 2, noLink: true,
  })
  if (response === 2) return false
  if (response === 0) return await new Promise(resolve => {
    ipcMain.once('settings:saved', (_, isSaved) => resolve(isSaved === true))
    window.webContents.send('settings:save')
  })
  draft.isDirty = false
  window.webContents.send('settings:reload')
  return true
}

/** 캐릭터 세트를 바로 바꿉니다. 이름이 세트마다 다르므로 고치던 내용부터 정리합니다. */
async function choosePack(name) {
  if ((crew.pack?.name ?? null) !== name && (await confirmDiscard())) {
    try { crew.choosePack(name) } catch (error) { dialog.showErrorBox('캐릭터 세트를 바꾸지 못했어요', error.message) }
    windows.settings?.webContents.send('settings:reload')
  }
  trayLabel = null // 바꾸지 않았으면 메뉴의 표시를 되돌림
  publish()
}

/** 개인 그림 폴더를 탐색기로 엽니다. 처음이면 만듭니다. */
function openCharacterFolder() {
  fs.mkdirSync(crew.customFolder, { recursive: true })
  shell.openPath(crew.customFolder)
}

const places = () => ({
  home: app.getPath('home'),
  system: isWindows ? [process.env.SystemRoot, process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.ProgramData, path.join(app.getPath('home'), 'AppData')] : [path.join(app.getPath('home'), 'Library')],
})

// MARK: 화면에서 온 부탁. 이 앱의 화면에서 온 것만 듣습니다.

function handle(name, action) {
  ipcMain.handle(name, (event, ...values) => {
    if (!event.senderFrame?.url.startsWith('crew://ui/')) throw new Error('모르는 화면')
    return action(...values)
  })
}

const text = value => (typeof value === 'string' ? value : '')

handle('state', snapshot)
handle('select', id => crew.select(id))
handle('chat:open', id => openChat(id))
handle('chat:send', (id, message) => crew.find(id)?.send(text(message)))
handle('chat:stop', id => crew.find(id)?.stop())
handle('chat:reset', async id => {
  const conversation = crew.find(id)
  if (!conversation) return
  const { response } = await dialog.showMessageBox(windows.chat, {
    type: 'warning', message: `${conversation.employee.name} 대화를 지울까요?`, detail: '이 창의 대화 기록이 지워지고 되돌릴 수 없어요.', buttons: ['지우고 새로 시작', '취소'], defaultId: 1, cancelId: 1, noLink: true,
  })
  if (response === 0) conversation.reset()
})
handle('copy', value => clipboard.writeText(text(value)))
handle('source:open', async file => {
  if (!crew.hasSource(file)) return
  // 문서는 열고, 스크립트처럼 열면 실행될 수 있는 파일은 탐색기에서 자리만 보여 줍니다
  const isDocument = /\.(pdf|docx|pptx|xlsx|hwpx|odt|txt|md|csv)$/i.test(file)
  if (!isDocument || (await shell.openPath(file))) shell.showItemInFolder(file)
})

handle('shelf:drag', startDrag)
handle('shelf:drop', isFace => { if (!endDrag() && shelf.isFolded && isFace) setFolded(false) })
handle('shelf:menu', () => {
  const window = windows.shelf
  shelf.isMenuOpen = true
  // 초점이 없는 창의 메뉴는 다른 곳을 눌러도 닫히지 않을 수 있어, 메뉴가 열린 동안만 초점을 받습니다
  window.setFocusable(true)
  window.setSkipTaskbar(true) // 초점을 받게 하면 작업 표시줄에 나타나므로
  window.focus()
  shelfMenu().popup({ window, callback: () => {
    shelf.isMenuOpen = false
    if (window.isDestroyed()) return
    window.setFocusable(false)
    window.setSkipTaskbar(true)
  } })
})

handle('settings:open', id => openSettings(text(id)))
handle('settings:load', () => ({ ...crew.loadSettings(), selected: settingsTarget }))
handle('settings:dirty', isDirty => { draft.isDirty = isDirty === true })
handle('settings:examples', (id, profile) => crew.automaticExamples(id, profile))
handle('settings:save', value => {
  const result = crew.saveSettings(value)
  if (result.ok) draft.isDirty = false
  return result
})
handle('settings:pack', name => choosePack(name))
handle('settings:characters', openCharacterFolder)
handle('references:add', async current => {
  const { filePaths } = await dialog.showOpenDialog(windows.settings, { title: '직원이 읽을 자료가 든 폴더를 고르세요', buttonLabel: '연결', properties: ['openDirectory', 'multiSelections'] })
  return addFolders(current, filePaths, places())
})
handle('references:scan', folder => work({ job: 'scan', folder: text(folder) }).done)
handle('references:names', folders => folderNames(Array.isArray(folders) ? folders.map(text) : []))
handle('references:show', folder => { if (fs.statSync(text(folder), { throwIfNoEntry: false })?.isDirectory()) shell.openPath(folder) })

// MARK: 시작과 끝

const types = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.png': 'image/png' }

/** 화면 파일과 캐릭터 그림만 내줍니다 */
async function serve(request) {
  const { host, pathname, searchParams } = new URL(request.url)
  const [, name, pose] = pathname.split('/')
  const file = host === 'ui' ? path.join(__dirname, 'ui', path.basename(name)) : host === 'image' ? crew.image(name, pose, searchParams.get('pack')) : undefined
  const type = file && types[path.extname(file).toLowerCase()]
  try {
    if (type) return new Response(await fs.promises.readFile(file), { headers: { 'content-type': `${type}; charset=utf-8` } })
  } catch {}
  return new Response('없음', { status: 404 })
}

let isQuitting = false
if (!app.requestSingleInstanceLock()) app.quit()
else {
  app.on('second-instance', () => { showShelf(); setFolded(false) })
  app.on('window-all-closed', () => {}) // 창을 닫아도 선반과 알림 영역에 남음
  app.on('before-quit', async event => {
    if (isQuitting || !draft.isDirty) return crew.stop()
    event.preventDefault()
    if (await confirmDiscard()) {
      isQuitting = true
      app.quit()
    }
  })
  app.whenReady().then(() => {
    Menu.setApplicationMenu(isWindows ? null : Menu.buildFromTemplate([{ role: 'appMenu' }, { role: 'editMenu' }]))
    protocol.handle('crew', serve)
    createShelf()
    createTray()
    if (process.env.DESKCREW_SELFTEST && process.env.DESKCREW_HOME && !app.isPackaged) {
      require('./dev/selftest').run({ app, windows, crew, shelf, openChat, openSettings, setFolded, folder: process.env.DESKCREW_SELFTEST })
    }
  })
}
