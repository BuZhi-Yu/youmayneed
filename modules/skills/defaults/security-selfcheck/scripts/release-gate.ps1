<#
.SYNOPSIS
  发布前安全闸门：一条命令跑完「脱敏检查 → API Key 纪律 → GitGuardian」，并给出放行/阻断结论。

.DESCRIPTION
  这是 skill 的入口工作流，按顺序执行：
    1. scan-sources   离线脱敏扫描（真名/私人邮箱/电脑用户名/本机路径/真人测试数据/常见密钥）
    2. audit-env      API Key 纪律（.gitignore、.env.example、硬编码、CI Secrets）
    3. ggshield       可选，GitGuardian 官方 600+ 密钥检测（有 GITGUARDIAN_API_KEY 且装了 ggshield 时）

  退出码：0 PASS（可发布）；1 WARN（建议处理后发布）；2 BLOCK（禁止发布）。

.PARAMETER ProjectPath
  项目根目录，默认当前目录。

.PARAMETER Target
  发布物目录（构建产物），例如 dist、build、release。给了就只扫这个目录做脱敏检查；
  不给则扫描整个项目（推荐在干净的 CI 工作区里用）。

.PARAMETER ReportPath
  把 Markdown 报告写到该路径（例如 release-check-2026-12-05.md）。

.PARAMETER RequireGitGuardian
  要求 GitHub Actions 里已接入 GitGuardian（audit-env 的检查项）。

.PARAMETER SkipGitGuardian
  即使环境里有 GITGUARDIAN_API_KEY 也不调用 ggshield（离线模式）。

.PARAMETER AllowWarn
  WARN 也按 PASS 处理，退出码 0。默认 WARN 退出码 1。

.PARAMETER AsJson
  输出 JSON 汇总，而不是人类可读报告。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File release-gate.ps1 -ProjectPath . -Target .\dist -ReportPath .\release-check.md

  发布前对 dist 做脱敏检查 + API Key 纪律检查，并写报告。
