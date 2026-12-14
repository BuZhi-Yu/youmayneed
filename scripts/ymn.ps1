#requires -Version 5.1
<#
.SYNOPSIS
  you-may-need 的统一入口：一个命令调所有脚本。

.DESCRIPTION
  只是分发，不改变各脚本的行为。子脚本仍然可以单独运行。

  用法：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\ymn.ps1 -Action <名字> [-Options @{...}]

  例：
    .\scripts\ymn.ps1 -Action check
    .\scripts\ymn.ps1 -Action smoke
    .\scripts\ymn.ps1 -Action verify -Options @{ Full = $true }
    .\scripts\ymn.ps1 -Action memory-fresh -Options @{ Details = $true }
    .\scripts\ymn.ps1 -Action new-skill -Options @{ Name = 'my-skill'; Trigger = '触发词'; OneLine = '一句话'; NotFor = '何时不用' }
    .\scripts\ymn.ps1 -Action publish -Options @{ Force = $true; IncludePrivate = $true; OutDir = '<目录>' }

.PARAMETER Action
  要执行的动作；省略时列出全部动作。

.PARAMETER Options
  传给目标脚本的参数表（按名字散开），例如 @{ Full = $true }。

.PARAMETER Rest
  位置参数：直接按顺序传给目标脚本（少数字典脚本用不到）。
#>
[CmdletBinding()]
param(
  [string] $Action,

  [hashtable] $Options = @{},

  [string] $With,

  [Parameter(ValueFromRemainingArguments = $true)]
  [object[]] $Rest
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot

# 动作 → 脚本（相对仓库根）
$map = [ordered]@{
  'check'         = 'scripts\verify.ps1'
  'verify'        = 'scripts\verify.ps1'
  'smoke'         = 'scripts\selfcheck.ps1'
  'selfcheck'     = 'scripts\selfcheck.ps1'
  'publish'       = 'scripts\publish.ps1'
  'public'        = 'scripts\export-public.ps1'
  'sync-docs'     = 'scripts\sync-docs.ps1'
  'new-skill'     = 'scripts\new-skill.ps1'
  'import-skill'  = 'scripts\import-skill.ps1'
  'memory-fresh'  = 'scripts\memory-fresh.ps1'
  'new-project'   = 'memory-routing\scripts\new-project.ps1'
  'add-memory'    = 'memory-routing\scripts\add-memory.ps1'
  'memory-verify' = 'memory-routing\scripts\verify.ps1'
  'backup-memory' = 'memory-checkpoint\scripts\backup-memory.ps1'
  'scan-sources'  = 'security-selfcheck\scripts\scan-sources.ps1'
  'audit-env'     = 'security-selfcheck\scripts\audit-env.ps1'
  'release-gate'  = 'security-selfcheck\scripts\release-gate.ps1'
}

if (-not $Action) {
  Write-Host 'you-may-need 入口。用法：ymn.ps1 -Action <名字> [-Options @{...}]' -ForegroundColor Cyan
  Write-Host ''
  foreach ($key in $map.Keys) {
    Write-Host ('  {0,-14} → {1}' -f $key, $map[$key])
  }
  Write-Host ''
  Write-Host '例：'
  Write-Host '  .\scripts\ymn.ps1 -Action check'
  Write-Host '  .\scripts\ymn.ps1 -Action memory-fresh -Options @{ Details = $true }'
  exit 0
}

if (-not $map.Contains($Action)) {
  Write-Host ('未知动作：' + $Action + '。可用：' + (($map.Keys) -join ', ')) -ForegroundColor Red
  exit 1
}

$target = Join-Path $root $map[$Action]
if (-not (Test-Path -LiteralPath $target)) {
  Write-Host ('找不到目标脚本：' + $target) -ForegroundColor Red
  exit 1
}

# check / smoke 带默认参数
if ($Action -eq 'check') { $Options = @{ Full = $true } + $Options }
if ($Action -eq 'smoke') { $Options = @{ Smoke = $true } + $Options }

$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

# 直接调用子脚本（同一进程）：参数表可以散开，exit 码会原样成为本进程的退出码。
# 不要用 `& powershell -File script @Options`——哈希表散开只对 PowerShell 命令有效。
if ($With) {
  # -With 是给 `powershell -File ymn.ps1 ... -With "-Details"` 用的：-File 会把哈希表变成字符串。
  $quoted = "'" + ($target -replace "'", "''") + "'"
  & ([scriptblock]::Create('& ' + $quoted + ' ' + $With))
  exit $LASTEXITCODE
}
if ($Options.Count -gt 0) {
  & $target @Options
} elseif ($Rest -and $Rest.Count -gt 0) {
  & $target @Rest
} else {
  & $target
}
exit $LASTEXITCODE
