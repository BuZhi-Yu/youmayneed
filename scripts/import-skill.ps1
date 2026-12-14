#requires -Version 5.1
<#
.SYNOPSIS
  导入一个已有的 skill 到本仓库并接进路由；也可只做检查（-Probe）。

.DESCRIPTION
  与 new-skill.ps1 的分工：
    - new-skill.ps1   从模板建一个新的空 skill；
    - 本脚本          导入别人（或别处）已经写好的 skill，保留原内容。

  做的事：
    1. 校验来源（目录含 SKILL.md，或一个扁平的 <name>.md），读 frontmatter
    2. 复制到 <仓库>/<name>/
    3. 写 PROVENANCE.md：来源、许可证、导入时间（不改动原 SKILL.md）
    4. 往 INDEX.md 加一行、往 INSTALL.md 依赖表加一行
    5. 跑 sync-docs.ps1 和 verify.ps1
    6. -Install：再把目录复制到 ~/.dsh/skills，让 DSH 直接发现它

  只复制，不联网。第三方 skill 的许可由你确认：只导入允许再分发的。

.PARAMETER Probe
  只检查，不写任何文件。输出 JSON（隐含 -Json）。

.PARAMETER Json
  只输出一行 JSON（进度信息不再打印），供插件解析。

.PARAMETER Install
  导入成功后，把目录复制到 ~/.dsh/skills/<name>，让 DSH 的技能目录能发现它。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\import-skill.ps1 -Probe -Source '<技能目录>'
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string] $Source,

  [string] $Name,

  [string] $Trigger,

  [string] $OneLine,

  [string] $NotFor,

  [string] $Upstream,

  [string] $License = '未声明',

  [switch] $Force,

  [switch] $Probe,

  [switch] $Json,

  [switch] $Install
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

. (Join-Path $PSScriptRoot 'lib-index.ps1')

$root = Split-Path -Parent $PSScriptRoot
$indexPath = Join-Path $root 'INDEX.md'
$installPath = Join-Path $root 'INSTALL.md'
$date = Get-Date -Format 'yyyy-MM-dd'
if ($Probe) { $Json = $true }

function Write-Info {
  param([string] $Message, [string] $Color = 'Gray')
  if (-not $Json) { Write-Host $Message -ForegroundColor $Color }
}

function Fail {
  param([string] $Message)
  if ($Json) {
    [Console]::Out.WriteLine(([ordered]@{ ok = $false; error = $Message } | ConvertTo-Json -Compress))
    exit 1
  }
  Write-Host $Message -ForegroundColor Red
  exit 1
}

function ConvertTo-TableCell {
  param([string] $Text)
  return ($Text -replace '[\r\n]+', ' ').Replace('|', '｜').Trim()
}

# ---- 1. 校验来源 -----------------------------------------------------------
try {
  $sourcePath = (Resolve-Path -LiteralPath $Source -ErrorAction Stop).Path
} catch {
  Fail ('来源不存在：' + $Source)
}

$isBundle = Test-Path -LiteralPath (Join-Path $sourcePath 'SKILL.md')
$isFlat = (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) -and $sourcePath.ToLowerInvariant().EndsWith('.md')
if (-not $isBundle -and -not $isFlat) {
  Fail ('来源不是 skill：既没有 SKILL.md，也不是 .md 文件：' + $sourcePath)
}

$skillFile = if ($isBundle) { Join-Path $sourcePath 'SKILL.md' } else { $sourcePath }
$defaultName = if ($isBundle) { Split-Path -Leaf $sourcePath } else { [System.IO.Path]::GetFileNameWithoutExtension($sourcePath) }
$nameProvided = -not [string]::IsNullOrWhiteSpace($Name)

