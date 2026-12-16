import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { canRead, readText, isDir, listDirs } from '../../core/fs.js'
import {
  parseRoutes,
  parseFrontmatter,
  lineCount,
  setRouteRow,
  appendRouteRow,
  renderIndex,
} from '../../core/markdown.js'
import { readState, writeState } from '../../core/state.js'
import { DEFAULTS_DIR, resolveRouter, routersDir } from '../../core/config.js'

export const id = 'skills'
export const title = '技能仓库'

function readRouteSkills(dir, routes) {
  const skills = []
  for (const route of routes) {
    const folder = path.join(dir, route.skill)
    const file = path.join(folder, 'SKILL.md')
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

export function loadRouter(app) {
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  const indexPath = path.join(router.dir, 'INDEX.md')
  const indexText = canRead(indexPath) ? readText(indexPath) : ''
  const routes = parseRoutes(indexText)
  return { router, routes, repoSkills: readRouteSkills(router.dir, routes), indexText }
}

export function readExtras(config) {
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
      const folder = path.join(target, route.skill)
      const file = path.join(folder, 'SKILL.md')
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
          sourcePath: folder,
          sourceKind: 'dir',
        })
      } else {
        out.push({
          skill: route.skill,
          trigger: route.trigger,
          oneLine: route.oneLine,
          notFor: route.notFor,
          entry: route.entry,
          missing: true,
          group: label,
          sourcePath: folder,
          sourceKind: 'dir',
        })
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
    const add = (skillFile, fallbackName, kind) => {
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
        sourcePath: kind === 'file' ? skillFile : path.dirname(skillFile),
        sourceKind: kind,
      })
    }
    for (const entry of entries) {
      if (entry.isDirectory()) {
        const skillFile = path.join(dir, entry.name, 'SKILL.md')
        if (canRead(skillFile)) add(skillFile, entry.name, 'dir')
      } else if (entry.isFile() && entry.name.endsWith('.md') && entry.name !== 'SKILL.md') {
        add(path.join(dir, entry.name), entry.name.replace(/\.md$/i, ''), 'file')
      }
    }
  }
  return out
}

