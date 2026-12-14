/**
 * Host half: reads the local you-may-need repository and DSH's skill catalog,
 * and registers the `/ymn` command. No network access.
 */
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { execFile } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const MAX_FILE_CHARS = 20000
const STATE_FILE = path.join(os.homedir(), '.dsh', 'you-may-need-dashboard.json')

function readState() {
  try {
    const parsed = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'))
    return parsed && typeof parsed === 'object' ? parsed : { repoEnabled: true, globalLink: false }
  } catch (error) {
    return { repoEnabled: true, globalLink: false }
  }
}

function writeState(patch) {
  const next = Object.assign({ repoEnabled: true, globalLink: false }, readState(), patch)
  fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true })
  fs.writeFileSync(STATE_FILE, JSON.stringify(next, null, 2), 'utf8')
  return next
}

function globalPaths() {
  const dshHome = path.join(os.homedir(), '.dsh')
  return {
    dshHome,
    skillsDir: path.join(dshHome, 'skills'),
    routerDir: path.join(dshHome, 'skills', 'you-may-need-index'),
    indexLink: path.join(dshHome, 'you-may-need'),
  }
}

// Windows 的 junction 在 Node 里不一定算 isSymbolicLink()（readlink 也可能 EINVAL）。
// 判断标准改成：通过这个路径能不能读到仓库的 INDEX.md。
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

function installGlobal(repo) {
  const paths = globalPaths()
  const routerSource = path.join(repo, 'you-may-need-index')
  if (!fs.existsSync(path.join(routerSource, 'SKILL.md'))) {
    return { ok: false, error: '仓库里找不到 you-may-need-index/SKILL.md：' + routerSource }
  }
  fs.mkdirSync(paths.skillsDir, { recursive: true })
  fs.rmSync(paths.routerDir, { recursive: true, force: true })
  fs.cpSync(routerSource, paths.routerDir, { recursive: true })

  const linkPath = paths.indexLink
  if (fs.existsSync(linkPath)) {
    if (!fs.existsSync(path.join(linkPath, 'INDEX.md'))) {
      return { ok: false, error: linkPath + ' 已存在，但不是指向仓库的链接；请先手动移走它。' }
    }
    try {
      fs.rmdirSync(linkPath)
    } catch (error) {
      return { ok: false, error: '无法替换已有链接：' + (error && error.message ? error.message : String(error)) }
    }
  }
  try {
    fs.symlinkSync(repo, linkPath, 'junction')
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
  // 只删插件自己建的 junction（状态文件里标记过），避免误删用户的真实目录。
  if (state.globalLink === true) {
    if (fs.existsSync(paths.indexLink)) {
      try {
        fs.rmdirSync(paths.indexLink)
      } catch (error) {
        /* 删不掉就保留，状态里会显示 */
      }
    }
    writeState({ globalLink: false })
  }
  return { ok: true, global: globalStatus() }
}

export const inject = ['commands']

function canRead(file) {
  try {
    fs.accessSync(file, fs.constants.R_OK)
    return true
  } catch {
    return false
  }
}

function resolveRepo(configured) {
  const candidates = []
  if (configured) candidates.push(configured)
  if (process.env.YMN_REPO) candidates.push(process.env.YMN_REPO)
  // The bundle normally lives at <repo>/plugin/, so its parent is the repo.
  candidates.push(path.resolve(HERE, '..'))
  candidates.push(path.join(os.homedir(), 'you-may-need'))
  for (const candidate of candidates) {
    if (candidate && canRead(path.join(candidate, 'INDEX.md'))) return candidate
  }
  return candidates[0]
}

function readText(file) {
  return fs.readFileSync(file, 'utf8')
}

function lineCount(text) {
  return text.split(/\r?\n/).length
}

/** Parse the routing table out of INDEX.md. */
function parseRoutes(text) {
  const lines = text.split(/\r?\n/)
  const rows = []
  let header = -1
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].trimStart().startsWith('| 触发场景')) {
      header = i
      break
    }
  }
  if (header < 0) return rows
  for (let i = header + 1; i < lines.length; i++) {
    const line = lines[i].trim()
    if (!line.startsWith('|')) break
    if (/^\|[\s:\-|]+\|$/.test(line)) continue
    const cells = line.replace(/^\|/, '').replace(/\|$/, '').split('|').map((cell) => cell.trim())
    if (cells.length < 5) continue
    rows.push({
      trigger: cells[0],
      skill: cells[1].replace(/`/g, '').replace(/\/$/, ''),
      oneLine: cells[2],
      entry: cells[3].replace(/`/g, ''),
      notFor: cells[4],
    })
  }
  return rows
}

