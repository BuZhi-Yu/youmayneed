#requires -Version 5.1
<#
.SYNOPSIS
  一条命令跑完全部体检：仓库一致性 + 发布闸门 + 本机外泄面（可选冒烟）。

.DESCRIPTION
  四段，按顺序跑，任何一段失败都不中断，最后统一汇总：

    1. 仓库一致性   scripts/verify.ps1 -Full
                    （skill 目录↔索引、frontmatter、生成块、BOM、发布排除、记忆结构、脱敏自扫描）
    2. 发布闸门     security-selfcheck/scripts/release-gate.ps1
                    （脱敏扫描 + API Key 纪律；GitGuardian 默认跳过并标注）
    3. 本机外泄面   scanner 看不到的东西：凭据文件、命令历史里的 token、
                    TEMP 里的导出残留、仓库外的副本
    4. 冒烟（可选） -Smoke：在临时副本里跑 new-project / add-memory / backup，
                    确认脚本真的能写、能校验，不碰真仓库

.PARAMETER SkipSecurity
  跳过第 2 段（离线时想快一点）。

.PARAMETER Smoke
  加跑第 4 段冒烟测试。

.PARAMETER ReportPath
  把汇总写成 Markdown 文件。

.PARAMETER AllowWarn
  只有 WARN 时也按通过处理（退出码 0）。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\selfcheck.ps1 -Smoke

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\selfcheck.ps1 -ReportPath .\selfcheck.md
#>
[CmdletBinding()]
param(
  [switch] $SkipSecurity,
  [switch] $Smoke,
  [string] $ReportPath,
  [switch] $AllowWarn
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$workspaceRoot = Split-Path -Parent $root
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$failures = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]
$report = New-Object System.Collections.Generic.List[string]

function Write-Section {
  param([string] $Title)
  Write-Host ''
  Write-Host ('== ' + $Title) -ForegroundColor Cyan
  $report.Add('')
  $report.Add('## ' + $Title)
}

function Add-Failure {
  param([string] $Message)
  $failures.Add($Message)
  $report.Add('- FAIL ' + $Message)
}

function Add-Warning {
  param([string] $Message)
  $warnings.Add($Message)
  $report.Add('- WARN ' + $Message)
}

function Invoke-Child {
  param(
    [string] $Title,
    [string] $Script,
    [string[]] $Arguments = @()
  )

  if (-not (Test-Path -LiteralPath $Script)) {
    Add-Failure ($Title + '：脚本不存在 ' + $Script)
    return 1
  }

  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $raw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previous
  }

  $text = ($raw | Out-String).Trim()
  $lines = @($text -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
  foreach ($line in $lines) { Write-Host ('   ' + $line) }

  if ($code -ne 0) {
    Add-Failure ($Title + ' 失败（退出码 ' + $code + '）')
  } else {
    Write-Host ('   ^ ' + $Title + ' OK') -ForegroundColor Green
    $report.Add('- OK ' + $Title)
  }
  return $code
}

# ---------------------------------------------------------------------------
# 1. 仓库一致性
# ---------------------------------------------------------------------------
Write-Section '1. 仓库一致性'
[void](Invoke-Child -Title 'verify -Full' -Script (Join-Path $root 'scripts/verify.ps1') -Arguments @('-Full'))

# ---------------------------------------------------------------------------
# 2. 发布闸门
# ---------------------------------------------------------------------------
Write-Section '2. 发布闸门（离线）'
if ($SkipSecurity) {
  Write-Host '   已跳过（-SkipSecurity）'
  $report.Add('- SKIP 用户跳过')
} else {
  [void](Invoke-Child -Title 'release-gate' `
      -Script (Join-Path $root 'security-selfcheck/scripts/release-gate.ps1') `
      -Arguments @('-ProjectPath', $root, '-SkipGitGuardian'))

  # 没装 ggshield 是常态，算提示；装了却没跑才是要处理的警告。
  $ggshield = Get-Command ggshield -ErrorAction SilentlyContinue
  if (-not $ggshield) {
    Write-Host '   GitGuardian：未安装 ggshield，只覆盖离线规则' -ForegroundColor DarkGray
    $report.Add('- INFO GitGuardian 未安装（离线规则已跑）')
  } elseif (-not $env:GITGUARDIAN_API_KEY) {
    Add-Warning 'ggshield 已安装但没有 GITGUARDIAN_API_KEY，第 3 步没法跑'
  } else {
    Add-Warning '本次跳过了 GitGuardian（-SkipGitGuardian），发布前应单独跑一次'
  }
}

