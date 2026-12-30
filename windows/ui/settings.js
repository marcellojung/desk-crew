import { crew, element, icon, portrait, setPack } from './common.js'

const $ = id => document.getElementById(id)
let state = await crew.state(), saved = await crew.loadSettings()
let draft = structuredClone(saved), selected = saved.selected ?? saved.ids[0], problem = null
const scans = new Map()

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)
const isEdited = id => (id === 'common' ? draft.common !== saved.common || !same(draft.sharedReferences, saved.sharedReferences) : !same(draft.profiles[id], saved.profiles[id]))
const isDirty = () => [...saved.ids, 'common'].some(isEdited)
const isDefault = id => (id === 'common' ? draft.common === saved.defaultCommon && !draft.sharedReferences.length : same(draft.profiles[id], saved.defaults[id]))

/** 고칠 때마다: 표시와 단추만 바꾸고 입력칸은 다시 그리지 않습니다 */
function touch() {
  problem = null
  refresh()
}
function refresh() {
  const dirty = isDirty()
  crew.setDirty(dirty)
  drawSide()
  $('default').disabled = isDefault(selected)
  $('cancel').disabled = $('save').disabled = !dirty
  $('status').className = problem ? 'bad' : ''
  $('status').textContent = problem ?? (dirty ? '저장하면 다음 메시지부터 적용돼요' : '저장됨')
}

function drawSide() {
  const focused = document.activeElement?.dataset?.id
  const row = (id, title, detail, image) => {
    const button = element('button', { class: `row${isEdited(id) ? ' edited' : ''}`, 'aria-current': id === selected, 'aria-label': `${title}, ${detail}${isEdited(id) ? ', 저장하지 않음' : ''}`, on: { click: () => show(id) } },
      image, element('span', { class: 'text' }, element('b', { text: title }), element('span', { class: 'small quiet', text: detail })))
    button.dataset.id = id
    return button
  }
  const picker = element('select', { 'aria-label': '캐릭터 세트', on: { change: event => crew.choosePack(event.target.value || null) } },
    element('option', { value: '', text: '기본 캐릭터' }), state.packs.map(name => element('option', { value: name, text: name })))
  picker.value = state.pack ?? ''
  $('side').replaceChildren(
    ...state.staff.map(({ id, employee }) => row(id, employee.name, employee.role, portrait(id))),
    row('common', '모든 직원', '공통 지침과 자료', icon('people')),
    element('div', { class: 'packs' }, element('span', { class: 'small quiet', text: '캐릭터 세트' }), picker,
      element('button', { class: 'link small', title: '이 폴더에 세트 폴더를 넣고 앱을 다시 켜면 목록에 나와요.', text: '그림 폴더 열기…', on: { click: () => crew.openCharacters() } })))
  setPack(state.pack)
  if (focused) $('side').querySelector(`[data-id="${focused}"]`)?.focus()
}

const title = (text, ...rest) => element('span', { class: 'title' }, element('span', { text }), ...rest)
const hint = text => element('span', { class: 'small quiet', text })

function input(name, target, key) {
  const box = element('input', { on: { input: () => { target[key] = box.value; touch() } } })
  box.value = target[key]
  return element('label', {}, title(name), box)
}

function editor(name, detail, target, key) {
  const limit = saved.limits.instructions.toLocaleString(), size = element('span', { class: 'small quiet' })
  const measure = () => { size.textContent = `${[...target[key]].length.toLocaleString()} / ${limit}` }
  const box = element('textarea', { class: 'long', 'aria-label': name, on: { input: () => { target[key] = box.value; measure(); touch() } } })
  box.value = target[key]
  measure()
  return element('div', { class: 'group grow' }, title(name, size), hint(detail), box, hint('지침과 직원이 읽은 자료는 Claude로 전송돼요. 비밀번호나 고객 정보는 넣지 마세요.'))
}

function folderSection(detail, target, key) {
  const box = element('div', { class: 'folders' }), warning = element('span', { class: 'small bad' })
  const add = element('button', { class: 'button', text: '폴더 추가…', title: `자료 폴더는 ${saved.limits.folders}개까지 연결할 수 있어요.`, on: {
    click: async () => {
      const result = await crew.addFolders(target[key])
      target[key] = result.folders
      warning.textContent = result.problem ?? ''
      draw()
      touch()
    },
  } })
  const draw = async () => {
    add.disabled = target[key].length >= saved.limits.folders
    const names = await crew.folderNames(target[key])
    box.replaceChildren(...target[key].map((path, index) => {
      const summary = element('span', { class: 'small quiet', text: '확인하고 있어요' })
      describe(path, summary)
      return element('div', { class: 'folder', title: path }, icon('folder'), element('span', { class: 'text' }, element('span', { text: names[index] }), summary),
        element('button', { class: 'plain', 'aria-label': `${names[index]} 탐색기에서 보기`, title: '탐색기에서 보기', on: { click: () => crew.showFolder(path) } }, icon('external')),
        element('button', { class: 'plain', 'aria-label': `${names[index]} 연결 끊기`, title: '연결만 끊어요. 원본 폴더는 그대로 있어요.', on: { click: () => { target[key] = target[key].filter(one => one !== path); draw(); touch() } } }, icon('close')))
    }))
  }
  draw()
  return element('div', { class: 'group' }, title('참고 자료', add), hint(detail), box, warning)
}

