'use strict'
const path = require('node:path')
const fs = require('node:fs')
const { EventEmitter } = require('node:events')
const { createHash, randomUUID } = require('node:crypto')
const { systemPrompt } = require('./employee')
const { originalOf } = require('./references')
const { loadJSON, saveJSON } = require('./files')
const claude = require('./claude')

const fingerprint = prompt => createHash('sha256').update(prompt).digest('hex')

/** 이어 갈 세션이 없을 때 보낼 글: 화면에 남은 최근 대화를 앞에 붙입니다 */
function promptWithHistory(prompt, history, limit = 12_000) {
  const lines = []
  let size = 0
  for (const message of history.filter(message => message.text).reverse()) {
    const line = (message.author === 'user' ? '사용자: ' : '나(직원): ') + message.text
    size += line.length
    if (size > limit) break
    lines.unshift(line)
  }
  return lines.length ? `[지금까지의 대화]\n${lines.join('\n\n')}\n\n[새 메시지]\n${prompt}` : prompt
}

function readLog(file) {
  const saved = loadJSON(file)
  return {
    // 이어 갈 Claude 세션과 그 세션을 시작한 지침. 이어 가는 세션은 처음 지침을 계속 쓰므로, 지침이 바뀌면 새 세션으로 옮깁니다.
    sessionID: typeof saved?.sessionID === 'string' ? saved.sessionID : null,
    instructions: typeof saved?.instructions === 'string' ? saved.instructions : null,
    messages: (Array.isArray(saved?.messages) ? saved.messages : []).filter(message => typeof message?.text === 'string' && ['user', 'employee'].includes(message.author)),
  }
}

/** 직원 한 명과의 대화. 바뀔 때마다 'change'를 알립니다. */
class Conversation extends EventEmitter {
  /** @param syncReferences 자료함을 최신으로 맞추는 함수 ({folder, sources, onProgress}) → {done: Promise<열 수 없는 폴더 이름[]>, cancel} */
  constructor({ employee, common, home, syncReferences, isOnScreen = () => false }) {
    super()
    Object.assign(this, { employee, common, syncReferences, isOnScreen })
    this.id = employee.id
    this.file = path.join(home, 'chats', `${this.id}.json`)
    this.workspace = path.join(home, 'workspace')
    this.library = path.join(home, 'library', this.id)
    this.log = readLog(this.file)
    this.reply = ''
    this.activity = null
    this.isWorking = false
    this.notice = null
    this.hasNews = false
    this.turn = 0 // 지금 요청의 번호. 중지한 요청의 늦은 출력을 버립니다.
    this.cancel = null
    this.sources = []
  }

  get status() { return this.isWorking ? 'working' : this.notice ? 'failed' : this.hasNews ? 'arrived' : 'ready' }

  /** 화면에 보낼 내용 */
  get view() {
    const { id, employee, reply, activity, isWorking, notice, status } = this
    return { id, employee, reply, activity, isWorking, notice, status, messages: this.log.messages }
  }

  /** 설정에서 고침. 답을 받는 중이면 다음 메시지부터 적용됩니다. */
  update(employee, common) {
    this.employee = employee
    this.common = common
    if (!employee.references.length && !this.isWorking) this.clearLibrary()
    this.emit('change')
  }

  /** 연결한 자료가 없어지면 사본도 남기지 않습니다 */
  clearLibrary() { fs.rmSync(this.library, { recursive: true, force: true }) }

  markSeen() {
    if (!this.hasNews) return
    this.hasNews = false
    this.emit('change')
  }

  send(raw) {
    const text = raw.trim()
    if (!text || this.isWorking) return
    const history = [...this.log.messages]
    this.log.messages.push({ id: randomUUID(), author: 'user', text, date: new Date().toISOString() })
    this.notice = null
    this.save()
    this.ask(text, history)
  }

