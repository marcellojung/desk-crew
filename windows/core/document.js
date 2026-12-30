'use strict'
// 자료 파일에서 글자만 꺼냅니다. 맥 앱의 DocumentText.swift와 같은 결과를 내야 합니다.
const fs = require('node:fs')
const path = require('node:path')
const { unzip } = require('./zip')
const { parseXML } = require('./xml')

const sizeLimit = 100_000_000, textLimit = 20_000_000

/** 읽을 수 없는 까닭. 직원이 사용자에게 그대로 알려 줄 수 있는 말로 씁니다. */
class Unreadable extends Error {}

const documents = { '.pdf': 'pdf', '.docx': 'word', '.pptx': 'slides', '.xlsx': 'sheets', '.xlsm': 'sheets', '.hwpx': 'hangul', '.odt': 'open' }
/** 비밀 열쇠로 보이는 파일은 자료로 쓰지 않습니다 */
const secrets = new Set(['.pem', '.key', '.p12', '.pfx', '.jks', '.keystore', '.ppk', '.kdbx'])
/** 글자처럼 보이지만 서식 기호뿐이라 그대로 읽을 수 없는 문서 */
const unsupported = new Set(['.rtf', '.doc'])

/** 읽을 수 있는 종류 (null이면 읽지 못함). 모르는 확장자는 앞부분에 글자만 있는지 봅니다. */
function kindOf(file) {
  const type = path.extname(file).toLowerCase(), name = path.basename(file)
  if (secrets.has(type) || unsupported.has(type) || (name.startsWith('id_') && !type)) return null
  if (documents[type]) return documents[type]
  let handle
  try {
    handle = fs.openSync(file, 'r')
    const head = Buffer.alloc(4096), size = fs.readSync(handle, head, 0, 4096, 0), start = head.subarray(0, size)
    if (!size) return null
    if (isWide(start)) return 'plain'
    return start.includes(0) || start.toString('latin1', 0, 4) === '%PDF' ? null : 'plain'
  } catch { return null } finally { if (handle !== undefined) fs.closeSync(handle) }
}

const isWide = data => (data[0] === 0xff && data[1] === 0xfe) || (data[0] === 0xfe && data[1] === 0xff)

async function readDocument(file, kind) {
  const { size } = fs.statSync(file)
  if (size > (kind === 'plain' ? textLimit : sizeLimit)) throw new Unreadable('파일이 너무 큽니다.')
  const data = fs.readFileSync(file)
  if (kind === 'plain') return check(decode(data))
  if (kind === 'pdf') return wrap(check(await pdf(data)))
  const zip = open(data)
  const read = { word: () => paragraphs(zip, ['word/document.xml', 'word/footnotes.xml']), hangul: () => paragraphs(zip, numbered(zip, 'Contents/section')), open: () => paragraphs(zip, ['content.xml'], true), slides: () => slides(zip), sheets: () => sheets(zip) }
  return wrap(check(read[kind]()))
}

function check(text) {
  if (!text.trim()) throw new Unreadable('글자가 없는 문서입니다.')
  return text
}

/** UTF-8이 아니면 윈도우에서 만든 한글 파일(CP949)로 읽습니다 */
function decode(data) {
  const encodings = isWide(data) ? [data[0] === 0xff ? 'utf-16le' : 'utf-16be'] : ['utf-8', 'euc-kr']
  for (const encoding of encodings) {
    try { return new TextDecoder(encoding, { fatal: true }).decode(data) } catch {}
  }
  throw new Unreadable('글자 인코딩을 알 수 없습니다.')
}

/** 한 줄이 너무 길면 찾은 줄이 생략되므로 낱말 사이에서 나눕니다 */
function wrap(text, width = 300) {
  return text.split(/\r\n|\r|\n/).flatMap(line => {
    const lines = []
    while (line.length > width) {
      const space = line.lastIndexOf(' ', width - 1), cut = space > 0 ? space : width
      lines.push(line.slice(0, cut))
      line = line.slice(cut).replace(/^ +/, '')
    }
    return [...lines, line]
  }).join('\n')
}