# ---------------------------------------------------------------------------
# 3. 本机外泄面
# ---------------------------------------------------------------------------
Write-Section '3. 本机外泄面'
Write-Host '   （扫描器不看的：凭据文件、命令历史、临时残留、仓库外副本）'

# 3.1 凭据文件
$credentialPatterns = @('.env', '*.pem', '*.key', '*.p12', '*.pfx', '*.kdbx', '*.npmrc', '*.pypirc', '.netrc')
$credentialHits = @()
foreach ($area in @($root, $workspaceRoot)) {
  if (-not (Test-Path -LiteralPath $area)) { continue }
  foreach ($pattern in $credentialPatterns) {
    $found = @(Get-ChildItem -LiteralPath $area -Recurse -File -Force -Filter $pattern -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\_selftest\\' -and $_.Name -notmatch '\.(example|template|tpl)$' })
    $credentialHits += $found
  }
}
$credentialHits = @($credentialHits | Sort-Object FullName -Unique)
if ($credentialHits.Count -eq 0) {
  Write-Host '   凭据文件：0 个' -ForegroundColor Green
  $report.Add('- 凭据文件：0')
} else {
  foreach ($hit in $credentialHits) {
    Add-Warning ('发现凭据类文件：' + $hit.FullName)
  }
}

# 3.2 命令历史里的 token
$historyFiles = @()
if ($env:APPDATA) { $historyFiles += (Join-Path $env:APPDATA 'Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt') }
if ($env:USERPROFILE) { $historyFiles += (Join-Path $env:USERPROFILE '.dsh\history.txt') }
$historyHit = $false
foreach ($history in $historyFiles) {
  if (-not (Test-Path -LiteralPath $history)) { continue }
  $match = Select-String -LiteralPath $history -Pattern 'ghp_[A-Za-z0-9]', 'github_pat_[A-Za-z0-9]' -ErrorAction SilentlyContinue
  if ($match) {
    $historyHit = $true
    Add-Failure ('命令历史里出现 token 形态：' + $history + '（第 ' + ($match.LineNumber -join ',') + ' 行）')
  }
}
if (-not $historyHit) {
  Write-Host '   命令历史：未发现 token 形态' -ForegroundColor Green
  $report.Add('- 命令历史：干净')
}

# 3.3 临时目录里的导出残留
$tempLeftovers = @()
foreach ($pattern in @('ymn-*', 'you-may-need-*')) {
  $tempLeftovers += @(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter $pattern -ErrorAction SilentlyContinue)
}
$tempLeftovers = @($tempLeftovers | Sort-Object FullName -Unique)
if ($tempLeftovers.Count -eq 0) {
  Write-Host '   临时导出残留：0 个' -ForegroundColor Green
  $report.Add('- 临时导出残留：0')
} else {
  foreach ($left in $tempLeftovers) {
    Add-Warning ('临时目录里还有导出副本（可能含 memory-bank）：' + $left.FullName)
  }
}

# 3.4 仓库外的副本
$outside = @(
  (Join-Path $workspaceRoot '.backups'),
  (Join-Path $workspaceRoot '.dsh\skills\you-may-need-index')
)
if ($env:USERPROFILE) {
  $outside += (Join-Path $env:USERPROFILE '.dsh\skills\you-may-need-index')
}
$seenOutside = 0
foreach ($path in $outside) {
  if (-not (Test-Path -LiteralPath $path)) { continue }
  $count = @(Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue).Count
  Write-Host ('   仓库外副本：' + $path + '（' + $count + ' 个文件）')
  $report.Add('- 仓库外副本：' + $path + '（' + $count + ' 个文件）')
  $seenOutside++
}
if ($seenOutside -eq 0) { $report.Add('- 仓库外副本：无') }

# ---------------------------------------------------------------------------
# 4. 冒烟（可选）
# ---------------------------------------------------------------------------
if ($Smoke) {
  Write-Section '4. 冒烟测试（临时副本）'
  $temp = Join-Path $env:TEMP ('ymn-smoke-' + (Get-Date -Format 'HHmmss'))
  try {
    Copy-Item -LiteralPath $root -Destination $temp -Recurse -Force
    Write-Host ('   副本：' + $temp)

    # 临时副本里没有用户数据；ROUTER.md 若还带着私有路由表，冒烟时 add-memory 的
    # 校验会去找 copy 里不存在的记忆文件。这里统一换成空模板，冒烟只看脚本逻辑。
    $routerTpl = Join-Path $temp 'memory-routing/templates/ROUTER.tpl.md'
    $routerTemp = Join-Path $temp 'memory-routing/ROUTER.md'
    if ((Test-Path -LiteralPath $routerTpl) -and (Test-Path -LiteralPath $routerTemp)) {
      Copy-Item -LiteralPath $routerTpl -Destination $routerTemp -Force
    }

    $newProject = Join-Path $temp 'memory-routing/scripts/new-project.ps1'
    $addMemory = Join-Path $temp 'memory-routing/scripts/add-memory.ps1'
    $backup = Join-Path $temp 'memory-checkpoint/scripts/backup-memory.ps1'
    $tempVerify = Join-Path $temp 'scripts/verify.ps1'
    $backupOut = Join-Path $temp '.smoke-backups'

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      $newProjectArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $newProject,
        '-Slug', 'smoke-test', '-Title', 'Smoke', '-OneLine', '冒烟用项目',
        '-Keywords', 'smoke-test、冒烟', '-NoVerify')
      $null = & $hostExe @newProjectArgs 2>&1
      $c1 = $LASTEXITCODE

      $addMemoryArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $addMemory,
        '-Project', 'smoke-test', '-Topic', 'smoke-topic', '-Scene', '冒烟',
        '-Symptom', '无', '-Cause', '验证', '-Fix', '记录', '-Keywords', 'smoke-topic、冒烟')
      $null = & $hostExe @addMemoryArgs 2>&1
      $c2 = $LASTEXITCODE

      $backupArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $backup,
        '-Project', 'smoke-test', '-OutDir', $backupOut)
      $null = & $hostExe @backupArgs 2>&1
      $c3 = $LASTEXITCODE

      $verifyArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tempVerify)
      $null = & $hostExe @verifyArgs 2>&1
      $c4 = $LASTEXITCODE
    } finally {
      $ErrorActionPreference = $previous
    }

    $smokeSteps = @(
      @{ Name = 'new-project'; Code = $c1 },
      @{ Name = 'add-memory'; Code = $c2 },
      @{ Name = 'backup-memory'; Code = $c3 },
      @{ Name = 'verify（含冒烟项目）'; Code = $c4 }
    )
    foreach ($step in $smokeSteps) {
      if ($step.Code -eq 0) {
        Write-Host ('   OK  ' + $step.Name) -ForegroundColor Green
        $report.Add('- OK 冒烟 ' + $step.Name)
      } else {
        Add-Failure ('冒烟 ' + $step.Name + ' 失败（退出码 ' + $step.Code + '）')
      }
    }
  } catch {
    Add-Failure ('冒烟测试异常：' + $_.Exception.Message)
    Write-Host ('   位置：' + $_.InvocationInfo.PositionMessage) -ForegroundColor DarkGray
  } finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# ---------------------------------------------------------------------------
