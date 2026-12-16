import path from 'node:path'
import os from 'node:os'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))

export const PLUGIN_ROOT = path.resolve(HERE, '..')
export const DEFAULTS_DIR = path.join(PLUGIN_ROOT, 'modules', 'skills', 'defaults')

export function resolveUserDir(config) {
  const configured = config && (config.userDir || config.userDataDir)
  if (configured) return path.resolve(String(configured))
  if (process.env.YMN_USER_DIR) return path.resolve(process.env.YMN_USER_DIR)
  return path.join(PLUGIN_ROOT, 'user')
}

export function memoryDir(userDir) {
  return path.join(userDir, 'memory-bank')
}

export function routersDir(userDir) {
  return path.join(userDir, 'routers')
}

export function resolveRouter(id, userDir) {
  const value = String(id || 'default')
  if (value === 'default') {
    return { id: 'default', label: '默认技能集', dir: DEFAULTS_DIR, writable: false }
  }
  const dir = path.isAbsolute(value) ? value : path.join(routersDir(userDir), value)
  return {
    id: value,
    label: path.isAbsolute(value) ? path.basename(value) : value,
    dir,
    writable: true,
  }
}
