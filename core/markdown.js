export function lineCount(text) {
  return text.split(/\r?\n/).length
}

export function parseRoutes(text) {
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

export function parseFrontmatter(text) {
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

export function sectionItems(text, heading) {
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

export function bulletFields(text) {
  const fields = {}
  for (const match of text.matchAll(/^-\s+\*\*(.+?)\*\*\s*[:：]\s*(.*)$/gm)) {
    fields[match[1].trim()] = match[2].trim()
  }
  return fields
}

export function cleanCell(value) {
  return String(value == null ? '' : value).replace(/[\r\n]+/g, ' ').replace(/\|/g, '｜').trim()
}

function newlineOf(text) {
  return text.includes('\r\n') ? '\r\n' : '\n'
}

/** Rewrite one route row in INDEX.md text. Pure function. */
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
  for (let i = header + 1; i < lines.length; i++) {
    const raw = lines[i].trim()
    if (!raw.startsWith('|')) break
    if (/^\|[\s:\-|]+\|$/.test(raw)) continue
    const cells = raw.replace(/^\|/, '').replace(/\|$/, '').split('|').map((cell) => cell.trim())
    if (cells.length < 5) continue
    const name = cells[1].replace(/`/g, '').replace(/\/$/, '')
    if (name !== skill) continue
    lines[i] = '| ' + cleanCell(trigger) + ' | `' + skill + '/` | ' + cleanCell(oneLine) + ' | ' + cells[3] + ' | ' + cleanCell(notFor) + ' |'
    return { ok: true, text: lines.join(newlineOf(text)) }
  }
  return { ok: false, error: 'INDEX.md 里没有 ' + skill + ' 的路由行' }
}

/** Append one row to INDEX.md text (creating the table when missing). */
export function appendRouteRow(text, row) {
  const skill = String((row && row.skill) || '').trim()
  const line = '| ' + cleanCell(row && row.trigger) + ' | `' + skill + '/` | ' + cleanCell(row && row.oneLine) +
    ' | `' + cleanCell((row && row.entry) || skill + '/SKILL.md') + '` | ' + cleanCell(row && row.notFor) + ' |'
  const nl = newlineOf(text)
  const lines = text ? text.split(/\r?\n/) : []
  let header = -1
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].trimStart().startsWith('| 触发场景')) {
      header = i
      break
    }
  }
  if (header < 0) {
    const base = text.replace(/\s*$/, '')
    const table = ['| 触发场景 | skill | 一句话 | 入口 | 何时不要用 |', '|---|---|---|---|---|', line]
    return (base ? base + nl + nl : '') + table.join(nl) + nl
  }
  let end = header + 1
  while (end < lines.length && lines[end].trim().startsWith('|')) end++
  lines.splice(end, 0, line)
  return lines.join(nl)
}

export function tableHeader() {
  return '| 触发场景 | skill | 一句话 | 入口 | 何时不要用 |'
}

export function renderIndex(title, rows) {
  const lines = ['# ' + title, '', tableHeader(), '|---|---|---|---|---|']
  for (const row of rows) {
    lines.push('| ' + cleanCell(row.trigger) + ' | `' + row.skill + '/` | ' + cleanCell(row.oneLine) + ' | `' +
      cleanCell(row.skill + '/SKILL.md') + '` | ' + cleanCell(row.notFor) + ' |')
  }
  return lines.join('\n') + '\n'
}
