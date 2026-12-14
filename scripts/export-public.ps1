#requires -Version 5.1
<#
.SYNOPSIS
  导出公开版：技能 + 插件 + 框架，不含个人项目数据。

.DESCRIPTION
  在 publish.ps1 的基础上多做几步，产出可以直接推到公开仓库的目录：
    1. publish.ps1 公开模式：排除 memory-bank/、LESSONS.md、route/、plugin/PLAN.md，
       ROUTER.md 换成空模板，删掉带 private:begin / private:end 注释标记的段落，并做脱敏扫描
    2. 结构检查：上面这些不该出现的都没有，插件和脚本还在
    3. 对导出副本跑 verify.ps1 -Full
    4. 插件 Host 冒烟（/ymn status）和新项目冒烟（new-project.ps1，在临时副本里）
  不上传；推送由你自己决定。

.PARAMETER OutDir
  输出目录。必须给。

.PARAMETER Force
  输出目录已存在时先清空。

.PARAMETER SkipVerify
  跳过导出副本上的 verify.ps1 -Full。

.PARAMETER SkipSmoke
  跳过插件 Host 冒烟和新项目冒烟。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\export-public.ps1 -OutDir '<目标目录>' -Force
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string] $OutDir,

  [switch] $Force,

  [switch] $SkipVerify,

  [switch] $SkipSmoke
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$problems = New-Object System.Collections.Generic.List[string]
$notes = New-Object System.Collections.Generic.List[string]

function Invoke-NodeCapture {
  param(
    [string] $NodePath,
    [string[]] $Arguments,
    [hashtable] $Environment
  )

  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $NodePath
  $psi.Arguments = (($Arguments | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' ')
  if ($Environment) {
    foreach ($key in $Environment.Keys) { $psi.EnvironmentVariables[$key] = $Environment[$key] }
  }
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
  $process = [System.Diagnostics.Process]::Start($psi)
  $stdout = $process.StandardOutput.ReadToEnd()
  $stderr = $process.StandardError.ReadToEnd()
  $process.WaitForExit()
  return @{ Code = $process.ExitCode; Out = $stdout; Err = $stderr }
}

# ---- 1. 公开导出 ------------------------------------------------------------
$publishArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'publish.ps1'), '-OutDir', $OutDir)
if ($Force) { $publishArgs += '-Force' }
& $hostExe @publishArgs
if ($LASTEXITCODE -ne 0) {
  Write-Host '导出失败或扫描有命中，已停止。' -ForegroundColor Red
  exit 1
}

# ---- 2. 结构检查 ------------------------------------------------------------
foreach ($forbidden in @('memory-bank', 'route', 'plugin\PLAN.md')) {
  if (Test-Path -LiteralPath (Join-Path $OutDir $forbidden)) { $problems.Add('公开版不应包含：' + $forbidden) }
}
$lessons = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -Filter 'LESSONS.md' -ErrorAction SilentlyContinue)
if ($lessons.Count -gt 0) { $problems.Add('公开版不应包含 LESSONS.md（' + $lessons.Count + ' 个）') }
$markerHits = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -ErrorAction SilentlyContinue |
  Where-Object { $_.Extension -in '.md', '.txt' } |
  Select-String -Pattern '<!--\s*private:begin' -ErrorAction SilentlyContinue)
if ($markerHits.Count -gt 0) { $problems.Add('公开版里还有 private 标记（' + $markerHits.Count + ' 处）') }

foreach ($needed in @('INDEX.md', 'plugin/package.json', 'plugin/index.js', 'plugin/client.js',
    'scripts/import-skill.ps1', 'scripts/sync-docs.ps1', 'you-may-need-index/SKILL.md', 'memory-routing/ROUTER.md')) {
  if (-not (Test-Path -LiteralPath (Join-Path $OutDir $needed))) { $problems.Add('公开版缺少：' + $needed) }
}

