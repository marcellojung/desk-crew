'use strict'
const { inflateRawSync } = require('node:zlib')

/**
 * 압축 파일에서 고른 항목만 풉니다.
 * @param wants 이름을 받아 풀지 정하는 함수
 * @param limit 풀어 놓은 크기의 합이 이보다 크면 멈춤
 * @returns 이름 → 내용
 */
function unzip(data, wants, limit) {
  // 끝에 있는 목차의 위치를 뒤에서부터 찾습니다
  let end = data.length - 22
  const first = Math.max(0, end - 0xffff)
  while (end >= first && data.readUInt32LE(end) !== 0x06054b50) end--
  if (end < first) throw new Error('압축 파일이 아님')
  const files = {}
  let position = data.readUInt32LE(end + 16), left = limit
  for (let count = data.readUInt16LE(end + 10); count > 0; count--) {
    if (data.readUInt32LE(position) !== 0x02014b50) throw new Error('목차가 깨짐')
    const flags = data.readUInt16LE(position + 8), method = data.readUInt16LE(position + 10), size = data.readUInt32LE(position + 20)
    const nameSize = data.readUInt16LE(position + 28), start = data.readUInt32LE(position + 42)
    const name = data.toString('utf8', position + 46, position + 46 + nameSize)
    position += 46 + nameSize + data.readUInt16LE(position + 30) + data.readUInt16LE(position + 32)
    if (!wants(name)) continue
    if (flags & 1) throw new Error('암호가 걸림')
    const body = start + 30 + data.readUInt16LE(start + 26) + data.readUInt16LE(start + 28)
    const packed = data.subarray(body, body + size)
    if (method !== 0 && method !== 8) throw new Error('모르는 압축 방식')
    files[name] = method === 0 ? packed : inflateRawSync(packed, { maxOutputLength: Math.max(1, left) })
    left -= files[name].length
    if (left < 0) throw new RangeError('너무 큼')
  }
  return files
}

module.exports = { unzip }
