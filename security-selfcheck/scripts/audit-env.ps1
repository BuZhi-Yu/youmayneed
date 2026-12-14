<#
.SYNOPSIS
  检查「API Key 放进 env」这条纪律是否真正落地：配置文件、忽略规则、示例文件、CI 注入。

.DESCRIPTION
  只读检查，不联网。它回答发布前必须确认的四件事：
    1. .env / *.key / *.pem 等真实凭据文件没有进入版本库，且被 .gitignore 覆盖；
    2. 仓库有 .env.example（或 .env.template）作为变量清单，且里面只有占位值；
    3. 源码/配置里没有硬编码密钥，一律从环境变量读取；
    4. CI（GitHub Actions/GitLab CI）里 GitGuardian 的 API Key 来自 Secrets，而不是明文。

  退出码：0 通过；1 有 WARN；2 有 BLOCK。

.PARAMETER ProjectPath
  项目根目录，默认当前目录。

.PARAMETER RequireGitGuardian
  要求 CI 工作流里配置了 GitHub Actions 版的 GitGuardian 扫描；缺失即为 WARN。

.PARAMETER Json
  以 JSON 输出，供 release-gate.ps1 或 CI 消费。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File audit-env.ps1 -ProjectPath .

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File audit-env.ps1 -RequireGitGuardian -Json
#>
[CmdletBinding()]
param(
  [string] $ProjectPath = '.',
  [switch] $RequireGitGuardian,
  [switch] $Json
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$checks = New-Object System.Collections.ArrayList
$script:BlockCount = 0
$script:WarnCount = 0

function Add-Check {
  param([string] $Id, [string] $Status, [string] $Title, [string] $Detail, [string] $Fix)
  if ($Status -eq 'BLOCK') { $script:BlockCount++ }
  if ($Status -eq 'WARN') { $script:WarnCount++ }
  [void]$checks.Add([pscustomobject]@{
      id = $Id; status = $Status; title = $Title; detail = $Detail; fix = $Fix
    })
}

function Get-RelativePath([string] $FullName) {
  if ($FullName.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
    return ($FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/')
  }
  return ($FullName -replace '\\', '/')
}

# ---------------------------------------------------------------------------
# .gitignore 解析：够用的子集（注释、锚定、目录、通配、! 取反）
# ---------------------------------------------------------------------------
function Read-Gitignore {
  param([string] $File)
  $patterns = New-Object System.Collections.ArrayList
  if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return ,([object[]]@()) }
  foreach ($raw in [System.IO.File]::ReadAllLines($File, [System.Text.Encoding]::UTF8)) {
    $line = $raw.Trim()
    if ($line.Length -eq 0 -or $line.StartsWith('#')) { continue }
    $negate = $false
    if ($line.StartsWith('!')) { $negate = $true; $line = $line.Substring(1).Trim() }
    if ($line.Length -eq 0) { continue }
    $dirOnly = $line.EndsWith('/')
    $line = $line.TrimEnd('/')
    $anchored = $line.StartsWith('/')
    $line = $line.TrimStart('/')
    if ($line.Length -eq 0) { continue }
    [void]$patterns.Add([pscustomobject]@{ Text = $line; Negate = $negate; DirOnly = $dirOnly; Anchored = $anchored })
  }
  return ,([object[]]@($patterns))
}

function Convert-IgnoreToRegex {
  param([string] $Pattern)
  $p = [regex]::Escape($Pattern)
  $p = $p -replace '\\\*\\\*', '@@ANY@@'
  $p = $p -replace '\\\*', '[^/]*'
  $p = $p -replace '\\\?', '[^/]'
  $p = $p -replace '@@ANY@@', '.*'
  return $p
}

function Test-Ignored {
  param([object[]] $Patterns, [string] $RelativePath)
  # 够用的子集语义：后出现的规则覆盖前面的规则，! 取反；无 / 的模式匹配任意层级
  $target = ($RelativePath -replace '\\', '/')
  $ignored = $false
  foreach ($p in $Patterns) {
    $re = Convert-IgnoreToRegex $p.Text
    if ($p.Anchored) { $rx = '^' + $re + '$' }
    else { $rx = '(^|/)' + $re + '$' }
    if ($target -match $rx) { $ignored = -not $p.Negate }
  }
  return $ignored
}

# ---------------------------------------------------------------------------
# 1) .gitignore 与真实凭据文件
# ---------------------------------------------------------------------------
$gitignorePath = Join-Path $root '.gitignore'
$patterns = Read-Gitignore $gitignorePath
if (-not (Test-Path -LiteralPath $gitignorePath -PathType Leaf)) {
  Add-Check 'gitignore-missing' 'BLOCK' '.gitignore 不存在' '没有忽略规则，.env、密钥、缓存都可能被提交。' '在项目根目录创建 .gitignore，至少加入 .env、.env.*、*.pem、*.key。'
} else {
  $required = @('.env', '.env.*', '*.pem', '*.key', '*.p12', '*.pfx', 'id_rsa', 'id_ed25519', '.npmrc', '.pypirc', '.netrc', '*.kdbx')
  $missing = @($required | Where-Object { -not (Test-Ignored -Patterns $patterns -RelativePath $_) })
  if ($missing.Count -gt 0) {
    Add-Check 'gitignore-coverage' 'BLOCK' '.gitignore 未覆盖敏感文件类型' ('缺少规则：' + ($missing -join '、')) '把上面这些类型加入 .gitignore；模板见 templates/gitignore-snippet.txt。'
  } else {
    Add-Check 'gitignore-coverage' 'PASS' '.gitignore 覆盖敏感文件类型' '已覆盖 .env、密钥、证书、凭据文件。' ''
  }
}

$secretFiles = @()
$walkFiles = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue)
foreach ($f in $walkFiles) {
  $rel = Get-RelativePath $f.FullName
  if ($rel -match '(^|/)_selftest/') { continue }  # 自检样例目录，跳过
  if ($rel -match '(^|/)(\.git|node_modules|dist|build|out|target|coverage|\.venv|venv|__pycache__)/') { continue }
  $name = $f.Name
  if ($name -match '^\.env(\.(?!example|sample|template|dist)[A-Za-z0-9._-]+)?$' -or
      $name -match '(?i)\.(pem|key|p12|pfx|jks|keystore|kdbx|ppk|asc|gpg)$' -or
      $name -match '(?i)^(id_rsa|id_ed25519|id_ecdsa|\.npmrc|\.pypirc|\.netrc)$' -or
      $name -match '(?i)(credentials|secrets?)\.(json|ya?ml|txt)$') {
    if ($rel -match '(?i)(^|/)(\.env\.(example|sample|template|dist)|.*example.*|.*sample.*|.*template.*)$') { continue }
    $secretFiles += $rel
  }
}
if ($secretFiles.Count -gt 0) {
  Add-Check 'secret-files-present' 'BLOCK' '工作区存在真实凭据文件' (($secretFiles | Select-Object -First 8) -join '、') '确认这些文件是否含真实值：含真实值的删除并轮换；必须共享的改成 .example 占位文件。'
} else {
  Add-Check 'secret-files-present' 'PASS' '工作区没有真实凭据文件' '未发现 .env、私钥、.npmrc 等文件。' ''
}

