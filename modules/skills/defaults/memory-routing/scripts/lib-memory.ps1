#requires -Version 5.1
# memory-routing/scripts 共用：UTF-8 读写 + markdown 表格追加。
# 刻意不依赖仓库根的 scripts/，这样 memory-routing 被单独复制到 .dsh/skills 也能用。

function Read-Utf8Text {
  param([string] $Path)
  return [System.IO.File]::ReadAllText($Path)
}

function Write-Utf8Text {
  param([string] $Path, [string] $Text)
  [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Add-TableRow {
  param(
    [string] $Path,
    [string] $HeaderPrefix,
    [string] $Row,
    [string] $SkipIfContains
  )

  $text = Read-Utf8Text $Path
  if ($SkipIfContains -and $text.Contains($SkipIfContains)) { return $false }

  $newline = "`n"
  if ($text.Contains("`r`n")) { $newline = "`r`n" }
  $lines = @($text -split '\r?\n')

  $header = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].TrimStart().StartsWith($HeaderPrefix)) { $header = $i; break }
  }
  if ($header -lt 0) { throw ('没找到表头「' + $HeaderPrefix + '」：' + $Path) }

  $last = $header
  for ($i = $header + 1; $i -lt $lines.Count; $i++) {
    if (-not $lines[$i].Trim().StartsWith('|')) { break }
    $last = $i
  }

  $head = @($lines[0..$last])
  $tail = @()
  if ($last -lt $lines.Count - 1) { $tail = @($lines[($last + 1)..($lines.Count - 1)]) }

  Write-Utf8Text -Path $Path -Text ((@($head) + @($Row) + @($tail)) -join $newline)
  return $true
}

function Format-TableCells {
  param([string] $Text)
  return ($Text -replace '[\r\n]+', ' ').Replace('|', '｜').Trim()
}