# 汇总
# ---------------------------------------------------------------------------
Write-Host ''
foreach ($warning in $warnings) { Write-Host ('WARN  ' + $warning) -ForegroundColor Yellow }

$report.Insert(0, '# selfcheck 报告')
$report.Insert(1, '')
$report.Insert(2, '- 时间：' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$report.Insert(3, '- 仓库：' + $root)
$report.Insert(4, '')

if ($ReportPath) {
  $full = if ([System.IO.Path]::IsPathRooted($ReportPath)) { $ReportPath } else { Join-Path $root $ReportPath }
  [System.IO.File]::WriteAllLines($full, $report, [System.Text.UTF8Encoding]::new($false))
  Write-Host ('报告：' + $full)
}

if ($failures.Count -gt 0) {
  Write-Host ('SELFCHECK FAILED: ' + $failures.Count + ' 项') -ForegroundColor Red
  $failures | ForEach-Object { Write-Host ('  - ' + $_) -ForegroundColor Red }
  exit 1
}

if (($warnings.Count -gt 0) -and (-not $AllowWarn)) {
  Write-Host ('SELFCHECK WARN: ' + $warnings.Count + ' 项（加 -AllowWarn 可按通过处理）') -ForegroundColor Yellow
  exit 1
}

Write-Host 'SELFCHECK OK' -ForegroundColor Green
exit 0