$text = [System.IO.File]::ReadAllText($skillFile)
$front = @{}
$match = [regex]::Match($text, '(?s)^---\r?\n(.*?)\r?\n---')
if (-not $match.Success) { Fail ('来源 SKILL.md 没有 YAML frontmatter：' + $skillFile) }
foreach ($line in ($match.Groups[1].Value -split '\r?\n')) {
  $kv = [regex]::Match($line, '^\s*([A-Za-z_][\w.-]*)\s*:\s*(.*)

$indexHasName = $false
foreach ($row in (Get-IndexRows -IndexPath $indexPath)) {
  if ($row.Skill -eq $Name) { $indexHasName = $true }
}
$targetDir = Join-Path $root $Name
$dirExists = Test-Path -LiteralPath $targetDir

$files = @(if ($isBundle) { Get-ChildItem -LiteralPath $sourcePath -Recurse -File } else { @(Get-Item -LiteralPath $sourcePath) })

$shownSource = $sourcePath
if ([System.IO.Path]::IsPathRooted($shownSource)) {
  $shownSource = '<local>/' + (Split-Path -Leaf $shownSource)
}

# ---- 2. -Probe：只读检查 ---------------------------------------------------
if ($Probe) {
  $report = [ordered]@{
    ok          = $true
    source      = $shownSource
    name        = $Name
    frontName   = $front['name']
    nameMatches = ($front['name'] -eq $Name)
    description = $front['description']
    version     = $(if ($front.ContainsKey('version')) { $front['version'] } elseif ($front.ContainsKey('metadata')) { '' } else { '' })
    bundle      = $isBundle
    files       = $files.Count
    bytes       = (($files | Measure-Object -Property Length -Sum).Sum)
    indexHasName = $indexHasName
    dirExists   = $dirExists
    willOverwrite = ($indexHasName -or $dirExists)
    installRoot = (Join-Path $env:USERPROFILE '.dsh\skills')
  }
  [Console]::Out.WriteLine(($report | ConvertTo-Json -Compress -Depth 4))
  exit 0
}

# ---- 3. 导入前的硬性检查 ---------------------------------------------------
if ($indexHasName) { Fail ('INDEX.md 里已经有 ' + $Name + '，不重复导入。') }
if ($dirExists -and (-not $Force)) { Fail ('目标目录已存在：' + $targetDir + '（要覆盖加 -Force）') }
foreach ($needed in @('Trigger', 'OneLine', 'NotFor')) {
  if (-not (Get-Variable -Name $needed -ValueOnly)) { Fail ('导入需要 -' + $needed + '（它决定路由和边界）。') }
}

# ---- 4. 复制 ---------------------------------------------------------------
if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
if ($isBundle) {
  Get-ChildItem -LiteralPath $sourcePath -Force | Copy-Item -Destination $targetDir -Recurse -Force
} else {
  Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $targetDir 'SKILL.md') -Force
}
Write-Info ('  create  ' + $Name + '/') 'Yellow'

if ($front['name'] -ne $Name) {
  Write-Info ('  注意：来源的 name 是「' + $front['name'] + '」，与目录名「' + $Name + '」不同；verify 会因此报警，需要你改 SKILL.md 的 name。') 'Yellow'
}

# ---- 5. 来源记录 -----------------------------------------------------------
# 不要写成 @('a' + $x, 'b') —— 逗号优先级高于 +，会被拼成一个字符串。
$provenance = New-Object System.Collections.Generic.List[string]
$provenance.Add('# 来源记录 · ' + $Name)
$provenance.Add('')
$provenance.Add('- **导入时间**：' + $date)
$provenance.Add('- **来源**：`' + $shownSource + '`（本机路径已脱敏）')
$provenance.Add('- **上游地址**：' + ($(if ($Upstream) { $Upstream } else { '未提供' })))
$provenance.Add('- **许可证**：' + $License)
$provenance.Add('- **导入方式**：`scripts/import-skill.ps1` 复制（原内容未改动）')
$provenance.Add('')
$provenance.Add('重新分发前请确认上游许可允许；本文件只记录来源，不改动 `SKILL.md` 的内容。')
[System.IO.File]::WriteAllLines((Join-Path $targetDir 'PROVENANCE.md'), $provenance, [System.Text.UTF8Encoding]::new($false))
Write-Info ('  create  ' + $Name + '/PROVENANCE.md') 'Yellow'

# ---- 6. 接进路由 -----------------------------------------------------------
$indexRow = '| ' + (ConvertTo-TableCell $Trigger) + ' | `' + $Name + '/` | ' + (ConvertTo-TableCell $OneLine) + ' | `' + $Name + '/SKILL.md` | ' + (ConvertTo-TableCell $NotFor) + ' |'
Add-MarkdownTableRow -Path $indexPath -HeaderPrefix '| 触发场景' -Row $indexRow
Write-Info '  update  INDEX.md' 'Yellow'

$installRow = '| `' + $Name + '` | 见 PROVENANCE.md | — |'
Add-MarkdownTableRow -Path $installPath -HeaderPrefix '| skill | 必需' -Row $installRow
Write-Info '  update  INSTALL.md' 'Yellow'

# ---- 7. 同步与校验 ---------------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$syncOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'sync-docs.ps1') 2>&1
$syncCode = $LASTEXITCODE
Write-Info ($syncOut | Out-String) 'Gray'
if ($syncCode -ne 0) { Fail 'sync-docs 失败（见上）。' }

$verifyOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1') 2>&1
$verifyCode = $LASTEXITCODE
Write-Info ($verifyOut | Out-String) 'Gray'

# ---- 8. 可选：安装到 DSH 技能目录 -----------------------------------------
$installed = $false
$installTarget = ''
if ($Install) {
  $skillsRoot = Join-Path $env:USERPROFILE '.dsh\skills'
  New-Item -ItemType Directory -Force -Path $skillsRoot | Out-Null
  $installTarget = Join-Path $skillsRoot $Name
  if (Test-Path -LiteralPath $installTarget) { Remove-Item -LiteralPath $installTarget -Recurse -Force }
  Copy-Item -LiteralPath $targetDir -Destination $installTarget -Recurse -Force
  $installed = $true
  Write-Info ('  install ' + $installTarget) 'Yellow'
}

if ($Json) {
  $result = [ordered]@{
    ok           = ($verifyCode -eq 0)
    name         = $Name
    dir          = $targetDir
    installed    = $installed
    installPath  = $installTarget
    verifyCode   = $verifyCode
    verifyOutput = (($verifyOut | Out-String).Trim())
  }
  [Console]::Out.WriteLine(($result | ConvertTo-Json -Compress -Depth 4))
  exit $verifyCode
}

Write-Host ''
Write-Host '导入完成，接下来确认三件事：' -ForegroundColor Cyan
Write-Host ('  1. ' + $Name + '/SKILL.md 的 frontmatter name 是否等于「' + $Name + '」。')
Write-Host '  2. PROVENANCE.md 里的许可证是否允许你再分发；不允许就别推公开库。'
Write-Host '  3. 把 INSTALL.md 里那行「见 PROVENANCE.md」换成真实依赖。'
exit $verifyCode
)
  if ($kv.Success) { $front[$kv.Groups[1].Value] = $kv.Groups[2].Value.Trim().Trim('"').Trim("'") }
}
foreach ($needed in @('name', 'description')) {
  if (-not $front.ContainsKey($needed) -or -not $front[$needed]) {
    Fail ('来源 SKILL.md 缺少 frontmatter 字段：' + $needed)
  }
}