# git 可用时再确认「未跟踪」
$git = Get-Command git -ErrorAction SilentlyContinue
if ($null -ne $git -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
  $tracked = @(& git -C $root ls-files 2>$null)
  if ($LASTEXITCODE -eq 0) {
    $leaked = @($tracked | Where-Object { $_ -match '(^|/)\.env($|\.)|\.(pem|key|p12|pfx|jks|kdbx)$|(^|/)id_(rsa|ed25519)$' })
    if ($leaked.Count -gt 0) {
      Add-Check 'git-tracked-secrets' 'BLOCK' 'git 已跟踪凭据文件' (($leaked | Select-Object -First 8) -join '、') 'git rm --cached 这些文件，轮换其中的密钥，再提交 .gitignore。'
    } else {
      Add-Check 'git-tracked-secrets' 'PASS' 'git 未跟踪凭据文件' '已跟踪文件里没有 .env/私钥。' ''
    }
  }
} else {
  $hasGitDir = Test-Path -LiteralPath (Join-Path $root '.git')
if ($hasGitDir) {
  Add-Check 'git-tracked-secrets' 'WARN' '无法确认 git 跟踪状态' '已找到 .git，但本机没有 git 命令，只能做文件系统检查。' '在装有 git 的机器上运行 git ls-files 复核；发布机应保留这项检查。'
} else {
  Add-Check 'git-tracked-secrets' 'PASS' '未检测到 git 仓库' '当前目录没有 .git，跳过跟踪状态检查。' ''
}
}

