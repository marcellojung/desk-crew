'use strict'
// 설정에서 고친 직원 정보. 처음 상태와 다른 것만 저장하며, 파일 모양은 맥 앱의 staff.json과 같습니다.
const { founders, defaultCommon } = require('./employee')

const nameLimit = 12, instructionsLimit = 8000, examplesLimit = 3, exampleLengthLimit = 40
const count = text => [...text].length
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)
const exampleLines = profile => (profile.examples ?? '').split(/\r?\n/).map(line => line.trim()).filter(Boolean)
const isObject = value => typeof value === 'object' && value !== null && !Array.isArray(value)

/** 처음 상태. 캐릭터 세트에 이름이 있으면 그 이름을 씁니다. */
const firstProfile = (founder, pack) => ({
  name: pack?.names[founder.id] ?? founder.name, role: founder.role, instructions: founder.instructions, examples: '', references: [],
})

const commonProblem = text => (count(text) > instructionsLimit ? `지침은 ${instructionsLimit}자까지 쓸 수 있어요.` : null)

/** 저장할 수 없는 까닭 (null이면 저장할 수 있음) */
function profileProblem(profile) {
  if (!profile.name.trim()) return '이름을 적어 주세요.'
  if (!profile.role.trim()) return '역할을 적어 주세요.'
  if (count(profile.name.trim()) > nameLimit) return `이름은 ${nameLimit}자까지 쓸 수 있어요.`
  if (count(profile.role.trim()) > nameLimit) return `역할은 ${nameLimit}자까지 쓸 수 있어요.`
  if (exampleLines(profile).length > examplesLimit) return `예시 질문은 ${examplesLimit}개까지 쓸 수 있어요.`
  if (exampleLines(profile).some(line => count(line) > exampleLengthLimit)) return `예시 질문은 한 줄에 ${exampleLengthLimit}자까지 쓸 수 있어요.`
  return commonProblem(profile.instructions)
}

class Settings {
  /** @param data staff.json의 내용. 모르는 모양은 버립니다. */
  constructor(data = {}) {
    const source = isObject(data) ? data : {}
    this.data = {
      profiles: isObject(source.profiles) ? source.profiles : {},
      customCommon: typeof source.customCommon === 'string' ? source.customCommon : undefined,
      commonReferences: Array.isArray(source.commonReferences) ? source.commonReferences.filter(path => typeof path === 'string') : undefined,
      characterSet: typeof source.characterSet === 'string' ? source.characterSet : undefined,
      setNames: isObject(source.setNames) ? source.setNames : undefined,
    }
  }

  toJSON() { return this.data }
  copy() { return new Settings(structuredClone(this.data)) }

  get common() { return this.data.customCommon ?? defaultCommon }
  set common(text) { this.data.customCommon = text.trim() === defaultCommon ? undefined : text.trim() }
  get sharedReferences() { return this.data.commonReferences ?? [] }
  set sharedReferences(paths) { this.data.commonReferences = paths.length ? paths : undefined }

  profile(founder, pack) {
    const saved = this.data.profiles[founder.id]
    const profile = firstProfile(founder)
    for (const key of ['name', 'role', 'instructions', 'examples']) if (typeof saved?.[key] === 'string') profile[key] = saved[key]
    if (Array.isArray(saved?.references)) profile.references = saved.references.filter(folder => typeof folder === 'string')
    if (pack) profile.name = this.data.setNames?.[pack.name]?.[founder.id] ?? firstProfile(founder, pack).name
    return profile
  }

  /** 세트를 쓰는 중이면 이름은 그 세트에만 저장해, 기본 캐릭터의 이름을 지킵니다 */
  setProfile(profile, founder, pack) {
    const clean = {
      name: profile.name.trim(), role: profile.role.trim(), instructions: profile.instructions.trim(),
      examples: exampleLines(profile).join('\n'), references: profile.references ?? [],
    }
    if (pack) {
      const all = this.data.setNames ?? {}, names = { ...all[pack.name] }
      if (clean.name === firstProfile(founder, pack).name) delete names[founder.id]
      else names[founder.id] = clean.name
      if (Object.keys(names).length) all[pack.name] = names
      else delete all[pack.name]
      this.data.setNames = Object.keys(all).length ? all : undefined
      clean.name = this.profile(founder).name
    }
    if (same(clean, firstProfile(founder))) {
      delete this.data.profiles[founder.id]
      return
    }
    // 맥 앱처럼 빈 값은 적지 않습니다
    if (!clean.examples) delete clean.examples
    if (!clean.references.length) delete clean.references
    this.data.profiles[founder.id] = clean
  }

  /** 고친 내용을 입힌 직원. 역할이나 지침을 바꿨으면 처음 역할에 맞춘 인사와 예시 질문은 쓰지 않습니다. */
  employee(founder, pack) {
    const profile = this.profile(founder, pack)
    const result = {
      ...founder, name: profile.name, role: profile.role, instructions: profile.instructions,
      references: [...new Set([...profile.references, ...this.sharedReferences])],
    }
    if (profile.role.trim() !== founder.role || profile.instructions.trim() !== founder.instructions) {
      result.opening = '무엇을 도와드릴까요?'
      result.suggestions = ['무엇을 도와줄 수 있는지 알려 줘', '어떻게 부탁하면 좋은지 예를 들어 줘', '필요한 걸 나한테 하나씩 물어봐 줘']
    }
    if (exampleLines(profile).length) result.suggestions = exampleLines(profile)
    return result
  }

  employees(pack) { return founders.map(founder => this.employee(founder, pack)) }
}

module.exports = { Settings, firstProfile, profileProblem, commonProblem, nameLimit, instructionsLimit, examplesLimit }
