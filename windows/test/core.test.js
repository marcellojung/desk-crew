'use strict'
const { test, describe, before, after } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const zlib = require('node:zlib')

// DESKCREW_APP을 정하면 설치된 앱의 파일을 시험합니다
const app = process.env.DESKCREW_APP ?? path.join(__dirname, '..')
const core = name => require(path.join(app, 'core', name))
const { founders, defaultCommon, limits, systemPrompt } = core('employee')
const { Settings, firstProfile, profileProblem } = core('settings')
const { listPacks, portrait } = core('packs')
const { loadJSON, saveJSON } = core('files')
const { promptWithHistory } = core('conversation')
const references = core('references')
const { kindOf, readDocument, wrap, Unreadable } = core('document')
const claude = core('claude')
const shelf = core('shelf')
const { work } = core('work')

const root = path.join(__dirname, '..', '..')
let box
before(() => { box = fs.mkdtempSync(path.join(os.tmpdir(), 'deskcrew-')) })
after(() => fs.rmSync(box, { recursive: true, force: true }))
const put = (name, data) => {
  const file = path.join(box, name)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, data)
  return file
}
/** 시험용 압축 파일 */
const zip = entries => {
  const bodies = [], index = []
  let offset = 0
  for (const [name, text] of Object.entries(entries)) {
    const title = Buffer.from(name), raw = Buffer.from(text), packed = zlib.deflateRawSync(raw)
    const head = Buffer.alloc(30), item = Buffer.alloc(46)
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(8, 8); head.writeUInt32LE(packed.length, 18); head.writeUInt32LE(raw.length, 22); head.writeUInt16LE(title.length, 26)
    item.writeUInt32LE(0x02014b50, 0); item.writeUInt16LE(8, 10); item.writeUInt32LE(packed.length, 20); item.writeUInt32LE(raw.length, 24); item.writeUInt16LE(title.length, 28); item.writeUInt32LE(offset, 42)
    bodies.push(head, title, packed); index.push(item, title)
    offset += 30 + title.length + packed.length
  }
  const list = Buffer.concat(index), end = Buffer.alloc(22), count = Object.keys(entries).length
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(count, 8); end.writeUInt16LE(count, 10); end.writeUInt32LE(list.length, 12); end.writeUInt32LE(offset, 16)
  return Buffer.concat([...bodies, list, end])
}
const read = file => readDocument(file, kindOf(file))

describe('맥 앱과 같은 내용', () => {
  const swift = name => fs.readFileSync(path.join(root, 'Sources', 'CrewCore', `${name}.swift`), 'utf8')
  const lines = text => text.split('\n').map(line => line.trim()).filter(Boolean)

  test('직원의 이름·역할·지침·예시 질문과 고정 지침이 같다', () => {
    const source = swift('Employee')
    for (const founder of founders) {
      for (const text of [`id: "${founder.id}", name: "${founder.name}", role: "${founder.role}", character: "${founder.character}"`, founder.opening, ...founder.suggestions, ...lines(founder.instructions)]) assert.ok(source.includes(text), text)
    }
    for (const line of [...lines(defaultCommon), ...lines(limits)]) assert.ok(source.includes(line), line)
    const rules = systemPrompt({ ...founders[0], references: ['/자료'] }, '')
    for (const line of lines(rules.slice(rules.indexOf('자료를 쓰는 방법:')))) assert.ok(source.includes(line), line)
  })

  test('Claude를 실행하는 옵션이 같다', () => {
    const source = swift('ClaudeCommand')
    for (const readsReferences of [false, true]) {
      for (const option of claude.claudeArguments({ systemPrompt: 'P', session: 'S', isNew: true, readsReferences }).filter(option => option && !['P', 'S'].includes(option))) assert.ok(source.includes(option), option)
    }
  })

  test('분야 목록을 함께 쓴다', () => {
    const fields = JSON.parse(fs.readFileSync(path.join(root, 'Resources', 'fields.json'), 'utf8'))
    for (const field of fields) assert.equal(profileProblem({ name: '코코', role: field.role, instructions: field.instructions, examples: field.examples.join('\n'), references: [] }), null, field.name)
  })
})

