'use strict'
// 설치된 Claude Code를 실행하고 답을 읽습니다. 옵션은 맥 앱의 ClaudeCommand.swift와 같아야 합니다.
const { spawn } = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const { StringDecoder } = require('node:string_decoder')

/**
 * 처음에는 도구·MCP·훅·개인 설정을 모두 끕니다. 도구가 없어도 글 속의 `@파일경로`는 Claude Code가 읽어 붙이므로 읽기 거부 규칙으로 막습니다.
 * 자료를 연결한 직원은 찾아 읽는 도구만 켜고, `--restricted`로 실행 폴더(자료함) 밖과 바로가기 너머를 막습니다.
 */
function claudeArguments({ systemPrompt, session, isNew, readsReferences = false }) {
  return [
    '-p', '--output-format', 'stream-json', '--verbose', '--include-partial-messages',
    '--tools', readsReferences ? 'Read,Grep,Glob' : '',
    '--strict-mcp-config', '--setting-sources', '', '--safe-mode', '--disable-slash-commands', '--no-chrome',
    '--system-prompt', systemPrompt,
    ...(readsReferences ? ['--restricted', '--permission-mode', 'dontAsk'] : ['--settings', '{"permissions":{"deny":["Read"]}}']),
    isNew ? '--session-id' : '--resume', session,
  ]
}

/** `/`로 시작하는 글이 명령으로 처리되지 않게 합니다 */
const claudeInput = text => (text.trimStart().startsWith('/') ? `[메시지]\n${text}` : text)

/**
 * claude가 설치되는 자리: 공식 설치 프로그램 → WinGet → npm → PATH.
 * `.cmd`는 셸을 거쳐야 실행되고 지침이 명령으로 해석될 수 있으므로 쓰지 않습니다.
 */
function claudeCandidates(env, platform = process.platform) {
  if (platform !== 'win32') return [`${env.HOME}/.local/bin/claude`, '/opt/homebrew/bin/claude', '/usr/local/bin/claude']
  const join = path.win32.join
  const found = []
  if (env.USERPROFILE) found.push(join(env.USERPROFILE, '.local', 'bin', 'claude.exe'))
  if (env.LOCALAPPDATA) found.push(join(env.LOCALAPPDATA, 'Microsoft', 'WinGet', 'Links', 'claude.exe'))
  if (env.APPDATA) found.push(join(env.APPDATA, 'npm', 'node_modules', '@anthropic-ai', 'claude-code', 'bin', 'claude.exe'))
  const search = (env.PATH ?? env.Path ?? '').split(';').map(folder => folder.trim()).filter(folder => path.win32.isAbsolute(folder))
  return [...found, ...search.map(folder => join(folder, 'claude.exe'))]
}

const isFile = file => { try { return fs.statSync(file).isFile() } catch { return false } }
const locateClaude = (env = process.env, exists = isFile, platform) => env.DESKCREW_CLAUDE || claudeCandidates(env, platform).find(exists)

/** 다른 Claude Code 안에서 실행됐을 때의 표시는 넘기지 않습니다 */
const claudeEnvironment = env => Object.fromEntries(Object.entries(env).filter(([key]) => !/^(CLAUDE|ELECTRON_|DESKCREW_)/i.test(key)))

/** 글자로 바꾼 사본(`요금표.pdf.txt`)은 원본 이름으로 */
function documentName(file) {
  const name = file.split(/[\\/]/).pop()
  return /\.[^.]+\.txt$/.test(name) ? name.slice(0, -4) : name
}

/** `stream-json` 한 줄에서 대화창에 필요한 것 */
function parseLine(line) {
  let object
  try { object = JSON.parse(line) } catch { return null }
  switch (object?.type) {
    case 'stream_event': {
      const delta = object.event?.type === 'content_block_delta' ? object.event.delta : null
      return delta?.type === 'text_delta' ? { type: 'text', text: delta.text } : null
    }
    case 'assistant': {
      const tool = (object.message?.content ?? []).findLast?.(part => part.type === 'tool_use')
      if (!tool) return null
      const file = tool.input?.file_path
      return { type: 'looking', text: typeof file === 'string' ? `‘${documentName(file)}’ 읽는 중` : '자료에서 찾는 중' }
    }
    case 'user': {
      const file = object.tool_use_result?.file?.filePath // 실패한 도구의 결과는 글이므로 여기 걸리지 않습니다
      return typeof file === 'string' ? { type: 'read', path: file } : null
    }
    case 'result': {
      const text = object.result ?? ''
      if (object.is_error || object.subtype !== 'success') return { type: 'failed', message: text || (object.errors ?? []).join('\n') }
      return { type: 'finished', text }
    }
    default: return null
  }
}

/** 실패를 사용자가 할 수 있는 일로 바꿉니다 */
function failure(message) {
  const text = message.toLowerCase()
  if (text.includes('no conversation found')) return { kind: 'sessionGone', guidance: '이전 대화를 이어 갈 수 없어요. 다시 보내 주세요.' }
  if (['/login', 'authentication', 'oauth', 'not logged in'].some(word => text.includes(word))) return { kind: 'signedOut', guidance: 'Claude Code에 로그인이 필요해요. 터미널에서 claude를 실행해 로그인해 주세요.' }
  if (['usage limit', 'rate limit', 'hit your limit'].some(word => text.includes(word))) return { kind: 'usageLimit', guidance: 'Claude 사용 한도에 닿았어요. 잠시 뒤에 다시 보내 주세요.' }
  if (text.includes('unknown option')) return { kind: 'outdated', guidance: '설치된 Claude Code가 이 기능을 몰라요. 터미널에서 claude update를 실행한 뒤 다시 보내 주세요.' }
  const short = message.trim().slice(0, 300)
  return { kind: 'other', guidance: short ? `답을 받지 못했어요: ${short}` : '답을 받지 못했어요. 다시 보내 주세요.' }
}
const missingClaude = 'Claude Code를 찾지 못했어요. 터미널에서 claude가 실행되는지 확인해 주세요.'

/**
 * Claude Code를 한 번 실행해 답 하나를 받습니다. 사용자의 글은 다른 프로그램에 보이지 않게 인자가 아니라 표준 입력으로 보냅니다.
 * @returns 멈추는 함수
 */
function runClaude({ executable, args, prompt, folder, onEvent, onExit }) {
  fs.mkdirSync(folder, { recursive: true })
  const child = spawn(executable, args, { cwd: folder, env: claudeEnvironment(process.env), windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] })
  const decoder = new StringDecoder('utf8') // 한글이 조각 사이에서 잘려도 깨지지 않게
  let rest = '', errors = '', isDone = false
  const read = text => {
    const lines = (rest + text).split('\n')
    rest = lines.pop()
    for (const line of lines) {
      const event = parseLine(line)
      if (event) onEvent(event)
    }
  }
  const finish = message => {
    if (isDone) return
    isDone = true
    onExit(message)
  }
  child.stdout.on('data', chunk => read(decoder.write(chunk)))
  child.stderr.on('data', chunk => { errors = (errors + chunk).slice(-2000) })
  child.stdin.on('error', () => {}) // Claude가 먼저 끝나도 앱이 함께 꺼지지 않게
  child.on('error', error => finish(error.message))
  child.on('close', () => {
    read(`${decoder.end()}\n`)
    finish(errors)
  })
  child.stdin.end(prompt)
  return () => child.kill()
}

module.exports = { claudeArguments, claudeInput, claudeCandidates, locateClaude, claudeEnvironment, documentName, parseLine, failure, missingClaude, runClaude }
