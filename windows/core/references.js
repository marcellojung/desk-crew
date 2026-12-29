'use strict'
// 사용자가 연결한 자료 폴더와, 직원이 읽는 자료함(글자로 바꾼 사본). 직원은 사본만 읽으므로 원본을 고칠 수 없습니다.
const fs = require('node:fs')
const path = require('node:path')

const folderLimit = 5, fileLimit = 3000
const notes = '_읽지 못한 파일.txt'
/** 자료가 아닌 것이 잔뜩 든 폴더 */
const ignored = new Set(['node_modules', 'Pods', 'DerivedData', '__pycache__', 'venv', '$RECYCLE.BIN', 'System Volume Information'])

/** 연결할 수 없는 까닭 (null이면 연결할 수 있음) */
function folderProblem(folder, { home, system = [] }, tools = path) {
  const contains = (parent, child) => {
    const relative = tools.relative(parent, child)
    return relative === '' || (!relative.startsWith('..') && !tools.isAbsolute(relative))
  }
  if (contains(folder, home)) return '홈 폴더 전체는 연결할 수 없어요. 그 안에 자료만 모은 폴더를 골라 주세요.'
  if (system.filter(Boolean).some(place => contains(place, folder))) return '앱과 시스템 파일이 있는 폴더는 연결할 수 없어요.'
  return null
}

/** 고른 폴더를 더합니다. 더하지 못한 것이 있으면 까닭도 알립니다. */
function addFolders(current, chosen, places) {
  const folders = (Array.isArray(current) ? current : []).filter(folder => typeof folder === 'string')
  let problem = null
  for (const folder of chosen) {
    if (folders.includes(folder)) continue
    const reason = folderProblem(folder, places) ?? (folders.length >= folderLimit ? `자료 폴더는 ${folderLimit}개까지 연결할 수 있어요.` : null)
    if (reason) problem = reason
    else folders.push(folder)
  }
  return { folders, problem }
}

/** 폴더 이름. 같은 이름이 있으면 번호를 붙입니다. 드라이브 전체(D:\)는 글자만 씁니다. */
function folderNames(folders) {
  const names = []
  for (const folder of folders) {
    const base = folder.split(/[\\/]/).filter(Boolean).pop()?.replace(':', '') || '자료'
    let name = base
    // 윈도우는 대소문자를 구분하지 않음
    for (let number = 2; names.some(used => used.toLowerCase() === name.toLowerCase()); number++) name = `${base} ${number}`
    names.push(name)
  }
  return names
}

/** 폴더 안의 파일. 숨긴 파일과 바로가기는 보지 않습니다. 폴더를 열 수 없으면 null. */
function scan(folder, limit = fileLimit) {
  const { kindOf } = require('./document')
  const contents = { readable: new Map(), unreadable: [], isCut: false }
  const visit = relative => {
    const entries = fs.readdirSync(path.join(folder, relative), { withFileTypes: true })
    for (const entry of entries.sort((a, b) => (a.name < b.name ? -1 : 1))) {
      if (contents.isCut) return
      // '~$보고서.docx'는 오피스가 열어 둔 동안 만드는 잠금 파일
      if (entry.name.startsWith('.') || entry.name.startsWith('~$') || ignored.has(entry.name)) continue
      const file = path.join(relative, entry.name)
      if (entry.isDirectory()) {
        try { visit(file) } catch { contents.unreadable.push(file) }
      } else if (entry.isFile()) {
        if (contents.readable.size + contents.unreadable.length >= limit) {
          contents.isCut = true
          return
        }
        const kind = kindOf(path.join(folder, file))
        if (kind) contents.readable.set(file, kind)
        else contents.unreadable.push(file)
      }
    }
  }
  try { visit('') } catch { return null }
  return contents
}

const modified = file => { try { return fs.statSync(file).mtime } catch { return null } }

/**
 * 바뀐 파일만 다시 바꾸고, 없어지거나 연결을 끊은 자료는 지웁니다.
 * @returns 지금 열 수 없는 폴더의 이름
 */
async function sync(library, sources, onProgress = () => {}) {
  fs.mkdirSync(library, { recursive: true, mode: 0o700 })
  const names = folderNames(sources), missing = []
  for (const old of fs.readdirSync(library)) {
    if (!names.includes(old)) fs.rmSync(path.join(library, old), { recursive: true, force: true })
  }
  for (const [index, name] of names.entries()) {
    const copy = path.join(library, name), contents = scan(sources[index])
    if (contents) await syncFolder(contents, sources[index], copy, onProgress)
    else {
      missing.push(name)
      fs.rmSync(copy, { recursive: true, force: true })
    }
  }
  return missing
}

async function syncFolder(contents, source, copy, onProgress) {
  const { readDocument, Unreadable } = require('./document')
  fs.mkdirSync(copy, { recursive: true })
  const expected = new Set([notes]), stale = []
  for (const [file, kind] of contents.readable) {
    const name = kind === 'plain' ? file : `${file}.txt` // 바꾼 사본에는 .txt를 덧붙여 원본과 구분합니다
    expected.add(name)
    const from = path.join(source, file), to = path.join(copy, name), date = modified(from), known = modified(to)
    if (date && !(known && Math.abs(known - date) < 10)) stale.push({ from, to, kind, date })
  }
  for (const [index, { from, to, kind, date }] of stale.entries()) {
    if (index % 5 === 0) onProgress(index, stale.length)
    let text
    try { text = await readDocument(from, kind) } catch (error) {
      if (!(error instanceof Unreadable)) continue
      text = `[읽지 못한 파일] ${error.message}` // 다음에 또 바꿔 보지 않고, 직원이 까닭을 알려 줄 수 있게
    }
    fs.mkdirSync(path.dirname(to), { recursive: true })
    fs.writeFileSync(to, text, { mode: 0o600 })
    fs.utimesSync(to, date, date)
  }
  const lines = contents.unreadable.slice(0, 200)
  if (contents.isCut) lines.push(`(파일이 ${fileLimit}개를 넘어 나머지는 보지 못했습니다.)`)
  if (lines.length) fs.writeFileSync(path.join(copy, notes), `이 폴더에 있지만 형식 때문에 읽지 못한 파일:\n${lines.join('\n')}\n`)
  else fs.rmSync(path.join(copy, notes), { force: true })
  for (const entry of fs.readdirSync(copy, { recursive: true, withFileTypes: true })) {
    const file = path.join(entry.parentPath, entry.name)
    if (entry.isFile() && !expected.has(path.relative(copy, file))) fs.rmSync(file, { force: true })
  }
}

/** 직원이 읽은 사본의 원본. 자료함 밖이거나 원본이 없으면 null. */
function originalOf(file, library, sources) {
  const real = place => { try { return fs.realpathSync.native(place) } catch { return path.resolve(place) } }
  const relative = path.relative(real(library), real(file))
  if (!relative || relative.startsWith('..') || path.isAbsolute(relative)) return null
  const [name, ...rest] = relative.split(path.sep), index = folderNames(sources).indexOf(name)
  if (index < 0 || !rest.length) return null
  const candidate = path.join(sources[index], ...rest)
  return [candidate, candidate.replace(/\.txt$/, '')].find(place => fs.existsSync(place)) ?? null
}

module.exports = { folderLimit, fileLimit, folderProblem, folderNames, addFolders, scan, sync, originalOf }
