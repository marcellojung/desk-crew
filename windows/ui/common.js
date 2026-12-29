// 화면들이 함께 쓰는 것
export const crew = window.crew

/** 요소 만들기. 글은 언제나 글자로만 넣으므로 답에 섞인 HTML이 실행되지 않습니다. */
export function element(tag, { class: name, text, on = {}, ...attributes } = {}, ...children) {
  const node = document.createElement(tag)
  if (name) node.className = name
  if (text !== undefined) node.textContent = text
  for (const [key, value] of Object.entries(attributes)) {
    if (value === true) node.setAttribute(key, '')
    else if (value !== false && value !== undefined && value !== null) node.setAttribute(key, value)
  }
  for (const [event, action] of Object.entries(on)) node.addEventListener(event, action)
  node.append(...children.flat().filter(child => child !== null && child !== undefined && child !== false))
  return node
}

const shapes = {
  gear: 'M8 3.6a4.4 4.4 0 1 0 0 8.8 4.4 4.4 0 0 0 0-8.8ZM8 6.3a1.7 1.7 0 1 0 0 3.4 1.7 1.7 0 0 0 0-3.4ZM12.4 8.0L14.2 8.0M11.1 11.1L12.4 12.4M8.0 12.4L8.0 14.2M4.9 11.1L3.6 12.4M3.6 8.0L1.8 8.0M4.9 4.9L3.6 3.6M8.0 3.6L8.0 1.8M11.1 4.9L12.4 3.6',
  sliders: 'M2 4.5h5M11 4.5h3M2 11.5h2M8 11.5h6M9 2.8v3.4M6 9.8v3.4',
  compose: 'M8 2.5H4A1.5 1.5 0 0 0 2.5 4v8A1.5 1.5 0 0 0 4 13.5h8a1.5 1.5 0 0 0 1.5-1.5V8M13 2l1 1-5.6 5.6-1.8.8.8-1.8L13 2Z',
  copy: 'M5.5 5.5h7v8h-7zM3.5 10.5v-8h7',
  check: 'M3 8.5l3.2 3L13 4.5',
  document: 'M4 1.8h5l3 3v9.4H4zM9 1.8v3h3M6 8h4M6 10.7h4',
  folder: 'M1.8 4.2h4l1.4 1.6h7v7H1.8z',
  external: 'M9.5 2.5h4v4M13.5 2.5 8 8M11.5 9.5v4h-9v-9h4',
  close: 'M4 4l8 8M12 4l-8 8',
  stop: 'M4.5 4.5h7v7h-7z',
  search: 'M7 2.5a4.5 4.5 0 1 0 0 9 4.5 4.5 0 0 0 0-9ZM10.4 10.4l3.4 3.4',
  bubble: 'M2 3h12v8H7l-3 2.6V11H2zM5 7h.01M8 7h.01M11 7h.01',
  warning: 'M8 2 14.5 13.5h-13zM8 6.5v3.2M8 11.6h.01',
  people: 'M8 4a2 2 0 1 0 0 4 2 2 0 0 0 0-4ZM4.5 13c.2-2.4 1.6-3.6 3.5-3.6s3.3 1.2 3.5 3.6M3 5.3a1.4 1.4 0 1 0 0 2.8M1 12c.1-1.6.8-2.5 1.9-2.8M13 5.3a1.4 1.4 0 1 1 0 2.8M15 12c-.1-1.6-.8-2.5-1.9-2.8',
}
export function icon(name) {
  const space = 'http://www.w3.org/2000/svg', svg = document.createElementNS(space, 'svg'), line = document.createElementNS(space, 'path')
  svg.setAttribute('viewBox', '0 0 16 16')
  svg.setAttribute('class', 'icon')
  svg.setAttribute('aria-hidden', 'true')
  line.setAttribute('d', shapes[name])
  svg.append(line)
  return svg
}

export const statusNames = { ready: '대기 중', working: '업무 중', arrived: '답변 도착', failed: '확인 필요' }
export const pill = status => element('span', { class: `pill ${status}`, text: statusNames[status] })

const still = matchMedia('(prefers-reduced-motion: reduce)')
let pack = null, isAlternate = false

/** 상태에 맞는 그림. 쉴 때 눈을 깜빡이고 일할 때 고개를 까딱입니다. */
export function portrait(id, status = 'ready') {
  const image = element('img', { class: 'portrait', alt: '', draggable: 'false' })
  image.dataset.id = id
  image.dataset.status = status
  pose(image)
  return image
}
function pose(image) {
  const { id, status } = image.dataset
  const name = { ready: isAlternate ? 'blink' : 'idle', working: isAlternate ? 'work2' : 'work1', arrived: 'arrived', failed: 'failed' }[status]
  const source = `${crew.imageBase}${id}/${name}${pack ? `?pack=${encodeURIComponent(pack)}` : ''}`
  if (image.getAttribute('src') !== source) image.setAttribute('src', source)
}
const poseAll = () => document.querySelectorAll('.portrait').forEach(pose)
export function setPack(name) {
  pack = name
  poseAll()
}
async function animate() {
  const wait = time => new Promise(resolve => setTimeout(resolve, time))
  for (;;) {
    const isBusy = document.querySelector('.portrait[data-status="working"]') !== null
    await wait(isBusy ? 320 : isAlternate ? 140 : 2500 + Math.random() * 4000)
    isAlternate = !still.matches && !isAlternate
    poseAll()
  }
}
animate()
