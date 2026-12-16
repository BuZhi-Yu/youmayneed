/**
 * Host entry: assembles core + modules and registers the `/ymn` command.
 * No network access; writes only through explicit commands.
 */
import { readState, writeState } from './core/state.js'
import { resolveUserDir, DEFAULTS_DIR } from './core/config.js'
import { readCatalog } from './core/catalog.js'
import * as skills from './modules/skills/index.js'
import * as memory from './modules/memory/index.js'
import * as health from './modules/health/index.js'
import * as settings from './modules/settings/index.js'

export const inject = ['commands']

const MODULES = { skills, memory, health, settings }

function firstWord(input) {
  const match = /^(\S+)\s*([\s\S]*)$/.exec(input)
  if (!match) return { head: input, rest: '' }
  return { head: match[1], rest: match[2] }
}

function json(value) {
  return { kind: 'success', text: JSON.stringify(value) }
}

function fail(message) {
  return { kind: 'success', text: JSON.stringify({ ok: false, error: message }) }
}

async function statusPayload(app) {
  const state = readState()
  const modules = state.modules
  const skillsStatus = modules.skills ? await skills.status(app) : null
  const memoryStatus = modules.memory ? memory.status(app) : null
  const healthStatus = modules.health ? health.status(app) : null
  const settingsStatus = settings.status(app)
  const skillList = skillsStatus ? skillsStatus.skills : []
  const projects = memoryStatus ? memoryStatus.projects : []
  const router = settingsStatus.activeRouter
  return {
    ok: true,
    generatedAt: new Date().toISOString(),
    modules,
    userDir: app.userDir,
    defaultsDir: DEFAULTS_DIR,
    activeRouter: router,
    router: { id: router.id, label: router.label, dir: router.dir, writable: router.writable },
    counts: {
      skills: skillList.length,
      routes: skillsStatus ? skillsStatus.counts.routes : 0,
      catalog: skillsStatus ? skillsStatus.counts.catalog : 0,
      extra: skillsStatus ? skillsStatus.counts.extra : 0,
      projects: projects.length,
    },
    skills: skillList,
    projects,
    health: healthStatus ? healthStatus.checks : [],
    catalogError: skillsStatus ? skillsStatus.catalogError || '' : '',
    settings: settingsStatus,
  }
}

export function apply(ctx, config) {
  const cfg = config || {}
  ctx.commands.register({
    name: 'ymn',
    description: 'you-may-need：技能仓库 / 项目记忆 / 体检 / 设置',
    input: { hint: '[status | skills … | memory … | health | settings …]' },
    handler: async ({ agent, rawInput, signal }) => {
      let catalogCache = null
      const app = {
        ctx,
        agent,
        signal,
        config: cfg,
        userDir: resolveUserDir(cfg),
        catalog: async () => {
          if (!catalogCache) catalogCache = await readCatalog(ctx, agent, signal)
          return catalogCache
        },
      }

      async function dispatch(moduleId, verb, restRaw) {
        const state = readState()
        if (moduleId !== 'settings' && !state.modules[moduleId]) {
          return fail('模块 ' + moduleId + ' 已停用（/ymn settings module ' + moduleId + ' on）')
        }
        const module = MODULES[moduleId]
        const payload = await module.run(app, verb, restRaw)
        return json(payload)
      }

      try {
        const input = String(rawInput || '').trim() || 'status'
        const first = firstWord(input)

        if (first.head === 'status' || first.head === 'refresh') {
          return json(await statusPayload(app))
        }
        if (first.head === 'open') {
          return json(memory.openFile(app, first.rest.trim()))
        }
        if (first.head === 'probe' || first.head === 'import' || first.head === 'set-trigger') {
          return await dispatch('skills', first.head, first.rest)
        }
        if (first.head === 'global') {
          return await dispatch('settings', 'global', first.rest)
        }
        if (first.head === 'repo') {
          const value = first.rest.trim()
          if (value === 'on' || value === 'off') {
            const next = writeState({ modules: { skills: value === 'on' } })
            return json({ ok: true, modules: next.modules, note: 'repo 开关已映射为 skills 模块开关' })
          }
          return fail('用法：/ymn repo on|off（等价于 /ymn settings module skills on|off）')
        }
        if (MODULES[first.head]) {
          const inner = firstWord(first.rest)
          return await dispatch(first.head, inner.head, inner.rest)
        }
        return fail('用法：/ymn [status | skills … | memory … | health | settings … | open <相对路径>]')
      } catch (error) {
        return fail('执行失败：' + (error && error.message ? error.message : String(error)))
      }
    },
  })
}
