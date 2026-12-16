#requires -Version 5.1
<#
.SYNOPSIS
  you-may-need 仓库自检：skill 目录、frontmatter、INDEX 路由表、文档一致性。

.DESCRIPTION
  默认做「结构一致性」检查：
    1. 仓库必备文件存在
    2. INDEX.md 索引表可解析，每行的入口文件存在
    3. 磁盘上的 skill 目录 ↔ INDEX.md 双向一致
    4. 每个 SKILL.md 的 frontmatter 合法：name 与目录同名、有 description、version/updated 格式正确
    5. SKILL.md 里用反引号引用的相对路径文件都存在
    6. README.md / AGENTS.md 的生成块与 INDEX.md 同步
    7. INSTALL.md 的依赖表覆盖每个 skill
    8. 已安装到 .dsh/skills 的路由 skill 与仓库副本一致（只提示，不阻断）

  -Full 额外跑：memory-routing 结构校验、security-selfcheck 自检、对本仓库做一次脱敏自扫描。

.PARAMETER Full
  连子自检一起跑。CI 用这个。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1

  加 skill 或改索引后先跑这个。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -Full

  发布仓库前跑这个。
#>
[CmdletBinding()]
param(
  [switch] $Full
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

. (Join-Path $PSScriptRoot 'lib-index.ps1')

$root = Split-Path -Parent $PSScriptRoot
$pluginRoot = $null
$candidate = $root
while ($candidate) {
  if (Test-Path -LiteralPath (Join-Path $candidate 'package.json')) { $pluginRoot = $candidate; break }
  $parent = Split-Path -Parent $candidate
  if (-not $parent -or $parent -eq $candidate) { break }
  $candidate = $parent
}
$workspaceRoot = Split-Path -Parent $root
if ($pluginRoot) { $workspaceRoot = Split-Path -Parent $pluginRoot }
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

# 常驻路由入口：它本身不参与被路由，所以不进 INDEX 索引表。
$skillAllowlist = @('you-may-need-index')

$failures = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Add-Failure {
  param([string] $Message)
  $failures.Add($Message)
}

function Add-Warning {
  param([string] $Message)
  $warnings.Add($Message)
}

function Get-Frontmatter {
  param([string] $Path)

  $lines = [System.IO.File]::ReadAllLines($Path)
  if ($lines.Count -lt 2) { return $null }
  if ($lines[0].Trim() -ne '---') { return $null }

  $end = -1
  for ($i = 1; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Trim() -eq '---') { $end = $i; break }
  }
  if ($end -lt 0) { return $null }

  $map = @{}
  for ($i = 1; $i -lt $end; $i++) {
    $line = $lines[$i]
    if ($line -match '^\s{2,}([A-Za-z_][\w\-]*)\s*:\s*(.*)$') {
      $map['metadata.' + $matches[1]] = $matches[2].Trim()
    } elseif ($line -match '^([A-Za-z_][\w\-]*)\s*:\s*(.*)$') {
      $map[$matches[1]] = $matches[2].Trim()
    }
  }
  return $map
}

function Get-MissingRefs {
  param(
    [string] $SkillFile,
    [string[]] $SearchRoots,
    [string] $RepoRoot
  )

  $text = Read-TextFile $SkillFile
  $pattern = '^(?:[\w.\-]+/)+[\w.\-]+\.(?:md|ps1|py|yml|yaml|json|txt|tpl|sh)$'

  # 反引号里的路径和 markdown 链接 [文字](路径) 都算引用。
  $refs = New-Object System.Collections.Generic.List[string]
  foreach ($match in [regex]::Matches($text, '`([^`\r\n]+)`')) { $refs.Add($match.Groups[1].Value) }
  foreach ($match in [regex]::Matches($text, '\[[^\]]*\]\(([^)\s]+)\)')) { $refs.Add($match.Groups[1].Value) }

  $missing = New-Object System.Collections.Generic.List[string]
  $seen = New-Object System.Collections.Generic.List[string]

  foreach ($raw in $refs) {
    $ref = ($raw -split '#')[0]
    if (-not $ref) { continue }
    if ($ref.StartsWith('http')) { continue }
    if ($ref -notmatch $pattern) { continue }
    if ($seen -contains $ref) { continue }
    $seen.Add($ref)

    # 相对路径可能相对 skill 目录写，也可能相对仓库根 / 工作区根写（路由 skill 装到 .dsh/skills 后就是后者）。
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($searchRoot in $SearchRoots) {
      $candidates.Add([System.IO.Path]::GetFullPath([System.IO.Path]::Combine($searchRoot, $ref)))
    }
    # 文档里用 you-may-need/ 前缀指仓库自己；仓库目录可能改了名，所以也试「去掉这个前缀、相对仓库根」。
    if ($ref -match '^you-may-need/(.+)$') {
      $candidates.Add([System.IO.Path]::GetFullPath([System.IO.Path]::Combine($RepoRoot, $matches[1])))
    }

    $found = $false
    foreach ($candidate in $candidates) {
      if (Test-Path -LiteralPath $candidate) { $found = $true; break }
    }
    if (-not $found) { $missing.Add($ref) }
  }
  return $missing
}