/** Minimal YAML frontmatter reader: flat keys, plus nested metadata.* keys. */
function parseFrontmatter(text) {
  const match = /^---\r?\n([\s\S]*?)\r?\n---/.exec(text)
  const out = {}
  if (!match) return out
  for (const line of match[1].split(/\r?\n/)) {
    const kv = /^\s*([A-Za-z_][\w.-]*)\s*:\s*(.*)$/.exec(line)
    if (!kv) continue
    const value = kv[2].trim().replace(/^["']/, '').replace(/["']$/, '')
    if (/^\s{2,}/.test(line)) out['metadata.' + kv[1]] = value
    else out[kv[1]] = value
  }
  return out
}

/** Numbered items under a `## <heading>` section. */
function sectionItems(text, heading) {
  const lines = text.split(/\r?\n/)
  const items = []
  let inside = false
  for (const line of lines) {
    if (/^##\s/.test(line)) {
      if (inside) break
      inside = line.replace(/^##\s*/, '').trim().startsWith(heading)
      continue
    }
    if (!inside) continue
    const numbered = /^\s*\d+\.\s+(.*)$/.exec(line)
    if (numbered) items.push(numbered[1].trim())
  }
  return items
}

function bulletFields(text) {
  const fields = {}
  for (const match of text.matchAll(/^-\s+\*\*(.+?)\*\*\s*[:：]\s*(.*)$/gm)) {
    fields[match[1].trim()] = match[2].trim()
  }
  return fields
}

function readLocalMap(bank) {
  const file = path.join(bank, '.local.json')
  if (!canRead(file)) return {}
  try {
    return JSON.parse(readText(file))
  } catch {
    return {}
  }
}

function ignored(relative, patterns) {
  return patterns.some((pattern) => relative.toLowerCase().endsWith(pattern.replace(/\*/g, '').toLowerCase()) ||
    new RegExp('^' + pattern.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*') + '$', 'i').test(relative))
}

/** Newest non-ignored file mtime under a project path. */
function newestMtime(projectPath, patterns) {
  let newest = 0
  const stack = [projectPath]
  while (stack.length) {
    const current = stack.pop()
    let entries
    try {
      entries = fs.readdirSync(current, { withFileTypes: true })
    } catch {
      continue
    }
    for (const entry of entries) {
      const full = path.join(current, entry.name)
      if (entry.isDirectory()) {
        const rel = path.relative(projectPath, full)
        if (ignored(rel, patterns)) continue
        stack.push(full)
      } else if (entry.isFile()) {
        const rel = path.relative(projectPath, full).replace(/\\/g, '/')
        if (ignored(rel, patterns)) continue
        try {
          const stat = fs.statSync(full)
          if (stat.mtimeMs > newest) newest = stat.mtimeMs
        } catch {
          /* skip */
        }
      }
    }
  }
  return newest
}

function readSkills(repo, routes) {
  const skills = []
  for (const route of routes) {
    const dir = path.join(repo, route.skill)
    const file = path.join(dir, 'SKILL.md')
    if (!canRead(file)) {
      skills.push({ ...route, missing: true })
      continue
    }
    const text = readText(file)
    const meta = parseFrontmatter(text)
    skills.push({
      ...route,
      version: meta['metadata.version'] || meta.version || '',
      updated: meta['metadata.updated'] || meta.updated || '',
      lines: lineCount(text),
    })
  }
  return skills
}

function readProjects(repo) {
  const bank = path.join(repo, 'memory-bank')
  if (!canRead(bank)) return []
  const map = readLocalMap(bank)
  const projects = []
  for (const entry of fs.readdirSync(bank, { withFileTypes: true })) {
    if (!entry.isDirectory() || entry.name === '_general') continue
    const dir = path.join(bank, entry.name)
    const indexPath = path.join(dir, 'INDEX.md')
    if (!canRead(indexPath)) {
      projects.push({ slug: entry.name, error: '缺少 INDEX.md' })
      continue
    }
    const text = readText(indexPath)
    const fields = bulletFields(text)
    const files = fs.readdirSync(dir)
      .filter((name) => name.endsWith('.md'))
      .sort()
      .map((name) => ({ name, lines: lineCount(readText(path.join(dir, name))) }))

    let freshness = { state: 'unmapped' }
    const mapping = map[entry.name]
    if (mapping && mapping.path && fs.existsSync(mapping.path)) {
      const patterns = Array.isArray(mapping.ignore) ? mapping.ignore : []
      const newest = newestMtime(mapping.path, patterns)
      const indexTime = fs.statSync(indexPath).mtimeMs
      if (newest > indexTime + 60000) {
        freshness = { state: 'stale', behindMinutes: Math.round((newest - indexTime) / 60000) }
      } else {
        freshness = { state: 'fresh' }
      }
    }

    projects.push({
      slug: entry.name,
      title: fields['项目'] || entry.name,
      oneLine: fields['一句话'] || '',
      status: fields['状态'] || '',
      stack: fields['技术栈'] || '',
      nextSteps: sectionItems(text, '下一步'),
      files,
      freshness,
    })
  }
  return projects
}

function readHealth(repo, routes, skills, projects) {
  const checks = []

  const onDisk = fs.readdirSync(repo, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && fs.existsSync(path.join(repo, entry.name, 'SKILL.md')))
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

  const brokenSkills = skills.filter((skill) => skill.missing)
  checks.push({
    id: 'skill-files',
    ok: brokenSkills.length === 0,
    label: '每个 skill 都有 SKILL.md',
    detail: brokenSkills.length ? '缺失：' + brokenSkills.map((skill) => skill.skill).join('、') : '全部存在',
  })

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

  return checks
}

/** DSH 已经发现的技能（用户级目录、自定义目录、内置 provider 都在里面）。 */
async function readCatalog(ctx, agent, signal) {
  // ctx.get() 是“可选取服务”；属性访问需要注入。两条都试，避免依赖注入声明。
  let skills
  try {
    skills = ctx.get ? ctx.get('skills') : undefined
  } catch (error) {
    skills = undefined
  }
  if ((!skills || typeof skills.list !== 'function')) {
    try {
      skills = ctx.skills
    } catch (error) {
      skills = undefined
    }
  }
  if (!skills || typeof skills.list !== 'function') {
    return { items: [], error: 'skills 服务不可用（ctx.get("skills") 与 ctx.skills 都拿不到）' }
  }

  let cwd
  try {
    let wd
    try {
      wd = ctx.get ? ctx.get('workingDirectory') : undefined
    } catch (error) {
      wd = undefined
    }
    if (!wd) {
      try {
        wd = ctx.workingDirectory
      } catch (error) {
        wd = undefined
      }
    }
    if (wd && agent && typeof wd.ensure === 'function') cwd = await wd.ensure(agent, signal)
  } catch (error) {
    /* 拿不到就交给 registry 默认行为 */
  }

  try {
    const summaries = await skills.list({ cwd, signal, scope: agent })
    return {
      items: (summaries || []).map((summary) => ({
        name: summary.name,
        description: summary.description || '',
        path: summary.path || '',
        modelInvocable: summary.modelInvocable !== false,
      })),
      error: '',
    }
  } catch (error) {
    return { items: [], error: 'skills.list 失败：' + (error && error.message ? error.message : String(error)) }
  }
}

/** 仓库里的路由技能 + DSH 目录里的技能，按名字合并。 */
/** 额外来源：config.repos 里的仓库 + config.skillDirs 里的裸 skill 目录。 */
function readExtras(config) {
  const out = []
  const seen = new Set()
  const take = (value) => {
    const key = String(value || '').toLowerCase()
    if (!key || seen.has(key)) return false
    seen.add(key)
    return true
  }

  const repos = Array.isArray(config && config.repos) ? config.repos : []
  for (const entry of repos) {
    const target = typeof entry === 'string' ? entry : (entry && (entry.path || entry.repoPath))
    if (!target) continue
    const label = (entry && entry.label) || path.basename(String(target))
    const indexPath = path.join(target, 'INDEX.md')
    if (!canRead(indexPath)) continue
    for (const route of parseRoutes(readText(indexPath))) {
      if (!take(route.skill)) continue
      const file = path.join(target, route.skill, 'SKILL.md')
      if (canRead(file)) {
        const text = readText(file)
        const meta = parseFrontmatter(text)
        out.push({
          skill: route.skill,
          trigger: route.trigger,
          oneLine: route.oneLine,
          notFor: route.notFor,
          entry: route.entry,
          version: meta['metadata.version'] || meta.version || '',
          updated: meta['metadata.updated'] || meta.updated || '',
          lines: lineCount(text),
          missing: false,
          group: label,
        })
      } else {
        out.push({ skill: route.skill, trigger: route.trigger, oneLine: route.oneLine, notFor: route.notFor, entry: route.entry, missing: true, group: label })
      }
    }
  }

  const dirs = Array.isArray(config && config.skillDirs) ? config.skillDirs : []
  for (const rawDir of dirs) {
    const dir = typeof rawDir === 'string' ? rawDir : (rawDir && rawDir.path)
    if (!dir) continue
    let entries
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true })
    } catch (error) {
      continue
    }
    const group = path.basename(String(dir).replace(/[\\/]+$/, '')) || 'skillDirs'
    const add = (skillFile, fallbackName) => {
      let text
      try {
        text = readText(skillFile)
      } catch (error) {
        return
      }
      const meta = parseFrontmatter(text)
      const name = meta.name || fallbackName
      if (!name || !take(name)) return
      out.push({
        skill: name,
        trigger: meta.description || '',
        oneLine: meta.description || '',
        notFor: '',
        entry: skillFile,
        version: meta['metadata.version'] || meta.version || '',
        updated: meta['metadata.updated'] || meta.updated || '',
        lines: lineCount(text),
        missing: false,
        group,
      })
    }
    for (const ent of entries) {
      if (ent.isDirectory()) {
        const skillFile = path.join(dir, ent.name, 'SKILL.md')
        if (canRead(skillFile)) add(skillFile, ent.name)
      } else if (ent.isFile() && ent.name.endsWith('.md') && ent.name !== 'SKILL.md') {
        add(path.join(dir, ent.name), ent.name.replace(/\.md$/i, ''))
      }
    }
  }
  return out
}

function mergeSkills(repoSkills, catalog, extras) {
  const index = new Map()
  const merged = []
  const add = (skill, source, inRoutes) => {
    const key = String(skill.skill || '').toLowerCase()
    if (!key || index.has(key)) return
    merged.push({
      skill: skill.skill,
      trigger: skill.trigger || '',
      oneLine: skill.oneLine || '',
      notFor: skill.notFor || '',
      entry: skill.entry || '',
      version: skill.version || '',
      updated: skill.updated || '',
      lines: skill.lines || 0,
      missing: Boolean(skill.missing),
      source,
      inRoutes,
      installed: false,
      modelInvocable: true,
      group: skill.group || '',
    })
    index.set(key, merged.length - 1)
  }
  for (const skill of repoSkills) add(skill, 'repo', true)
  for (const skill of (extras || [])) add(skill, 'extra', true)
  for (const item of catalog || []) {
    const key = String(item.name || '').toLowerCase()
    if (!key) continue
    const at = index.get(key)
    if (at !== undefined) {
      merged[at].installed = true
      merged[at].modelInvocable = item.modelInvocable
      if (!merged[at].oneLine) merged[at].oneLine = item.description
      continue
    }
    merged.push({
      skill: item.name,
      trigger: item.description,
      oneLine: item.description,
      notFor: '',
      entry: item.path || '',
      version: '',
      updated: '',
      lines: 0,
      missing: false,
      source: 'catalog',
      inRoutes: false,
      installed: true,
      modelInvocable: item.modelInvocable,
      group: '',
    })
  }
  return merged
}

function buildStatus(repo, catalog, extra, config) {
  const indexPath = path.join(repo, 'INDEX.md')
  if (!canRead(indexPath)) {
    return { ok: false, repo, error: '找不到 ' + indexPath }
  }
  const routes = parseRoutes(readText(indexPath))
  const items = (catalog && catalog.items) || []
  const extras = readExtras(config)
  const repoSkills = readSkills(repo, routes)
  const skills = mergeSkills(repoSkills, items, extras)
  const projects = readProjects(repo)
  return Object.assign({
    ok: true,
    repo,
    generatedAt: new Date().toISOString(),
    counts: {
      skills: skills.length,
      projects: projects.length,
      routes: routes.length,
      catalog: items.length,
      extra: extras.length,
    },
    catalogError: (catalog && catalog.error) || '',
    skills,
    projects,
    health: readHealth(repo, routes, repoSkills, projects),
  }, extra || {})
}

/** 仓库被关掉时：只显示 DSH 目录里的技能，不读仓库任何文件。 */
function buildCatalogOnlyStatus(repo, catalog, extra) {
  const items = (catalog && catalog.items) || []
  const skills = mergeSkills([], items)
  return Object.assign({
    ok: true,
    repo,
    repoEnabled: false,
    generatedAt: new Date().toISOString(),
    counts: { skills: skills.length, projects: 0, routes: 0, catalog: items.length },
    catalogError: (catalog && catalog.error) || '',
    skills,
    projects: [],
    health: [],
  }, extra || {})
}

function readRepoFile(repo, relative) {  const target = path.resolve(repo, relative)
  const normalized = target.replace(/\\/g, '/').toLowerCase()
  const root = repo.replace(/\\/g, '/').toLowerCase()
  if (!normalized.startsWith(root + '/')) return { ok: false, error: '只能读仓库内的文件：' + relative }
  if (!canRead(target)) return { ok: false, error: '读不到：' + relative }
  const text = readText(target)
  return {
    ok: true,
    path: relative,
    truncated: text.length > MAX_FILE_CHARS,
    text: text.slice(0, MAX_FILE_CHARS),
  }
}

// Import bridge: delegates to the repository's scripts/import-skill.ps1.
function normalizeSource(input) {
  const cleaned = String(input || '').trim().replace(/^["']|["']$/g, '')
  if (/[\\/]SKILL\.md$/i.test(cleaned)) return path.dirname(cleaned)
  return cleaned
}

function runPowerShell(repo, scriptName, args, timeoutMs) {
  return new Promise((resolve) => {
    const scriptPath = path.join(repo, 'scripts', scriptName)
    if (!fs.existsSync(scriptPath)) {
      resolve({ code: 1, stdout: '', stderr: '', message: '找不到脚本：' + scriptPath })
      return
    }
    const exe = process.platform === 'win32' ? 'powershell.exe' : 'pwsh'
    try {
      execFile(exe, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath, ...args],
        { timeout: timeoutMs || 180000, maxBuffer: 4 * 1024 * 1024, windowsHide: true },
        (error, stdout, stderr) => {
          const code = error && typeof error.code === 'number' ? error.code : (error ? 1 : 0)
          resolve({
            code,
            stdout: String(stdout || ''),
            stderr: String(stderr || ''),
            message: error && error.message ? error.message : '',
          })
        })
    } catch (error) {
      resolve({
        code: 1,
        stdout: '',
        stderr: '',
        message: '无法启动 PowerShell（' + (error && error.message ? error.message : String(error)) + '）',
      })
    }
  })
}

function runImportScript(repo, args, timeoutMs) {
  return runPowerShell(repo, 'import-skill.ps1', args, timeoutMs)
}

/** 纯函数：改写 INDEX.md 文本里某个 skill 的路由行。 */
export function setRouteRow(text, request) {
  const skill = String((request && request.skill) || '').trim()
  const trigger = String((request && request.trigger) || '').trim()
  const oneLine = String((request && request.oneLine) || '').trim()
  const notFor = String((request && request.notFor) || '').trim()
  if (!skill || !trigger || !oneLine || !notFor) {
    return { ok: false, error: 'skill / trigger / oneLine / notFor 都不能为空' }
  }
  if (!text.includes('| 触发场景')) return { ok: false, error: 'INDEX.md 里没有路由表' }
  const lines = text.split(/\r?\n/)
  let header = -1
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].trimStart().startsWith('| 触发场景')) {
      header = i
      break
    }
  }
  if (header < 0) return { ok: false, error: 'INDEX.md 里没有路由表' }
  const clean = (value) => String(value).replace(/[\r\n]+/g, ' ').replace(/\|/g, '｜').trim()
  for (let i = header + 1; i < lines.length; i++) {
    const raw = lines[i].trim()
    if (!raw.startsWith('|')) break
    if (/^\|[\s:\-|]+\|$/.test(raw)) continue
    const cells = raw.replace(/^\|/, '').replace(/\|$/, '').split('|').map((cell) => cell.trim())
    if (cells.length < 5) continue
    const name = cells[1].replace(/`/g, '').replace(/\/$/, '')
    if (name !== skill) continue
    lines[i] = '| ' + clean(trigger) + ' | `' + skill + '/` | ' + clean(oneLine) + ' | ' + cells[3] + ' | ' + clean(notFor) + ' |'
    return { ok: true, text: lines.join('\r\n') }
  }
  return { ok: false, error: 'INDEX.md 里没有 ' + skill + ' 的路由行' }
}

/** 改 INDEX.md 里某个 skill 的路由行（触发词/一句话/边界），再同步生成块并自检。 */
async function setRoute(repo, request) {
  const skill = String((request && request.skill) || '').trim()
  const trigger = String((request && request.trigger) || '').trim()
  const oneLine = String((request && request.oneLine) || '').trim()
  const notFor = String((request && request.notFor) || '').trim()
  if (!skill || !trigger || !oneLine || !notFor) {
    return { ok: false, error: 'skill / trigger / oneLine / notFor 都不能为空' }
  }
  const indexPath = path.join(repo, 'INDEX.md')
  if (!canRead(indexPath)) return { ok: false, error: '找不到 ' + indexPath }
  const rewritten = setRouteRow(readText(indexPath), { skill, trigger, oneLine, notFor })
  if (!rewritten.ok) return rewritten
  fs.writeFileSync(indexPath, rewritten.text, 'utf8')

  const sync = await runPowerShell(repo, 'sync-docs.ps1', [])
  const verify = await runPowerShell(repo, 'verify.ps1', [])
  return {
    ok: verify.code === 0,
    skill,
    trigger,
    oneLine,
    notFor,
    syncCode: sync.code,
    verifyCode: verify.code,
    verifyOutput: (verify.stdout + '\n' + verify.stderr).trim().slice(-4000),
  }
}

function parseJsonOutput(result) {
  const lines = result.stdout.split(/\r?\n/).map((line) => line.trim()).filter(Boolean)
  for (let i = lines.length - 1; i >= 0; i--) {
    if (!lines[i].startsWith('{')) continue
    try {
      return JSON.parse(lines[i])
    } catch (error) {
      /* 继续往上找 */
    }
  }
  return null
}

export function apply(ctx, config) {
  const repo = resolveRepo(config && config.repoPath)
  const settings = config || {}

  ctx.commands.register({
    name: 'ymn',
    description: 'you-may-need：查看技能路由、项目记忆与仓库健康',
    input: { hint: '[status|refresh|open <相对路径>|probe <目录>|import <json>|set-trigger <json>|repo on|off|global on|off]' },
    handler: async ({ agent, rawInput, signal }) => {
      const input = String(rawInput || '').trim()
      const parts = input.split(/\s+/).filter(Boolean)
      const sub = parts[0] || 'status'
      try {
        if (sub === 'status' || sub === 'refresh') {
          const state = readState()
          const catalog = await readCatalog(ctx, agent, signal)
          const extra = { repoEnabled: state.repoEnabled !== false, global: globalStatus() }
          const payload = extra.repoEnabled
            ? buildStatus(repo, catalog, extra, settings)
            : buildCatalogOnlyStatus(repo, catalog, extra)
          return { kind: 'success', text: JSON.stringify(payload) }
        }
        if (sub === 'repo') {
          const value = parts[1] || ''
          if (value !== 'on' && value !== 'off') {
            const state = readState()
            return { kind: 'success', text: JSON.stringify({ ok: true, repoEnabled: state.repoEnabled !== false }) }
          }
          const state = writeState({ repoEnabled: value === 'on' })
          return { kind: 'success', text: JSON.stringify({ ok: true, repoEnabled: state.repoEnabled }) }
        }
        if (sub === 'global') {
          const value = parts[1] || ''
          if (value === 'on') return { kind: 'success', text: JSON.stringify(installGlobal(repo)) }
          if (value === 'off') return { kind: 'success', text: JSON.stringify(removeGlobal()) }
          return { kind: 'success', text: JSON.stringify({ ok: true, global: globalStatus() }) }
        }
        if (sub === 'open') {
          const relative = input.slice('open'.length).trim()
          if (!relative) return { kind: 'error', text: '用法：/ymn open <相对路径>' }
          return { kind: 'success', text: JSON.stringify(readRepoFile(repo, relative)) }
        }
        if (sub === 'probe') {
          const raw = input.slice('probe'.length).trim()
          if (!raw) return { kind: 'error', text: '用法：/ymn probe <技能目录>' }
          const result = await runImportScript(repo, ['-Probe', '-Source', normalizeSource(raw)])
          const payload = parseJsonOutput(result)
          return {
            kind: 'success',
            text: JSON.stringify(payload || {
              ok: false,
              error: result.stderr.trim() || result.message || ('脚本退出码 ' + result.code),
            }),
          }
        }
        if (sub === 'import') {
          const rest = input.slice('import'.length).trim()
          let request
          try {
            request = JSON.parse(rest)
          } catch (error) {
            return { kind: 'error', text: '用法：/ymn import {"source":"...","trigger":"...","oneLine":"...","notFor":"..."}' }
          }
          if (!request || !request.source) return { kind: 'error', text: '缺少 source' }
          const args = ['-Json', '-Source', normalizeSource(request.source)]
          if (request.name) args.push('-Name', String(request.name))
          const map = [['trigger', '-Trigger'], ['oneLine', '-OneLine'], ['notFor', '-NotFor'], ['upstream', '-Upstream'], ['license', '-License']]
          for (const pair of map) {
            if (request[pair[0]]) args.push(pair[1], String(request[pair[0]]))
          }
          if (request.install) args.push('-Install')
          if (request.force) args.push('-Force')
          const result = await runImportScript(repo, args)
          const payload = parseJsonOutput(result)
          return {
            kind: 'success',
            text: JSON.stringify(payload || {
              ok: false,
              error: result.stderr.trim() || result.message || ('脚本退出码 ' + result.code),
            }),
          }
        }
        if (sub === 'set-trigger') {
          const rest = input.slice('set-trigger'.length).trim()
          let request
          try {
            request = JSON.parse(rest)
          } catch (error) {
            return { kind: 'error', text: '用法：/ymn set-trigger {"skill":"...","trigger":"...","oneLine":"...","notFor":"..."}' }
          }
          const result = await setRoute(repo, request)
          return { kind: 'success', text: JSON.stringify(result) }
        }
        return { kind: 'error', text: '用法：/ymn [status|refresh|open <相对路径>|probe <目录>|import <json>|set-trigger <json>|repo on|off|global on|off]' }
      } catch (error) {
        return { kind: 'error', text: '读取失败：' + (error && error.message ? error.message : String(error)) }
      }
    },
  })
}
