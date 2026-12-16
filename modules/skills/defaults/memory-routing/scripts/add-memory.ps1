#requires -Version 5.1
<#
.SYNOPSIS
  往 memory-bank 里记一条项目记忆：追加条目、补项目 INDEX 行、需要时补 ROUTER 行、跑校验。

.DESCRIPTION
  把「记一条」的机械步骤一次做完：
    1. 按 templates/PROBLEM.md 的格式生成条目（症状 / 环境 / 根因 / 有效做法 / 不要再做 / 通用性）
    2. 追加到 memory-bank/<project>/<topic>.md（不存在就建，并写文件头）
    3. 新主题自动往项目 INDEX.md 的「问题 / 主题 → 文件」表加一行
    4. 新主题自动往 ROUTER.md 加一行（要 -Keywords；不想加路由就 -NoRoute）
    5. 跑 scripts/verify.ps1

  脚本不判断「值不值得记」：根因没验证就别记，或者明确写成「假设，待验证」。

.PARAMETER Project
  项目 slug（memory-bank 下的目录名），或 `_general` 表示跨项目通用记忆。

.PARAMETER Topic
  主题文件名，kebab-case，例如 topic-a、topic-b。

.PARAMETER Scene
  一句话场景，写在条目标题里，例如「双击 exe 没反应」。

.PARAMETER Symptom
  症状：用户看到什么、原始报错/退出码/事件 ID。

.PARAMETER Context
  环境/触发条件：系统版本、策略、DPI、启动方式、前置操作。

.PARAMETER Cause
  根因：已确认的机制；不确定的写「假设，待验证」。

.PARAMETER Fix
  有效做法：下一步直接照做的做法。多个步骤用换行或「；」分隔，脚本编号。

.PARAMETER VerifyBy
  验证方法：命令或观察点。

.PARAMETER Dont
  不要再做：踩过的死路，以及为什么。

.PARAMETER Reusable
  标记为「可复用」。第二个项目再遇到才蒸馏到 `_general/`。

.PARAMETER Keywords
  新主题的触发词（用户会怎么说）。新增主题且要加路由时必填。