# 没指定 -Name 时优先用 frontmatter 的 name（那才是 DSH 要求的名字），其次才是文件夹名。
if (-not $nameProvided) {
  $frontName = [string]$front['name']
  $Name = if ($frontName -match '^[a-z0-9]+(-[a-z0-9]+)*

$indexHasName = $false
foreach ($row in (Get-IndexRows -IndexPath $indexPath)) {
  if ($row.Skill -eq $Name) { $indexHasName = $true }
}
$targetDir = Join-Path $root $Name
$dirExists = Test-Path -LiteralPath $targetDir

$files = @(if ($isBundle) { Get-ChildItem -LiteralPath $sourcePath -Recurse -File } else { @(Get-Item -LiteralPath $sourcePath) })

$shownSource = $sourcePath
if ([System.IO.Path]::IsPathRooted($shownSource)) {
  $shownSource = '<local>/' + (Split-Path -Leaf $shownSource)
}

# ---- 2. -Probe：只读检查 ---------------------------------------------------
if ($Probe) {
  $report = [ordered]@{
    ok          = $true
    source      = $shownSource
    name        = $Name
    frontName   = $front['name']
    nameMatches = ($front['name'] -eq $Name)
    description = $front['description']
    version     = $(if ($front.ContainsKey('version')) { $front['version'] } elseif ($front.ContainsKey('metadata')) { '' } else { '' })
    bundle      = $isBundle
    files       = $files.Count
    bytes       = (($files | Measure-Object -Property Length -Sum).Sum)
    indexHasName = $indexHasName
    dirExists   = $dirExists
    willOverwrite = ($indexHasName -or $dirExists)
    installRoot = (Join-Path $env:USERPROFILE '.dsh\skills')
  }
  [Console]::Out.WriteLine(($report | ConvertTo-Json -Compress -Depth 4))
  exit 0
}

# ---- 3. 导入前的硬性检查 ---------------------------------------------------
if ($indexHasName) { Fail ('INDEX.md 里已经有 ' + $Name + '，不重复导入。') }
if ($dirExists -and (-not $Force)) { Fail ('目标目录已存在：' + $targetDir + '（要覆盖加 -Force）') }
foreach ($needed in @('Trigger', 'OneLine', 'NotFor')) {
  if (-not (Get-Variable -Name $needed -ValueOnly)) { Fail ('导入需要 -' + $needed + '（它决定路由和边界）。') }
}

# ---- 4. 复制 ---------------------------------------------------------------
if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
if ($isBundle) {
  Get-ChildItem -LiteralPath $sourcePath -Force | Copy-Item -Destination $targetDir -Recurse -Force
} else {
  Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $targetDir 'SKILL.md') -Force
}
Write-Info ('  create  ' + $Name + '/') 'Yellow'

if ($front['name'] -ne $Name) {
  Write-Info ('  注意：来源的 name 是「' + $front['name'] + '」，与目录名「' + $Name + '」不同；verify 会因此报警，需要你改 SKILL.md 的 name。') 'Yellow'
}

# ---- 5. 来源记录 -----------------------------------------------------------
# 不要写成 @('a' + $x, 'b') —— 逗号优先级高于 +，会被拼成一个字符串。
$provenance = New-Object System.Collections.Generic.List[string]
$provenance.Add('# 来源记录 · ' + $Name)
$provenance.Add('')
$provenance.Add('- **导入时间**：' + $date)
$provenance.Add('- **来源**：`' + $shownSource + '`（本机路径已脱敏）')
$provenance.Add('- **上游地址**：' + ($(if ($Upstream) { $Upstream } else { '未提供' })))
$provenance.Add('- **许可证**：' + $License)
$provenance.Add('- **导入方式**：`scripts/import-skill.ps1` 复制（原内容未改动）')
$provenance.Add('')
$provenance.Add('重新分发前请确认上游许可允许；本文件只记录来源，不改动 `SKILL.md` 的内容。')
[System.IO.File]::WriteAllLines((Join-Path $targetDir 'PROVENANCE.md'), $provenance, [System.Text.UTF8Encoding]::new($false))
Write-Info ('  create  ' + $Name + '/PROVENANCE.md') 'Yellow'

# ---- 6. 接进路由 -----------------------------------------------------------
$indexRow = '| ' + (ConvertTo-TableCell $Trigger) + ' | `' + $Name + '/` | ' + (ConvertTo-TableCell $OneLine) + ' | `' + $Name + '/SKILL.md` | ' + (ConvertTo-TableCell $NotFor) + ' |'
Add-MarkdownTableRow -Path $indexPath -HeaderPrefix '| 触发场景' -Row $indexRow
Write-Info '  update  INDEX.md' 'Yellow'

$installRow = '| `' + $Name + '` | 见 PROVENANCE.md | — |'
Add-MarkdownTableRow -Path $installPath -HeaderPrefix '| skill | 必需' -Row $installRow
Write-Info '  update  INSTALL.md' 'Yellow'

# ---- 7. 同步与校验 ---------------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$syncOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'sync-docs.ps1') 2>&1
$syncCode = $LASTEXITCODE
Write-Info ($syncOut | Out-String) 'Gray'
if ($syncCode -ne 0) { Fail 'sync-docs 失败（见上）。' }

$verifyOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1') 2>&1
$verifyCode = $LASTEXITCODE
Write-Info ($verifyOut | Out-String) 'Gray'

# ---- 8. 可选：安装到 DSH 技能目录 -----------------------------------------
$installed = $false
$installTarget = ''
if ($Install) {
  $skillsRoot = Join-Path $env:USERPROFILE '.dsh\skills'
  New-Item -ItemType Directory -Force -Path $skillsRoot | Out-Null
  $installTarget = Join-Path $skillsRoot $Name
  if (Test-Path -LiteralPath $installTarget) { Remove-Item -LiteralPath $installTarget -Recurse -Force }
  Copy-Item -LiteralPath $targetDir -Destination $installTarget -Recurse -Force
  $installed = $true
  Write-Info ('  install ' + $installTarget) 'Yellow'
}

if ($Json) {
  $result = [ordered]@{
    ok           = ($verifyCode -eq 0)
    name         = $Name
    dir          = $targetDir
    installed    = $installed
    installPath  = $installTarget
    verifyCode   = $verifyCode
    verifyOutput = (($verifyOut | Out-String).Trim())
  }
  [Console]::Out.WriteLine(($result | ConvertTo-Json -Compress -Depth 4))
  exit $verifyCode
}

Write-Host ''
Write-Host '导入完成，接下来确认三件事：' -ForegroundColor Cyan
Write-Host ('  1. ' + $Name + '/SKILL.md 的 frontmatter name 是否等于「' + $Name + '」。')
Write-Host '  2. PROVENANCE.md 里的许可证是否允许你再分发；不允许就别推公开库。'
Write-Host '  3. 把 INSTALL.md 里那行「见 PROVENANCE.md」换成真实依赖。'
exit $verifyCode
) { $frontName } else { $defaultName }
}
if ($Name -notmatch '^[a-z0-9]+(-[a-z0-9]+)*

$indexHasName = $false
foreach ($row in (Get-IndexRows -IndexPath $indexPath)) {
  if ($row.Skill -eq $Name) { $indexHasName = $true }
}
$targetDir = Join-Path $root $Name
$dirExists = Test-Path -LiteralPath $targetDir

$files = @(if ($isBundle) { Get-ChildItem -LiteralPath $sourcePath -Recurse -File } else { @(Get-Item -LiteralPath $sourcePath) })

$shownSource = $sourcePath
if ([System.IO.Path]::IsPathRooted($shownSource)) {
  $shownSource = '<local>/' + (Split-Path -Leaf $shownSource)
}

# ---- 2. -Probe：只读检查 ---------------------------------------------------
if ($Probe) {
  $report = [ordered]@{
    ok          = $true
    source      = $shownSource
    name        = $Name
    frontName   = $front['name']
    nameMatches = ($front['name'] -eq $Name)
    description = $front['description']
    version     = $(if ($front.ContainsKey('version')) { $front['version'] } elseif ($front.ContainsKey('metadata')) { '' } else { '' })
    bundle      = $isBundle
    files       = $files.Count
    bytes       = (($files | Measure-Object -Property Length -Sum).Sum)
    indexHasName = $indexHasName
    dirExists   = $dirExists
    willOverwrite = ($indexHasName -or $dirExists)
    installRoot = (Join-Path $env:USERPROFILE '.dsh\skills')
  }
  [Console]::Out.WriteLine(($report | ConvertTo-Json -Compress -Depth 4))
  exit 0
}

# ---- 3. 导入前的硬性检查 ---------------------------------------------------
if ($indexHasName) { Fail ('INDEX.md 里已经有 ' + $Name + '，不重复导入。') }
if ($dirExists -and (-not $Force)) { Fail ('目标目录已存在：' + $targetDir + '（要覆盖加 -Force）') }
foreach ($needed in @('Trigger', 'OneLine', 'NotFor')) {
  if (-not (Get-Variable -Name $needed -ValueOnly)) { Fail ('导入需要 -' + $needed + '（它决定路由和边界）。') }
}

# ---- 4. 复制 ---------------------------------------------------------------
if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
if ($isBundle) {
  Get-ChildItem -LiteralPath $sourcePath -Force | Copy-Item -Destination $targetDir -Recurse -Force
} else {
  Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $targetDir 'SKILL.md') -Force
}
Write-Info ('  create  ' + $Name + '/') 'Yellow'