describe('직원 설정', () => {
  const [coder, planner] = founders
  test('고친 내용만 저장하고, 처음으로 되돌리면 남지 않는다', () => {
    const settings = new Settings()
    assert.deepEqual(settings.employee(coder), { ...coder, references: [] })
    settings.setProfile({ ...firstProfile(coder), name: ' 준 ', role: '영어 선생님' }, coder)
    settings.common = '- 영어로'
    const edited = settings.employee(coder)
    assert.equal(edited.name, '준')
    assert.ok(!edited.suggestions.some(text => coder.suggestions.includes(text)))
    assert.match(systemPrompt(edited, settings.common), /'영어 선생님'[\s\S]*- 영어로[\s\S]*대화만/)
    settings.setProfile(firstProfile(coder), coder)
    settings.common = defaultCommon
    assert.deepEqual(JSON.parse(JSON.stringify(settings)), { profiles: {} })
  })

  test('맥 앱의 staff.json을 읽고, 모르는 모양은 버린다', () => {
    const settings = new Settings({ profiles: { coder: { name: '준', role: '백엔드', instructions: 'x' } }, commonReferences: ['/공통'], characterSet: '로봇', setNames: { 로봇: { coder: '삐삐' } } })
    assert.equal(settings.employee(coder).name, '준')
    assert.equal(settings.employee(coder, { name: '로봇', names: {} }).name, '삐삐')
    assert.deepEqual(settings.employee(planner).references, ['/공통'])
    assert.equal(new Settings([1]).employee(coder).name, '코코')
    assert.equal(new Settings({ profiles: { coder: 3 } }).employee(coder).name, '코코')
  })

  test('세트를 쓰는 동안 고친 이름은 그 세트에만 남는다', () => {
    const settings = new Settings(), pack = { name: '로봇', names: { coder: '삐삐' } }
    settings.setProfile({ ...firstProfile(coder, pack), name: '뽀뽀', role: '프론트' }, coder, pack)
    assert.equal(settings.employee(coder, pack).name, '뽀뽀')
    assert.equal(settings.employee(coder).name, '코코')
    assert.equal(settings.employee(coder).role, '프론트')
  })

  test('자료를 연결한 직원만 읽을 수 있다고 알린다', () => {
    const settings = new Settings()
    settings.setProfile({ ...firstProfile(coder), references: ['C:\\자료\\규정', 'D:\\공통'] }, coder)
    settings.sharedReferences = ['D:\\공통']
    assert.deepEqual(settings.employee(coder).references, ['C:\\자료\\규정', 'D:\\공통'])
    const prompt = systemPrompt(settings.employee(coder), '', ['공통'])
    assert.match(prompt, /안에 있습니다: '규정'\n/)
    assert.match(prompt, /열 수 없습니다.*'공통'/)
    assert.deepEqual(settings.employee(coder).suggestions, coder.suggestions)
  })

  test('저장할 수 없는 까닭을 알린다', () => {
    const base = firstProfile(coder)
    assert.equal(profileProblem(base), null)
    assert.match(profileProblem({ ...base, name: ' ' }), /이름/)
    assert.match(profileProblem({ ...base, role: '가'.repeat(13) }), /12자/)
    assert.match(profileProblem({ ...base, instructions: '가'.repeat(8001) }), /8000자/)
    assert.match(profileProblem({ ...base, examples: '1\n2\n3\n4' }), /3개/)
  })
})

describe('파일', () => {
  test('저장하고 다시 읽으며, 깨진 파일은 덮어쓰지 않는다', () => {
    const file = path.join(box, 'store', 'a.json')
    assert.equal(loadJSON(file), undefined)
    saveJSON(file, { a: '가' })
    assert.deepEqual(loadJSON(file), { a: '가' })
    fs.writeFileSync(file, '깨짐')
    assert.equal(loadJSON(file), undefined)
    assert.ok(fs.readdirSync(path.dirname(file)).some(name => name.startsWith('a-깨짐-')))
  })

  test('직원 그림이 있는 폴더만 세트로 보고, 없는 장면은 가까운 그림으로 대신한다', () => {
    const custom = path.join(box, 'Characters'), builtInFolder = path.join(root, 'Resources', 'Characters')
    put('Characters/로봇/coder.png', ''); put('Characters/로봇/names.json', '{"coder":" 삐삐 ","planner":""}')
    put('Characters/공룡/planner-idle.png', ''); put('Characters/공룡/names.json', '깨짐'); put('Characters/메모/a.txt', '')
    assert.deepEqual(listPacks(custom), [{ name: '공룡', names: {} }, { name: '로봇', names: { coder: '삐삐' } }])
    assert.equal(portrait({ id: 'coder', pose: 'work2', pack: '로봇', customFolder: custom, builtInFolder }), path.join(custom, '로봇', 'coder.png'))
    assert.equal(portrait({ id: 'coder', pose: 'arrived', customFolder: custom, builtInFolder }), path.join(builtInFolder, 'cat-idle.png'))
    assert.equal(portrait({ id: '../x', pose: 'idle', customFolder: custom, builtInFolder }), undefined)
  })
})

