import fs from 'node:fs'
import path from 'node:path'
import { readState } from '../../core/state.js'
import { canRead } from '../../core/fs.js'
import { memoryDir } from '../../core/config.js'
import { loadRouter } from '../skills/index.js'
import { readProjects } from '../memory/index.js'

export const id = 'health'
export const title = '体检'

export function checksFor(app) {
  const state = readState()
  const checks = []

  if (state.modules.skills) {
    const { router, routes, repoSkills } = loadRouter(app)
    const onDisk = fs.readdirSync(router.dir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory() && fs.existsSync(path.join(router.dir, entry.name, 'SKILL.md')))
      .map((entry) => entry.name)
      .filter((name) => name !== 'you-may-need-index')
    const indexed = new Set(routes.map((route) => route.skill))
    const missingRows = onDisk.filter((name) => !indexed.has(name))
    checks.push({
      id: 'index-coverage',
      ok: missingRows.length === 0,
      label: 'INDEX 覆盖所有 skill 目录',
      detail: missingRows.length ? '缺行：' + missingRows.join('、') : onDisk.length + ' 个 skill 都有路由行',
    })
    const brokenSkills = repoSkills.filter((skill) => skill.missing)
    checks.push({
      id: 'skill-files',
      ok: brokenSkills.length === 0,
      label: '每个 skill 都有 SKILL.md',
      detail: brokenSkills.length ? '缺失：' + brokenSkills.map((skill) => skill.skill).join('、') : '全部存在',
    })
  }

  if (state.modules.memory) {
    const bank = memoryDir(app.userDir)
    const projects = readProjects(bank)
    const brokenProjects = projects.filter((project) => project.error)
    checks.push({
      id: 'project-index',
      ok: brokenProjects.length === 0,
      label: '每个项目都有 INDEX.md',
      detail: brokenProjects.length ? '缺失：' + brokenProjects.map((project) => project.slug).join('、') : projects.length + ' 个项目',
    })
    const stale = projects.filter((project) => project.freshness && project.freshness.state === 'stale')
    checks.push({
      id: 'memory-fresh',
      ok: stale.length === 0,
      label: '记忆不落后于项目',
      detail: stale.length ? '落后：' + stale.map((project) => project.slug).join('、') : '无过期项目',
    })
  }

  return checks
}

export function status(app) {
  return { ok: true, checks: checksFor(app) }
}

export async function run(app, verb) {
  if (!verb || verb === 'status') return status(app)
  return { ok: false, error: '未知动作：health ' + verb }
}