if ($front['name'] -ne $Name) {
  Write-Info ('  注意：来源的 name 是「' + $front['name'] + '」，与目录名「' + $Name + '」不同；verify 会因此报警，需要你改 SKILL.md 的 name。') 'Yellow'
}

# ---- 5. 来源记录 -----------------------------------------------------------
# 不要写成 @('a' + $x, 'b') —— 逗号优先级高于 +，会被拼成一个字符串。
$provenance = New-Object System.Collections.Generic.List[string]
$provenance.Add('# 来源记录 · ' + $Name)
$provenance.Add('')
$provenance.Add('- **导入时间**：' + $date)
$provenance.Add('- **来源**：`' + $shownSource + '`（本机路径已脱敏）')
$provenance.Add('- **上游地址**：' + ($(if ($Upstream) { $Upstream } else { '未提供' })))
$provenance.Add('- **许可证**：' + $License)
$provenance.Add('- **导入方式**：`scripts/import-skill.ps1` 复制（原内容未改动）')
$provenance.Add('')
$provenance.Add('重新分发前请确认上游许可允许；本文件只记录来源，不改动 `SKILL.md` 的内容。')
[System.IO.File]::WriteAllLines((Join-Path $targetDir 'PROVENANCE.md'), $provenance, [System.Text.UTF8Encoding]::new($false))
Write-Info ('  create  ' + $Name + '/PROVENANCE.md') 'Yellow'

