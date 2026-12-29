'use strict'
// 창까지 켜서 확인하는 개발용 점검: DESKCREW_HOME(시험용 기록 폴더)과 DESKCREW_SELFTEST(결과 폴더)를 정하고 앱을 켭니다.
// 화면 그림과 result.json을 남기고 끝납니다. Claude Code가 있으면 메시지를 하나 보냅니다.
const fs = require('node:fs')
const path = require('node:path')
const { desktopCapturer, screen } = require('electron')
const layout = require('../core/shelf')
const { openMouse } = require('./mouse')

exports.run = async ({ app, windows, crew, shelf, openChat, openSettings, setFolded, folder }) => {
  fs.mkdirSync(folder, { recursive: true })
  const checks = [], wait = time => new Promise(resolve => setTimeout(resolve, time))
  const check = (name, isOK, detail) => checks.push({ name, isOK: Boolean(isOK), detail })
  const until = async (name, test, limit = 15000) => {
    const start = Date.now()
    let value
    while (!(value = await test()) && Date.now() - start < limit) await wait(50)
    check(name, value, `${Date.now() - start}ms`)
    return value
  }
  const js = (name, code) => windows[name].webContents.executeJavaScript(code)
  const shoot = async (name, window) => fs.writeFileSync(path.join(folder, `${name}.png`), (await windows[window].webContents.capturePage()).toPNG())
  const desktop = async name => {
    const { width, height } = screen.getPrimaryDisplay().size
    const [source] = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: { width, height } })
    if (source) fs.writeFileSync(path.join(folder, `${name}.png`), source.thumbnail.toPNG())
  }
  const listen = window => window.webContents.on('console-message', event => { if (event.level === 'error') check(`화면 오류: ${event.message}`, false) })

  /** 진짜 마우스로 펼치기, 누르기, 자동 접기, 메뉴, 끌기 */
  const useMouse = async () => {
    const mouse = await openMouse(), count = crew.conversations.length
    const at = (x, y) => {
      const bounds = windows.shelf.getBounds(), point = screen.dipToScreenPoint({ x: Math.round(bounds.x + x), y: Math.round(bounds.y + y) })
      return [point.x, point.y]
    }
    const center = rect => at(rect.x + rect.width / 2, rect.y + rect.height / 2)
    const click = async () => { await mouse('down'); await wait(60); await mouse('up') }
    const owner = async point => Number(await mouse('owner', ...point)) === process.pid
    const folded = layout.foldedRect(count), gear = [layout.windowSize(count).width - 51, 199]

    await mouse('move', ...at(folded.x - 60, folded.y + 20))
    await wait(200)
    check('접힌 선반 옆은 뒤에 있는 앱이 눌림', !(await owner(at(folded.x - 60, folded.y + 20))))
    await mouse('move', ...center(folded))
    await until('접힌 선반 위에서는 마우스를 받음', () => owner(center(folded)))
    await click()
    await until('누르면 펼쳐짐', () => !shelf.isFolded)
    await mouse('move', ...center(layout.personRect(1, false)))
    await until('캐릭터에 올리면 커짐', () => shelf.hovered === 1)
    await wait(100)
    await click()
    await until('캐릭터를 누르면 대화창이 열림', () => windows.chat?.isVisible() && crew.selected === crew.conversations[1].id)
    windows.chat.close()

    await mouse('move', ...at(...gear))
    await wait(200)
    await click()
    await until('톱니바퀴를 누르면 메뉴가 열림', () => shelf.isMenuOpen)
    await wait(400)
    await desktop('0-menu')
    const { workArea } = screen.getPrimaryDisplay(), corner = screen.dipToScreenPoint({ x: workArea.x + 60, y: workArea.y + workArea.height - 12 })
    await mouse('move', corner.x, corner.y) // 바탕 화면
    await wait(100)
    await click()
    await until('다른 곳을 누르면 메뉴가 닫힘', () => !shelf.isMenuOpen, 5000)
    const start = Date.now()
    await until('마우스가 떠나면 접힘', () => shelf.isFolded, 5000)
    check('2초쯤 뒤에 접힘', Date.now() - start > 1200, `${Date.now() - start}ms`)

    const before = windows.shelf.getBounds(), from = center(folded)
    await mouse('move', ...from)
    await wait(200)
    await mouse('down')
    for (let step = 1; step <= 10; step++) { await mouse('move', from[0] - step * 20, from[1] - step * 10); await wait(20) }
    await wait(100)
    await mouse('up')
    await until('끌면 옮겨짐', () => shelf.drag === null)
    await wait(200)
    const after = windows.shelf.getBounds()
    check('끈 만큼 옮겨지고 크기는 그대로', Math.abs(after.x - before.x + 200) <= 2 && Math.abs(after.y - before.y + 100) <= 2 && after.width === before.width && after.height === before.height, JSON.stringify({ before, after }))
    check('끌고 나서도 접혀 있음', shelf.isFolded)
    mouse.close()
  }

  try {
    await until('선반이 보임', () => windows.shelf?.isVisible())
    listen(windows.shelf)
    await until('선반 그림', () => js('shelf', `document.images.length === 3 && [...document.images].every(image => image.naturalWidth > 0)`))
    if (process.platform === 'win32') await useMouse()
    shelf.isHeld = true // 진짜 마우스 대신 정해 둔 자리로 확인
    await until('접힌 얼굴 셋', () => js('shelf', `document.querySelectorAll('.folded .face img').length === 3 && [...document.images].every(image => image.naturalWidth > 0)`))
    await desktop('1-folded')
    const area = screen.getPrimaryDisplay().workArea, bounds = windows.shelf.getBounds()
    check('선반이 화면 안에 있음', bounds.x >= area.x && bounds.y + bounds.height <= area.y + area.height, JSON.stringify({ area, bounds }))
    setFolded(false)
    shelf.hovered = 1
    await until('펼친 직원 셋', () => js('shelf', `document.querySelectorAll('.open .person').length === 3`))
    await wait(400)
    await desktop('2-open')

    const source = path.join(folder, '자료')
    fs.mkdirSync(source, { recursive: true })
    fs.writeFileSync(path.join(source, '규정.txt'), '연차는 11일')
    openSettings('coder')
    await until('설정 창', () => windows.settings?.isVisible())
    listen(windows.settings)
    await until('설정 입력칸', () => js('settings', `document.querySelector('.names input')?.value === '${crew.find('coder').employee.name}'`))
    await js('settings', `{ const field = document.querySelector('.names select'); field.selectedIndex = 3; field.dispatchEvent(new Event('change')) }`)
    await until('분야를 고르면 저장 단추가 켜짐', () => js('settings', `!document.getElementById('save').disabled`))
    await js('settings', `document.getElementById('save').click()`)
    await until('저장한 역할이 적용됨', () => crew.find('coder').employee.role !== '개발자')
    const settings = crew.settings.copy()
    settings.sharedReferences = [source]
    crew.apply(settings)
    await js('settings', `[...document.querySelectorAll('.row')].at(-1).click()`)
    windows.settings.webContents.send('settings:reload')
    await until('자료 폴더를 다른 프로세스가 셈', () => js('settings', `document.querySelector('.folder .small')?.textContent.includes('1개')`))
    await shoot('3-settings', 'settings')
    windows.settings.close()

    await openChat('coder')
    listen(windows.chat)
    await until('대화창', () => js('chat', `document.querySelectorAll('.card').length === 3 && document.querySelector('.welcome') !== null && [...document.images].every(image => image.naturalWidth > 0)`))
    await shoot('4-chat', 'chat')
    await js('chat', `{ const box = document.getElementById('draft'); box.value = '연차는 며칠이야?'; box.dispatchEvent(new Event('input')); document.getElementById('send').click() }`)
    const one = crew.find('coder')
    await until('답이나 안내가 옴', () => one.status !== 'working' && (one.view.notice || one.log.messages.length === 2), 60000)
    check('답 또는 안내', true, one.view.notice ?? one.log.messages.at(-1).text)
    await wait(300)
    await shoot('5-answer', 'chat')
    await desktop('6-desktop')
  } catch (error) { check(`중간에 멈춤: ${error.stack}`, false) }
  fs.writeFileSync(path.join(folder, 'result.json'), JSON.stringify(checks, null, 2))
  const failed = checks.filter(({ isOK }) => !isOK).length
  console.log(checks.map(({ name, isOK, detail }) => `${isOK ? '통과' : '실패'}  ${name}${detail ? `  (${detail})` : ''}`).join('\n'))
  app.exit(failed ? 1 : 0)
}