async function pdf(data) {
  // 그림을 그릴 때만 쓰는 것이라 빈 껍데기면 됩니다. 없으면 큰 그림 라이브러리(@napi-rs/canvas)를 찾습니다.
  globalThis.DOMMatrix ??= class {}
  globalThis.Path2D ??= class {}
  const { getDocument, VerbosityLevel } = await import('pdfjs-dist/legacy/build/pdf.mjs')
  const root = path.dirname(require.resolve('pdfjs-dist/package.json'))
  const folder = name => path.join(root, name).replaceAll('\\', '/') + '/'
  let document, task
  try {
    // 글꼴이 들어 있지 않은 한글 PDF는 cmaps가 있어야 글자를 압니다
    task = getDocument({
      data: new Uint8Array(data), cMapUrl: folder('cmaps'), cMapPacked: true, standardFontDataUrl: folder('standard_fonts'),
      verbosity: VerbosityLevel.ERRORS, isEvalSupported: false, useSystemFonts: false,
    })
    document = await task.promise
  } catch (error) {
    throw new Unreadable(error?.name === 'PasswordException' ? '암호가 걸린 PDF입니다.' : 'PDF를 열지 못했습니다.')
  }
  try {
    const pages = []
    let hasText = false
    for (let number = 1; number <= document.numPages; number++) {
      const page = await document.getPage(number)
      const { items } = await page.getTextContent()
      const text = items.map(item => (item.str ?? '') + (item.hasEOL ? '\n' : '')).join('')
      hasText ||= text.trim() !== ''
      pages.push(`[${number}쪽]\n${text}`)
      page.cleanup()
    }
    if (!hasText) throw new Unreadable('글자가 없는 PDF입니다. 스캔한 문서로 보입니다.')
    return pages.join('\n\n')
  } finally { await task.destroy() }
}

// 압축된 XML 문서 (docx, pptx, xlsx, hwpx, odt)

/** 필요한 XML만 풉니다. 풀면 너무 커지는 문서는 열지 않습니다. */
function open(data) {
  try { return unzip(data, name => /\.(xml|rels)$/.test(name), sizeLimit) } catch (error) {
    throw new Unreadable(error instanceof RangeError ? '문서 안의 내용이 너무 큽니다.' : '문서를 열지 못했습니다. 깨졌거나 암호가 걸려 있을 수 있습니다.')
  }
}

/** `<앞부분><번호>.xml`을 번호 순서로 */
function numbered(zip, prefix) {
  const number = name => Number(name.slice(prefix.length, -4))
  return Object.keys(zip).filter(name => name.startsWith(prefix) && /^\d+\.xml$/.test(name.slice(prefix.length))).sort((a, b) => number(a) - number(b))
}

/** 문단과 표가 있는 문서의 글자. 표는 한 행을 한 줄로 씁니다. */
function paragraphText(data, isOpenDocument = false) {
  let result = '', isText = false, cells = 0, depth = 0
  const cell = isOpenDocument ? 'table-cell' : 'tc', row = isOpenDocument ? 'table-row' : 'tr'
  const isParagraph = name => name === 'p' || (isOpenDocument && name === 'h')
  parseXML(data, {
    start(name) {
      if (isOpenDocument && isParagraph(name)) depth++
      if (name === 't') isText = true
      else if (name === 'tab') { if (!isText || isOpenDocument) result += '\t' }
      else if (name === 'br' || name === 'lineBreak' || name === 'line-break') result += cells > 0 ? ' ' : '\n'
      else if (isOpenDocument && name === 's') result += ' '
      else if (name === cell) cells++
    },
    text(text) { if (isOpenDocument ? depth > 0 : isText) result += text },
    end(name) {
      if (name === 't') isText = false
      else if (isParagraph(name)) {
        if (isOpenDocument) depth--
        result += cells > 0 ? ' ' : '\n'
      } else if (name === cell) {
        cells--
        result += '| '
      } else if (name === row) result += '\n'
    },
  })
  return result
}

const paragraphs = (zip, entries, isOpenDocument) => entries.filter(name => zip[name]).map(name => paragraphText(zip[name], isOpenDocument)).join('\n')
const slides = zip => numbered(zip, 'ppt/slides/slide').map((name, index) => `[슬라이드 ${index + 1}]\n${paragraphText(zip[name])}`).join('\n\n')