# ---------------------------------------------------------------------------
# 2) .env.example 变量清单
# ---------------------------------------------------------------------------
$exampleCandidates = @('.env.example', '.env.template', '.env.sample', '.env.dist')
$exampleFile = $null
foreach ($c in $exampleCandidates) {
  $p = Join-Path $root $c
  if (Test-Path -LiteralPath $p -PathType Leaf) { $exampleFile = $p; break }
}
# 有没有 env 引用（代码里读环境变量的迹象）？
$envRefs = @()
foreach ($f in $walkFiles) {
  $rel = Get-RelativePath $f.FullName
  if ($rel -match '(^|/)_selftest/') { continue }  # 自检样例目录，跳过
  if ($rel -match '(^|/)(\.git|node_modules|dist|build|out|target|coverage|\.venv|venv|__pycache__)/') { continue }
  if ($f.Length -gt 1MB) { continue }
  if ($rel -notmatch '(?i)\.(js|ts|jsx|tsx|mjs|cjs|py|cs|go|rs|java|kt|rb|php|ps1|sh|yml|yaml|toml|json)$') { continue }
  try {
    $text = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
  } catch { continue }
  if ($text -match '(?i)(process\.env\.|os\.environ|os\.getenv|Environment\.GetEnvironmentVariable|System\.getenv|ENV\[)') {
    $envRefs += $rel
  }
}
if ($null -eq $exampleFile) {
  if ($envRefs.Count -gt 0) {
    Add-Check 'env-example' 'BLOCK' '缺少 .env.example 变量清单' ('代码在 ' + ($envRefs.Count) + ' 个文件里读取环境变量，但仓库没有示例清单。') '新建 .env.example，只写变量名和占位值（如 OPENAI_API_KEY=your_key_here），不要写真实值。'
  } else {
    Add-Check 'env-example' 'PASS' '未使用环境变量清单' '项目里没有读取环境变量的迹象，跳过。' ''
  }
} else {
  $exampleRel = Get-RelativePath $exampleFile
  $badValues = @()
  foreach ($line in [System.IO.File]::ReadAllLines($exampleFile, [System.Text.Encoding]::UTF8)) {
    if ($line -match '^\s*#' -or $line -notmatch '^\s*(?:export\s+)?[A-Za-z_][A-Za-z0-9_.]*\s*=\s*(.+?)\s*$') { continue }
    $value = $Matches[1].Trim().Trim('"', "'")
    if ($value.Length -eq 0) { continue }
    if ($value -match '^(\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|<[^>]+>|\{\{[^}]+\}\})$') { continue }
    if ($value -match '(?i)(your|my|xxx|placeholder|example|sample|dummy|fake|changeme|todo|replace|<|\{|none|null)') { continue }
    if ($value.Length -ge 8 -and $value -match '[A-Za-z]' -and $value -match '[0-9]') { $badValues += ('{0} 的值看起来像真实值' -f (($line -split '=')[0].Trim())) }
  }
  if ($badValues.Count -gt 0) {
    Add-Check 'env-example-values' 'WARN' '.env.example 里可能有真实值' (($badValues | Select-Object -First 5) -join '；') '示例文件只保留占位值；真实值放本机 .env（已被忽略）或密钥管理服务。'
  } else {
    Add-Check 'env-example' 'PASS' '存在占位值示例清单' ('{0}（{1} 行）' -f $exampleRel, ([System.IO.File]::ReadAllLines($exampleFile).Count)) '发布时把 .env.example 一起交付，方便使用者知道要配哪些变量。'
  }
}