function Invoke-ChildScript {
  param(
    [string] $Title,
    [string] $Script,
    [string[]] $Arguments
  )

  if (-not (Test-Path -LiteralPath $Script)) {
    Add-Failure ($Title + '：脚本不存在 ' + $Script)
    return
  }

  # 子脚本失败时会把错误写到 stderr；把 stderr 并进输出并临时放宽 EAP，避免变成终止错误。
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $raw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previous
  }

  $lines = @(($raw | Out-String) -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
  foreach ($line in $lines) { Write-Host ('       ' + $line) }

  if ($code -ne 0) {
    Add-Failure ($Title + ' 失败（退出码 ' + $code + '）')
  }
}

# ---------------------------------------------------------------------------
# 1. 必备文件与脚本编码
# ---------------------------------------------------------------------------
Write-Host '[1/7] 必备文件、编码与发布排除'
$required = @(
  'INDEX.md',
  'EVOLUTION.md',
  'AGENTS.md',
  'README.md',
  'INSTALL.md',
  'memory-routing/scripts/new-project.ps1',
  'memory-routing/scripts/add-memory.ps1',
  'publish-exclude.txt',
  'scripts/import-skill.ps1',
  'scripts/ymn.ps1',
  'scripts/memory-fresh.ps1',
  'scripts/publish.ps1',
  'scripts/selfcheck.ps1',
  'scripts/upload-github.py',
  'scripts/lib-index.ps1',
  'scripts/sync-docs.ps1',
  'templates/SKILL.tpl.md'
)
foreach ($rel in $required) {
  if (-not (Test-Path -LiteralPath (Join-Path $root $rel))) {
    Add-Failure ('缺少必备文件：' + $rel)
  }
}

# Windows PowerShell 5.1 按 ANSI 读没有 BOM 的 .ps1：含中文却没 BOM 会乱码甚至语法错。
foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.ps1')) {
  $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
  $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
  $hasNonAscii = ([System.Text.Encoding]::UTF8.GetString($bytes) -match '[^\x00-\x7F]')
  if ($hasNonAscii -and (-not $hasBom)) {
    $rel = $file.FullName.Substring($root.Length).TrimStart('\', '/')
    Add-Failure ($rel + ' 含非 ASCII 字符但没有 UTF-8 BOM，Windows PowerShell 5.1 会按 ANSI 解码出错')
  }
}

# 发布排除表必须和 .gitignore 同步，否则「用 git 推」那条路会漏掉隐私文件。
$excludePath = Join-Path $root 'publish-exclude.txt'
$gitignorePath = Join-Path $root '.gitignore'
if (-not (Test-Path -LiteralPath $excludePath)) {
  Add-Failure '缺少 publish-exclude.txt（发布排除表）'
} elseif (-not (Test-Path -LiteralPath $gitignorePath)) {
  Add-Failure '缺少 .gitignore'
} else {
  $gitignoreLines = @([System.IO.File]::ReadAllLines($gitignorePath) | ForEach-Object { $_.Trim() })
  foreach ($line in [System.IO.File]::ReadAllLines($excludePath)) {
    $pattern = $line.Trim()
    if (-not $pattern) { continue }
    if ($pattern.StartsWith('#')) { continue }
    if ($gitignoreLines -notcontains $pattern) {
      Add-Failure ('.gitignore 缺少发布排除项：' + $pattern + '（publish-exclude.txt 里有）')
    }
  }
}

# ---------------------------------------------------------------------------
# 2. INDEX.md 索引表
# ---------------------------------------------------------------------------
Write-Host '[2/7] INDEX.md 索引表'
$indexPath = Join-Path $root 'INDEX.md'
$indexRows = @()
$indexSkills = New-Object System.Collections.Generic.List[string]

if (Test-Path -LiteralPath $indexPath) {
  try {
    $indexRows = @(Get-IndexRows -IndexPath $indexPath)
  } catch {
    Add-Failure $_.Exception.Message
  }
}