.PARAMETER NoRoute
  新主题也不加 ROUTER 行（例如并进已有主题文件时）。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\add-memory.ps1 `
    -Project my-project -Topic topic-name `
    -Scene '双击 exe 没反应' -Symptom '双击后无窗口，任务管理器看不到进程' `
    -Context 'Windows 11，Smart App Control 开启' `
    -Cause '未签名 exe 被 SAC 拦截，事件 3033' `
    -Fix '查 VerifiedAndReputablePolicyState；改用受信任签名或关闭 SAC' `
    -VerifyBy '事件查看器 CodeIntegrity 日志' -Reusable
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string] $Project,

  [Parameter(Mandatory = $true)]
  [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
  [string] $Topic,

  [Parameter(Mandatory = $true)]
  [string] $Scene,

  [Parameter(Mandatory = $true)]
  [string] $Symptom,

  [string] $Context = '未记录',

  [Parameter(Mandatory = $true)]
  [string] $Cause,

  [Parameter(Mandatory = $true)]
  [string] $Fix,

  [string] $VerifyBy = '未记录',

  [string] $Dont = '—',

  [switch] $Reusable,

  [string] $Keywords,

  [switch] $NoRoute,

  [switch] $CreateProject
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
$projectDir = Join-Path $bank $Project
$topicPath = Join-Path $projectDir ($Topic + '.md')
$indexPath = Join-Path $projectDir 'INDEX.md'
$routerPath = Join-Path $root 'ROUTER.md'
$date = Get-Date -Format 'yyyy-MM-dd'
$isGeneral = ($Project -eq '_general')

if (-not (Test-Path -LiteralPath $bank)) {
  Write-Host ('找不到存储区：' + $bank) -ForegroundColor Red
  exit 1
}
if (-not $isGeneral) {
  if (-not (Test-Path -LiteralPath $projectDir)) {
    if (-not $CreateProject) {
      Write-Host ('项目记忆不存在：' + $Project) -ForegroundColor Red
      Write-Host '先建项目：memory-routing\scripts\new-project.ps1 -Slug ... -Title ... -OneLine ... -Keywords ...' -ForegroundColor Yellow
      Write-Host '或者给本命令加 -CreateProject：按 slug 自动建骨架（Title/OneLine 先填占位）。' -ForegroundColor Yellow
      exit 1
    }
    if (-not $Keywords) {
      Write-Host '-CreateProject 自动建项目需要 -Keywords（用户会怎么说），否则 ROUTER 加不了有意义的路由。' -ForegroundColor Red
      exit 1
    }

    $hostExe = (Get-Process -Id $PID).Path
    if (-not $hostExe) { $hostExe = 'powershell.exe' }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'new-project.ps1') `
      -Slug $Project -Title $Project -OneLine '待补：这个项目是什么' -Keywords $Project -NoVerify
    if ($LASTEXITCODE -ne 0) {
      Write-Host '自动建项目失败，先手工跑 new-project.ps1。' -ForegroundColor Red
      exit 1
    }
    Write-Host ('  auto   已建项目骨架 memory-bank/' + $Project + '（Title/OneLine 是占位，记得改）') -ForegroundColor Yellow
  }
  if (-not (Test-Path -LiteralPath $indexPath)) {
    Write-Host ('项目缺少 INDEX.md：' + $indexPath) -ForegroundColor Red
    exit 1
  }
}
New-Item -ItemType Directory -Force -Path $projectDir | Out-Null

$isNewTopic = -not (Test-Path -LiteralPath $topicPath)
if ($isNewTopic -and (-not $NoRoute) -and (-not $Keywords)) {
  Write-Host '新增主题会加一条 ROUTER 路由，需要 -Keywords（用户会怎么说）。' -ForegroundColor Red
  Write-Host '不想加路由就加 -NoRoute（例如内容其实属于已有主题）。' -ForegroundColor Yellow
  exit 1
}

# ---- 1. 生成条目 -----------------------------------------------------------
$steps = @($Fix -split '\r?\n|；|;' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
if ($steps.Count -eq 0) {
  Write-Host '有效做法（-Fix）不能为空。' -ForegroundColor Red
  exit 1
}
$fixBlock = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt $steps.Count; $i++) {
  $fixBlock.Add('  ' + ($i + 1) + '. ' + $steps[$i])
}

$reuse = '项目特定'
if ($Reusable) { $reuse = '可复用（第二个项目再遇到就蒸馏到 `_general/`）' }

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('## ' + $date + ' · ' + $Scene)
$lines.Add('')
$lines.Add('- **症状**：' + $Symptom.Trim())
$lines.Add('- **环境/触发**：' + $Context.Trim())
$lines.Add('- **根因**：' + $Cause.Trim())
$lines.Add('- **有效做法**：')
foreach ($step in $fixBlock) { $lines.Add($step) }
$lines.Add('- **验证方法**：' + $VerifyBy.Trim())
$lines.Add('- **不要再做**：' + $Dont.Trim())
$lines.Add('- **通用性**：' + $reuse)

# ---- 2. 写入文件 -----------------------------------------------------------
if ($isNewTopic) {
  $header = '# ' + $Project + ' · ' + $Topic + ' 记忆'
  if ($isGeneral) { $header = '# 通用记忆 · ' + $Topic }
  Write-Utf8Text -Path $topicPath -Text (($header + "`n`n" + ($lines -join "`n")) + "`n")
  Write-Host ('  create  memory-bank/' + $Project + '/' + $Topic + '.md') -ForegroundColor Yellow
} else {
  $old = Read-Utf8Text $topicPath
  $newline = "`n"
  if ($old.Contains("`r`n")) { $newline = "`r`n" }
  $body = ($lines -join $newline)
  Write-Utf8Text -Path $topicPath -Text ($old.TrimEnd() + $newline + $newline + $body + $newline)
  Write-Host ('  append  memory-bank/' + $Project + '/' + $Topic + '.md') -ForegroundColor Yellow
}

# ---- 3. 项目 INDEX 加行 ----------------------------------------------------
if (-not $isGeneral) {
  $label = $Topic
  if ($Keywords) { $label = Format-TableCells $Keywords }
  $row = '| ' + $label + ' | `' + $Topic + '.md` |'
  $added = Add-TableRow -Path $indexPath -HeaderPrefix '| 问题 / 主题' -Row $row -SkipIfContains ('`' + $Topic + '.md`')
  if ($added) { Write-Host '  update  INDEX.md' -ForegroundColor Yellow }
}

# ---- 4. ROUTER 加行 --------------------------------------------------------
if ($isNewTopic -and (-not $NoRoute)) {
  $routerText = Read-Utf8Text $routerPath
  $target = 'memory-bank/' + $Project + '/' + $Topic + '.md'
  if ($routerText.Contains('`' + $target + '`')) {
    Write-Host '  skip    ROUTER.md（已有这个目标的行）' -ForegroundColor DarkGray
  } else {
    $row = '| ' + (Format-TableCells $Keywords) + ' | `' + $target + '` |'
    [void](Add-TableRow -Path $routerPath -HeaderPrefix '| 用户会怎么说' -Row $row)
    Write-Host '  update  ROUTER.md' -ForegroundColor Yellow
  }
}

# ---- 5. 校验 ---------------------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

Write-Host ''
& $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1')
$verifyCode = $LASTEXITCODE

Write-Host ''
if ($verifyCode -eq 0) {
  Write-Host '记完了。' -ForegroundColor Green
  if ((-not $Reusable) -and (-not $isGeneral)) {
    Write-Host '如果这条在第二个项目也成立，补 -Reusable 或手动蒸馏到 memory-bank/_general/。'
  }
} else {
  Write-Host '校验没过，按上面的报错改。' -ForegroundColor Yellow
}
exit $verifyCode
