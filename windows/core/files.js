'use strict'
const fs = require('node:fs')
const path = require('node:path')
const { randomUUID } = require('node:crypto')

/** 이 컴퓨터에만 저장하는 JSON 파일. 읽을 수 없는 파일은 덮어쓰지 않게 옆으로 옮기고 undefined를 줍니다. */
function loadJSON(file) {
  let text
  try { text = fs.readFileSync(file, 'utf8') } catch { return undefined }
  try { return JSON.parse(text) } catch {
    const { dir, name } = path.parse(file)
    try { fs.renameSync(file, path.join(dir, `${name}-깨짐-${randomUUID().slice(0, 8)}.json`)) } catch {}
    return undefined
  }
}

/** 쓰다가 꺼져도 앞의 내용이 남게, 옆에 다 쓴 뒤 바꿔 놓습니다 */
function saveJSON(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 })
  const next = `${file}.${process.pid}.tmp`
  fs.writeFileSync(next, JSON.stringify(value), { mode: 0o600 })
  fs.renameSync(next, file)
}

module.exports = { loadJSON, saveJSON }