foreach ($row in $indexRows) {
  if ($row.Cells.Count -ne 5) {
    Add-Failure ('INDEX.md 第 ' + $row.Line + ' 行应为 5 列，实际 ' + $row.Cells.Count + ' 列')
    continue
  }
  if (-not $row.Skill) {
    Add-Failure ('INDEX.md 第 ' + $row.Line + ' 行缺少 skill 目录名')
    continue
  }
  if ($indexSkills -contains $row.Skill) {
    Add-Failure ('INDEX.md 里重复的 skill：' + $row.Skill)
  }
  $indexSkills.Add($row.Skill)

  if (-not (Test-Path -LiteralPath (Join-Path $root $row.Skill))) {
    Add-Failure ('INDEX.md 第 ' + $row.Line + ' 行指向的目录不存在：' + $row.Skill)
    continue
  }

  $entryMatch = [regex]::Match($row.EntryRaw, '`([^`]+\.md)`')
  if (-not $entryMatch.Success) {
    Add-Failure ('INDEX.md 第 ' + $row.Line + ' 行「入口」列缺少反引号包裹的 .md 路径')
    continue
  }
  $entryRel = $entryMatch.Groups[1].Value
  $entryFull = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $entryRel))
  if (-not (Test-Path -LiteralPath $entryFull)) {
    Add-Failure ('INDEX.md 第 ' + $row.Line + ' 行的入口文件不存在：' + $entryRel)
  }
}

if ($indexRows.Count -eq 0 -and $failures.Count -eq 0) {
  Add-Failure 'INDEX.md 的索引表里没有任何 skill 行'
}

# ---------------------------------------------------------------------------
# 3. 磁盘 ↔ 索引 双向一致
# ---------------------------------------------------------------------------
Write-Host '[3/7] skill 目录与 INDEX.md 双向一致'
$diskSkills = @(
  Get-ChildItem -LiteralPath $root -Directory |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } |
    ForEach-Object { $_.Name }
)

foreach ($name in $diskSkills) {
  if ($skillAllowlist -contains $name) { continue }
  if (-not ($indexSkills -contains $name)) {
    Add-Failure ('磁盘上有 SKILL.md 但 INDEX.md 没有这一行（跑 scripts/new-skill.ps1 或手动加行）：' + $name)
  }
}
foreach ($name in $indexSkills) {
  if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $root $name) 'SKILL.md'))) {
    Add-Failure ('INDEX.md 里的 skill 缺少 SKILL.md：' + $name)
  }
}

# ---------------------------------------------------------------------------
# 4. frontmatter 与 SKILL.md 内部引用
# ---------------------------------------------------------------------------
Write-Host '[4/7] frontmatter 与 SKILL.md 引用'
foreach ($name in $diskSkills) {
  $skillFile = Join-Path (Join-Path $root $name) 'SKILL.md'
  $front = Get-Frontmatter -Path $skillFile
  if ($null -eq $front) {
    Add-Failure ($name + '/SKILL.md 缺少或损坏的 YAML frontmatter')
    continue
  }

  if (-not $front.ContainsKey('name')) {
    Add-Failure ($name + '/SKILL.md frontmatter 缺少 name')
  } elseif ($front['name'] -ne $name) {
    Add-Failure ($name + '/SKILL.md 的 name「' + $front['name'] + '」与目录名不一致（复制回 .dsh/skills 会加载失败）')
  }

  if (-not $front.ContainsKey('description') -or $front['description'] -eq '') {
    Add-Failure ($name + '/SKILL.md frontmatter 缺少 description')
  }

  if (-not $front.ContainsKey('metadata.version')) {
    Add-Failure ($name + '/SKILL.md frontmatter 缺少 metadata.version')
  } elseif ($front['metadata.version'] -notmatch '^\d+\.\d+\.\d+$') {
    Add-Failure ($name + '/SKILL.md 的 metadata.version 不是 x.y.z：' + $front['metadata.version'])
  }

  if (-not $front.ContainsKey('metadata.updated')) {
    Add-Failure ($name + '/SKILL.md frontmatter 缺少 metadata.updated')
  } elseif ($front['metadata.updated'] -notmatch '^\d{4}-\d{2}-\d{2}$') {
    Add-Failure ($name + '/SKILL.md 的 metadata.updated 不是 YYYY-MM-DD：' + $front['metadata.updated'])
  }

  foreach ($ref in (Get-MissingRefs -SkillFile $skillFile -SearchRoots @((Split-Path -Parent $skillFile), $root, $workspaceRoot) -RepoRoot $root)) {
    Add-Failure ($name + '/SKILL.md 引用的文件不存在：' + $ref)
  }
}

# ---------------------------------------------------------------------------
# 5. README / AGENTS 与 INDEX 同步
# ---------------------------------------------------------------------------
Write-Host '[5/7] README / AGENTS 生成块'
Invoke-ChildScript -Title 'sync-docs 检查' -Script (Join-Path $root 'scripts/sync-docs.ps1') -Arguments @('-Check')

# ---------------------------------------------------------------------------
# 6. INSTALL 依赖表覆盖
# ---------------------------------------------------------------------------
Write-Host '[6/7] INSTALL.md 依赖表'
$installPath = Join-Path $root 'INSTALL.md'
if (Test-Path -LiteralPath $installPath) {
  $installText = Read-TextFile $installPath
  foreach ($name in $indexSkills) {
    if ($installText -notmatch [regex]::Escape($name)) {
      Add-Failure ('INSTALL.md 依赖表没有提到：' + $name)
    }
  }
} else {
  Add-Failure '缺少 INSTALL.md'
}