# ---- 6. 接进路由 -----------------------------------------------------------
$indexRow = '| ' + (ConvertTo-TableCell $Trigger) + ' | `' + $Name + '/` | ' + (ConvertTo-TableCell $OneLine) + ' | `' + $Name + '/SKILL.md` | ' + (ConvertTo-TableCell $NotFor) + ' |'
Add-MarkdownTableRow -Path $indexPath -HeaderPrefix '| 触发场景' -Row $indexRow
Write-Info '  update  INDEX.md' 'Yellow'

$installRow = '| `' + $Name + '` | 见 PROVENANCE.md | — |'
Add-MarkdownTableRow -Path $installPath -HeaderPrefix '| skill | 必需' -Row $installRow
Write-Info '  update  INSTALL.md' 'Yellow'

# ---- 7. 同步与校验 ---------------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$syncOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'sync-docs.ps1') 2>&1
$syncCode = $LASTEXITCODE
Write-Info ($syncOut | Out-String) 'Gray'
if ($syncCode -ne 0) { Fail 'sync-docs 失败（见上）。' }

$verifyOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1') 2>&1
$verifyCode = $LASTEXITCODE
Write-Info ($verifyOut | Out-String) 'Gray'

# ---- 8. 可选：安装到 DSH 技能目录 -----------------------------------------
$installed = $false
$installTarget = ''
if ($Install) {
  $skillsRoot = Join-Path $env:USERPROFILE '.dsh\skills'
  New-Item -ItemType Directory -Force -Path $skillsRoot | Out-Null
  $installTarget = Join-Path $skillsRoot $Name
  if (Test-Path -LiteralPath $installTarget) { Remove-Item -LiteralPath $installTarget -Recurse -Force }
  Copy-Item -LiteralPath $targetDir -Destination $installTarget -Recurse -Force
  $installed = $true
  Write-Info ('  install ' + $installTarget) 'Yellow'
}

