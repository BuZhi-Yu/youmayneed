#requires -Version 5.1
<#
.SYNOPSIS
  新建一个项目记忆：建 memory-bank/<slug>/INDEX.md、往 ROUTER.md 加一行、跑校验。

.DESCRIPTION
  把「加一个项目」的机械步骤一次做完：
    1. 用 templates/PROJECT_INDEX.md 生成 memory-bank/<slug>/INDEX.md
    2. 需要的话再生成 design-thinking.md（templates/PROJECT_THINKING.md）
    3. 在 ROUTER.md 的路由表加一行「用户会怎么说 → INDEX.md」
    4. 跑 scripts/verify.ps1

  脚本只负责骨架，判断「这个项目是什么」仍然是人的事；生成出来的 <...> 占位要自己填。

.PARAMETER Slug
  目录名，kebab-case，例如 my-project。

.PARAMETER Title
  项目显示名，例如「我的项目」。

.PARAMETER OneLine
  一句话：这个项目是什么。

.PARAMETER Keywords
  触发词：用户会怎么问这个项目（顿号分隔）。这一列决定路由准不准。

.PARAMETER Location
  项目位置，默认 `<workspace>/<slug>`。

.PARAMETER Stack
  技术栈，默认「待补」。

.PARAMETER Entry
  入口文件/命令，默认「待补」。

.PARAMETER WithThinking
  同时生成 design-thinking.md（产品思路骨架）。

.PARAMETER Force
  目录已存在时覆盖 INDEX.md。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\new-project.ps1 `
    -Slug my-app -Title 'My App' -OneLine '一个本地笔记工具' `
    -Keywords 'My App、笔记工具、本地笔记' -Stack '.NET 8 / Avalonia' -Entry 'MyApp.exe'
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
  [string] $Slug,

  [Parameter(Mandatory = $true)]
  [string] $Title,

  [Parameter(Mandatory = $true)]
  [string] $OneLine,

  [Parameter(Mandatory = $true)]
  [string] $Keywords,

  [string] $Location,

  [string] $Stack = '待补',

  [string] $Entry = '待补',

  [switch] $WithThinking,

  [switch] $Force,

  [switch] $NoVerify
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

. (Join-Path $PSScriptRoot 'lib-memory.ps1')

$root = Split-Path -Parent $PSScriptRoot
$repoRoot = Split-Path -Parent $root
$pluginRoot = $null
$candidate = $repoRoot
while ($candidate) {
  if (Test-Path -LiteralPath (Join-Path $candidate 'package.json')) { $pluginRoot = $candidate; break }
  $parent = Split-Path -Parent $candidate
  if (-not $parent -or $parent -eq $candidate) { break }
  $candidate = $parent
}
$dataRoot = $repoRoot
if ($pluginRoot -and (Test-Path -LiteralPath (Join-Path $pluginRoot 'user'))) { $dataRoot = Join-Path $pluginRoot 'user' }
$bank = Join-Path $dataRoot 'memory-bank'
$projectDir = Join-Path $bank $Slug
$indexPath = Join-Path $projectDir 'INDEX.md'
$routerPath = Join-Path $root 'ROUTER.md'
$templatePath = Join-Path $root 'templates/PROJECT_INDEX.md'
$date = Get-Date -Format 'yyyy-MM-dd'

if (-not (Test-Path -LiteralPath $bank)) {
  New-Item -ItemType Directory -Force -Path $bank | Out-Null
  Write-Host ('已创建存储区：' + $bank) -ForegroundColor Yellow
}
if (-not (Test-Path -LiteralPath $routerPath)) {
  Write-Host ('找不到 ROUTER.md：' + $routerPath) -ForegroundColor Red
  exit 1
}
if (-not (Test-Path -LiteralPath $templatePath)) {
  Write-Host ('找不到模板：' + $templatePath) -ForegroundColor Red
  exit 1
}

$routerText = Read-Utf8Text $routerPath
if ($routerText.Contains('memory-bank/' + $Slug + '/')) {
  Write-Host ('ROUTER.md 里已经有 ' + $Slug + '，不重复添加。') -ForegroundColor Red
  exit 1
}
if ((Test-Path -LiteralPath $indexPath) -and (-not $Force)) {
  Write-Host ('项目记忆已存在：' + $indexPath + '（要覆盖加 -Force）') -ForegroundColor Red
  exit 1
}
if (-not $Location) { $Location = '<workspace>/' + $Slug }

# ---- 1. 生成 INDEX.md ------------------------------------------------------
New-Item -ItemType Directory -Force -Path $projectDir | Out-Null

$text = Read-Utf8Text $templatePath
$newline = "`n"
if ($text.Contains("`r`n")) { $newline = "`r`n" }

$text = $text.Replace('<项目名>', $Title)
$text = $text.Replace('<一句话是什么>', $OneLine)
$text = $text.Replace('<workspace>/<project-path>', $Location)
$text = $text.Replace('<进行中 / 已完成 / 被策略阻塞 / 已归档>（<日期>）', '进行中（' + $date + '）')
$text = $text.Replace('<语言 / 框架 / 关键依赖>', $Stack)
$text = $text.Replace('<启动/构建/主文件>', $Entry)
$text = $text.Replace('<YYYY-MM-DD>', $date)

# 模板里的示例主题行只是示范；真实主题由 add-memory.ps1 记录时自动补行。
$text = (@($text -split '\r?\n') | Where-Object { $_ -notmatch '<topic>\.md' }) -join $newline

Write-Utf8Text -Path $indexPath -Text $text
Write-Host ('  create  memory-bank/' + $Slug + '/INDEX.md') -ForegroundColor Yellow

# ---- 2. 可选：design-thinking.md ------------------------------------------
if ($WithThinking) {
  $thinkingTemplate = Join-Path $root 'templates/PROJECT_THINKING.md'
  $thinking = Read-Utf8Text $thinkingTemplate
  $thinking = $thinking.Replace('<项目名>', $Title)
  $thinking = $thinking.Replace('<这个项目到底是什么，不是什么>', $OneLine)
  Write-Utf8Text -Path (Join-Path $projectDir 'design-thinking.md') -Text $thinking
  Write-Host ('  create  memory-bank/' + $Slug + '/design-thinking.md') -ForegroundColor Yellow
}

# ---- 3. ROUTER.md 加一行 ---------------------------------------------------
$row = '| ' + (Format-TableCells $Keywords) + ' | `memory-bank/' + $Slug + '/INDEX.md` |'
$added = Add-TableRow -Path $routerPath -HeaderPrefix '| 用户会怎么说' -Row $row
if ($added) {
  Write-Host '  update  ROUTER.md' -ForegroundColor Yellow
} else {
  Write-Host '  skip    ROUTER.md（已有同一路径的行）' -ForegroundColor DarkGray
}

# ---- 4. 校验 ---------------------------------------------------------------
if ($NoVerify) { exit 0 }

$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

Write-Host ''
& $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1')
$verifyCode = $LASTEXITCODE

Write-Host ''
Write-Host '接下来做三件事：' -ForegroundColor Cyan
Write-Host ('  1. 填 memory-bank/' + $Slug + '/INDEX.md 里的 <...> 占位：最重要的 3 条、当前未解决、相关文件。')
Write-Host ('  2. 有踩坑就记：memory-routing\scripts\add-memory.ps1 -Project ' + $Slug + ' -Topic <主题> ...')
Write-Host '  3. 产品思路要留档就补 -WithThinking 生成的 design-thinking.md。'
exit $verifyCode