# ---------------------------------------------------------------------------
# 3) 源码/配置硬编码
# ---------------------------------------------------------------------------
$hardcoded = @()
foreach ($f in $walkFiles) {
  $rel = Get-RelativePath $f.FullName
  if ($rel -match '(^|/)_selftest/') { continue }  # 自检样例目录，跳过
  if ($rel -match '(^|/)(\.git|node_modules|dist|build|out|target|coverage|\.venv|venv|__pycache__)/') { continue }
  if ($rel -match '(?i)\.(min\.js|map|lock)$|(^|/)(package-lock\.json|pnpm-lock\.yaml|yarn\.lock)$') { continue }
  if ($f.Length -gt 1MB) { continue }
  if ($rel -notmatch '(?i)\.(js|ts|jsx|tsx|mjs|cjs|py|cs|go|rs|java|kt|rb|php|ps1|sh|bat|cmd|ya?ml|toml|ini|conf|cfg|properties|xml|json|md)$') { continue }
  try { $lines = [System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::UTF8) } catch { continue }
  for ($i = 0; $i -lt $lines.Length; $i++) {
    $line = $lines[$i]
    if ($line -match '(?i)(security-selfcheck:\s*ignore|ggignore)') { continue }
    # 只怀疑「给密钥类变量赋了字面量」
    if ($line -notmatch '(?i)(api[_-]?key|secret|token|password|passwd|pwd|credential|private[_-]?key|access[_-]?key)\s*[:=]\s*["'']([^"'']{8,})["'']') { continue }
    $value = $Matches[2]
    if ($value -match '^(\$\{?[A-Za-z_]|<[^>]+>|\{\{[^}]+\}\})$') { continue }
    if ($value -match '(?i)(your|my|xxx|placeholder|example|sample|dummy|fake|mock|changeme|todo|replace|none|null|undefined|redacted)') { continue }
    if ($value -notmatch '[A-Za-z]' -or $value -notmatch '[0-9]') { continue }
    $masked = $value.Substring(0, 4) + '****'
    $hardcoded += ('{0}:{1} {2}' -f $rel, ($i + 1), $masked)
  }
}
if ($hardcoded.Count -gt 0) {
  Add-Check 'hardcoded-secrets' 'BLOCK' '源码/配置里疑似硬编码密钥' (($hardcoded | Select-Object -First 8) -join '；') '改为 process.env.X / os.environ["X"] / Environment.GetEnvironmentVariable("X")；真实值只放 .env 或密钥管理服务，并轮换已泄露的值。'
} else {
  Add-Check 'hardcoded-secrets' 'PASS' '未见硬编码密钥' '密钥类变量赋的都是占位符或环境变量引用。' ''
}

