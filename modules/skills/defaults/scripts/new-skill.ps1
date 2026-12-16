#requires -Version 5.1
<#
.SYNOPSIS
  新建一个归档 skill：建目录、套模板、往 INDEX.md 加一行、同步文档并自检。

.DESCRIPTION
  一次把「加 skill」需要的文件都摆好，避免漏掉索引或文档：
    1. 建 <name>/SKILL.md 与 <name>/LESSONS.md（用 templates/）
    2. 往 INDEX.md 索引表末尾加一行
    3. 往 INSTALL.md 依赖表加一行（先写「待补」，之后改成真实依赖）
    4. 跑 scripts/sync-docs.ps1、scripts/verify.ps1

.PARAMETER Name
  目录名，kebab-case（如 desktop-pet-release）。必须与 frontmatter 的 name 一致。

.PARAMETER Trigger
  触发场景：写用户会怎么说，顿号分隔。这一列决定路由准不准。

.PARAMETER OneLine
  一句话说明这个 skill 做什么、产出什么。用在 README 的 skill 清单里。

.PARAMETER NotFor
  什么情况下不要用。防止路由过头。

.PARAMETER Dependencies
  INSTALL.md 依赖表里写的依赖，默认「待补」。

.PARAMETER Force
  目录已存在时覆盖 SKILL.md / LESSONS.md（不删目录里的其它文件）。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/new-skill.ps1 -Name pdf-compare `
    -Trigger 'PDF 对比、版本差异、合同改了什么' `
    -OneLine '把两版 PDF 的差异标出来并给出变更清单' `
    -NotFor '只做格式转换、不涉及版本对比'
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
  [string] $Name,

  [Parameter(Mandatory = $true)]
  [string] $Trigger,

  [Parameter(Mandatory = $true)]
  [string] $OneLine,

  [Parameter(Mandatory = $true)]
  [string] $NotFor,

  [string] $Dependencies = '待补',

  [switch] $Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

. (Join-Path $PSScriptRoot 'lib-index.ps1')

$root = Split-Path -Parent $PSScriptRoot
$indexPath = Join-Path $root 'INDEX.md'
$installPath = Join-Path $root 'INSTALL.md'
$skillDir = Join-Path $root $Name
$skillFile = Join-Path $skillDir 'SKILL.md'
$lessonsFile = Join-Path $skillDir 'LESSONS.md'
$date = Get-Date -Format 'yyyy-MM-dd'

function ConvertTo-TableCell {
  param([string] $Text)
  return ($Text -replace '[\r\n]+', ' ').Replace('|', '｜')
}

function ConvertTo-YamlValue {
  param([string] $Text)
  return ($Text -replace '[\r\n]+', ' ').Replace('"', "'")
}

# ---- 前置检查 -------------------------------------------------------------
if (-not (Test-Path -LiteralPath $indexPath)) {
  Write-Host ('找不到 INDEX.md：' + $indexPath) -ForegroundColor Red
  exit 1
}
if (-not (Test-Path -LiteralPath $installPath)) {
  Write-Host ('找不到 INSTALL.md：' + $installPath) -ForegroundColor Red
  exit 1
}

$existing = @(Get-IndexRows -IndexPath $indexPath | Where-Object { $_.Skill -eq $Name })
if ($existing.Count -gt 0) {
  Write-Host ('INDEX.md 里已经有 ' + $Name + '，不重复添加。') -ForegroundColor Red
  exit 1
}
if ((Test-Path -LiteralPath $skillDir) -and (-not $Force)) {
  Write-Host ('目录已存在：' + $skillDir + '（要覆盖模板文件加 -Force）') -ForegroundColor Red
  exit 1
}

# ---- 1. 目录与模板 --------------------------------------------------------
New-Item -ItemType Directory -Force -Path $skillDir | Out-Null

$safeOneLine = ConvertTo-YamlValue $OneLine
$safeTrigger = ConvertTo-YamlValue $Trigger

function New-FromTemplate {
  param(
    [string] $TemplatePath,
    [string] $TargetPath
  )

  $text = Read-TextFile $TemplatePath
  $text = $text.Replace('{{name}}', $Name)
  $text = $text.Replace('{{date}}', $date)
  $text = $text.Replace('{{oneLine}}', $safeOneLine)
  $text = $text.Replace('{{trigger}}', $safeTrigger)
  $text = $text.Replace('{{notFor}}', (ConvertTo-YamlValue $NotFor))
  Write-TextFile -Path $TargetPath -Text $text
}

New-FromTemplate -TemplatePath (Join-Path $root 'templates/SKILL.tpl.md') -TargetPath $skillFile
New-FromTemplate -TemplatePath (Join-Path $root 'templates/LESSONS.tpl.md') -TargetPath $lessonsFile
Write-Host ('  create  ' + $Name + '/SKILL.md、' + $Name + '/LESSONS.md') -ForegroundColor Yellow

# ---- 2. INDEX.md 加一行 ---------------------------------------------------
$indexRow = '| ' + (ConvertTo-TableCell $Trigger) + ' | `' + $Name + '/` | ' + (ConvertTo-TableCell $OneLine) + ' | `' + $Name + '/SKILL.md` | ' + (ConvertTo-TableCell $NotFor) + ' |'
Add-MarkdownTableRow -Path $indexPath -HeaderPrefix '| 触发场景' -Row $indexRow
Write-Host '  update  INDEX.md' -ForegroundColor Yellow

# ---- 3. INSTALL.md 依赖表加一行 ------------------------------------------
$installRow = '| `' + $Name + '` | ' + (ConvertTo-TableCell $Dependencies) + ' | — |'
Add-MarkdownTableRow -Path $installPath -HeaderPrefix '| skill | 必需' -Row $installRow
Write-Host '  update  INSTALL.md' -ForegroundColor Yellow

# ---- 4. 同步文档 + 自检 ---------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

& $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'sync-docs.ps1')
if ($LASTEXITCODE -ne 0) {
  Write-Host 'sync-docs 失败，先修上面报的错。' -ForegroundColor Red
  exit 1
}

Write-Host ''
& $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1')
$verifyCode = $LASTEXITCODE

Write-Host ''
Write-Host '接下来做这三件事：' -ForegroundColor Cyan
Write-Host ('  1. 填 ' + $Name + '/SKILL.md 里的「待补」：工作流、资源、边界。frontmatter 的 description 要写清「做什么 + 什么时候用」。')
Write-Host ('  2. 把 INSTALL.md 依赖表里 ' + $Name + ' 那行的「待补」改成真实依赖。')
Write-Host '  3. 真正用过一次后，按 EVOLUTION.md 往 LESSONS.md 记一条。'
Write-Host ''
if ($verifyCode -ne 0) {
  Write-Host 'verify 还有失败项（多半是上面的「待补」还没填完），改完再跑：' -ForegroundColor Yellow
  Write-Host '  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -Full'
  exit 1
}
exit 0