export function mergeSkills(repoSkills, catalogItems, extras) {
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
  for (const skill of extras || []) add(skill, 'extra', true)
  for (const item of catalogItems || []) {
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

export async function status(app) {
  const { router, routes, repoSkills } = loadRouter(app)
  const extras = readExtras(app.config)
  const catalog = await app.catalog()
  const skills = mergeSkills(repoSkills, catalog.items, extras)
  return {
    ok: true,
    router: { id: router.id, label: router.label, dir: router.dir, writable: router.writable },
    counts: {
      skills: skills.length,
      routes: routes.length,
      catalog: catalog.items.length,
      extra: extras.length,
    },
    skills,
    catalogError: catalog.error || '',
  }
}

export function normalizeSource(input) {
  const cleaned = String(input || '').trim().replace(/^["']|["']$/g, '')
  if (/[\\/]SKILL\.md$/i.test(cleaned)) return path.dirname(cleaned)
  return cleaned
}

function maskedPath(source) {
  return path.isAbsolute(source) ? '<local>/' + path.basename(source) : source
}

function dirSize(dir) {
  let total = 0
  const stack = [dir]
  while (stack.length) {
    const current = stack.pop()
    let entries
    try {
      entries = fs.readdirSync(current, { withFileTypes: true })
    } catch (error) {
      continue
    }
    for (const entry of entries) {
      const full = path.join(current, entry.name)
      if (entry.isDirectory()) stack.push(full)
      else {
        try {
          total += fs.statSync(full).size
        } catch (error) {
          /* skip */
        }
      }
    }
  }
  return total
}

function inspectSource(source) {
  const cleaned = normalizeSource(source)
  if (!cleaned) return { ok: false, error: '没有给来源路径' }
  let stat
  try {
    stat = fs.statSync(cleaned)
  } catch (error) {
    return { ok: false, error: '来源不存在：' + cleaned }
  }
  let folder = null
  let file = null
  let bundle = false
  let baseName = ''
  if (stat.isDirectory()) {
    const skillFile = path.join(cleaned, 'SKILL.md')
    if (!canRead(skillFile)) return { ok: false, error: '来源不是 skill：目录里没有 SKILL.md：' + cleaned }
    bundle = true
    folder = cleaned
    file = skillFile
    baseName = path.basename(cleaned)
  } else if (stat.isFile() && /\.md$/i.test(cleaned)) {
    file = cleaned
    baseName = path.basename(cleaned).replace(/\.md$/i, '')
  } else {
    return { ok: false, error: '来源不是 skill：必须是含 SKILL.md 的目录，或一个 .md 文件：' + cleaned }
  }
  const text = readText(file)
  const front = parseFrontmatter(text)
  if (!front.name || !front.description) {
    return { ok: false, error: '来源 SKILL.md 缺少 frontmatter 字段 name/description' }
  }
  const frontName = front.name
  const name = /^[a-z0-9]+(-[a-z0-9]+)*$/.test(frontName) ? frontName : baseName
  return {
    ok: true,
    folder,
    file,
    bundle,
    baseName,
    front,
    frontName,
    name,
    description: front.description,
    version: front['metadata.version'] || front.version || '',
    files: bundle ? dirSize(folder) : stat.size,
  }
}

export function probeSkill(app, source) {
  const info = inspectSource(source)
  if (!info.ok) return info
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  const indexPath = path.join(router.dir, 'INDEX.md')
  const routes = canRead(indexPath) ? parseRoutes(readText(indexPath)) : []
  const indexHasName = routes.some((route) => route.skill === info.name)
  const entryDir = path.join(router.dir, info.name)
  const dirExists = fs.existsSync(entryDir)
  return {
    ok: true,
    source: maskedPath(info.folder || info.file),
    name: info.name,
    frontName: info.frontName,
    nameMatches: info.frontName === info.name,
    description: info.description,
    version: info.version,
    bundle: info.bundle,
    files: info.files,
    bytes: info.bundle ? dirSize(info.folder) : info.files,
    indexHasName,
    dirExists,
    willOverwrite: indexHasName || dirExists,
    router: { id: router.id, label: router.label, writable: router.writable },
  }
}

export function importSkill(app, request) {
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  if (!router.writable) {
    return { ok: false, error: '当前是默认技能集（只读）；请先新建或选择一个路由仓库（/ymn settings router <名字> 或「新建路由仓库」）。' }
  }
  const info = inspectSource(request && request.source)
  if (!info.ok) return info
  const name = request.name ? String(request.name).trim() : info.name
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(name)) {
    return { ok: false, error: '目录名必须是 kebab-case：' + name }
  }
  const trigger = String((request && request.trigger) || '').trim()
  const oneLine = String((request && request.oneLine) || '').trim()
  const notFor = String((request && request.notFor) || '').trim()
  if (!trigger || !oneLine || !notFor) {
    return { ok: false, error: 'trigger / oneLine / notFor 都不能为空' }
  }
  const indexPath = path.join(router.dir, 'INDEX.md')
  let indexText = canRead(indexPath) ? readText(indexPath) : ''
  const routes = parseRoutes(indexText)
  if (routes.some((route) => route.skill === name)) {
    return { ok: false, error: 'INDEX.md 里已经有 ' + name + '，不重复导入。' }
  }
  const dest = path.join(router.dir, name)
  if (fs.existsSync(dest) && !(request && request.force)) {
    return { ok: false, error: '目标目录已存在：' + dest + '（要覆盖加 force）' }
  }
  if (fs.existsSync(dest)) fs.rmSync(dest, { recursive: true, force: true })
  try {
    fs.mkdirSync(path.dirname(dest), { recursive: true })
    if (info.bundle) fs.cpSync(info.folder, dest, { recursive: true })
    else {
      fs.mkdirSync(dest, { recursive: true })
      fs.copyFileSync(info.file, path.join(dest, 'SKILL.md'))
    }
  } catch (error) {
    return { ok: false, error: '复制失败：' + (error && error.message ? error.message : String(error)) }
  }

  const date = new Date().toISOString().slice(0, 10)
  const provenance = [
    '# 来源记录 · ' + name,
    '',
    '- **导入时间**：' + date,
    '- **来源**：`' + maskedPath(info.folder || info.file) + '`（本机路径已脱敏）',
    '- **上游地址**：' + ((request && request.upstream) || '未提供'),
    '- **许可证**：' + ((request && request.license) || '未声明'),
    '- **导入方式**：插件 skills 模块（原内容未改动）',
    '',
    '重新分发前请确认上游许可允许；本记录不改动 `SKILL.md` 的内容。',
  ].join('\n') + '\n'
  fs.writeFileSync(path.join(dest, 'PROVENANCE.md'), provenance, 'utf8')

  if (!indexText.trim()) indexText = '# 技能路由\n\n'
  indexText = appendRouteRow(indexText, { skill: name, trigger, oneLine, notFor })
  fs.writeFileSync(indexPath, indexText, 'utf8')

  let installed = false
  let installedPath = ''
  if (request && request.install) {
    const skillsRoot = path.join(os.homedir(), '.dsh', 'skills')
    fs.mkdirSync(skillsRoot, { recursive: true })
    installedPath = path.join(skillsRoot, name)
    fs.rmSync(installedPath, { recursive: true, force: true })
    fs.cpSync(dest, installedPath, { recursive: true })
    installed = true
  }
  return { ok: true, name, dir: dest, installed, installedPath, router: router.id }
}

export function setTrigger(app, request) {
  const state = readState()
  const router = resolveRouter(state.activeRouter, app.userDir)
  if (!router.writable) {
    return { ok: false, error: '当前是默认技能集（只读）；改触发词前先新建或选择一个路由仓库。' }
  }
  const indexPath = path.join(router.dir, 'INDEX.md')
  if (!canRead(indexPath)) return { ok: false, error: '找不到 ' + indexPath }
  const result = setRouteRow(readText(indexPath), request)
  if (!result.ok) return result
  fs.writeFileSync(indexPath, result.text, 'utf8')
  return {
    ok: true,
    skill: String((request && request.skill) || ''),
    trigger: String((request && request.trigger) || ''),
    oneLine: String((request && request.oneLine) || ''),
    notFor: String((request && request.notFor) || ''),
    router: router.id,
  }
}

export async function scan(app) {
  const items = []
  const seen = new Set()
  const add = (item) => {
    const key = String(item.name || '').toLowerCase()
    if (!key || seen.has(key)) return
    seen.add(key)
    items.push(item)
  }

  for (const entry of listDirs(DEFAULTS_DIR)) {
    const file = path.join(DEFAULTS_DIR, entry.name, 'SKILL.md')
    if (!canRead(file)) continue
    const meta = parseFrontmatter(readText(file))
    add({
      name: meta.name || entry.name,
      description: meta.description || '',
      source: '默认集',
      path: path.join(DEFAULTS_DIR, entry.name),
      kind: 'dir',
      copyable: true,
    })
  }

  const { router, routes } = loadRouter(app)
  if (router.id !== 'default') {
    for (const route of routes) {
      const folder = path.join(router.dir, route.skill)
      const file = path.join(folder, 'SKILL.md')
      if (!canRead(file)) continue
      const meta = parseFrontmatter(readText(file))
      add({
        name: meta.name || route.skill,
        description: meta.description || '',
        source: '当前路由仓库',
        path: folder,
        kind: 'dir',
        copyable: true,
      })
    }
  }

  for (const extra of readExtras(app.config)) {
    if (!extra.sourcePath) continue
    add({
      name: extra.skill,
      description: extra.oneLine || extra.trigger || '',
      source: '其它来源',
      path: extra.sourcePath,
      kind: extra.sourceKind || 'dir',
      copyable: true,
    })
  }

  const catalog = await app.catalog()
  for (const item of catalog.items) {
    let target = item.path || ''
    let kind = null
    if (target) {
      try {
        const stat = fs.statSync(target)
        if (stat.isDirectory()) kind = 'dir'
        else if (stat.isFile()) {
          if (path.basename(target).toLowerCase() === 'skill.md') {
            const parent = path.dirname(target)
            if (isDir(parent)) {
              target = parent
              kind = 'dir'
            } else kind = 'file'
          } else kind = 'file'
        }
      } catch (error) {
        kind = null
      }
    }
    add({
      name: item.name,
      description: item.description || '',
      source: 'DSH 目录',
      path: target,
      kind: kind || 'file',
      copyable: Boolean(kind),
    })
  }

  return { ok: true, skills: items }
}

export async function createRouter(app, request) {
  const slug = String((request && request.slug) || '').trim()
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug)) {
    return { ok: false, error: '仓库名要 kebab-case（小写字母、数字、连字符）' }
  }
  const picks = Array.isArray(request && request.skills) ? request.skills : []
  if (picks.length === 0) return { ok: false, error: '至少选一个 skill' }
  const target = path.join(routersDir(app.userDir), slug)
  if (fs.existsSync(target) && !(request && request.force)) {
    return { ok: false, error: '已存在：user/routers/' + slug + '（要覆盖加 force）' }
  }
  const scanned = await scan(app)
  const byName = new Map(scanned.skills.map((item) => [String(item.name).toLowerCase(), item]))
  const rows = []
  const seen = new Set()
  for (const pick of picks) {
    const name = String((pick && pick.name) || '').trim()
    const key = name.toLowerCase()
    if (!key || seen.has(key)) continue
    const found = byName.get(key)
    if (!found) return { ok: false, error: '扫描列表里没有：' + name }
    if (!found.copyable || !found.path) return { ok: false, error: '这个 skill 没有可复制的路径：' + name }
    seen.add(key)
    rows.push({
      skill: found.name,
      sourcePath: found.path,
      kind: found.kind,
      trigger: String((pick.trigger || found.description || found.name)).trim(),
      oneLine: String((pick.oneLine || found.description || found.name)).trim(),
      notFor: String((pick.notFor || '暂未指定')).trim(),
    })
  }
  if (rows.length === 0) return { ok: false, error: '没有可用的 skill' }

  if (fs.existsSync(target)) fs.rmSync(target, { recursive: true, force: true })
  fs.mkdirSync(target, { recursive: true })
  for (const row of rows) {
    const dest = path.join(target, row.skill)
    try {
      if (row.kind === 'dir') fs.cpSync(row.sourcePath, dest, { recursive: true })
      else {
        fs.mkdirSync(dest, { recursive: true })
        fs.copyFileSync(row.sourcePath, path.join(dest, 'SKILL.md'))
      }
    } catch (error) {
      return { ok: false, error: '复制失败：' + row.skill + '：' + (error && error.message ? error.message : String(error)) }
    }
  }
  fs.writeFileSync(
    path.join(target, 'INDEX.md'),
    renderIndex('技能路由 · ' + slug, rows.map((row) => ({ trigger: row.trigger, skill: row.skill, oneLine: row.oneLine, notFor: row.notFor }))),
    'utf8',
  )
  const activate = !(request && request.activate === false)
  if (activate) writeState({ activeRouter: slug })
  return { ok: true, id: slug, dir: target, count: rows.length, activated: activate, skills: rows.map((row) => row.skill) }
}

export async function run(app, verb, restRaw) {
  const rest = String(restRaw || '').trim()
  switch (verb) {
    case '':
    case 'status':
      return status(app)
    case 'probe':
      return probeSkill(app, rest)
    case 'scan':
    case 'catalog':
      return scan(app)
    case 'import': {
      let request
      try {
        request = JSON.parse(rest)
      } catch (error) {
        return { ok: false, error: '用法：/ymn skills import {"source":"...","trigger":"...","oneLine":"...","notFor":"..."}' }
      }
      return importSkill(app, request)
    }
    case 'set-trigger': {
      let request
      try {
        request = JSON.parse(rest)
      } catch (error) {
        return { ok: false, error: '用法：/ymn skills set-trigger {"skill":"...","trigger":"...","oneLine":"...","notFor":"..."}' }
      }
      return setTrigger(app, request)
    }
    case 'create-router': {
      let request
      try {
        request = JSON.parse(rest)
      } catch (error) {
        return { ok: false, error: '用法：/ymn skills create-router {"slug":"my-routes","skills":[{"name":"...","trigger":"...","oneLine":"...","notFor":"..."}]}' }
      }
      return createRouter(app, request)
    }
    default:
      return { ok: false, error: '未知动作：skills ' + verb }
  }
}