describe('Claude 실행', () => {
  test('윈도우의 설치 자리를 차례로 찾고, 셸이 필요한 .cmd는 쓰지 않는다', () => {
    const env = { USERPROFILE: 'C:\\Users\\a', APPDATA: 'C:\\Users\\a\\AppData\\Roaming', LOCALAPPDATA: 'C:\\Users\\a\\AppData\\Local', Path: 'C:\\tools;.;relative' }
    const places = claude.claudeCandidates(env, 'win32')
    assert.equal(places[0], 'C:\\Users\\a\\.local\\bin\\claude.exe')
    assert.ok(places.every(place => place.endsWith('claude.exe')) && places.includes('C:\\tools\\claude.exe') && places.length === 4)
    assert.equal(claude.locateClaude(env, place => place.startsWith('C:\\tools'), 'win32'), 'C:\\tools\\claude.exe')
    assert.equal(claude.locateClaude(env, () => false, 'win32'), undefined)
  })

  test('자료가 없으면 도구를 끄고, 있으면 읽는 도구만 켠다', () => {
    const value = (list, name) => list[list.indexOf(name) + 1]
    const plain = claude.claudeArguments({ systemPrompt: 'P', session: 'S', isNew: true })
    assert.equal(value(plain, '--tools'), '')
    assert.deepEqual(JSON.parse(value(plain, '--settings')).permissions.deny, ['Read'])
    assert.deepEqual(plain.slice(-2), ['--session-id', 'S'])
    const reader = claude.claudeArguments({ systemPrompt: 'P', session: 'S', isNew: false, readsReferences: true })
    assert.equal(value(reader, '--tools'), 'Read,Grep,Glob')
    assert.ok(reader.includes('--restricted') && !reader.includes('--settings'))
    assert.deepEqual(reader.slice(-2), ['--resume', 'S'])
    assert.equal(claude.claudeInput('/help'), '[메시지]\n/help')
    assert.deepEqual(claude.claudeEnvironment({ CLAUDECODE: '1', Path: 'x', ELECTRON_RUN_AS_NODE: '1' }), { Path: 'x' })
  })

  test('답, 자료를 여는 일, 실패를 읽는다', () => {
    const line = object => claude.parseLine(JSON.stringify(object))
    assert.deepEqual(line({ type: 'stream_event', event: { type: 'content_block_delta', delta: { type: 'text_delta', text: '안녕' } } }), { type: 'text', text: '안녕' })
    assert.equal(line({ type: 'stream_event', event: { type: 'content_block_delta', delta: { type: 'thinking_delta', thinking: '음' } } }), null)
    assert.deepEqual(line({ type: 'assistant', message: { content: [{ type: 'tool_use', name: 'Read', input: { file_path: 'C:\\자료\\요금표.pdf.txt' } }] } }), { type: 'looking', text: '‘요금표.pdf’ 읽는 중' })
    assert.deepEqual(line({ type: 'user', tool_use_result: { file: { filePath: 'C:\\a.md' } } }), { type: 'read', path: 'C:\\a.md' })
    assert.equal(line({ type: 'user', tool_use_result: 'Error: outside' }), null)
    assert.deepEqual(line({ type: 'result', subtype: 'success', result: '끝' }), { type: 'finished', text: '끝' })
    assert.deepEqual(line({ type: 'result', subtype: 'error_during_execution', is_error: true, errors: ['No conversation found'] }), { type: 'failed', message: 'No conversation found' })
    assert.equal(claude.parseLine('깨진 줄'), null)
    assert.deepEqual(['No conversation found with session ID', 'Please run /login', 'hit your limit', "error: unknown option '--restricted'", 'x'].map(text => claude.failure(text).kind), ['sessionGone', 'signedOut', 'usageLimit', 'outdated', 'other'])
  })

  test('이어 갈 세션이 없으면 최근 대화부터 한도까지 붙인다', () => {
    const history = [{ author: 'user', text: '오래된 글' }, { author: 'employee', text: '답' }]
    assert.equal(promptWithHistory('새 글', []), '새 글')
    assert.match(promptWithHistory('새 글', history), /사용자: 오래된 글[\s\S]*새 글$/)
    assert.doesNotMatch(promptWithHistory('새 글', history, 10), /오래된 글/)
  })
})