if ($Json) {
  $result = [ordered]@{
    ok           = ($verifyCode -eq 0)
    name         = $Name
    dir          = $targetDir
    installed    = $installed
    installPath  = $installTarget
    verifyCode   = $verifyCode
    verifyOutput = (($verifyOut | Out-String).Trim())
  }
  [Console]::Out.WriteLine(($result | ConvertTo-Json -Compress -Depth 4))
  exit $verifyCode
}

Write-Host ''
Write-Host '导入完成，接下来确认三件事：' -ForegroundColor Cyan
Write-Host ('  1. ' + $Name + '/SKILL.md 的 frontmatter name 是否等于「' + $Name + '」。')
Write-Host '  2. PROVENANCE.md 里的许可证是否允许你再分发；不允许就别推公开库。'
Write-Host '  3. 把 INSTALL.md 里那行「见 PROVENANCE.md」换成真实依赖。'
exit $verifyCode
) {
  Fail ('目录名必须是 kebab-case：' + $Name + '（用 -Name 指定一个）')
}

$indexHasName = $false
foreach ($row in (Get-IndexRows -IndexPath $indexPath)) {
  if ($row.Skill -eq $Name) { $indexHasName = $true }
}
$targetDir = Join-Path $root $Name
$dirExists = Test-Path -LiteralPath $targetDir

