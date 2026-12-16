import fs from 'node:fs'
import path from 'node:path'
import { canRead, readText } from '../../core/fs.js'
import { sectionItems, bulletFields, lineCount } from '../../core/markdown.js'
import { memoryDir } from '../../core/config.js'

export const id = 'memory'
export const title = '项目记忆'
const MAX_FILE_CHARS = 20000

function readLocalMap(bank) {
  const file = path.join(bank, '.local.json')
  if (!canRead(file)) return {}
  try {
    return JSON.parse(readText(file))
  } catch (error) {
    return {}
  }
}

function ignored(relative, patterns) {
  return patterns.some((pattern) => relative.toLowerCase().endsWith(pattern.replace(/\*/g, '').toLowerCase()) ||
    new RegExp('^' + pattern.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*') + '$', 'i').test(relative))
}

function newestMtime(projectPath, patterns) {
  let newest = 0
  const stack = [projectPath]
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
        } catch (error) {
          /* skip */
        }
      }
    }
  }
  return newest
}

export function readProjects(bank) {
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

export function status(app) {
  const bank = memoryDir(app.userDir)
  return { ok: true, memoryDir: bank, exists: fs.existsSync(bank), projects: readProjects(bank) }
}

export function openFile(app, relative) {
  const root = app.userDir.replace(/\\/g, '/').toLowerCase()
  const target = path.resolve(app.userDir, relative)
  const normalized = target.replace(/\\/g, '/').toLowerCase()
  if (!normalized.startsWith(root + '/')) return { ok: false, error: '只能读用户数据目录里的文件：' + relative }
  if (!canRead(target)) return { ok: false, error: '读不到：' + relative }
  const text = readText(target)
  return {
    ok: true,
    path: relative,
    truncated: text.length > MAX_FILE_CHARS,
    text: text.slice(0, MAX_FILE_CHARS),
  }
}

export async function run(app, verb, restRaw) {
  const rest = String(restRaw || '').trim()
  if (!verb || verb === 'status') return status(app)
  if (verb === 'open') return openFile(app, rest)
  return { ok: false, error: '未知动作：memory ' + verb }
}
