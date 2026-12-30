'use strict'
const path = require('node:path')
const { fork } = require('node:child_process')

/**
 * 자료를 다루는 일을 다른 프로세스에 맡깁니다.
 * Electron의 utilityProcess에서는 pdf.js가 브라우저로 잘못 알기 때문에 보통 Node로 켭니다.
 * @param message `{ job: 'scan', folder }` 또는 `{ job: 'sync', folder, sources }`
 */
function work(message, onProgress = () => {}) {
  const child = fork(path.join(__dirname, 'worker.js'), [], { env: { ...process.env, ELECTRON_RUN_AS_NODE: '1' }, execArgv: [], stdio: ['ignore', 'ignore', 'ignore', 'ipc'], windowsHide: true, serialization: 'advanced' })
  const done = new Promise((resolve, reject) => {
    child.on('message', ({ progress, error, result }) => {
      if (progress) onProgress(...progress)
      else if (error !== undefined) reject(new Error(error))
      else resolve(result)
    })
    child.on('error', reject)
    child.on('exit', () => reject(new Error('자료를 읽는 일이 중간에 멈췄어요.')))
  })
  const cancel = () => child.kill()
  done.then(cancel, cancel)
  child.send(message, error => { if (error) cancel() })
  return { done, cancel }
}

module.exports = { work }