$files = @(if ($isBundle) { Get-ChildItem -LiteralPath $sourcePath -Recurse -File } else { @(Get-Item -LiteralPath $sourcePath) })

$shownSource = $sourcePath
if ([System.IO.Path]::IsPathRooted($shownSource)) {
  $shownSource = '<local>/' + (Split-Path -Leaf $shownSource)
}

# ---- 2. -Probe：只读检查 ---------------------------------------------------
if ($Probe) {
  $report = [ordered]@{
    ok          = $true
    source      = $shownSource
    name        = $Name
    frontName   = $front['name']
    nameMatches = ($front['name'] -eq $Name)
    description = $front['description']
    version     = $(if ($front.ContainsKey('version')) { $front['version'] } elseif ($front.ContainsKey('metadata')) { '' } else { '' })
    bundle      = $isBundle
    files       = $files.Count
    bytes       = (($files | Measure-Object -Property Length -Sum).Sum)
    indexHasName = $indexHasName
    dirExists   = $dirExists
    willOverwrite = ($indexHasName -or $dirExists)
    installRoot = (Join-Path $env:USERPROFILE '.dsh\skills')
  }
  [Console]::Out.WriteLine(($report | ConvertTo-Json -Compress -Depth 4))
  exit 0
}

# ---- 3. 导入前的硬性检查 ---------------------------------------------------
if ($indexHasName) { Fail ('INDEX.md 里已经有 ' + $Name + '，不重复导入。') }
if ($dirExists -and (-not $Force)) { Fail ('目标目录已存在：' + $targetDir + '（要覆盖加 -Force）') }
foreach ($needed in @('Trigger', 'OneLine', 'NotFor')) {
  if (-not (Get-Variable -Name $needed -ValueOnly)) { Fail ('导入需要 -' + $needed + '（它决定路由和边界）。') }
}

# ---- 4. 复制 ---------------------------------------------------------------
if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
if ($isBundle) {
  Get-ChildItem -LiteralPath $sourcePath -Force | Copy-Item -Destination $targetDir -Recurse -Force
} else {
  Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $targetDir 'SKILL.md') -Force
}
Write-Info ('  create  ' + $Name + '/') 'Yellow'

if ($front['name'] -ne $Name) {
  Write-Info ('  注意：来源的 name 是「' + $front['name'] + '」，与目录名「' + $Name + '」不同；verify 会因此报警，需要你改 SKILL.md 的 name。') 'Yellow'
}

