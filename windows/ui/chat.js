import { crew, element, icon, pill, portrait, setPack, statusNames } from './common.js'
import { split, inline } from './message.js'

const $ = id => document.getElementById(id)
const drafts = {}
let state = null, shownID = null, shownMessages = '', shownStaff = ''

$('settings').append(icon('sliders'), '지침')
$('reset').append(icon('compose'), '새 대화')
$('stop').append(icon('stop'), '중지')
const current = () => state.staff.find(({ id }) => id === state.selected)

function copyButton(text) {
  const label = document.createTextNode('복사'), button = element('button', { class: 'plain' }, icon('copy'), label)
  button.addEventListener('click', async () => {
    await crew.copy(text)
    label.textContent = '복사했어요'
    setTimeout(() => { label.textContent = '복사' }, 1500)
  })
  return button
}

const styled = text => element('p', {}, inline(text).map(({ kind, text }) => (kind === 'text' ? text : element(kind === 'bold' ? 'b' : 'code', { text }))))
const code = ({ language, text }) => element('div', { class: 'code' }, element('div', {}, element('span', { text: language || '코드' }), copyButton(text)), element('pre', {}, element('code', { text })))

function sourceList(sources) {
  const limit = 5, name = path => path.split(/[\\/]/).pop()
  return element('div', { class: 'sources' }, element('span', { text: '읽은 자료' }),
    sources.slice(0, limit).map(path => element('button', { class: 'link', title: path, on: { click: () => crew.openSource(path) } }, icon('document'), name(path))),
    sources.length > limit && element('span', { title: sources.slice(limit).join('\n'), text: `외 ${sources.length - limit}개` }))
}

function bubble({ author, text, isPartial, sources }, isLive = false) {
  if (author === 'user') return element('article', { class: 'message mine' }, element('div', { class: 'bubble' }, element('p', { text })))
  return element('article', { class: 'message' },
    element('div', { class: 'bubble' }, split(text).map(part => (part.kind === 'code' ? code(part) : styled(part.text)))),
    sources?.length > 0 && sourceList(sources),
    !isLive && element('div', { class: 'under' }, isPartial && element('span', { text: '끝까지 받지 못한 답이에요' }), copyButton(text)))
}

function welcome({ id, employee, folders }) {
  return element('div', { class: 'welcome' }, portrait(id),
    element('p', { text: `안녕하세요, ${employee.role} ${employee.name}입니다. ${employee.opening}` }),
    employee.suggestions.map(text => element('button', { class: 'button', text, on: { click: () => { setDraft(`${text}\n`); $('draft').focus() } } })),
    folders.length
      ? element('span', { class: 'under' }, icon('folder'), `연결한 자료: ${folders.join(', ')}`)
      : element('button', { class: 'link', on: { click: () => crew.openSettings(id) } }, icon('folder'), '내 자료 폴더를 연결하면 그 자료로 답해요'))
}

function setDraft(text) {
  $('draft').value = text
  drafts[state.selected] = text
  measure()
}

function measure() {
  const box = $('draft')
  box.style.height = 'auto'
  box.style.height = `${Math.min(142, box.scrollHeight)}px`
  $('send').disabled = !box.value.trim()
}

function drawStaff() {
  const next = JSON.stringify([state.selected, state.staff.map(({ employee, status }) => [employee.name, employee.role, status])])
  if (next === shownStaff) return
  shownStaff = next
  const focused = document.activeElement?.dataset?.id
  $('staff').replaceChildren(...state.staff.map(({ id, employee, status }) => {
    const card = element('button', { class: 'card', 'aria-current': id === state.selected, 'aria-label': `${employee.name}, ${employee.role}, ${statusNames[status]}`, on: { click: () => crew.select(id) } },
      portrait(id, status), element('span', { class: 'text' }, element('b', { text: employee.name }), element('span', { class: 'small quiet', text: employee.role }), pill(status)))
    card.dataset.id = id
    return card
  }))
  if (focused) $('staff').querySelector(`[data-id="${focused}"]`)?.focus()
}

function drawMessages(one, isSwitched) {
  const list = $('messages')
  const isAtEnd = list.scrollHeight - list.scrollTop - list.clientHeight < 40
  const next = JSON.stringify([one.id, one.messages.length, one.messages.at(-1)?.id, one.messages.length ? null : [one.employee, one.folders]])
  // 끝난 답은 다시 그리지 않아 글자를 고르던 것이 풀리지 않습니다
  const isChanged = next !== shownMessages
  if (isChanged) {
    shownMessages = next
    list.replaceChildren(...(one.messages.length ? one.messages.map(message => bubble(message)) : [welcome(one)]))
  }
  list.querySelectorAll(':scope > .live').forEach(node => node.remove())
  const live = []
  if (one.isWorking) live.push(one.reply ? bubble({ author: 'employee', text: one.reply }, true) : element('div', { class: 'working', role: 'status' }, icon(one.activity ? 'search' : 'bubble'), one.activity ?? '생각하고 있어요'))
  if (one.notice) live.push(element('div', { class: 'notice', role: 'alert' }, icon('warning'), one.notice))
  live.forEach(node => node.classList.add('live'))
  list.append(...live)
  if (!one.messages.length) list.scrollTop = 0
  else if (isSwitched || isAtEnd || (isChanged && one.messages.at(-1).author === 'user')) list.scrollTop = list.scrollHeight
}

function draw(next) {
  state = next
  const one = current(), isSwitched = shownID !== one.id
  shownID = one.id
  $('name').textContent = one.employee.name
  $('role').textContent = one.employee.role
  $('reset').disabled = !one.messages.length
  $('send').hidden = one.isWorking
  $('stop').hidden = !one.isWorking
  $('draft').setAttribute('aria-label', `${one.employee.name}에게 보낼 메시지`)
  drawStaff()
  drawMessages(one, isSwitched)
  if (isSwitched) {
    $('draft').value = drafts[one.id] ?? ''
    measure()
    $('draft').focus()
  }
  setPack(state.pack)
}

function send() {
  const text = $('draft').value
  if (!text.trim() || current().isWorking) return
  crew.send(state.selected, text)
  setDraft('')
}

$('draft').addEventListener('input', () => setDraft($('draft').value))
$('draft').addEventListener('keydown', event => {
  if (event.key !== 'Enter' || event.shiftKey || event.isComposing || event.keyCode === 229) return // 한글 조합 중에는 보내지 않음
  event.preventDefault()
  send()
})
$('composer').addEventListener('submit', event => {
  event.preventDefault()
  send()
})
$('stop').addEventListener('click', () => crew.stop(state.selected))
$('reset').addEventListener('click', () => crew.reset(state.selected))
$('settings').addEventListener('click', () => crew.openSettings(state.selected))
crew.onState(draw)
draw(await crew.state())