#>
[CmdletBinding()]
param(
  [string] $ProjectPath = '.',
  [string] $Target,
  [string] $ReportPath,
  [switch] $RequireGitGuardian,
  [switch] $SkipGitGuardian,
  [switch] $AllowWarn,
  [switch] $AsJson
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$scriptDir = Split-Path -Parent $PSCommandPath
$scanScript = Join-Path $scriptDir 'scan-sources.ps1'
$auditScript = Join-Path $scriptDir 'audit-env.ps1'
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

function Invoke-JsonScript {
  param([string] $Script, [string[]] $Arguments)
  $raw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1
  $code = $LASTEXITCODE
  $text = ($raw | Out-String)
  $obj = $null
  try { $obj = $text | ConvertFrom-Json } catch { }
  return [pscustomobject]@{ Code = $code; Data = $obj; Raw = $text }
}

$startedAt = Get-Date
$results = New-Object System.Collections.ArrayList
$blocks = New-Object System.Collections.ArrayList
$warns = New-Object System.Collections.ArrayList

# ---------------------------------------------------------------------------
# 1. 脱敏扫描
# ---------------------------------------------------------------------------
$scanTarget = if ($Target) { (Resolve-Path -LiteralPath (Join-Path $root $Target) -ErrorAction SilentlyContinue) } else { $null }
if ($Target -and $null -eq $scanTarget) {
  Write-Host ('发布物目录不存在：{0}' -f (Join-Path $root $Target)) -ForegroundColor Red
  exit 2
}
$scanPath = if ($scanTarget) { $scanTarget.Path } else { $root }
$scanArgs = @('-Path', $scanPath, '-Json')
$scan = Invoke-JsonScript -Script $scanScript -Arguments $scanArgs
if ($null -eq $scan.Data) {
  [void]$blocks.Add('scan-sources 未能返回结果：' + $scan.Raw.Trim())
} else {
  [void]$results.Add([pscustomobject]@{ Name = '脱敏扫描 scan-sources'; Code = $scan.Code; Data = $scan.Data })
  foreach ($f in @($scan.Data.findings)) {
    if ($f.severity -eq 'high') { [void]$blocks.Add(('{0}:{1} {2}（{3}）' -f $f.file, $f.line, $f.title, $f.evidence)) }
    elseif ($f.severity -eq 'medium') { [void]$warns.Add(('{0}:{1} {2}（{3}）' -f $f.file, $f.line, $f.title, $f.evidence)) }
    else { [void]$warns.Add(('{0}:{1} {2}（{3}，低风险）' -f $f.file, $f.line, $f.title, $f.evidence)) }
  }
}

# ---------------------------------------------------------------------------
# 2. API Key 纪律
# ---------------------------------------------------------------------------
$auditArgs = @('-ProjectPath', $root, '-Json')
if ($RequireGitGuardian) { $auditArgs += '-RequireGitGuardian' }
$audit = Invoke-JsonScript -Script $auditScript -Arguments $auditArgs
if ($null -eq $audit.Data) {
  [void]$blocks.Add('audit-env 未能返回结果：' + $audit.Raw.Trim())
} else {
  [void]$results.Add([pscustomobject]@{ Name = 'API Key 纪律 audit-env'; Code = $audit.Code; Data = $audit.Data })
  foreach ($c in @($audit.Data.checks)) {
    if ($c.status -eq 'BLOCK') { [void]$blocks.Add(('{0}：{1}' -f $c.title, $c.detail)) }
    elseif ($c.status -eq 'WARN') { [void]$warns.Add(('{0}：{1}' -f $c.title, $c.detail)) }
  }
}

# ---------------------------------------------------------------------------
# 3. GitGuardian（可选，联网）
# ---------------------------------------------------------------------------
$gg = [pscustomobject]@{ Status = 'skipped'; Detail = '未设置 GITGUARDIAN_API_KEY 或已用 -SkipGitGuardian'; Files = @() }
$ggCmd = Get-Command ggshield -ErrorAction SilentlyContinue
if ($SkipGitGuardian) {
  $gg = [pscustomobject]@{ Status = 'skipped'; Detail = '用户使用 -SkipGitGuardian 跳过'; Files = @() }
} elseif (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  $gg = [pscustomobject]@{ Status = 'skipped'; Detail = '未安装 git，ggshield 的 repo/path 命令无法使用'; Files = @() }
} elseif ($null -eq $ggCmd) {
  $gg = [pscustomobject]@{ Status = 'skipped'; Detail = '未安装 ggshield；安装方式见 references/gitguardian.md'; Files = @() }
} elseif ([string]::IsNullOrWhiteSpace($env:GITGUARDIAN_API_KEY)) {
  $gg = [pscustomobject]@{ Status = 'skipped'; Detail = '未设置 GITGUARDIAN_API_KEY；先 ggshield auth login 或注入环境变量'; Files = @() }
} else {
  Write-Host '  → 调用 ggshield secret scan ...（联网，可能需要几秒）' -ForegroundColor DarkGray
  $ggArgs = if ($scanTarget) { @('secret', 'scan', 'path', '--recursive', '--yes', $scanTarget.Path, '--format', 'json') } else { @('secret', 'scan', 'repo', $root, '--format', 'json') }
  $ggRaw = & $ggCmd.Source @ggArgs 2>&1
  $ggCode = $LASTEXITCODE
  $ggText = ($ggRaw | Out-String)
  $ggJson = $null
  try { $ggJson = $ggText | ConvertFrom-Json } catch { }
  $ggStatus = if ($ggCode -eq 0) { 'pass' } elseif ($ggCode -eq 1) { 'block' } else { 'error' }
  $detail = switch ($ggCode) {
    0 { '未发现泄露密钥' }
    1 { '发现泄露密钥（ggshield 退出码 1）' }
    3 { 'GitGuardian 认证失败（退出码 3），检查 API Key' }
    4 { 'GitGuardian 服务不可达或未扫描（退出码 4）' }
    default { ('ggshield 返回退出码 {0}' -f $ggCode) }
  }
  $hits = @()
  if ($null -ne $ggJson -and $ggJson.PSObject.Properties['entities_with_incidents']) {
    foreach ($entity in @($ggJson.entities_with_incidents)) {
      foreach ($inc in @($entity.incidents)) {
        $hits += ('{0}（{1}，{2}）' -f $entity.filename, $inc.detector_name, $inc.detector_group)
      }
    }
  }
  if ($ggStatus -eq 'block') { foreach ($h in $hits) { [void]$blocks.Add('GitGuardian：' + $h) }; if ($hits.Count -eq 0) { [void]$blocks.Add('GitGuardian 报告了泄露，但未能解析 JSON 明细；请直接运行 ggshield 查看。') } }
  elseif ($ggStatus -eq 'error') { [void]$warns.Add('GitGuardian 未完成扫描：' + $detail + '；发布前应重跑，避免把「没扫」当成「没问题」。') }
  $gg = [pscustomobject]@{ Status = $ggStatus; Detail = $detail; Files = $hits }
  [void]$results.Add([pscustomobject]@{ Name = 'GitGuardian ggshield'; Code = $ggCode; Data = $gg })
}

# ---------------------------------------------------------------------------
# 结论
# ---------------------------------------------------------------------------
$verdict = if ($blocks.Count -gt 0) { 'BLOCK' } elseif ($warns.Count -gt 0) { 'WARN' } else { 'PASS' }
$exitCode = switch ($verdict) { 'BLOCK' { 2 } 'WARN' { if ($AllowWarn) { 0 } else { 1 } } default { 0 } }
$duration = [Math]::Round(((Get-Date) - $startedAt).TotalSeconds, 1)

$report = [pscustomobject]@{
  tool = 'security-selfcheck/release-gate'
  version = 1
  checkedAt = $startedAt.ToString('o')
  durationSeconds = $duration
  project = $root
  target = if ($scanTarget) { $scanTarget.Path } else { '(整个项目)' }
  verdict = $verdict
  blocks = @($blocks)
  warns = @($warns)
  gitguardian = $gg
  stages = @($results | ForEach-Object { [pscustomobject]@{ name = $_.Name; exitCode = $_.Code } })
  exitCode = $exitCode
}

if ($AsJson) {
  $report | ConvertTo-Json -Depth 8
  exit $exitCode
}

$sb = New-Object System.Text.StringBuilder
function Add-Line([string] $Text = '', [string] $Color = 'Gray') {
  Write-Host $Text -ForegroundColor $Color
  [void]$sb.AppendLine($Text)
}

Add-Line ''
Add-Line '============================================' 'Cyan'
Add-Line ' 发布前安全闸门 · release-gate' 'Cyan'
Add-Line '============================================' 'Cyan'
Add-Line (' 项目：{0}' -f $root)
Add-Line (' 扫描范围：{0}' -f $report.target)
Add-Line (' 时间：{0}' -f $startedAt.ToString('yyyy-MM-dd HH:mm:ss'))
Add-Line ''
foreach ($stage in $results) {
  $mark = if ($stage.Code -eq 0) { 'OK  ' } else { '待处理' }
  Add-Line (' [{0}] {1}' -f $mark, $stage.Name) 'White'
}
Add-Line (' [info] GitGuardian：{0} — {1}' -f $gg.Status, $gg.Detail) 'White'
Add-Line ''

if ($blocks.Count -gt 0) {
  Add-Line ('阻断项（{0}）— 不处理不能发布：' -f $blocks.Count) 'Red'
  $i = 0
  foreach ($b in $blocks) { $i++; Add-Line ('  {0}. {1}' -f $i, $b) 'Red' }
  Add-Line ''
}
if ($warns.Count -gt 0) {
  Add-Line ('待确认项（{0}）— 建议发布前处理：' -f $warns.Count) 'Yellow'
  $i = 0
  foreach ($w in $warns) { $i++; Add-Line ('  {0}. {1}' -f $i, $w) 'Yellow' }
  Add-Line ''
}

$verdictText = switch ($verdict) {
  'BLOCK' { '结论：BLOCK — 存在阻断项，禁止发布。' }
  'WARN' { '结论：WARN — 无阻断项，建议先确认待确认项再发布。' }
  default { '结论：PASS — 可以发布。' }
}
$verdictColor = if ($verdict -eq 'BLOCK') { 'Red' } elseif ($verdict -eq 'WARN') { 'Yellow' } else { 'Green' }
Add-Line $verdictText $verdictColor
Add-Line ('用时 {0}s；离线扫描只覆盖本地规则，GitGuardian 负责 600+ 密钥特征。' -f $duration) 'DarkGray'
Add-Line ''
Add-Line '操作清单：' 'Cyan'
Add-Line '  1) 阻断项逐条修复：换占位值 / 移除文件 / 轮换密钥；'
Add-Line '  2) 已泄露的真实密钥：先去控制台吊销，再清理 git 历史（git filter-repo 或 BFG）；'
Add-Line '  3) 修完后重新运行本脚本，直到 PASS；把报告附在发布单里。'
Add-Line ''

if ($ReportPath) {
  $fullReport = Join-Path $root $ReportPath
  $md = @()
  $md += '# 发布前安全自检报告'
  $md += ''
  $md += ('- 项目：`{0}`' -f $root)
  $md += ('- 扫描范围：`{0}`' -f $report.target)
  $md += ('- 时间：{0}' -f $startedAt.ToString('yyyy-MM-dd HH:mm:ss'))
  $md += ('- 结论：**{0}**' -f $verdict)
  $md += ''
  $md += '## 检查阶段'
  $md += ''
  $md += '| 阶段 | 结果 |'
  $md += '|---|---|'
  foreach ($stage in $results) { $md += ('| {0} | exit {1} |' -f $stage.Name, $stage.Code) }
  $md += ('| GitGuardian | {0} — {1} |' -f $gg.Status, $gg.Detail)
  $md += ''
  $md += '## 阻断项'
  $md += ''
  if ($blocks.Count -eq 0) { $md += '无。' } else { foreach ($b in $blocks) { $md += ('- [ ] ' + $b) } }
  $md += ''
  $md += '## 待确认项'
  $md += ''
  if ($warns.Count -eq 0) { $md += '无。' } else { foreach ($w in $warns) { $md += ('- [ ] ' + $w) } }
  $md += ''
  $md += '## 复跑命令'
  $md += ''
  $md += '```powershell'
  $md += ('powershell -NoProfile -ExecutionPolicy Bypass -File "{0}" -ProjectPath "{1}"{2}' -f $PSCommandPath, $root, $(if ($Target) { ' -Target ' + $Target } else { '' }))
  $md += '```'
  $md += ''
  $md += '---'
  $md += ''
  $md += '由 security-selfcheck skill 生成；报告不含密钥原文，证据均打码。'
  [System.IO.File]::WriteAllLines($fullReport, $md, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host ('报告已写入：{0}' -f $fullReport) -ForegroundColor Cyan
}

exit $exitCode
