#requires -Version 5.1
<#
.SYNOPSIS
  导出公开版：插件框架 + 默认技能集，不带用户数据。

.DESCRIPTION
  从当前仓库（插件根）复制一份可以直接推到公开仓库的目录：
    排除：user/、.github/、.backups/、**/LESSONS.md、docs/PLAN.md、.env、*.log、node_modules/、__pycache__/
    保留：core/、modules/（含 modules/skills/defaults/ 默认技能集）、locale/、docs/、README、AGENTS 等
  导出后检查：没有不该出现的目录/文件、脱敏扫描、默认技能集 verify、插件 Host 冒烟。
  不上传。

.PARAMETER OutDir
  输出目录（必填）。不能是仓库本身或仓库内路径。

.PARAMETER Force
  输出目录已存在时先清空。

.PARAMETER SkipScan
  跳过脱敏扫描。

.PARAMETER SkipVerify
  跳过默认技能集的 verify.ps1。

.PARAMETER SkipSmoke
  跳过插件 Host 冒烟。
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string] $OutDir,

  [switch] $Force,

  [switch] $SkipScan,

  [switch] $SkipVerify,

  [switch] $SkipSmoke
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }
$problems = New-Object System.Collections.Generic.List[string]
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
$rootFull = [System.IO.Path]::GetFullPath($root)

