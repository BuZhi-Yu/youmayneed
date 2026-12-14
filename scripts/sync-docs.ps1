#requires -Version 5.1
<#
.SYNOPSIS
  以 INDEX.md 为唯一事实源，同步 README.md / AGENTS.md 里的 skill 清单。

.DESCRIPTION
  INDEX.md 的索引表是唯一需要手工维护的地方；本脚本只重写目标文件里
  <!-- skills:begin --> 与 <!-- skills:end --> 之间的内容，标记之外的文字一律不动。

    README.md  → 「skill 清单」表格（目录 + 一句话）
    AGENTS.md  → 路由条目（触发场景 → 入口）

.PARAMETER Check
  只比对不写入。生成结果与现有文件不一致时退出码 1，供 verify.ps1 / CI 使用。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/sync-docs.ps1

  重新生成 README.md / AGENTS.md 的 skill 清单。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/sync-docs.ps1 -Check

  只检查它们是否落后于 INDEX.md。
#>
[CmdletBinding()]
param(
  [switch] $Check
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

. (Join-Path $PSScriptRoot 'lib-index.ps1')

$root = Split-Path -Parent $PSScriptRoot
$indexPath = Join-Path $root 'INDEX.md'

$beginMarker = '<!-- skills:begin · 由 scripts/sync-docs.ps1 从 INDEX.md 生成，勿手改 -->'
$endMarker = '<!-- skills:end -->'

function New-ReadmeTable {
  param($Rows)

  $out = New-Object System.Collections.Generic.List[string]
  $out.Add('| skill | 一句话 |')
  $out.Add('|---|---|')
  foreach ($row in $Rows) {
    $out.Add('| [`' + $row.Skill + '/`](' + $row.Skill + '/SKILL.md) | ' + $row.OneLine + ' |')
  }
  return $out
}

function New-AgentsList {
  param($Rows)

  $out = New-Object System.Collections.Generic.List[string]
  foreach ($row in $Rows) {
    $out.Add('- ' + $row.Trigger + ' → `you-may-need/' + $row.Entry + '`')
  }
  return $out
}

function Get-SyncedText {
  param(
    [string] $Path,
    [string[]] $Generated
  )

  $text = Read-TextFile $Path
  $newline = "`n"
  if ($text.Contains("`r`n")) { $newline = "`r`n" }
  $lines = @($text -split '\r?\n')

  $out = New-Object System.Collections.Generic.List[string]
  $inBlock = $false
  $markers = 0

  foreach ($line in $lines) {
    $trimmed = $line.TrimStart()

    if ($trimmed.StartsWith('<!-- skills:begin')) {
      $markers++
      $inBlock = $true
      $out.Add($beginMarker)
      foreach ($item in $Generated) { $out.Add($item) }
      continue
    }

    if ($trimmed.StartsWith('<!-- skills:end')) {
      $markers++
      $inBlock = $false
      $out.Add($endMarker)
      continue
    }

    if ($inBlock) { continue }
    $out.Add($line)
  }

  if ($markers -ne 2) {
    throw ($Path + ' 缺少 skills 标记：需要各一行 <!-- skills:begin --> 与 <!-- skills:end -->，实际找到 ' + $markers + ' 个')
  }

  return ($out -join $newline)
}

$rows = @(Get-IndexRows -IndexPath $indexPath)
if ($rows.Count -eq 0) {
  Write-Host 'SYNC-DOCS: INDEX.md 的索引表里没有任何 skill 行' -ForegroundColor Red
  exit 1
}

$entry = @()
foreach ($row in $rows) {
  $match = [regex]::Match($row.EntryRaw, '`([^`]+\.md)`')
  if (-not $match.Success) {
    Write-Host ('SYNC-DOCS: INDEX.md 第 ' + $row.Line + ' 行的「入口」列缺少反引号包裹的 .md 路径') -ForegroundColor Red
    exit 1
  }
  $entry = $entry + ([pscustomobject]@{ Trigger = $row.Trigger; Skill = $row.Skill; OneLine = $row.OneLine; Entry = $match.Groups[1].Value })
}

$targets = @(
  [pscustomobject]@{
    Name    = 'README.md'
    Path    = (Join-Path $root 'README.md')
    Content = @(New-ReadmeTable -Rows $entry)
  },
  [pscustomobject]@{
    Name    = 'AGENTS.md'
    Path    = (Join-Path $root 'AGENTS.md')
    Content = @(New-AgentsList -Rows $entry)
  }
)

$stale = New-Object System.Collections.Generic.List[string]
$changed = 0

foreach ($target in $targets) {
  if (-not (Test-Path -LiteralPath $target.Path)) {
    $stale.Add($target.Name + ' 不存在')
    continue
  }

  try {
    $synced = Get-SyncedText -Path $target.Path -Generated $target.Content
  } catch {
    $stale.Add($_.Exception.Message)
    continue
  }

  if ($synced -ceq (Read-TextFile $target.Path)) { continue }

  if ($Check) {
    $stale.Add($target.Name + ' 与 INDEX.md 不同步（跑 scripts/sync-docs.ps1 重新生成）')
  } else {
    Write-TextFile -Path $target.Path -Text $synced
    $changed++
    Write-Host ('  sync  ' + $target.Name) -ForegroundColor Yellow
  }
}

if ($Check) {
  if ($stale.Count -gt 0) {
    Write-Host 'SYNC-DOCS: 不同步' -ForegroundColor Red
    $stale | ForEach-Object { Write-Host (' - ' + $_) -ForegroundColor Red }
    exit 1
  }
  Write-Host ('SYNC-DOCS OK: ' + $rows.Count + ' 个 skill，README/AGENTS 与 INDEX.md 一致。') -ForegroundColor Green
  exit 0
}

if ($stale.Count -gt 0) {
  Write-Host 'SYNC-DOCS: 处理失败' -ForegroundColor Red
  $stale | ForEach-Object { Write-Host (' - ' + $_) -ForegroundColor Red }
  exit 1
}

Write-Host ('SYNC-DOCS OK: ' + $rows.Count + ' 个 skill，更新 ' + $changed + ' 个文件。') -ForegroundColor Green
exit 0
