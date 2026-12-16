<#
.SYNOPSIS
  自检：验证 scan-sources.ps1 的命中率与放行逻辑。全部数据为合成假值。

.DESCRIPTION
  运行两组样例：
    positive/  必须命中 22 条规则（含行内抑制、CID 校验、占位符放行）
    clean/     必须零命中（占位符、example 域、RFC 5737 地址、env 引用）
  用 powershell/pwsh 子进程运行扫描器，隔离会话状态。退出码 0 通过，1 失败。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File run-selftest.ps1
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $PSCommandPath
$skillRoot = Split-Path -Parent $here
$scanner = Join-Path $skillRoot 'scripts/scan-sources.ps1'

$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

function Invoke-Scan([string] $target) {
  $stdout = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $scanner -Path $target -Json -IncludeFixtures 2>&1
  $code = $LASTEXITCODE
  $text = ($stdout | Out-String)
  $report = $null
  try { $report = $text | ConvertFrom-Json } catch { }
  return [pscustomobject]@{ Code = $code; Report = $report; Raw = $text }
}

$failures = New-Object System.Collections.Generic.List[string]

# ---- 正例 ----
$positive = Invoke-Scan (Join-Path $here 'positive')
if ($null -eq $positive.Report) {
  Write-Host "FAIL 正例没有返回合法 JSON：`n$($positive.Raw)" -ForegroundColor Red
  exit 1
}

$expectedRules = @(
  'github-token', 'gitlab-token', 'openai-key', 'anthropic-key', 'google-api-key',
  'slack-token', 'stripe-key', 'huggingface-token', 'sendgrid-key', 'npm-token',
  'jwt', 'connection-string', 'generic-assignment', 'private-key-block',
  'email-personal', 'cn-mobile', 'cn-id-card', 'cn-name', 'home-path', 'abs-local-path', 'hostname', 'private-ip'
)
$hitRules = @($positive.Report.findings | ForEach-Object { $_.rule } | Sort-Object -Unique)
foreach ($rule in $expectedRules) {
  if ($hitRules -notcontains $rule) { $failures.Add("正例未命中规则：$rule") }
}
if ($positive.Code -ne 1) { $failures.Add("正例退出码应为 1，实际 $($positive.Code)") }

# 行内抑制：第 4 行（AWS 合成值）与第 30 行（github-token）带 ignore 标记，不应出现在结果里；
# 第 5 行同样的 github-token 没有标记，必须出现。
$awsHit = @($positive.Report.findings | Where-Object { $_.rule -eq 'aws-access-key-id' })
$ghHits = @($positive.Report.findings | Where-Object { $_.rule -eq 'github-token' })
if ($awsHit.Count -ne 0) { $failures.Add('行内抑制失效：AWS 合成值仍被报出') }
if ($ghHits.Count -ne 1 -or $ghHits[0].line -ne 5) { $failures.Add("行内抑制范围不对：github-token 应只命中第 5 行，实际 $(@($ghHits | ForEach-Object { $_.line }) -join ',')") }

# 占位符不得被报
$placeholderHits = @($positive.Report.findings | Where-Object { $_.evidence -match '(?i)example\.(com|org)|your|placeholder|changeme' })
if ($placeholderHits.Count -ne 0) { $failures.Add("占位符被误报 $($placeholderHits.Count) 处") }

# 输出中不得出现完整密钥原文
foreach ($rawLine in $positive.Raw -split "`n") {
  if ($rawLine -match ('ghp_' + 'AbCdEf0123456789AbCdEf0123456789abcd') -or $rawLine -match ('sk-proj-' + 'AbCdEf0123456789')) {
    $failures.Add('JSON 输出泄露了完整密钥原文'); break
  }
}

# ---- 干净样例 ----
$clean = Invoke-Scan (Join-Path $here 'clean')
if ($null -eq $clean.Report) {
  $failures.Add("干净样例没有返回合法 JSON：$($clean.Raw)")
} else {
  $cleanFindings = @($clean.Report.findings)
  if ($clean.Code -ne 0 -or $cleanFindings.Count -ne 0) {
    $failures.Add("干净样例误报 $($cleanFindings.Count) 处（退出码 $($clean.Code)）")
    $cleanFindings | ForEach-Object { $failures.Add(('  {0}:{1} {2} {3}' -f $_.file, $_.line, $_.rule, $_.evidence)) }
  }
}

# ---- audit-env：干净样例应 PASS ----
$auditScript = Join-Path $skillRoot 'scripts/audit-env.ps1'
$auditRaw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $auditScript -ProjectPath (Join-Path $here 'audit-clean') -Json 2>&1
$auditCode = $LASTEXITCODE
$auditJson = $null
try { $auditJson = (($auditRaw | Out-String) | ConvertFrom-Json) } catch { }
if ($null -eq $auditJson) {
  $failures.Add('audit-env 干净样例没有返回合法 JSON')
} elseif ($auditCode -ne 0 -or $auditJson.blocks -ne 0) {
  $failures.Add("audit-env 干净样例应为 PASS，实际 exit=$auditCode blocks=$($auditJson.blocks)")
}

# ---- audit-env：反例必须拦住 ----
$auditRaw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $auditScript -ProjectPath (Join-Path $here 'audit-blocked') -Json 2>&1
$auditCode = $LASTEXITCODE
$auditJson = $null
try { $auditJson = (($auditRaw | Out-String) | ConvertFrom-Json) } catch { }
if ($null -eq $auditJson) {
  $failures.Add('audit-env 反例没有返回合法 JSON')
} else {
  if ($auditCode -ne 2) { $failures.Add("audit-env 反例退出码应为 2，实际 $auditCode") }
  $ids = @($auditJson.checks | ForEach-Object { $_.id })
  foreach ($need in @('gitignore-coverage', 'secret-files-present', 'hardcoded-secrets')) {
    if ($ids -notcontains $need) { $failures.Add("audit-env 反例缺少检查项 $need") }
  }
  $hard = @($auditJson.checks | Where-Object { $_.id -eq 'hardcoded-secrets' })
  if ($hard.Count -gt 0 -and $hard[0].status -ne 'BLOCK') { $failures.Add('audit-env 未把硬编码密钥判为 BLOCK') }
}

# ---- release-gate：反例必须 BLOCK，且不输出密钥原文 ----
$gateScript = Join-Path $skillRoot 'scripts/release-gate.ps1'
$gateRaw = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $gateScript -ProjectPath (Join-Path $here 'audit-blocked') -SkipGitGuardian -AsJson 2>&1
$gateCode = $LASTEXITCODE
$gateJson = $null
try { $gateJson = (($gateRaw | Out-String) | ConvertFrom-Json) } catch { }
if ($null -eq $gateJson) {
  $failures.Add('release-gate 反例没有返回合法 JSON')
} else {
  if ($gateJson.verdict -ne 'BLOCK') { $failures.Add("release-gate 反例结论应为 BLOCK，实际 $($gateJson.verdict)") }
  if ($gateCode -ne 2) { $failures.Add("release-gate 反例退出码应为 2，实际 $gateCode") }
  if ((($gateRaw | Out-String)) -match ('sk-proj-' + 'AbCdEf0123456789')) { $failures.Add('release-gate 输出泄露了完整密钥原文') }
}

if ($failures.Count -gt 0) {
  Write-Host "自检失败：$($failures.Count) 项" -ForegroundColor Red
  $failures | ForEach-Object { Write-Host " - $_" }
  exit 1
}
Write-Host ('自检通过：{0} 条规则命中 + 1 条被行内抑制，干净样例零误报。' -f $expectedRules.Count) -ForegroundColor Green
exit 0
