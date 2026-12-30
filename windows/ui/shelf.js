import { crew, element, icon, pill, portrait, setPack, statusNames } from './common.js'

const root = document.getElementById('shelf')
const signs = { working: '…', arrived: '✓', failed: '!' }
let shown = ''

/** 누른 채 움직이면 창을 옮기고, 제자리에서 떼면 onDrop이 정합니다 */
function draggable(node, isFace) {
  node.addEventListener('pointerdown', event => {
    if (event.button !== 0 || event.target.closest('button')) return
    node.setPointerCapture(event.pointerId)
    crew.startDrag({ x: event.clientX, y: event.clientY })
    const end = () => {
      node.removeEventListener('pointerup', end)
      node.removeEventListener('pointercancel', end)
      crew.drop(isFace)
    }
    node.addEventListener('pointerup', end)
    node.addEventListener('pointercancel', end)
  })
  return node
}

function person({ id, employee, status }, index, isHovered) {
  const top = isHovered
    ? element('span', { class: 'name' }, element('b', { text: employee.name }), element('span', { class: 'small', text: employee.role }), pill(status))
    : status !== 'ready' && element('span', { class: `badge ${status}`, text: signs[status] })
  const button = element('button', { class: `person${isHovered ? ' hovered' : ''}`, 'aria-label': `${employee.name}, ${employee.role}, ${statusNames[status]}`, on: { click: () => crew.openChat(id) } }, top, portrait(id, status))
  button.style.left = `${24 + 18 + 122 * (index + 0.5)}px`
  return button
}

function draw({ staff, pack, shelf: { isFolded, hovered } }) {
  const next = JSON.stringify([staff.map(({ employee, status }) => [employee.name, employee.role, status]), isFolded, hovered])
  setPack(pack)
  if (next === shown) return
  shown = next
  root.className = isFolded ? 'folded' : 'open'
  if (isFolded) {
    root.replaceChildren(draggable(element('div', { class: 'board', title: '누르면 펼치고, 끌면 옮겨요', 'aria-label': `선반 펼치기, ${staff.map(({ employee, status }) => `${employee.name} ${statusNames[status]}`).join(', ')}` },
      staff.map(({ id, status }) => element('span', { class: 'face' }, portrait(id, status), status !== 'ready' && element('i', { class: `dot ${status}` })))), true))
    return
  }
  root.replaceChildren(
    draggable(element('div', { class: 'board' }), false),
    ...staff.map((one, index) => person(one, index, hovered === index)),
    element('button', { class: 'menu', 'aria-label': '선반 메뉴', on: { click: () => crew.openMenu() } }, icon('gear')))
  setPack(pack)
}

crew.onState(draw)
draw(await crew.state())
