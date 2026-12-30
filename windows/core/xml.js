'use strict'
const names = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" }
const decode = text => text.replace(/&(?:#x([\da-f]+)|#(\d+)|(\w+));/gi, (whole, hex, number, name) => {
  if (name) return names[name] ?? whole
  const code = hex ? parseInt(hex, 16) : Number(number)
  return code <= 0x10ffff ? String.fromCodePoint(code) : ''
})
const local = name => name.slice(name.indexOf(':') + 1)
const token = /<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<![^>]*>|<\/([^\s>]+)\s*>|<([^\s/>]+)((?:\s+[^\s=>/]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>|([^<]+)/g
const attribute = /([^\s=]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g

/** 문서 파일의 XML을 읽으며 여닫는 이름(접두사를 뗀)과 글자를 알려 줍니다 */
function parseXML(data, { start = () => {}, end = () => {}, text = () => {} }) {
  const wide = data[0] === 0xff && data[1] === 0xfe
  for (const [, cdata, close, open, attributes, isEmpty, plain] of new TextDecoder(wide ? 'utf-16le' : 'utf-8').decode(data).matchAll(token)) {
    if (plain !== undefined) text(decode(plain))
    else if (cdata !== undefined) text(cdata)
    else if (close) end(local(close))
    else if (open) {
      const values = {}
      for (const [, name, double, single] of attributes.matchAll(attribute)) values[local(name)] = decode(double ?? single)
      start(local(open), values)
      if (isEmpty) end(local(open))
    }
  }
}

module.exports = { parseXML }