if ($OutDir -eq $rootFull -or $OutDir.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar)) {
  Write-Host '输出目录不能在仓库里面。' -ForegroundColor Red
  exit 2
}
if (Test-Path -LiteralPath $OutDir) {
  if (-not $Force) {
    Write-Host ('输出目录已存在：' + $OutDir + '（加 -Force 清空重来）') -ForegroundColor Red
    exit 2
  }
  Remove-Item -LiteralPath $OutDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$rootExcluded = @('user', '.backups', '.github', 'node_modules', '__pycache__', '.git', '.vscode', '.idea')
function Test-Excluded([string] $rel) {
  $parts = $rel -split '/'
  if ($rootExcluded -contains $parts[0]) { return $true }
  if ($rel -eq 'docs/PLAN.md') { return $true }
  if ($rel -match '(^|/)LESSONS\.md$') { return $true }
  if ($rel -match '\.log$') { return $true }
  if ($rel -match '(^|/)__pycache__/') { return $true }
  if ($rel -match '(^|/)\.env$' -and $rel -notmatch '/_selftest/') { return $true }
  return $false
}

$copied = 0
$skipped = New-Object System.Collections.Generic.List[string]
Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force | ForEach-Object {
  $rel = $_.FullName.Substring($rootFull.Length).TrimStart('\', '/') -replace '\\', '/'
  if (Test-Excluded $rel) { [void]$skipped.Add($rel); return }
  $dest = Join-Path $OutDir ($rel -replace '/', '\')
  $destDir = Split-Path -Parent $dest
  if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
  Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
  $script:copied++
}
Write-Host ('导出：' + $copied + ' 个文件 → ' + $OutDir) -ForegroundColor Green
Write-Host ('排除：' + $skipped.Count + ' 个文件')

# 个人记忆路由表不进公开版：用空模板替换
$routerTpl = Join-Path $OutDir 'modules/skills/defaults/memory-routing/templates/ROUTER.tpl.md'
$routerOut = Join-Path $OutDir 'modules/skills/defaults/memory-routing/ROUTER.md'
if (Test-Path -LiteralPath $routerTpl) {
  Copy-Item -LiteralPath $routerTpl -Destination $routerOut -Force
  Write-Host 'ROUTER.md：已替换为空模板（个人路由表不进公开版）' -ForegroundColor Cyan
} else {
  $problems.Add('找不到 ROUTER.tpl.md，无法替换个人记忆路由表')
}

# ---- 结构检查 --------------------------------------------------------------
foreach ($forbidden in @('user', '.github', 'docs/PLAN.md')) {
  if (Test-Path -LiteralPath (Join-Path $OutDir $forbidden)) { $problems.Add('公开版不应包含：' + $forbidden) }
}
$lessons = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -Filter 'LESSONS.md' -ErrorAction SilentlyContinue)
if ($lessons.Count -gt 0) { $problems.Add('公开版不应包含 LESSONS.md（' + $lessons.Count + ' 个）') }
foreach ($needed in @('package.json', 'index.js', 'client.js', 'core', 'modules/skills/defaults/INDEX.md', 'modules/skills/defaults/you-may-need-index/SKILL.md', 'locale', 'README.md')) {
  if (-not (Test-Path -LiteralPath (Join-Path $OutDir $needed))) { $problems.Add('公开版缺少：' + $needed) }
}

# ---- 脱敏扫描 --------------------------------------------------------------
if (-not $SkipScan) {
  $scanner = Join-Path $OutDir 'modules/skills/defaults/security-selfcheck/scripts/scan-sources.ps1'
  if (Test-Path -LiteralPath $scanner) {
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File $scanner -Path $OutDir
    if ($LASTEXITCODE -ne 0) { $problems.Add('脱敏扫描有命中') }
  } else {
    $problems.Add('公开版里找不到扫描器')
  }
}

# ---- 默认技能集 verify -----------------------------------------------------
if (-not $SkipVerify) {
  $verify = Join-Path $OutDir 'modules/skills/defaults/scripts/verify.ps1'
  if (Test-Path -LiteralPath $verify) {
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File $verify
    if ($LASTEXITCODE -ne 0) { $problems.Add('默认技能集 verify 未通过') }
  } else {
    $problems.Add('公开版里找不到默认技能集的 verify.ps1')
  }
}

# ---- 插件 Host 冒烟 --------------------------------------------------------
if (-not $SkipSmoke) {
  $node = $env:DSH_NODE_EXECUTABLE
  if (-not $node) {
    $cmd = Get-Command node -ErrorAction SilentlyContinue
    if ($cmd) { $node = $cmd.Source }
  }
  if ($node) {
    $fakeHome = Join-Path $env:TEMP ('ymn-public-home-' + [System.Guid]::NewGuid().ToString('N'))
    $fakeUser = Join-Path $env:TEMP ('ymn-public-user-' + [System.Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $fakeHome, $fakeUser | Out-Null
    $smokeFile = Join-Path $env:TEMP ('ymn-public-smoke-' + [System.Guid]::NewGuid().ToString('N') + '.mjs')
    $js = @'
const mod = await import('file:///' + process.argv[2].replace(/\\/g, '/') + '/index.js')
let handler
const ctx = { commands: { register: (def) => { handler = def.handler } }, get: () => undefined }
mod.apply(ctx, {})
const data = JSON.parse((await handler({ rawInput: 'status' })).text)
if (!data.ok) throw new Error('status failed: ' + (data.error || 'unknown'))
if (!data.counts || data.counts.routes < 1) throw new Error('no routes found')
console.log('status ok: skills=' + data.counts.skills + ' routes=' + data.counts.routes + ' modules=' + JSON.stringify(data.modules))
'@
    try {
      [System.IO.File]::WriteAllText($smokeFile, $js, [System.Text.UTF8Encoding]::new($false))
      $psi = New-Object System.Diagnostics.ProcessStartInfo
      $psi.FileName = $node
      $psi.Arguments = '"' + $smokeFile + '" "' + $OutDir + '"'
      $psi.EnvironmentVariables['ELECTRON_RUN_AS_NODE'] = '1'
      $psi.EnvironmentVariables['USERPROFILE'] = $fakeHome
      $psi.EnvironmentVariables['HOME'] = $fakeHome
      $psi.EnvironmentVariables['YMN_USER_DIR'] = $fakeUser
      $psi.UseShellExecute = $false
      $psi.RedirectStandardOutput = $true
      $psi.RedirectStandardError = $true
      $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
      $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
      $process = [System.Diagnostics.Process]::Start($psi)
      $out = $process.StandardOutput.ReadToEnd()
      $err = $process.StandardError.ReadToEnd()
      $process.WaitForExit()
      if ($process.ExitCode -ne 0) { $problems.Add('插件 Host 冒烟失败：' + (($err + ' ' + $out).Trim() -replace '\s+', ' ')) }
      else { Write-Host ('  OK  ' + $out.Trim()) -ForegroundColor Green }
    } finally {
      Remove-Item -LiteralPath $smokeFile -Force -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $fakeHome, $fakeUser -Recurse -Force -ErrorAction SilentlyContinue
    }
  } else {
    Write-Host '提示：未找到 Node，跳过插件 Host 冒烟' -ForegroundColor Yellow
  }
}

Write-Host ''
if ($problems.Count -gt 0) {
  Write-Host '公开版检查未通过：' -ForegroundColor Red
  foreach ($p in $problems) { Write-Host ('  - ' + $p) -ForegroundColor Red }
  exit 1
}
Write-Host '公开版已导出；这里不会上传。' -ForegroundColor Green
exit 0
