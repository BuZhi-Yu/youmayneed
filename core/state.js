import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'

export const STATE_FILE = path.join(os.homedir(), '.dsh', 'you-may-need-dashboard.json')

export const DEFAULT_MODULES = { skills: true, memory: true, health: true, settings: true }

export function readState() {
  let parsed = {}
  try {
    parsed = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'))
  } catch (error) {
    parsed = {}
  }
  const stored = parsed && typeof parsed.modules === 'object' && parsed.modules ? parsed.modules : {}
  const modules = Object.assign({}, DEFAULT_MODULES, stored)
  modules.settings = true
  return {
    modules,
    activeRouter: typeof parsed.activeRouter === 'string' && parsed.activeRouter ? parsed.activeRouter : 'default',
    globalLink: parsed.globalLink === true,
  }
}

export function writeState(patch) {
  const current = readState()
  const next = Object.assign({}, current, patch || {})
  if (patch && patch.modules && typeof patch.modules === 'object') {
    next.modules = Object.assign({}, current.modules, patch.modules)
  }
  next.modules = Object.assign({}, DEFAULT_MODULES, next.modules || {})
  next.modules.settings = true
  fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true })
  fs.writeFileSync(STATE_FILE, JSON.stringify(next, null, 2), 'utf8')
  return next
}