# ---- 5. 来源记录 -----------------------------------------------------------
# 不要写成 @('a' + $x, 'b') —— 逗号优先级高于 +，会被拼成一个字符串。
$provenance = New-Object System.Collections.Generic.List[string]
$provenance.Add('# 来源记录 · ' + $Name)
$provenance.Add('')
$provenance.Add('- **导入时间**：' + $date)
$provenance.Add('- **来源**：`' + $shownSource + '`（本机路径已脱敏）')
$provenance.Add('- **上游地址**：' + ($(if ($Upstream) { $Upstream } else { '未提供' })))
$provenance.Add('- **许可证**：' + $License)
$provenance.Add('- **导入方式**：`scripts/import-skill.ps1` 复制（原内容未改动）')
$provenance.Add('')
$provenance.Add('重新分发前请确认上游许可允许；本文件只记录来源，不改动 `SKILL.md` 的内容。')
[System.IO.File]::WriteAllLines((Join-Path $targetDir 'PROVENANCE.md'), $provenance, [System.Text.UTF8Encoding]::new($false))
Write-Info ('  create  ' + $Name + '/PROVENANCE.md') 'Yellow'

# ---- 6. 接进路由 -----------------------------------------------------------
$indexRow = '| ' + (ConvertTo-TableCell $Trigger) + ' | `' + $Name + '/` | ' + (ConvertTo-TableCell $OneLine) + ' | `' + $Name + '/SKILL.md` | ' + (ConvertTo-TableCell $NotFor) + ' |'
Add-MarkdownTableRow -Path $indexPath -HeaderPrefix '| 触发场景' -Row $indexRow
Write-Info '  update  INDEX.md' 'Yellow'

$installRow = '| `' + $Name + '` | 见 PROVENANCE.md | — |'
Add-MarkdownTableRow -Path $installPath -HeaderPrefix '| skill | 必需' -Row $installRow
Write-Info '  update  INSTALL.md' 'Yellow'

# ---- 7. 同步与校验 ---------------------------------------------------------
$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) { $hostExe = 'powershell.exe' }

$syncOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'sync-docs.ps1') 2>&1
$syncCode = $LASTEXITCODE
Write-Info ($syncOut | Out-String) 'Gray'
if ($syncCode -ne 0) { Fail 'sync-docs 失败（见上）。' }

$verifyOut = & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify.ps1') 2>&1
$verifyCode = $LASTEXITCODE
Write-Info ($verifyOut | Out-String) 'Gray'

# ---- 8. 可选：安装到 DSH 技能目录 -----------------------------------------
$installed = $false
$installTarget = ''
if ($Install) {
  $skillsRoot = Join-Path $env:USERPROFILE '.dsh\skills'
  New-Item -ItemType Directory -Force -Path $skillsRoot | Out-Null
  $installTarget = Join-Path $skillsRoot $Name
  if (Test-Path -LiteralPath $installTarget) { Remove-Item -LiteralPath $installTarget -Recurse -Force }
  Copy-Item -LiteralPath $targetDir -Destination $installTarget -Recurse -Force
  $installed = $true
  Write-Info ('  install ' + $installTarget) 'Yellow'
}

if ($Json) {
  $result = [ordered]@{
    ok           = ($verifyCode -eq 0)
    name         = $Name
    dir          = $targetDir
    installed    = $installed
    installPath  = $installTarget
    verifyCode   = $verifyCode
    verifyOutput = (($verifyOut | Out-String).Trim())
  }
  [Console]::Out.WriteLine(($result | ConvertTo-Json -Compress -Depth 4))
  exit $verifyCode
}

Write-Host ''
Write-Host '导入完成，接下来确认三件事：' -ForegroundColor Cyan
Write-Host ('  1. ' + $Name + '/SKILL.md 的 frontmatter name 是否等于「' + $Name + '」。')
Write-Host '  2. PROVENANCE.md 里的许可证是否允许你再分发；不允许就别推公开库。'
Write-Host '  3. 把 INSTALL.md 里那行「见 PROVENANCE.md」换成真实依赖。'
exit $verifyCode