# ---- 3. verify --------------------------------------------------------------
if (-not $SkipVerify) {
  Write-Host ''
  Write-Host '校验导出副本：' -ForegroundColor Cyan
  & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $OutDir 'scripts\verify.ps1') -Full
  if ($LASTEXITCODE -ne 0) { $problems.Add('导出副本的 verify 未通过') }
}

# ---- 4. 冒烟 ----------------------------------------------------------------
if (-not $SkipSmoke) {
  Write-Host ''
  Write-Host '冒烟：' -ForegroundColor Cyan

  $node = $env:DSH_NODE_EXECUTABLE
  if (-not $node) {
    $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
    if ($nodeCommand) { $node = $nodeCommand.Source }
  }
  if ($node) {
    $smokeScript = Join-Path $env:TEMP ('ymn-public-node-smoke-' + [System.Guid]::NewGuid().ToString('N') + '.mjs')
    $js = @'
const mod = await import('file:///' + process.argv[2].replace(/\\/g, '/') + '/plugin/index.js')
let handler
mod.apply({ commands: { register: (def) => { handler = def.handler } }, get: () => undefined }, {})
const result = await handler({ rawInput: 'status' })
const data = JSON.parse(result.text)
if (!data.ok) throw new Error('status failed: ' + (data.error || 'unknown'))
const skills = data.skills || []
console.log('status ok: skills=' + skills.length + ' routes=' + (data.counts && data.counts.routes) + ' projects=' + (data.projects || []).length)
'@
    try {
      [System.IO.File]::WriteAllText($smokeScript, $js, [System.Text.UTF8Encoding]::new($false))
      $envMap = @{ ELECTRON_RUN_AS_NODE = '1'; YMN_REPO = $OutDir }
      $result = Invoke-NodeCapture -NodePath $node -Arguments @($smokeScript, $OutDir) -Environment $envMap
      if ($result.Code -ne 0) {
        $problems.Add('插件 Host 冒烟失败：' + (($result.Err + ' ' + $result.Out).Trim() -replace '\s+', ' ').Substring(0, [Math]::Min(200, (($result.Err + ' ' + $result.Out).Trim() -replace '\s+', ' ').Length)))
      } else {
        Write-Host ('  OK  ' + $result.Out.Trim()) -ForegroundColor Green
      }
    } finally {
      Remove-Item -LiteralPath $smokeScript -Force -ErrorAction SilentlyContinue
    }
  } else {
    $notes.Add('未找到 Node（DSH_NODE_EXECUTABLE 或 PATH），跳过插件 Host 冒烟')
  }

  # 新项目冒烟：在临时副本里跑，不动导出目录
  $smokeDir = Join-Path $env:TEMP ('ymn-public-smoke-' + [System.Guid]::NewGuid().ToString('N'))
  try {
    Copy-Item -LiteralPath $OutDir -Destination $smokeDir -Recurse -Force
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $smokeDir 'memory-routing\scripts\new-project.ps1') `
      -Slug 'demo-project' -Title 'Demo Project' -OneLine '演示项目' -Keywords '演示'
    if ($LASTEXITCODE -ne 0) {
      $problems.Add('新项目冒烟失败（new-project.ps1）')
    } else {
      Write-Host '  OK  new-project（空 ROUTER 可以加行）' -ForegroundColor Green
    }
  } catch {
    $problems.Add('新项目冒烟异常：' + $_.Exception.Message)
  } finally {
    Remove-Item -LiteralPath $smokeDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}

# ---- 5. 结论 ----------------------------------------------------------------
Write-Host ''
foreach ($note in $notes) { Write-Host ('提示：' + $note) -ForegroundColor Yellow }
if ($problems.Count -gt 0) {
  Write-Host '公开版检查未通过：' -ForegroundColor Red
  foreach ($problem in $problems) { Write-Host ('  - ' + $problem) -ForegroundColor Red }
  exit 1
}
$count = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -Force).Count
Write-Host ('公开版已导出：' + $count + ' 个文件 → ' + $OutDir) -ForegroundColor Green
Write-Host '可以发布（这里不会上传）。'
exit 0
