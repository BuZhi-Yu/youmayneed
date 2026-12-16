#requires -Version 5.1
<#
.SYNOPSIS
  检查项目记忆是否跟上了项目本身：项目有没有在记忆更新之后又被改过。

.DESCRIPTION
  记忆里写的是 `<workspace>/...` 这种占位路径（为了不泄露本机目录），所以真实路径
  只能放在本机的 `memory-bank/.local.json`：它是本地文件，已在 .gitignore 与发布排除里。

  判断方法：对每个有映射的项目，取项目目录里（排除 ignore 列表后）最新的文件修改时间，
  与该项目的 INDEX.md 修改时间比较。项目更新更晚 = 记忆可能过时。

  这是**提示**不是判决：改个注释也会触发。真正要判断的是「状态 / 下一步 / 取舍」有没有变。

.PARAMETER GraceMinutes
  允许的时差，默认 1 分钟，避免同一秒的写入误报。

.PARAMETER Strict
  有过期项目时退出码 1（默认只提示，退出码 0）。

.PARAMETER Details
  对过期项目列出最近改动的 3 个文件。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\memory-fresh.ps1 -Details
#>
[CmdletBinding()]
param(
  [int] $GraceMinutes = 1,
  [switch] $Strict,
  [switch] $Details
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$pluginRoot = $null
$candidate = $root
while ($candidate) {
  if (Test-Path -LiteralPath (Join-Path $candidate 'package.json')) { $pluginRoot = $candidate; break }
  $parent = Split-Path -Parent $candidate
  if (-not $parent -or $parent -eq $candidate) { break }
  $candidate = $parent
}
$dataRoot = $root
if ($pluginRoot -and (Test-Path -LiteralPath (Join-Path $pluginRoot 'user'))) { $dataRoot = Join-Path $pluginRoot 'user' }
$bank = Join-Path $dataRoot 'memory-bank'
$mapPath = Join-Path $bank '.local.json'

if (-not (Test-Path -LiteralPath $bank)) {
  Write-Host '没有 memory-bank/，跳过。'
  exit 0
}
if (-not (Test-Path -LiteralPath $mapPath)) {
  Write-Host ('没有本地映射 ' + $mapPath + '，跳过过期检测。') -ForegroundColor DarkGray
  Write-Host '（这是公开副本的正常状态：真实项目路径不随仓库分发）'
  exit 0
}

$map = Get-Content -LiteralPath $mapPath -Raw -Encoding UTF8 | ConvertFrom-Json
$mapNames = @($map.PSObject.Properties.Name)

function Test-Ignored {
  param([string] $Relative, [string[]] $Patterns)
  foreach ($pattern in $Patterns) {
    if ($Relative -like $pattern) { return $true }
  }
  return $false
}

$stale = New-Object System.Collections.Generic.List[object]
$checked = 0
$skipped = New-Object System.Collections.Generic.List[string]

foreach ($project in @(Get-ChildItem -LiteralPath $bank -Directory | Where-Object { $_.Name -ne '_general' })) {
  $slug = $project.Name
  $indexPath = Join-Path $project.FullName 'INDEX.md'
  if (-not (Test-Path -LiteralPath $indexPath)) { continue }

  if ($mapNames -notcontains $slug) {
    $skipped.Add($slug)
    continue
  }

  $entry = $map.$slug
  $projectPath = [string] $entry.path
  if (-not $projectPath -or -not (Test-Path -LiteralPath $projectPath)) {
    Write-Host ('! ' + $slug + '：映射路径不存在 ' + $projectPath) -ForegroundColor Yellow
    continue
  }

  $ignore = @()
  if ($entry.PSObject.Properties.Name -contains 'ignore') { $ignore = @($entry.ignore) }

  $indexTime = (Get-Item -LiteralPath $indexPath).LastWriteTime
  $newest = $null
  $newestFiles = @()

  $files = @(Get-ChildItem -LiteralPath $projectPath -Recurse -File -ErrorAction SilentlyContinue)
  foreach ($file in $files) {
    $relative = $file.FullName.Substring($projectPath.Length).TrimStart('\', '/') -replace '\\', '/'
    if (Test-Ignored -Relative $relative -Patterns $ignore) { continue }
    if ($null -eq $newest -or $file.LastWriteTime -gt $newest) { $newest = $file.LastWriteTime }
  }

  $checked++
  if ($null -eq $newest) {
    Write-Host ('? ' + $slug + '：项目目录里没有可比对的文件') -ForegroundColor DarkGray
    continue
  }

  $delta = [int](($newest - $indexTime).TotalMinutes)
  if ($delta -gt $GraceMinutes) {
    $stale.Add([pscustomobject]@{ Slug = $slug; Delta = $delta; Newest = $newest; Path = $projectPath })
    Write-Host ('STALE ' + $slug + '：项目在记忆更新后还改过（晚了 ' + $delta + ' 分钟，最近 ' + $newest.ToString('yyyy-MM-dd HH:mm') + '）') -ForegroundColor Yellow
    if ($Details) {
      $recent = @($files |
          Where-Object { -not (Test-Ignored -Relative ($_.FullName.Substring($projectPath.Length).TrimStart('\', '/') -replace '\\', '/') -Patterns $ignore) } |
          Sort-Object LastWriteTime -Descending | Select-Object -First 3)
      foreach ($file in $recent) {
        Write-Host ('       ' + $file.FullName.Substring($projectPath.Length).TrimStart('\', '/') + '  ' + $file.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
      }
    }
  } else {
    Write-Host ('OK    ' + $slug + '：记忆不早于项目（记忆 ' + $indexTime.ToString('yyyy-MM-dd HH:mm') + '）') -ForegroundColor Green
  }
}

if ($skipped.Count -gt 0) {
  Write-Host ('未配置映射、跳过：' + ($skipped -join '、')) -ForegroundColor DarkGray
}

Write-Host ''
if ($stale.Count -eq 0) {
  Write-Host ('MEMORY FRESH OK：' + $checked + ' 个项目都跟上了。') -ForegroundColor Green
  exit 0
}

Write-Host ('MEMORY STALE：' + $stale.Count + ' 个项目可能过时。按这个顺序复查：') -ForegroundColor Yellow
Write-Host '  1. INDEX.md 的「状态」和「下一步 3 条」——过时的直接改掉，不要往后追加。'
Write-Host '  2. 这次做了取舍 → design-thinking.md 的取舍表加/改一行。'
Write-Host '  3. 版本流水想留就写 changelog.md，别进 INDEX。'
exit ($(if ($Strict) { 1 } else { 0 }))
