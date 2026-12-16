#requires -Version 5.1
# 校验 memory-routing：
#   1. ROUTER.md 里的路由目标都存在（路径相对仓库根）
#   2. 每个项目目录都有 INDEX.md，且 INDEX.md 里点名的文件都存在
#   3. 单个记忆文件不超过 200 行
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$root = Split-Path -Parent $PSScriptRoot        # memory-routing/
$repoRoot = Split-Path -Parent $root            # default skill pack root
$routerPath = Join-Path $root 'ROUTER.md'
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
$repoRoot = $dataRoot
$bank = Join-Path $dataRoot 'memory-bank'
$bankExists = Test-Path -LiteralPath $bank
$problems = New-Object System.Collections.Generic.List[string]

function Read-Utf8([string] $Path) {
    return [System.IO.File]::ReadAllText($Path)
}

if (-not (Test-Path -LiteralPath $routerPath)) {
    Write-Error "缺少 ROUTER.md：$routerPath"
    exit 1
}

# ---- 1. 路由目标 -----------------------------------------------------------
$router = Read-Utf8 $routerPath
$refs = @([regex]::Matches($router, '`([^`]+)`') | ForEach-Object { $_.Groups[1].Value } |
    Where-Object { $_ -match '^(memory-bank/|route/)' -and $_ -notmatch '[<>]' } |
    Sort-Object -Unique)

foreach ($ref in $refs) {
    # 公开分发的副本不带 memory-bank/（隐私数据），这类目标不参与校验
    if ($ref.StartsWith('memory-bank/') -and (-not $bankExists)) { continue }
    $target = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($repoRoot, $ref))
    if (-not (Test-Path -LiteralPath $target)) {
        $problems.Add("ROUTER 目标不存在：$ref")
    }
}

# ROUTER：一行只指向一个文件（不允许一行挂多个，否则“只读一个”就失效了）
$routerLines = @([System.IO.File]::ReadAllLines($routerPath))
$routerHeader = -1
for ($i = 0; $i -lt $routerLines.Count; $i++) {
    if ($routerLines[$i].TrimStart().StartsWith('| 用户会怎么说')) { $routerHeader = $i; break }
}
if ($routerHeader -lt 0) {
    $problems.Add('ROUTER.md 里没有路由表')
} else {
    for ($i = $routerHeader + 1; $i -lt $routerLines.Count; $i++) {
        $line = $routerLines[$i].Trim()
        if (-not $line.StartsWith('|')) { break }
        if ($line -match '^\|[\s:\-|]+\|$') { continue }
        $targets = [regex]::Matches($line, '`([^`]+\.md)`')
        if ($targets.Count -ne 1) {
            $problems.Add("ROUTER 第 $($i + 1) 行应恰好指向 1 个文件，实际 $($targets.Count) 个")
        }
    }
}

