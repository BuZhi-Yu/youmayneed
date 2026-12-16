#requires -Version 5.1
<#
.SYNOPSIS
  导出一份可以公开的干净副本：按 publish-exclude.txt 剔除隐私与项目相关文件，再做脱敏扫描。

.DESCRIPTION
  不碰原仓库，只往输出目录复制「该发布的东西」：
    1. 逐个文件判断是否命中 publish-exclude.txt（`.git` 永远跳过）
    2. 复制到输出目录，保留相对结构
    3. 公开模式：用 memory-routing/templates/ROUTER.tpl.md 替换 ROUTER.md；
       删除带 private:begin / private:end 注释标记的段落（私有模式只删标记行，内容保留）
    4. 对输出目录跑 security-selfcheck 的 scan-sources.ps1
    5. 可选打 zip

  退出码：0 可发布；1 导出失败或有扫描命中；2 参数错误。

.PARAMETER OutDir
  输出目录，默认 "$env:TEMP\you-may-need-publish"。必须为空或加 -Force。

.PARAMETER Zip
  额外打一个 zip（放在输出目录旁边，文件名 you-may-need-public-<日期>.zip）。

.PARAMETER Force
  输出目录已存在时先清空。

.PARAMETER IncludePrivate
  私有仓库做完整备份时用：跳过 publish-exclude.txt 里「公开版排除」那一段，
  把 memory-bank/ 与 LESSONS.md 也带上。凭据与运行时垃圾仍然排除。

.PARAMETER SkipScan
  跳过脱敏扫描（不建议）。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\publish.ps1 -Force

  导出一份干净副本并扫描，看看到底会传出去哪些文件。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\publish.ps1 -Force -Zip

  额外产出 zip，可直接拖到 GitHub 网页上传。
#>
[CmdletBinding()]
param(
  [string] $OutDir,

  [switch] $Zip,

  [switch] $Force,

  [switch] $IncludePrivate,

  [switch] $SkipScan
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot
$excludePath = Join-Path $root 'publish-exclude.txt'
if (-not $OutDir) { $OutDir = Join-Path $env:TEMP 'you-may-need-publish' }
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
$rootFull = [System.IO.Path]::GetFullPath($root)

if (-not (Test-Path -LiteralPath $excludePath)) {
  Write-Host ('找不到排除表：' + $excludePath) -ForegroundColor Red
  exit 2
}
if ($OutDir -eq $rootFull -or $OutDir.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar)) {
  Write-Host '输出目录不能在仓库里面（会把仓库自己复制一遍）。' -ForegroundColor Red
  exit 2
}

# ---- 排除规则 --------------------------------------------------------------
$patterns = New-Object System.Collections.Generic.List[string]
$inPublicOnly = $false
foreach ($line in [System.IO.File]::ReadAllLines($excludePath)) {
  $pattern = $line.Trim()
  if (-not $pattern) { continue }
  if ($pattern -match '^#\s*---\s*公开版排除开始\s*---$') { $inPublicOnly = $true; continue }
  if ($pattern -match '^#\s*---\s*公开版排除结束\s*---$') { $inPublicOnly = $false; continue }
  if ($pattern.StartsWith('#')) { continue }
  if ($inPublicOnly -and $IncludePrivate) { continue }
  $patterns.Add($pattern)
}

function Test-Excluded {
  param([string] $RelativePath)

  $parts = $RelativePath -split '/'
  if ($parts[0] -eq '.git') { return $true }

  # _selftest 是合成样例（假密钥、假 .env），自检脚本必须要它们，永远保留
  if ($RelativePath -like '_selftest/*' -or $RelativePath -like '*/_selftest/*') { return $false }

  foreach ($pattern in $patterns) {
    if ($pattern.EndsWith('/')) {
      $dir = $pattern.TrimEnd('/')
      if ($RelativePath -eq $dir -or $RelativePath.StartsWith($dir + '/')) { return $true }
    } elseif ($pattern.StartsWith('**/')) {
      $suffix = '/' + $pattern.Substring(3)
      if ($RelativePath.EndsWith($suffix)) { return $true }
    } else {
      if ($parts[-1] -like $pattern) { return $true }
    }
  }
  return $false
}