/** 엑셀처럼 자리와 속성이 필요한 XML */
function tree(data) {
  const root = { name: '', attributes: {}, children: [], text: '' }, stack = [root]
  parseXML(data, {
    start(name, attributes) {
      const node = { name, attributes, children: [], text: '' }
      stack.at(-1).children.push(node)
      stack.push(node)
    },
    text(text) { stack.at(-1).text += text },
    end() { stack.pop() },
  })
  return root
}
const all = (node, name) => node.children.flatMap(child => [...(child.name === name ? [child] : []), ...all(child, name)])
/** 읽는 법(rPh)을 뺀 글자 */
const visibleText = node => (node.name === 't' ? node.text : node.children.filter(child => child.name !== 'rPh').map(visibleText).join(''))

/** 엑셀 한 행을 `값 | 값` 한 줄로 바꿉니다. 날짜는 일련번호로 저장되므로 날짜로 되돌립니다. */
function sheets(zip) {
  const nodes = name => (zip[name] ? tree(zip[name]) : null)
  const list = (name, tag) => { const node = nodes(name); return node ? all(node, tag) : [] }
  const workbook = nodes('xl/workbook.xml')
  if (!workbook) throw new Unreadable('엑셀 문서를 열지 못했습니다.')
  const targets = new Map(list('xl/_rels/workbook.xml.rels', 'Relationship').map(({ attributes }) => [attributes.Id, attributes.Target]))
  const strings = list('xl/sharedStrings.xml', 'si').map(visibleText)
  const dates = dateStyles(nodes('xl/styles.xml'))
  const startsIn1904 = ['1', 'true'].includes(all(workbook, 'workbookPr')[0]?.attributes.date1904)

  const value = cell => {
    const raw = cell.children.find(child => child.name === 'v')?.text ?? ''
    switch (cell.attributes.t) {
      case 's': return strings[Number(raw)] ?? ''
      case 'inlineStr': return visibleText(cell)
      case 'b': return raw === '1' ? '참' : '거짓'
      case 'str': case 'e': case 'd': return raw
      default: {
        const serial = Number(raw)
        return raw && dates.has(Number(cell.attributes.s ?? 0)) && serial >= 0 && serial < 2_958_466 ? date(serial, startsIn1904) : raw
      }
    }
  }
  const line = row => {
    const cells = []
    for (const cell of row.children.filter(child => child.name === 'c')) {
      // 빈칸을 건너뛴 자리도 채워야 열이 맞습니다
      const letters = /^[A-Z]*/.exec(cell.attributes.r ?? '')[0]
      const column = [...letters].reduce((sum, letter) => sum * 26 + letter.charCodeAt(0) - 64, 0)
      while (cells.length < Math.min(column - 1, 1000)) cells.push('')
      cells.push(value(cell).replaceAll('\n', ' '))
    }
    while (cells.at(-1) === '') cells.pop()
    return cells.join(' | ')
  }
  return all(workbook, 'sheet').flatMap(({ attributes }) => {
    const target = targets.get(attributes.id)
    const sheet = target && nodes(target.startsWith('/') ? target.slice(1) : `xl/${target}`)
    return sheet ? [`[시트 ${attributes.name ?? ''}]\n${all(sheet, 'row').map(line).filter(Boolean).join('\n')}`] : []
  }).join('\n\n')
}

function dateStyles(styles) {
  if (!styles) return new Set()
  const between = (id, first, last) => id >= first && id <= last
  // 따옴표와 대괄호 안의 글자는 서식이 아님
  const custom = new Set(all(styles, 'numFmt').filter(({ attributes }) => /[ymdh]/i.test((attributes.formatCode ?? '').replace(/"[^"]*"|\[[^\]]*\]/g, ''))).map(({ attributes }) => Number(attributes.numFmtId)))
  const isDate = id => custom.has(id) || between(id, 14, 22) || between(id, 27, 36) || between(id, 45, 47) || between(id, 50, 58)
  return new Set((all(styles, 'cellXfs')[0]?.children ?? []).flatMap(({ attributes }, index) => (isDate(Number(attributes.numFmtId)) ? [index] : [])))
}

function date(serial, startsIn1904) {
  // 엑셀의 1일은 1900-01-01이고, 없는 날(1900-02-29)이 끼어 있어 1899-12-30부터 셉니다
  const seconds = Math.round(serial * 86400)
  const text = new Date((seconds + (startsIn1904 ? -2_082_844_800 : -2_209_161_600)) * 1000).toISOString()
  if (serial < 1) return text.slice(11, 16)
  return seconds % 86400 === 0 ? text.slice(0, 10) : `${text.slice(0, 10)} ${text.slice(11, 16)}`
}

module.exports = { kindOf, readDocument, wrap, Unreadable }
