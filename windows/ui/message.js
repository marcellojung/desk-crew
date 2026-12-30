/** 답을 글과 코드 블록으로 나눕니다. 답을 받는 중이라 닫히지 않은 코드 블록도 코드로 봅니다. */
export function split(message) {
  const parts = []
  let lines = [], fence = null
  const close = () => {
    const text = lines.join('\n')
    lines = []
    if (fence) parts.push({ kind: 'code', language: fence.language, text })
    else if (text.trim()) parts.push({ kind: 'text', text: text.trim() })
  }
  for (const line of message.split('\n')) {
    const trimmed = line.trim(), marker = /^`*/.exec(trimmed)[0], rest = trimmed.slice(marker.length)
    if (fence ? marker.length >= fence.size && !rest : marker.length >= 3 && !rest.includes('`')) {
      close()
      fence = fence ? null : { size: marker.length, language: rest.trim() }
    } else lines.push(line)
  }
  if (fence || lines.length) close()
  return parts
}

/** 굵게·코드 같은 줄 안 서식과 목록 점만 보여 줍니다 */
export function inline(text) {
  const plain = text.replace(/^( *)[-*] /gm, '$1• ')
  const parts = []
  let position = 0
  for (const match of plain.matchAll(/`([^`\n]+)`|\*\*([^*\n]+)\*\*/g)) {
    if (match.index > position) parts.push({ kind: 'text', text: plain.slice(position, match.index) })
    parts.push(match[1] !== undefined ? { kind: 'code', text: match[1] } : { kind: 'bold', text: match[2] })
    position = match.index + match[0].length
  }
  if (position < plain.length) parts.push({ kind: 'text', text: plain.slice(position) })
  return parts
}