async function describe(path, node) {
  if (!scans.has(path)) scans.set(path, crew.scanFolder(path).catch(() => null))
  const contents = await scans.get(path)
  if (!contents) {
    node.className = 'small bad'
    node.textContent = '폴더를 열 수 없어요. 옮겼거나 권한이 없을 수 있어요.'
    return
  }
  node.className = `small ${contents.readable ? 'quiet' : 'warn'}`
  node.textContent = `읽을 수 있는 파일 ${contents.readable.toLocaleString()}개`
    + (contents.unreadable ? ` · 읽을 수 없는 파일 ${contents.unreadable.toLocaleString()}개` : '')
    + (contents.isCut ? ` · 파일이 많아 ${saved.limits.files.toLocaleString()}개까지만 읽어요` : '')
  node.title = contents.examples.join('\n')
}

function show(id) {
  selected = id
  const form = $('form')
  if (id === 'common') {
    form.replaceChildren(
      editor('모든 직원 공통 지침', '세 직원 모두에게 직원별 지침과 함께 적용돼요. 말투나 답의 길이처럼 공통으로 원하는 것을 적어 주세요.', draft, 'common'),
      folderSection('세 직원이 모두 읽는 자료예요. 회사 소개나 용어집처럼 함께 쓰는 것을 연결하세요.', draft, 'sharedReferences'))
  } else {
    const profile = draft.profiles[id], suggested = draft.fields.find(field => field.role === profile.role)?.references ?? '늘 찾아보는 규정, 양식, 잘 쓴 결과물'
    const field = element('select', { on: {
      change: () => {
        const chosen = draft.fields.find(({ name }) => name === field.value)
        if (!chosen) return
        // 이름과 자료 폴더는 그대로 둡니다
        Object.assign(profile, { role: chosen.role, instructions: chosen.instructions, examples: chosen.examples.join('\n') })
        show(id)
        touch()
      },
    } }, element('option', { value: '', text: '고르기' }), draft.fields.map(({ name }) => element('option', { value: name, text: name })))
    field.value = draft.fields.find(one => one.role === profile.role && one.instructions === profile.instructions)?.name ?? ''
    const examples = element('textarea', { rows: '3', 'aria-label': '예시 질문', on: { input: () => { profile.examples = examples.value; touch() } } })
    examples.value = profile.examples
    crew.examples(id, profile).then(lines => { examples.placeholder = lines.join('\n') })
    form.replaceChildren(
      element('div', { class: 'names' }, input('이름', profile, 'name'), input('역할', profile, 'role'), element('label', { title: '분야에 맞는 역할, 지침, 예시 질문으로 채워요. 저장해야 적용돼요.' }, title('분야'), field)),
      editor('지침', '내 상황, 원하는 답의 형식, 하지 말아야 할 것을 적어 주세요. 한 줄에 하나씩 적으면 잘 지켜요.', profile, 'instructions'),
      folderSection(`연결한 폴더의 글을 찾아 읽고 답해요. 원본은 고치지 않아요. 넣으면 좋은 것: ${suggested}.`, profile, 'references'),
      element('div', { class: 'group' }, title('예시 질문'), hint(`빈 대화창에 보여요. 한 줄에 하나씩 ${saved.limits.examples}개까지 적고, 비워 두면 아래 흐린 글처럼 알아서 보여 줘요.`), examples))
  }
  form.scrollTop = 0
  refresh()
}

async function reload() {
  saved = await crew.loadSettings()
  draft = structuredClone(saved)
  problem = null
  scans.clear()
  show(selected)
}

async function save() {
  const result = await crew.saveSettings({ profiles: draft.profiles, common: draft.common, sharedReferences: draft.sharedReferences })
  if (result.ok) {
    await reload()
    return true
  }
  if (result.id && result.id !== selected) show(result.id)
  problem = result.problem
  refresh()
  return false
}

$('default').addEventListener('click', () => {
  if (selected === 'common') Object.assign(draft, { common: saved.defaultCommon, sharedReferences: [] })
  else draft.profiles[selected] = structuredClone(saved.defaults[selected])
  problem = null
  show(selected)
})
$('cancel').addEventListener('click', reload)
$('save').addEventListener('click', save)
addEventListener('keydown', event => {
  if (!(event.ctrlKey || event.metaKey) || event.key.toLowerCase() !== 's') return
  event.preventDefault()
  if (isDirty()) save()
})
crew.onState(next => {
  state = next
  drawSide()
})
crew.onSelectSettings(id => { if (id !== selected) show(id) })
crew.onReloadSettings(reload)
crew.onSaveSettings(async () => crew.reportSaved(await save()))
show(selected)
