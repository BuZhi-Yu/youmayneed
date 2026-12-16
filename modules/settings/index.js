import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { readState, writeState } from '../../core/state.js'
import { canRead, readText } from '../../core/fs.js'
import { parseRoutes } from '../../core/markdown.js'
import { DEFAULTS_DIR, resolveRouter, routersDir } from '../../core/config.js'

export const id = 'settings'
export const title = '设置'
const MODULE_IDS = ['skills', 'memory', 'health', 'settings']

function globalPaths() {
  const dshHome = path.join(os.homedir(), '.dsh')
  return {
    dshHome,
    skillsDir: path.join(dshHome, 'skills'),
    routerDir: path.join(dshHome, 'skills', 'you-may-need-index'),
    indexLink: path.join(dshHome, 'you-may-need'),
  }
}

function globalStatus() {
  const paths = globalPaths()
  const routerInstalled = fs.existsSync(path.join(paths.routerDir, 'SKILL.md'))
  const indexReadable = fs.existsSync(path.join(paths.indexLink, 'INDEX.md'))
  return {
    ok: routerInstalled && indexReadable,
    routerInstalled,
    indexReadable,
    indexLink: paths.indexLink,
    skillsDir: paths.skillsDir,
  }
}

function installGlobal(app) {
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  const paths = globalPaths()
  const routerSource = path.join(DEFAULTS_DIR, 'you-may-need-index')
  if (!canRead(path.join(routerSource, 'SKILL.md'))) {
    return { ok: false, error: '默认技能集里找不到 you-may-need-index/SKILL.md' }
  }
  fs.mkdirSync(paths.skillsDir, { recursive: true })
  fs.rmSync(paths.routerDir, { recursive: true, force: true })
  fs.cpSync(routerSource, paths.routerDir, { recursive: true })

  const linkPath = paths.indexLink
  if (fs.existsSync(linkPath)) {
    if (!fs.existsSync(path.join(linkPath, 'INDEX.md'))) {
      return { ok: false, error: linkPath + ' 已存在，但不是指向路由仓库的链接；请先手动移走它。' }
    }
    try {
      fs.rmdirSync(linkPath)
    } catch (error) {
      return { ok: false, error: '无法替换已有链接：' + (error && error.message ? error.message : String(error)) }
    }
  }
  try {
    fs.symlinkSync(router.dir, linkPath, 'junction')
  } catch (error) {
    return { ok: false, error: 'router 已复制，但建不了 junction：' + (error && error.message ? error.message : String(error)) }
  }
  writeState({ globalLink: true })
  return { ok: true, global: globalStatus() }
}

function removeGlobal() {
  const paths = globalPaths()
  const state = readState()
  fs.rmSync(paths.routerDir, { recursive: true, force: true })
  if (state.globalLink === true) {
    if (fs.existsSync(paths.indexLink)) {
      try {
        fs.rmdirSync(paths.indexLink)
      } catch (error) {
        /* leave it; status will show */
      }
    }
    writeState({ globalLink: false })
  }
  return { ok: true, global: globalStatus() }
}

export function routerList(app) {
  const list = [{ id: 'default', label: '默认技能集', writable: false }]
  const base = routersDir(app.userDir)
  if (fs.existsSync(base)) {
    for (const entry of fs.readdirSync(base, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue
      if (!fs.existsSync(path.join(base, entry.name, 'INDEX.md'))) continue
      list.push({ id: entry.name, label: entry.name, writable: true })
    }
  }
  return list
}

export function status(app) {
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  return {
    ok: true,
    modules: state.modules,
    activeRouter: { id: router.id, label: router.label, dir: router.dir, writable: router.writable },
    routers: routerList(app),
    global: globalStatus(),
    userDir: app.userDir,
    defaultsDir: DEFAULTS_DIR,
  }
}

export async function run(app, verb, restRaw) {
  const rest = String(restRaw || '').trim()
  if (!verb || verb === 'status') return status(app)

  if (verb === 'module') {
    const parts = rest.split(/\s+/).filter(Boolean)
    const target = parts[0]
    const value = parts[1]
    if (!MODULE_IDS.includes(target)) return { ok: false, error: '模块名不对：' + target }
    if (target === 'settings') return { ok: false, error: 'settings 模块不能关闭' }
    if (value !== 'on' && value !== 'off') return { ok: false, error: '用法：/ymn settings module <模块> on|off' }
    const next = writeState({ modules: { [target]: value === 'on' } })
    return { ok: true, modules: next.modules }
  }

  if (verb === 'router') {
    if (!rest) return { ok: false, error: '用法：/ymn settings router <default|仓库名|路径>' }
    const router = resolveRouter(rest, app.userDir)
    if (rest !== 'default' && !canRead(path.join(router.dir, 'INDEX.md'))) {
      return { ok: false, error: '找不到路由仓库（需要 INDEX.md）：' + rest }
    }
    writeState({ activeRouter: rest })
    return { ok: true, activeRouter: { id: router.id, label: router.label, dir: router.dir, writable: router.writable } }
  }

  if (verb === 'routers') {
    return { ok: true, routers: routerList(app), activeRouter: resolveRouter(readState().activeRouter, app.userDir) }
  }

  if (verb === 'global') {
    if (rest === 'on') return installGlobal(app)
    if (rest === 'off') return removeGlobal()
    return { ok: true, global: globalStatus() }
  }

  if (verb === 'data') {
    const state = readState()
    const router = resolveRouter(state.activeRouter, app.userDir)
    return { ok: true, userDir: app.userDir, defaultsDir: DEFAULTS_DIR, activeRouter: router, memoryDir: path.join(app.userDir, 'memory-bank'), routersDir: routersDir(app.userDir) }
  }

  return { ok: false, error: '未知动作：settings ' + verb }
}