# ---------------------------------------------------------------------------
# 4) CI 里的 GitGuardian
# ---------------------------------------------------------------------------
$workflowDir = Join-Path $root '.github/workflows'
$ciFiles = @()
if (Test-Path -LiteralPath $workflowDir) {
  $ciFiles = @(Get-ChildItem -LiteralPath $workflowDir -File -Include '*.yml', '*.yaml' -ErrorAction SilentlyContinue)
}
$gitlabCi = Join-Path $root '.gitlab-ci.yml'
if (Test-Path -LiteralPath $gitlabCi -PathType Leaf) { $ciFiles += Get-Item -LiteralPath $gitlabCi }
$ggFiles = @()
$ggPlaintext = @()
foreach ($ci in $ciFiles) {
  $text = [System.IO.File]::ReadAllText($ci.FullName, [System.Text.Encoding]::UTF8)
  if ($text -match '(?i)gitguardian|ggshield') {
    $ggFiles += (Get-RelativePath $ci.FullName)
    if ($text -match '(?i)GITGUARDIAN_API_KEY\s*[:=]\s*(?!\$\{\{\s*secrets\.)(?!\$\{?[A-Z])([A-Za-z0-9_\-]{8,})') {
      $ggPlaintext += (Get-RelativePath $ci.FullName)
    }
  }
}
if ($ggPlaintext.Count -gt 0) {
  Add-Check 'gitguardian-plaintext' 'BLOCK' 'CI 文件里出现明文 GitGuardian API Key' (($ggPlaintext) -join '、') '删除明文，改为 Secrets 引用：GITGUARDIAN_API_KEY: ${{ secrets.GITGUARDIAN_API_KEY }}（GitLab：$GITGUARDIAN_API_KEY CI 变量）。该 Key 已泄露，立即轮换。'
} elseif ($ggFiles.Count -gt 0) {
  Add-Check 'gitguardian-ci' 'PASS' 'CI 已接入 GitGuardian' (($ggFiles) -join '、') '确保该 job 被列为 Required status check，PR 无法绕过。'
} elseif ($RequireGitGuardian) {
  Add-Check 'gitguardian-ci' 'WARN' 'CI 尚未接入 GitGuardian' '未在 .github/workflows 或 .gitlab-ci.yml 中发现 ggshield/GitGuardian。' '按 templates/github-actions-gitguardian.yml 增加扫描 job，把 Key 放进仓库 Secrets。'
} else {
  Add-Check 'gitguardian-ci' 'PASS' 'CI 未接入 GitGuardian（未强制要求）' '本地发布前仍应执行 references/gitguardian.md 中的命令。' ''
}

# ---------------------------------------------------------------------------
# 输出
# ---------------------------------------------------------------------------
$exitCode = if ($script:BlockCount -gt 0) { 2 } elseif ($script:WarnCount -gt 0) { 1 } else { 0 }

if ($Json) {
  [pscustomobject]@{
    tool = 'security-selfcheck/audit-env'
    version = 1
    checkedAt = (Get-Date).ToString('o')
    root = $root
    blocks = $script:BlockCount
    warns = $script:WarnCount
    checks = @($checks)
    exitCode = $exitCode
  } | ConvertTo-Json -Depth 5
  exit $exitCode
}

Write-Host ''
Write-Host 'API Key 纪律检查 · audit-env' -ForegroundColor Cyan
Write-Host ('  项目：{0}' -f $root)
Write-Host ''
$badge = @{ 'PASS' = '✓ PASS'; 'WARN' = '! WARN'; 'BLOCK' = '✗ BLOCK' }
$color = @{ 'PASS' = 'Green'; 'WARN' = 'Yellow'; 'BLOCK' = 'Red' }
foreach ($c in $checks) {
  Write-Host ('[{0}] {1}' -f $badge[$c.status], $c.title) -ForegroundColor $color[$c.status]
  if ($c.detail) { Write-Host ('        {0}' -f $c.detail) }
  if ($c.status -ne 'PASS' -and $c.fix) { Write-Host ('        处理：{0}' -f $c.fix) -ForegroundColor DarkGray }
}
Write-Host ''
Write-Host ('汇总：BLOCK {0} · WARN {1}' -f $script:BlockCount, $script:WarnCount) -ForegroundColor Cyan
if ($script:BlockCount -gt 0) {
  Write-Host '结论：API Key 纪律未达标，先处理 BLOCK 项再发布。' -ForegroundColor Red
} elseif ($script:WarnCount -gt 0) {
  Write-Host '结论：基本达标，有需要留意的项。' -ForegroundColor Yellow
} else {
  Write-Host '结论：API Key 纪律检查通过。' -ForegroundColor Green
}
exit $exitCode
