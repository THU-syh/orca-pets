import { execFile } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { access, constants } from 'node:fs/promises'
import { promisify } from 'node:util'

const run = promisify(execFile)
const app = fileURLToPath(new URL('./Orca%20Pets.app', import.meta.url))
const signal = action => run('/usr/bin/notifyutil', ['-p', 'local.orcapets.desktop.' + action], { timeout: 2000 })

export function connect(orca, notify, launch) {
  orca.events.on('agent.status.changed', async () => {
    await notify('refresh')
  })
  orca.commands.register('pet.open', async () => {
    await launch()
    await notify('menu')
    return '桌宠已打开'
  })
}

export default function activate(orca) {
  connect(orca, signal, async () => {
    if (process.platform !== 'darwin') throw new Error('Orca Pets 需要 macOS')
    await access(app + '/Contents/MacOS/OrcaPets', constants.X_OK)
    await run('/usr/bin/open', ['-g', app], { timeout: 4000 })
    await new Promise(resolve => setTimeout(resolve, 500))
  })
}