  async ask(text, history) {
    const executable = claude.locateClaude()
    if (!executable) {
      this.notice = claude.missingClaude
      this.emit('change')
      return
    }
    const turn = ++this.turn, { employee, common } = this
    Object.assign(this, { reply: '', sources: [], isWorking: true, activity: null, cancel: null })
    let missing = []
    try {
      if (employee.references.length) {
        // 자료함을 최신으로 맞춘 뒤에 물어봅니다
        this.activity = '자료를 확인하고 있어요'
        this.emit('change')
        const sync = this.syncReferences({
          folder: this.library, sources: employee.references,
          onProgress: (done, total) => {
            if (this.turn !== turn) return
            this.activity = `자료를 읽기 좋게 바꾸고 있어요 (${done + 1}/${total})`
            this.emit('change')
          },
        })
        this.cancel = sync.cancel
        missing = await sync.done
      } else {
        this.clearLibrary()
      }
      if (this.turn !== turn) return
      this.run({ turn, executable, employee, prompt: systemPrompt(employee, common, missing), text, history })
    } catch (error) {
      if (this.turn === turn) this.settle(`자료를 준비하지 못했어요. ${error.message}`)
    }
  }

  run({ turn, executable, employee, prompt, text, history }) {
    const readsReferences = employee.references.length > 0
    const resumed = this.log.instructions === fingerprint(prompt) ? this.log.sessionID : null
    const session = resumed ?? randomUUID()
    let outcome = null
    this.activity = null
    this.cancel = claude.runClaude({
      executable,
      args: claude.claudeArguments({ systemPrompt: prompt, session, isNew: !resumed, readsReferences }),
      prompt: claude.claudeInput(resumed ? text : promptWithHistory(text, history)),
      folder: readsReferences ? this.library : this.workspace,
      onEvent: event => {
        if (this.turn !== turn) return
        if (event.type === 'text') this.reply += event.text
        else if (event.type === 'looking') {
          this.reply = '' // 찾기 전에 한 혼잣말은 답이 아님
          this.activity = event.text
        } else if (event.type === 'read') {
          const original = originalOf(event.path, this.library, employee.references)
          if (original && !this.sources.includes(original)) this.sources.push(original)
        } else outcome = event
        this.emit('change')
      },
      onExit: errors => {
        if (this.turn !== turn) return
        const answer = outcome?.type === 'finished' ? outcome.text || this.reply : ''
        if (answer) return this.finish(answer, session, prompt)
        const problem = claude.failure(outcome?.message || errors)
        this.log.sessionID = null
        if (problem.kind === 'sessionGone' && resumed) this.ask(text, history) // 화면의 대화를 붙여 새 세션으로 한 번 더
        else this.settle(problem.guidance)
      },
    })
    this.emit('change')
  }

  finish(text, session, prompt) {
    Object.assign(this.log, { sessionID: session, instructions: fingerprint(prompt) })
    this.log.messages.push({ id: randomUUID(), author: 'employee', text, date: new Date().toISOString(), ...(this.sources.length ? { sources: this.sources } : {}) })
    Object.assign(this, { isWorking: false, activity: null, reply: '', cancel: null, hasNews: !this.isOnScreen(this.id) })
    this.save()
  }

  /** 끝까지 받지 못함: 받은 데까지 남기고, 다음에는 화면의 대화를 붙여 새로 시작합니다 */
  settle(notice) {
    this.log.sessionID = null
    if (this.reply) this.log.messages.push({ id: randomUUID(), author: 'employee', text: this.reply, date: new Date().toISOString(), isPartial: true })
    Object.assign(this, { isWorking: false, activity: null, reply: '', cancel: null, notice })
    this.save()
  }

  stop() {
    if (!this.isWorking) return
    this.turn++
    this.cancel?.()
    this.settle(null)
  }

  /** 화면의 대화를 지우고 새로 시작 */
  reset() {
    this.stop()
    Object.assign(this, { log: { sessionID: null, instructions: null, messages: [] }, notice: null, hasNews: false })
    this.save()
  }

  save() {
    try { saveJSON(this.file, this.log) } catch (error) { this.notice = `대화를 저장하지 못했어요: ${error.message}` }
    this.emit('change')
  }
}

module.exports = { Conversation, promptWithHistory, fingerprint }
