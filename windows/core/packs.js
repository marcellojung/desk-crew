'use strict'
// 캐릭터 세트와 상태별 그림. 폴더 모양과 파일 이름은 맥 앱과 같습니다.
const fs = require('node:fs')
const path = require('node:path')
const { founders } = require('./employee')
const { nameLimit } = require('./settings')

const poses = ['idle', 'blink', 'work1', 'work2', 'arrived', 'failed']
const fallback = { blink: ['blink', 'idle'], work1: ['work1', 'idle'], work2: ['work2', 'work1', 'idle'], arrived: ['arrived', 'idle'], failed: ['failed', 'idle'], idle: ['idle'] }

/** 직원 그림이 하나라도 있는 하위 폴더만, 이름순으로 */
function listPacks(folder) {
  let children = []
  try { children = fs.readdirSync(folder, { withFileTypes: true }) } catch {}
  return children
    .filter(child => child.isDirectory() && !child.name.startsWith('.'))
    .filter(child => founders.some(({ id }) => [`${id}.png`, `${id}-idle.png`].some(name => fs.existsSync(path.join(folder, child.name, name)))))
    .map(child => {
      let names = {}
      try {
        const saved = JSON.parse(fs.readFileSync(path.join(folder, child.name, 'names.json'), 'utf8'))
        for (const { id } of founders) {
          const name = typeof saved?.[id] === 'string' ? saved[id].trim() : ''
          if (name && [...name].length <= nameLimit) names[id] = name
        }
      } catch { names = {} }
      return { name: child.name, names }
    })
    .sort((a, b) => a.name.localeCompare(b.name, 'ko', { numeric: true }))
}

/** 그 장면의 그림 파일. 개인 그림을 먼저 찾고, 없는 장면은 가까운 장면으로 대신합니다. */
function portrait({ id, pose, pack, customFolder, builtInFolder }) {
  const founder = founders.find(founder => founder.id === id)
  if (!founder || !poses.includes(pose)) return undefined
  const custom = pack ? path.join(customFolder, pack) : customFolder
  return [
    ...fallback[pose].map(name => path.join(custom, `${id}-${name}.png`)),
    path.join(custom, `${id}.png`),
    ...fallback[pose].map(name => path.join(builtInFolder, `${founder.character}-${name}.png`)),
  ].find(file => fs.existsSync(file))
}

module.exports = { listPacks, portrait }
