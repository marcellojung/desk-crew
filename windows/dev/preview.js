'use strict'
// 화면을 브라우저에서 여는 개발용 서버: node dev/preview.js [포트]. 이 컴퓨터에서만 열립니다.
// 창이 필요한 일(폴더 고르기, 선반 끌기)은 흉내만 냅니다. 대화는 진짜 Claude Code로 합니다.
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const { Crew } = require('../core/crew')
const { addFolders, folderNames } = require('../core/references')
const { work } = require('../core/work')

const home = process.env.DESKCREW_HOME
if (!home) throw new Error('DESKCREW_HOME에 시험용 폴더를 정해 주세요.')
const ui = path.join(__dirname, '..', 'ui')
const crew = new Crew({
  home, resources: path.join(__dirname, '..', '..', 'Resources'), isOnScreen: () => true,
  syncReferences: ({ folder, sources, onProgress }) => work({ job: 'sync', folder, sources }, onProgress),
})
const shelf = { isFolded: true, hovered: null }, listeners = new Set()
const snapshot = () => ({ ...crew.snapshot(), shelf })
const publish = () => listeners.forEach(response => response.write(`data: ${JSON.stringify(snapshot())}\n\n`))
crew.on('change', publish)

const calls = {
  state: snapshot, select: id => crew.select(id), openChat: id => crew.select(id),
  send: (id, text) => crew.find(id)?.send(text), stop: id => crew.find(id)?.stop(), reset: id => crew.find(id)?.reset(),
  drop: () => { shelf.isFolded = false; publish() }, hover: index => { Object.assign(shelf, { isFolded: false, hovered: index }); publish() },
  loadSettings: () => crew.loadSettings(), saveSettings: value => crew.saveSettings(value), examples: (id, profile) => crew.automaticExamples(id, profile), choosePack: name => crew.choosePack(name),
  addFolders: current => addFolders(current, (process.env.DESKCREW_FOLDERS ?? '').split(path.delimiter).filter(Boolean), { home: require('node:os').homedir() }),
  folderNames: folderNames,
  scanFolder: folder => work({ job: 'scan', folder }).done,
}
const bridge = `window.crew = new Proxy({ imageBase: '/image/', onState: action => { new EventSource('/events').onmessage = event => action(JSON.parse(event.data)) } }, {
  get: (known, name) => known[name] ?? (name.startsWith('on') ? () => {} : async (...values) => (await fetch('/call/' + name, { method: 'POST', body: JSON.stringify(values) })).json()) })`
const types = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.png': 'image/png' }

http.createServer(async (request, response) => {
  const { pathname, searchParams } = new URL(request.url, 'http://localhost')
  const send = (body, type) => response.writeHead(200, { 'content-type': `${type}; charset=utf-8` }).end(body)
  if (!/^(localhost|127\.0\.0\.1)(:\d+)?$/.test(request.headers.host ?? '')) return response.writeHead(403).end()
  if (pathname === '/bridge.js') return send(bridge, types['.js'])
  if (pathname === '/events') {
    response.writeHead(200, { 'content-type': 'text/event-stream' })
    listeners.add(response)
    return request.on('close', () => listeners.delete(response))
  }
  if (pathname.startsWith('/call/')) {
    let body = ''
    for await (const chunk of request) body += chunk
    return send(JSON.stringify((await calls[pathname.slice(6)]?.(...JSON.parse(body))) ?? null), 'application/json')
  }
  const [, , id, pose] = pathname.split('/')
  const file = pathname.startsWith('/image/') ? crew.image(id, pose, searchParams.get('pack')) : path.join(ui, path.basename(pathname))
  if (!file || !fs.existsSync(file) || !types[path.extname(file)]) return response.writeHead(404).end()
  const data = fs.readFileSync(file)
  if (path.extname(file) !== '.html') return response.writeHead(200, { 'content-type': types[path.extname(file)] }).end(data)
  return send(data.toString().replace('<link', '<script src="bridge.js"></script>\n<link'), types['.html'])
}).listen(Number(process.argv[2] ?? 5178), '127.0.0.1', function () { console.log(`http://127.0.0.1:${this.address().port}/chat.html`) })
