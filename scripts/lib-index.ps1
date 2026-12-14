#requires -Version 5.1
# INDEX.md 解析与读写的公共函数。由 sync-docs.ps1 / verify.ps1 / new-skill.ps1 点源（dot-source）使用。
# 约定：INDEX.md 的索引表以「| 触发场景」开头，固定 5 列；表头文案改了要同步改这里。

function Read-TextFile {
  param([string] $Path)
  return [System.IO.File]::ReadAllText($Path)
}

function Write-TextFile {
  param([string] $Path, [string] $Text)
  [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Find-MarkdownTable {
  param(
    [string] $Path,
    [string] $HeaderPrefix
  )

  $lines = [System.IO.File]::ReadAllLines($Path)
  $header = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].TrimStart().StartsWith($HeaderPrefix)) { $header = $i; break }
  }
  if ($header -lt 0) {
    throw ('没找到表头「' + $HeaderPrefix + '」：' + $Path)
  }

  $last = $header
  for ($i = $header + 1; $i -lt $lines.Count; $i++) {
    if (-not $lines[$i].Trim().StartsWith('|')) { break }
    $last = $i
  }

  return [pscustomobject]@{
    Path    = $Path
    Header  = $header
    LastRow = $last
    Lines   = $lines
  }
}

function Add-MarkdownTableRow {
  param(
    [string] $Path,
    [string] $HeaderPrefix,
    [string] $Row
  )

  $table = Find-MarkdownTable -Path $Path -HeaderPrefix $HeaderPrefix
  $text = Read-TextFile $Path
  $newline = "`n"
  if ($text.Contains("`r`n")) { $newline = "`r`n" }
  $lines = @($text -split '\r?\n')

  $at = $table.LastRow
  $head = @($lines[0..$at])
  $tail = @()
  if ($at -lt $lines.Count - 1) { $tail = @($lines[($at + 1)..($lines.Count - 1)]) }

  $merged = @($head) + @($Row) + @($tail)
  Write-TextFile -Path $Path -Text ($merged -join $newline)
}

function Get-IndexRows {
  param([string] $IndexPath)

  $table = Find-MarkdownTable -Path $IndexPath -HeaderPrefix '| 触发场景'
  $rows = New-Object System.Collections.Generic.List[object]

  for ($i = $table.Header + 1; $i -le $table.LastRow; $i++) {
    $line = $table.Lines[$i].Trim()
    if ($line -match '^\|[\s:\-|]+\|$') { continue }

    $cells = @($line.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })

    $trigger = ''
    $skill = ''
    $oneLine = ''
    $entryRaw = ''
    $notFor = ''
    if ($cells.Count -gt 0) { $trigger = $cells[0] }
    if ($cells.Count -gt 1) { $skill = $cells[1].Trim('`').TrimEnd('/') }
    if ($cells.Count -gt 2) { $oneLine = $cells[2] }
    if ($cells.Count -gt 3) { $entryRaw = $cells[3] }
    if ($cells.Count -gt 4) { $notFor = $cells[4] }

    $rows.Add([pscustomobject]@{
        Line     = $i + 1
        Cells    = $cells
        Trigger  = $trigger
        Skill    = $skill
        OneLine  = $oneLine
        EntryRaw = $entryRaw
        NotFor   = $notFor
      })
  }

  return $rows
}
