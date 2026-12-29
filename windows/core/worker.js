'use strict'
// 자료를 바꾸는 일은 따로 돌려, 큰 문서나 깨진 문서가 화면을 멈추지 않게 합니다. (work.js가 켭니다)
const { scan, sync } = require('./references')

const reply = message => { if (process.connected) process.send(message) }

process.once('message', async ({ job, folder, sources }) => {
  try {
    if (job === 'scan') {
      const contents = scan(folder)
      reply({ result: contents && { readable: contents.readable.size, unreadable: contents.unreadable.length, examples: contents.unreadable.slice(0, 20), isCut: contents.isCut } })
    } else reply({ result: await sync(folder, sources, (done, total) => reply({ progress: [done, total] })) })
  } catch (error) { reply({ error: error.message }) }
})
process.once('disconnect', () => process.exit()) // 앱이 꺼지면 함께 끝냄