# ---- 导出 ------------------------------------------------------------------
if (Test-Path -LiteralPath $OutDir) {
  if (-not $Force) {
    Write-Host ('输出目录已存在：' + $OutDir + '（加 -Force 清空重来）') -ForegroundColor Red
    exit 2
  }
  Remove-Item -LiteralPath $OutDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$copied = 0
$skipped = New-Object System.Collections.Generic.List[string]

Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force | ForEach-Object {
  $relative = $_.FullName.Substring($rootFull.Length).TrimStart('\', '/') -replace '\\', '/'

  if (Test-Excluded -RelativePath $relative) {
    if (-not ($skipped -contains $relative)) { $skipped.Add($relative) }
    return
  }

  $target = Join-Path $OutDir ($relative -replace '/', '\')
  $targetDir = Split-Path -Parent $target
  if (-not (Test-Path -LiteralPath $targetDir)) {
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
  }
  Copy-Item -LiteralPath $_.FullName -Destination $target -Force
  $copied++
}

Write-Host ''
$mode = '公开版（已剔除项目记忆与经验库）'
if ($IncludePrivate) { $mode = '私有完整备份（含 memory-bank 与 LESSONS.md）' }
Write-Host ('模式：' + $mode) -ForegroundColor Cyan
Write-Host ('导出：' + $copied + ' 个文件 → ' + $OutDir) -ForegroundColor Green

$topSkipped = @($skipped | ForEach-Object { ($_ -split '/')[0] } | Sort-Object -Unique)
if ($topSkipped.Count -gt 0) {
  Write-Host ('排除：' + $skipped.Count + ' 个文件，涉及 ' + ($topSkipped -join '、'))
}

# ---- 公开版：去私有标记、替换 ROUTER 模板 ----------------------------------
function Remove-PrivateMarkers {
  param([string] $FilePath, [switch] $RemoveBlocks)

  $bytes = [System.IO.File]::ReadAllBytes($FilePath)
  $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
  if ($hasBom) {
    $text = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
  } else {
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
  }
  if ($RemoveBlocks) {
    $next = [regex]::Replace($text, '(?s)<!--\s*private:begin\s*-->.*?<!--\s*private:end\s*-->', '')
  } else {
    $next = [regex]::Replace($text, '(?m)^[ \t]*<!--\s*private:(?:begin|end)\s*-->[ \t]*\r?\n', '')
  }
  if ($next -ne $text) {
    [System.IO.File]::WriteAllText($FilePath, $next, (New-Object System.Text.UTF8Encoding($hasBom)))
  }
  return ($next -match '<!--\s*private:begin')
}

$privateLeft = 0
$textFiles = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -ErrorAction SilentlyContinue |
  Where-Object { $_.Extension -in '.md', '.txt' })
foreach ($textFile in $textFiles) {
  if (Remove-PrivateMarkers -FilePath $textFile.FullName -RemoveBlocks:(-not $IncludePrivate)) {
    $privateLeft++
    Write-Host ('  残留私有标记：' + $textFile.FullName) -ForegroundColor Yellow
  }
}

if (-not $IncludePrivate) {
  $routerTemplate = Join-Path $root 'memory-routing/templates/ROUTER.tpl.md'
  $routerOut = Join-Path $OutDir 'memory-routing\ROUTER.md'
  if (Test-Path -LiteralPath $routerTemplate) {
    $routerDir = Split-Path -Parent $routerOut
    if (-not (Test-Path -LiteralPath $routerDir)) { New-Item -ItemType Directory -Force -Path $routerDir | Out-Null }
    Copy-Item -LiteralPath $routerTemplate -Destination $routerOut -Force
    Write-Host 'ROUTER：公开版已替换为空模板（个人路由表不进公开版）' -ForegroundColor Cyan
  } else {
    Write-Host 'WARN 找不到 memory-routing/templates/ROUTER.tpl.md，ROUTER.md 保持原样' -ForegroundColor Yellow
  }
}

# ---- 脱敏扫描 --------------------------------------------------------------
$scanCode = 0
if (-not $SkipScan) {
  $scanner = Join-Path $root 'security-selfcheck/scripts/scan-sources.ps1'
  if (Test-Path -LiteralPath $scanner) {
    Write-Host ''
    Write-Host '脱敏扫描（导出的副本）：'
    $hostExe = (Get-Process -Id $PID).Path
    if (-not $hostExe) { $hostExe = 'powershell.exe' }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File $scanner -Path $OutDir
    $scanCode = $LASTEXITCODE
  } else {
    Write-Host '跳过扫描：找不到 scan-sources.ps1' -ForegroundColor Yellow
  }
}

# ---- 打包 ------------------------------------------------------------------
if ($Zip) {
  $zipPath = Join-Path (Split-Path -Parent $OutDir) ('you-may-need-public-' + (Get-Date -Format 'yyyyMMdd') + '.zip')
  if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
  Compress-Archive -Path (Join-Path $OutDir '*') -DestinationPath $zipPath -Force
  Write-Host ('打包：' + $zipPath) -ForegroundColor Green
}

Write-Host ''
if ($scanCode -ne 0) {
  Write-Host '扫描有命中：先按报告改，再发布。' -ForegroundColor Red
  exit 1
}
if ($privateLeft -gt 0 -and (-not $IncludePrivate)) {
  Write-Host '公开版里还有残留的 private:begin 标记，先修掉。' -ForegroundColor Red
  exit 1
}
Write-Host '可以发布。' -ForegroundColor Green
Write-Host '  · 有 git：在输出目录 git init → add → commit → push。'
Write-Host '  · 没 git：把 zip 拖到 GitHub 网页上传，或用 Git Data API。'
exit 0
