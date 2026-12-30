'use strict'
// 창과 상관없는 앱의 상태: 직원, 설정, 캐릭터 세트
const path = require('node:path')
const { EventEmitter } = require('node:events')
const { founders } = require('./employee')
const { Settings, firstProfile, profileProblem, commonProblem, instructionsLimit, examplesLimit } = require('./settings')
const { Conversation } = require('./conversation')
const { listPacks, portrait } = require('./packs')
const { loadJSON, saveJSON } = require('./files')
const { folderLimit, fileLimit, folderNames } = require('./references')

const text = value => (typeof value === 'string' ? value : '')
const list = value => (Array.isArray(value) ? value.filter(item => typeof item === 'string') : [])
const byFounder = make => Object.fromEntries(founders.map(founder => [founder.id, make(founder)]))

class Crew extends EventEmitter {
  constructor({ home, resources, syncReferences, isOnScreen }) {
    super()
    this.file = path.join(home, 'staff.json')
    this.customFolder = path.join(home, 'Characters')
    this.builtInFolder = path.join(resources, 'Characters')
    this.settings = new Settings(loadJSON(this.file))
    this.packs = listPacks(this.customFolder)
    this.fields = loadJSON(path.join(resources, 'fields.json')) ?? []
    this.selected = founders[0].id
    this.conversations = this.settings.employees(this.pack).map(employee => new Conversation({
      employee, common: this.settings.common, home, syncReferences, isOnScreen: id => this.selected === id && isOnScreen(),
    }))
    for (const conversation of this.conversations) conversation.on('change', () => this.emit('change'))
  }

  /** 쓰고 있는 캐릭터 세트. 폴더가 없어졌으면 기본 캐릭터로 봅니다. */
  get pack() { return this.packs.find(pack => pack.name === this.settings.data.characterSet) }
  get current() { return this.find(this.selected) }
  find(id) { return this.conversations.find(conversation => conversation.id === id) }

  select(id) {
    if (!this.find(id)) return
    this.selected = id
    this.current.markSeen()
    this.emit('change')
  }

  snapshot() {
    return {
      selected: this.selected, pack: this.pack?.name ?? null, packs: this.packs.map(({ name }) => name),
      staff: this.conversations.map(({ view }) => ({ ...view, folders: folderNames(view.employee.references) })),
    }
  }

  image(id, pose, pack) {
    return portrait({ id, pose, pack: this.packs.find(({ name }) => name === pack)?.name, customFolder: this.customFolder, builtInFolder: this.builtInFolder })
  }

  /** 답 아래에 보여 준 자료인지 */
  hasSource(file) { return this.conversations.some(({ log }) => log.messages.some(({ sources }) => Array.isArray(sources) && sources.includes(file))) }

  /** 저장에 성공했을 때만 직원에게 적용합니다 */
  apply(next) {
    saveJSON(this.file, next)
    this.settings = next
    const employees = next.employees(this.pack)
    for (const [index, conversation] of this.conversations.entries()) conversation.update(employees[index], next.common)
    this.emit('change')
  }

  /** 캐릭터 세트를 바꿈 (null이면 기본 캐릭터) */
  choosePack(name) {
    const next = this.settings.copy()
    next.data.characterSet = this.packs.some(pack => pack.name === name) ? name : undefined
    this.apply(next)
  }

  // 설정 화면

  loadSettings() {
    const { settings, pack, fields } = this
    return {
      ids: founders.map(({ id }) => id), fields, limits: { instructions: instructionsLimit, examples: examplesLimit, folders: folderLimit, files: fileLimit },
      profiles: byFounder(founder => settings.profile(founder, pack)), defaults: byFounder(founder => firstProfile(founder, pack)),
      common: settings.common, defaultCommon: new Settings().common, sharedReferences: settings.sharedReferences,
    }
  }

  saveSettings(value) {
    const next = this.settings.copy()
    for (const founder of founders) {
      const source = value?.profiles?.[founder.id]
      const profile = {
        name: text(source?.name), role: text(source?.role), instructions: text(source?.instructions), examples: text(source?.examples),
        references: list(source?.references).slice(0, folderLimit),
      }
      const problem = profileProblem(profile)
      if (problem) return { problem, id: founder.id }
      next.setProfile(profile, founder, this.pack)
    }
    const problem = commonProblem(text(value?.common))
    if (problem) return { problem, id: 'common' }
    next.common = text(value.common)
    next.sharedReferences = list(value.sharedReferences).slice(0, folderLimit)
    try { this.apply(next) } catch (error) { return { problem: `저장하지 못했어요: ${error.message}` } }
    return { ok: true }
  }

  /** 역할과 지침에 맞춰 자동으로 나올 예시 질문 */
  automaticExamples(id, profile) {
    const founder = founders.find(founder => founder.id === id)
    if (!founder) return []
    const settings = new Settings()
    settings.setProfile({ name: founder.name, role: text(profile?.role), instructions: text(profile?.instructions), examples: '', references: [] }, founder)
    return settings.employee(founder).suggestions
  }

  stop() { this.conversations.forEach(conversation => conversation.stop()) }
}

module.exports = { Crew }