# ---- 2 / 3. 存储区 ---------------------------------------------------------
if (-not $bankExists) {
    Write-Host '       （没有 memory-bank/：按公开分发的空记忆处理，跳过记忆内容校验）'
    $projectCount = 0
} else {
    $projects = @(Get-ChildItem -LiteralPath $bank -Directory | Where-Object { $_.Name -ne '_general' })

    foreach ($project in $projects) {
        $index = Join-Path $project.FullName 'INDEX.md'
        if (-not (Test-Path -LiteralPath $index)) {
            $problems.Add("项目缺少 INDEX.md：$($project.Name)")
            continue
        }

        # INDEX.md 里 `xxx.md` 形式的引用必须真实存在（防止文件改名后表格腐烂）。
        # 只查记忆主题文件（全小写 kebab）——INDEX.md 里也会提到项目自己的 README.md、src/Foo.cs 之类，那些不归这里管。
        $text = Read-Utf8 $index
        foreach ($match in [regex]::Matches($text, '`([^`\r\n]+\.md)`')) {
            $name = $match.Groups[1].Value
            if ($name -cnotmatch '^[a-z0-9][a-z0-9\-]*\.md$') { continue }
            if (-not (Test-Path -LiteralPath (Join-Path $project.FullName $name))) {
                $problems.Add("INDEX.md 里点名的文件不存在：$($project.Name)/$name")
            }
        }
    }

    # ---- 结构判据（比行数更能防退化） --------------------------------------
    $indexFields = @('项目', '一句话', '位置', '状态', '技术栈', '入口')
    foreach ($project in $projects) {
        $indexPath = Join-Path $project.FullName 'INDEX.md'
        if (-not (Test-Path -LiteralPath $indexPath)) { continue }
        $indexText = Read-Utf8 $indexPath

        foreach ($field in $indexFields) {
            $pattern = '(?m)^-\s+\*\*' + [regex]::Escape($field) + '\*\*'
            if ($indexText -notmatch $pattern) {
                $problems.Add("INDEX.md 缺少字段「$field」：$($project.Name)")
            }
        }

        $nextSection = [regex]::Match($indexText, '(?ms)^## 下一步\s*?\r?\n(.*?)(?=^## |\z)')
        if (-not $nextSection.Success) {
            $problems.Add("INDEX.md 缺少「## 下一步」一节：$($project.Name)")
        } else {
            $nextCount = ([regex]::Matches($nextSection.Groups[1].Value, '(?m)^\s*\d+\.\s')).Count
            if ($nextCount -ne 3) {
                $problems.Add("「下一步」应恰好 3 条（可执行动作），实际 $nextCount 条：$($project.Name)")
            }
        }

        $thinkingPath = Join-Path $project.FullName 'design-thinking.md'
        if (Test-Path -LiteralPath $thinkingPath) {
            $thinking = Read-Utf8 $thinkingPath

            foreach ($section in @('一句话命题', '目标用户', '设计原则', '关键取舍', '非目标', '后续路线')) {
                if ($thinking -notmatch ('(?m)^## .*' + [regex]::Escape($section))) {
                    $problems.Add("design-thinking 缺少「$section」一节：$($project.Name)")
                }
            }

            $principles = [regex]::Match($thinking, '(?ms)^## .*设计原则.*?\r?\n(.*?)(?=^## |\z)')
            if ($principles.Success) {
                $count = ([regex]::Matches($principles.Groups[1].Value, '(?m)^\s*\d+\.\s')).Count
                if ($count -lt 3) {
                    $problems.Add("「设计原则」应至少 3 条，实际 $count 条：$($project.Name)")
                }
            }

            $nonGoals = [regex]::Match($thinking, '(?ms)^## 非目标\s*?\r?\n(.*?)(?=^## |\z)')
            if ($nonGoals.Success) {
                $count = ([regex]::Matches($nonGoals.Groups[1].Value, '(?m)^-\s')).Count
                if ($count -lt 3) {
                    $problems.Add("「非目标」应至少 3 条，实际 $count 条：$($project.Name)")
                }
            }

            $tradeoffs = [regex]::Match($thinking, '(?ms)^## .*关键取舍.*?\r?\n(.*?)(?=^## |\z)')
            if ($tradeoffs.Success) {
                $headerLine = @($tradeoffs.Groups[1].Value -split '\r?\n' | Where-Object { $_.Trim().StartsWith('|') } | Select-Object -First 1)
                if ($headerLine.Count -eq 0) {
                    $problems.Add("「关键取舍」缺少表格：$($project.Name)")
                } else {
                    $cells = @($headerLine[0].Trim().Trim('|') -split '\|').Count
                    if ($cells -ne 3) {
                        $problems.Add("「关键取舍」表应为 3 列（选择 / 原因 / 放弃的方案），实际 $cells 列：$($project.Name)")
                    }
                }
            }
        }
    }

    Get-ChildItem -LiteralPath $bank -Recurse -File -Filter '*.md' | ForEach-Object {
        $lines = ([System.IO.File]::ReadAllLines($_.FullName)).Count
        if ($lines -gt 200) {
            $rel = $_.FullName.Substring($repoRoot.Length).TrimStart('\', '/')
            $problems.Add("记忆文件过长（$lines 行）：$rel")
        }
    }
}

if ($problems.Count -gt 0) {
    Write-Host 'MEMORY-ROUTING CHECK FAILED' -ForegroundColor Red
    $problems | ForEach-Object { Write-Host (' - ' + $_) -ForegroundColor Red }
    exit 1
}

$projectCount = 0
$bankNote = '存储区 memory-bank/'
if ($bankExists) {
    $projectCount = @(Get-ChildItem -LiteralPath $bank -Directory | Where-Object { $_.Name -ne '_general' }).Count
} else {
    $bankNote = '无 memory-bank/（公开分发的空记忆）'
}
Write-Host ("MEMORY-ROUTING CHECK OK: {0} 个路由目标，{1} 个项目，{2}。" -f $refs.Count, $projectCount, $bankNote) -ForegroundColor Green
exit 0