# ---------------------------------------------------------------------------
# 7. 已安装的路由 skill 是否与仓库一致
# ---------------------------------------------------------------------------
Write-Host '[7/7] 已安装的路由 skill'
$repoRouteSkill = Join-Path $root 'you-may-need-index/SKILL.md'
if (Test-Path -LiteralPath $repoRouteSkill) {
  $repoHash = (Get-FileHash -LiteralPath $repoRouteSkill -Algorithm SHA256).Hash
  $installedCandidates = @(
    (Join-Path $workspaceRoot '.dsh/skills/you-may-need-index/SKILL.md'),
    (Join-Path $workspaceRoot '.agents/skills/you-may-need-index/SKILL.md')
  )
  if ($env:USERPROFILE) {
    $installedCandidates += (Join-Path $env:USERPROFILE '.dsh/skills/you-may-need-index/SKILL.md')
    $installedCandidates += (Join-Path $env:USERPROFILE '.agents/skills/you-may-need-index/SKILL.md')
  }
  foreach ($candidate in $installedCandidates) {
    if (-not (Test-Path -LiteralPath $candidate)) { continue }
    $installedHash = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash
    if ($installedHash -ne $repoHash) {
      Add-Warning ('已安装的路由 skill 与仓库副本不一致，重新复制一次：' + $candidate)
    }
  }
}

# ---------------------------------------------------------------------------
# -Full：子自检
# ---------------------------------------------------------------------------
if ($Full) {
  Write-Host '[full] 子自检'
  Invoke-ChildScript -Title 'memory-routing 结构校验' -Script (Join-Path $root 'memory-routing/scripts/verify.ps1') -Arguments @()
  Invoke-ChildScript -Title 'security-selfcheck 自检' -Script (Join-Path $root 'security-selfcheck/_selftest/run-selftest.ps1') -Arguments @()

  $scanner = Join-Path $root 'security-selfcheck/scripts/scan-sources.ps1'
  if (Test-Path -LiteralPath $scanner) {
    Write-Host '       脱敏自扫描：'
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      $raw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $scanner -Path $root -Json 2>&1
      $code = $LASTEXITCODE
    } finally {
      $ErrorActionPreference = $previous
    }
    $report = $null
    try { $report = (($raw | Out-String) | ConvertFrom-Json) } catch { }
    if ($code -eq 0) {
      Write-Host '       0 命中'
    } elseif ($null -ne $report) {
      $rules = @($report.findings | ForEach-Object { $_.rule } | Sort-Object -Unique) -join ', '
      Add-Failure ('脱敏自扫描有命中：' + $rules)
    } else {
      Add-Failure ('脱敏自扫描执行失败（退出码 ' + $code + '）')
    }
  } else {
    Add-Failure '找不到 security-selfcheck/scripts/scan-sources.ps1'
  }

  # 记忆是否落后于项目本身（需要本机 memory-bank/.local.json 才生效，公开副本自动跳过）
  $freshScript = Join-Path $root 'scripts/memory-fresh.ps1'
  if (Test-Path -LiteralPath $freshScript) {
    Write-Host '       记忆新鲜度：'
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      $freshRaw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $freshScript -Strict 2>&1
      $freshCode = $LASTEXITCODE
    } finally {
      $ErrorActionPreference = $previous
    }
    foreach ($line in @(($freshRaw | Out-String) -split '\r?\n' | Where-Object { $_ -match '^(STALE|!|MEMORY|OK )' })) {
      Write-Host ('       ' + $line)
    }
    if ($freshCode -ne 0) {
      Add-Warning '有项目记忆落后于项目本身（跑 scripts/memory-fresh.ps1 -Details 看最近改了什么）'
    }
  }
}

# ---------------------------------------------------------------------------
# 结果
# ---------------------------------------------------------------------------
Write-Host ''
foreach ($warning in $warnings) {
  Write-Host ('WARN  ' + $warning) -ForegroundColor Yellow
}

if ($failures.Count -gt 0) {
  Write-Host ('VERIFY FAILED: ' + $failures.Count + ' 项') -ForegroundColor Red
  $failures | ForEach-Object { Write-Host ('  - ' + $_) -ForegroundColor Red }
  exit 1
}

$summary = 'VERIFY OK: ' + $diskSkills.Count + ' 个 skill，INDEX 路由 ' + $indexSkills.Count + ' 条'
if ($warnings.Count -gt 0) { $summary = $summary + '，' + $warnings.Count + ' 条提示' }
Write-Host $summary -ForegroundColor Green
exit 0
