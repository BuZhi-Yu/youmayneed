#requires -Version 5.1
<#
.SYNOPSIS
  给 memory-bank 做一次本地快照（带 SHA256 校验和），用于上下文丢失前的兜底。

.DESCRIPTION
  只复制文件，不联网、不碰发布逻辑。快照默认放在仓库外：
  `~/.dsh/backups/you-may-need/<时间戳>-<范围>/`

  每个快照带一份 MANIFEST.txt：时间、范围、文件数、总字节、每个文件的 SHA256。
  用 `-List` 查看已有快照，`-Keep` 控制保留份数（默认 10，超出删最旧的）。

  注意：快照只保护已经写进 memory-bank 的内容。对话里还没落盘的结论，
  要先跑 memory-routing/scripts/add-memory.ps1 记下来，再快照。

.PARAMETER Project
  只备份 memory-bank 下的某个项目目录。省略则备份整个 memory-bank。

.PARAMETER OutDir
  快照根目录。默认优先用仓库上一级的 `.backups\you-may-need`（在仓库外，不污染 git、
  也不会被自检扫描）；那一级不可写时退回仓库内的 `.backups\you-may-need`。

.PARAMETER Keep
  保留最近几份，默认 10；设为 0 表示不清理。

.PARAMETER List
  只列出已有快照，不新建。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-checkpoint\scripts\backup-memory.ps1

  备份整个 memory-bank。
#>
[CmdletBinding()]
param(
  [string] $Project,

  [string] $OutDir,

  [int] $Keep = 10,

  [switch] $List
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pluginRoot = $null
$candidate = $root
while ($candidate) {
  if (Test-Path -LiteralPath (Join-Path $candidate 'package.json')) { $pluginRoot = $candidate; break }
  $parent = Split-Path -Parent $candidate
  if (-not $parent -or $parent -eq $candidate) { break }
  $candidate = $parent
}
if ($pluginRoot) { $root = $pluginRoot }
$bank = if ($pluginRoot) { Join-Path $pluginRoot 'user\memory-bank' } else { Join-Path $root 'memory-bank' }

function Get-WritableOutDir {
  $candidates = @(
    (Join-Path (Split-Path -Parent $root) '.backups\you-may-need'),
    (Join-Path $root '.backups\you-may-need')
  )
  foreach ($candidate in $candidates) {
    try {
      New-Item -ItemType Directory -Force -Path $candidate -ErrorAction Stop | Out-Null
      return $candidate
    } catch {
      continue
    }
  }
  return $null
}

if (-not $OutDir) {
  $OutDir = Get-WritableOutDir
  if (-not $OutDir) {
    Write-Host '没有可写的快照目录。用 -OutDir 指定一个当前用户能写的位置。' -ForegroundColor Red
    exit 1
  }
}

function Get-SnapshotDirs {
  if (-not (Test-Path -LiteralPath $OutDir)) { return @() }
  return @(Get-ChildItem -LiteralPath $OutDir -Directory | Sort-Object Name -Descending)
}

# ---- 只看已有快照 ----------------------------------------------------------
if ($List) {
  $snapshots = @(Get-SnapshotDirs)
  if ($snapshots.Count -eq 0) {
    Write-Host ('还没有快照：' + $OutDir) -ForegroundColor Yellow
    exit 0
  }
  Write-Host ('快照目录：' + $OutDir) -ForegroundColor Cyan
  foreach ($snapshot in $snapshots) {
    $manifest = Join-Path $snapshot.FullName 'MANIFEST.txt'
    $summary = ''
    if (Test-Path -LiteralPath $manifest) {
      $lines = @([System.IO.File]::ReadAllLines($manifest))
      $summary = ($lines | Where-Object { $_ -match '^(files|bytes):' }) -join '  '
    }
    Write-Host ('  ' + $snapshot.Name + '  ' + $summary)
  }
  exit 0
}

# ---- 新建快照 --------------------------------------------------------------
if (-not (Test-Path -LiteralPath $bank)) {
  Write-Host ('找不到记忆目录：' + $bank) -ForegroundColor Red
  exit 1
}

$scopeName = 'all'
$source = $bank
if ($Project) {
  $source = Join-Path $bank $Project
  if (-not (Test-Path -LiteralPath $source)) {
    Write-Host ('项目记忆不存在：' + $source) -ForegroundColor Red
    Write-Host '先建项目：memory-routing\scripts\new-project.ps1 ...' -ForegroundColor Yellow
    exit 1
  }
  $scopeName = $Project
}

$files = @(Get-ChildItem -LiteralPath $source -Recurse -File)
if ($files.Count -eq 0) {
  Write-Host ('没有可备份的文件：' + $source) -ForegroundColor Yellow
  exit 1
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$dest = Join-Path $OutDir ($stamp + '-' + $scopeName)
New-Item -ItemType Directory -Force -Path $dest | Out-Null

$manifest = New-Object System.Collections.Generic.List[string]
$manifest.Add('you-may-need memory snapshot')
$manifest.Add('time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
$manifest.Add('scope: ' + $scopeName)
$manifest.Add('source: ' + $source)

$totalBytes = 0
$hashes = New-Object System.Collections.Generic.List[string]

foreach ($file in $files) {
  $relative = $file.FullName.Substring($bank.Length).TrimStart('\', '/') -replace '\\', '/'
  $target = Join-Path $dest ($relative -replace '/', '\')
  $targetDir = Split-Path -Parent $target
  if (-not (Test-Path -LiteralPath $targetDir)) {
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
  }
  Copy-Item -LiteralPath $file.FullName -Destination $target -Force
  $totalBytes += $file.Length
  $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  $hashes.Add($hash + '  ' + $relative)
}

$manifest.Add('files: ' + $files.Count)
$manifest.Add('bytes: ' + $totalBytes)
$manifest.Add('--- SHA256 ---')
foreach ($line in $hashes) { $manifest.Add($line) }

[System.IO.File]::WriteAllLines((Join-Path $dest 'MANIFEST.txt'), $manifest, [System.Text.UTF8Encoding]::new($false))

# ---- 清理旧快照 ------------------------------------------------------------
$removed = 0
if ($Keep -gt 0) {
  $all = @(Get-ChildItem -LiteralPath $OutDir -Directory | Sort-Object Name -Descending)
  if ($all.Count -gt $Keep) {
    foreach ($old in ($all | Select-Object -Skip $Keep)) {
      Remove-Item -LiteralPath $old.FullName -Recurse -Force
      $removed++
    }
  }
}

$remaining = @(Get-ChildItem -LiteralPath $OutDir -Directory).Count

Write-Host ''
Write-Host ('快照：' + $dest) -ForegroundColor Green
Write-Host ('范围：' + $scopeName + '；文件 ' + $files.Count + ' 个，' + $totalBytes + ' 字节')
if ($removed -gt 0) { Write-Host ('清理旧快照：' + $removed + ' 份') }
Write-Host ('当前保留：' + $remaining + ' 份')
Write-Host ''
Write-Host '提醒：快照只保护已经写进 memory-bank 的内容。本轮还没落盘的结论，先跑：' -ForegroundColor Yellow
Write-Host '  memory-routing\scripts\add-memory.ps1 -Project <slug> -Topic <topic> ...'
exit 0