describe('문서 읽기', () => {
  test('워드·파워포인트·한글·오픈 문서의 문단과 표를 읽는다', async () => {
    const word = put('규정.docx', zip({ 'word/document.xml': '<w:document><w:p><w:r><w:t>연차 </w:t></w:r><w:r><w:t>규정 &amp; 안내</w:t></w:r></w:p><w:tbl><w:tr><w:tc><w:p><w:r><w:t>1년차</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t xml:space="preserve">11일</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:document>' }))
    assert.equal(await read(word), '연차 규정 & 안내\n1년차 | 11일 | \n')
    const slide = text => `<p:sld><a:p><a:r><a:t>${text}</a:t></a:r></a:p></p:sld>`
    assert.equal(await read(put('소개.pptx', zip({ 'ppt/slides/slide10.xml': slide('끝'), 'ppt/slides/slide2.xml': slide('처음'), 'ppt/slides/_rels/slide2.xml.rels': '<x/>' }))), '[슬라이드 1]\n처음\n\n\n[슬라이드 2]\n끝\n')
    assert.equal(await read(put('공문.hwpx', zip({ 'Contents/section0.xml': '<hs:sec><hp:p><hp:run><hp:t>시행일</hp:t></hp:run></hp:p></hs:sec>' }))), '시행일\n')
    assert.equal(await read(put('메모.odt', zip({ 'content.xml': '<office:text><text:h>제목</text:h><text:p>본문<text:s/>글</text:p></office:text>' }))), '제목\n본문 글\n')
  })

  test('엑셀은 시트 이름과 열 자리를 지키고, 날짜는 날짜로 읽는다', async () => {
    const book = put('비용.xlsx', zip({
      'xl/workbook.xml': '<workbook><sheets><sheet name="비용" sheetId="1" r:id="rId7"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '<Relationships><Relationship Id="rId7" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/sharedStrings.xml': '<sst><si><t>날짜</t></si><si><r><t>금</t></r><r><t>액</t></r><rPh><t>읽는 법</t></rPh></si></sst>',
      'xl/styles.xml': '<styleSheet><numFmts><numFmt numFmtId="170" formatCode="yyyy&quot;년&quot; m"/><numFmt numFmtId="171" formatCode="[Red]#,##0&quot;day&quot;"/></numFmts><cellXfs><xf numFmtId="0"/><xf numFmtId="14"/><xf numFmtId="170"/><xf numFmtId="171"/></cellXfs></styleSheet>',
      'xl/worksheets/sheet1.xml': '<worksheet><sheetData><row><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row><row><c r="A2" s="1"><v>46000</v></c><c r="B2" s="2"><v>46000.5</v></c><c r="C2" s="3"><v>3700</v></c><c r="D2"/></row><row/></sheetData></worksheet>',
    }))
    assert.equal(await read(book), '[시트 비용]\n날짜 |  | 금액\n2025-12-09 | 2025-12-09 12:00 | 3700')
  })

  const hasPDF = (() => { try { return Boolean(require.resolve('pdfjs-dist/package.json', { paths: [app] })) } catch { return false } })()
  test('글꼴이 들어 있지 않은 한글 PDF도 쪽을 나눠 읽는다', { skip: !hasPDF && 'npm install을 하면 확인함' }, async () => {
    const page = text => {
      const hex = Buffer.from(text, 'utf16le').swap16().toString('hex')
      return `BT /F1 12 Tf 50 700 Td <${hex}> Tj ET`
    }
    const stream = text => `<< /Length ${text.length} >>\nstream\n${text}\nendstream`
    const objects = [
      '<< /Type /Catalog /Pages 2 0 R >>', '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
      ...[7, 8].map(number => `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F1 5 0 R >> >> /Contents ${number} 0 R >>`),
      '<< /Type /Font /Subtype /Type0 /BaseFont /Batang /Encoding /UniKS-UCS2-H /DescendantFonts [6 0 R] >>',
      '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Batang /CIDSystemInfo << /Registry (Adobe) /Ordering (Korea1) /Supplement 1 >> /FontDescriptor 9 0 R >>',
      stream(page('연차 규정')), stream(page('11일')),
      '<< /Type /FontDescriptor /FontName /Batang /Flags 4 /FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 >>',
    ]
    let body = '%PDF-1.4\n'
    const offsets = objects.map((object, index) => {
      const offset = body.length
      body += `${index + 1} 0 obj\n${object}\nendobj\n`
      return offset
    })
    const table = body.length
    body += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${offsets.map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${table}\n%%EOF`
    assert.equal(await read(put('규정.pdf', body)), '[1쪽]\n연차 규정\n\n[2쪽]\n11일')
    await assert.rejects(read(put('깨짐.pdf', '%PDF-1.4 아님')), Unreadable)
  })

  test('윈도우의 한글 글 파일도 읽고, 그림·열쇠·깨진 문서는 읽지 않는다', async () => {
    assert.equal(await read(put('메모.txt', Buffer.from([0xc8, 0xaf, 0xba, 0xd2]))), '환불')
    assert.equal(await read(put('메모2.txt', Buffer.from('\ufeff환불', 'utf16le'))), '환불')
    for (const file of [put('로고.png', Buffer.from([0x89, 0x50, 0, 1])), put('server.pem', 'KEY'), put('id_rsa', 'KEY'), put('옛날.rtf', '{\\rtf1 hi}'), put('빈.txt', '')]) assert.equal(kindOf(file), null, file)
    await assert.rejects(read(put('깨짐.docx', '아님')), Unreadable)
    const lines = wrap('낱말 '.repeat(200) + '\n짧은 줄').split('\n')
    assert.ok(lines.every(line => line.length <= 300) && lines.length === 3 && lines.at(-1) === '짧은 줄')
  })
})

describe('참고 자료', () => {
  test('바뀐 것만 다시 바꾸고, 숨긴 파일은 빼며, 원본은 그대로 둔다', async () => {
    const source = path.join(box, '원본'), library = path.join(box, '자료함'), sources = [source]
    put('원본/요금.txt', '3,700원'); put('원본/하위/공문.hwpx', zip({ 'Contents/section0.xml': '<p><t>시행일</t></p>' }))
    put('원본/.env', 'PASSWORD=1'); put('원본/node_modules/a.js', 'x'); put('원본/로고.png', Buffer.from([0, 1])); put('원본/깨짐.docx', '아님')
    const files = () => fs.readdirSync(library, { recursive: true, withFileTypes: true }).filter(entry => entry.isFile()).map(entry => entry.name).sort()
    let converted = 0
    const run = (list = sources) => references.sync(library, list, (_, total) => { converted = total })
    assert.deepEqual(await run(), [])
    assert.deepEqual(files(), ['_읽지 못한 파일.txt', '공문.hwpx.txt', '깨짐.docx.txt', '요금.txt'])
    assert.match(fs.readFileSync(path.join(library, '원본', '깨짐.docx.txt'), 'utf8'), /읽지 못한 파일/)

    const original = file => references.originalOf(path.join(library, file), library, sources)
    assert.equal(original('원본/요금.txt'), path.join(source, '요금.txt'))
    assert.equal(original('원본/하위/공문.hwpx.txt'), path.join(source, '하위', '공문.hwpx'))
    assert.equal(original('원본/_읽지 못한 파일.txt'), null)
    assert.equal(original('../원본/.env'), null)

    converted = 0
    await run()
    assert.equal(converted, 0)
    put('원본/요금.txt', '4,000원')
    fs.utimesSync(path.join(source, '요금.txt'), new Date(), new Date(Date.now() + 5000))
    fs.rmSync(path.join(source, '하위'), { recursive: true })
    await run()
    assert.equal(converted, 1)
    assert.equal(fs.readFileSync(path.join(library, '원본', '요금.txt'), 'utf8'), '4,000원')
    assert.ok(!files().includes('공문.hwpx.txt'))

    assert.deepEqual(await run([...sources, path.join(box, '없는 폴더')]), ['없는 폴더'])
    await run([])
    assert.deepEqual(files(), [])
    assert.ok(fs.existsSync(path.join(source, '요금.txt')))
  })

  test('다른 프로세스에 맡기고, 그만두면 알린다', async () => {
    const source = path.join(box, '맡김'), library = path.join(box, '맡김-자료함')
    put('맡김/a.txt', '가'); put('맡김/b.png', Buffer.from([0]))
    assert.deepEqual(await work({ job: 'scan', folder: source }).done, { readable: 1, unreadable: 1, examples: ['b.png'], isCut: false })
    assert.equal(await work({ job: 'scan', folder: path.join(box, '없음') }).done, null)
    const progress = []
    assert.deepEqual(await work({ job: 'sync', folder: library, sources: [source] }, (...values) => progress.push(values)).done, [])
    assert.equal(fs.readFileSync(path.join(library, '맡김', 'a.txt'), 'utf8'), '가')
    assert.deepEqual(progress, [[0, 1]])
    const stopped = work({ job: 'sync', folder: library, sources: [source] })
    stopped.cancel()
    await assert.rejects(stopped.done, /멈췄어요/)
  })

  test('바로가기 너머는 읽지 않는다', { skip: process.platform === 'win32' && '윈도우는 권한이 있어야 바로가기를 만듦' }, () => {
    put('밖/비밀.txt', '비밀'); put('안/a.txt', 'a')
    fs.symlinkSync(path.join(box, '밖'), path.join(box, '안', '폴더'))
    fs.symlinkSync(path.join(box, '밖', '비밀.txt'), path.join(box, '안', '파일.txt'))
    assert.deepEqual([...references.scan(path.join(box, '안')).readable.keys()], ['a.txt'])
  })

  test('파일이 너무 많으면 한도까지만 보고 알린다', () => {
    for (let index = 0; index < 5; index++) put(`많음/${index}.txt`, 'x')
    const contents = references.scan(path.join(box, '많음'), 3)
    assert.ok(contents.readable.size === 3 && contents.isCut)
  })

  test('이름이 같은 폴더는 번호로 나누고, 홈 전체나 시스템 폴더는 연결하지 못한다', () => {
    assert.deepEqual(references.folderNames(['C:\\a\\Data', 'D:\\data', 'D:\\']), ['Data', 'data 2', 'D'])
    const places = { home: 'C:\\Users\\a', system: ['C:\\Windows', 'C:\\Users\\a\\AppData'] }
    const problem = folder => references.folderProblem(folder, places, path.win32)
    for (const folder of ['C:\\', 'C:\\Users', 'c:\\users\\A', 'C:\\Windows\\System32', 'C:\\Users\\a\\AppData\\Roaming']) assert.ok(problem(folder), folder)
    for (const folder of ['C:\\Users\\a\\Documents\\자료', 'D:\\', 'D:\\Users', 'C:\\Users\\ab']) assert.equal(problem(folder), null, folder)
  })
})

describe('선반 자리', () => {
  test('캐릭터와 선반 위에서만 마우스를 받는다', () => {
    const hit = (x, y, state) => shelf.hitTest({ x, y }, { count: 3, isFolded: false, hovered: null, ...state })
    assert.deepEqual(hit(103, 200), { isInside: true, hovered: 0 })
    assert.deepEqual(hit(103, 100), { isInside: false, hovered: null })
    assert.deepEqual(hit(103, 100, { hovered: 0 }), { isInside: true, hovered: 0 }) // 커진 캐릭터
    assert.deepEqual(hit(440, 230), { isInside: true, hovered: null })
    assert.equal(hit(30, 230, { isFolded: true }).isInside, false)
  })

  test('화면 밖으로 나간 만큼만 안으로 옮긴다', () => {
    const area = { x: 0, y: 0, width: 1000, height: 700 }, open = { count: 3, isFolded: false }
    assert.deepEqual(shelf.settle({ x: 100, y: 300 }, area, open), { x: 100, y: 300 })
    assert.deepEqual(shelf.settle({ x: 900, y: 900 }, area, open), { x: 1000 - 442 - 24, y: 700 - 74 - 174 })
    assert.equal(shelf.settle({ x: 680, y: 300 }, area, { count: 3, isFolded: true }).x, 680)
  })
})
