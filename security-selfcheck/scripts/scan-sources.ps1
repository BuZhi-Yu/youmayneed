<#
$ErrorView = 'NormalView'
.SYNOPSIS
  发布前脱敏扫描：在本机离线检查源码、文档、配置、资源中是否混入了
  真实密钥、私人信息（真名/私人邮箱/电脑用户名/本机路径）、真人测试数据。

.DESCRIPTION
  纯离线、只读扫描。不联网、不上传任何内容，命中内容默认打码输出。
  退出码：0 无问题；1 发现需要处理的问题；2 参数或执行错误。

  这是「发布前脱敏检查」的第一道闸；第二道闸是 GitGuardian（ggshield），
  见 references/gitguardian.md。两者职责不同：本脚本查「人」的信息与常见密钥格式，
  商业检测引擎查 600+ 种密钥特征。

.PARAMETER Path
  要扫描的文件或目录。可为多个。默认当前目录。

.PARAMETER Staged
  只扫描 git 暂存区（git diff --cached --name-only）。需要 git；不依赖文件系统遍历。

.PARAMETER ChangedSince
  扫描相对该 git 引用变更的文件，例如 -ChangedSince origin/main。

.PARAMETER IncludeFixtures
  连 test/fixtures/demo/example 等假数据目录也扫描。默认跳过这些目录，
  因为脱敏检查恰恰要求这些目录里只能是假数据；需要抽查时用本开关。

.PARAMETER Include
  只扫描匹配的文件名通配符，可多个。默认 *.*。

.PARAMETER Exclude
  额外排除的文件/目录通配符（相对路径或 ** 形式），可多个。

.PARAMETER Config
  配置文件路径，默认 <Path 根>/.security-selfcheck.json。
  支持 allowPatterns（追加到全局放行正则）、excludePaths（追加排除）、
  severityFloor（low|medium|high，默认 low）、pii.enabled、pii.nameContexts。

.PARAMETER NoPii
  只查密钥与私密文件，不查真人信息。

.PARAMETER ShowPreview
  在终端输出命中行的打码预览（默认只给文件/行号/规则/证据摘要）。

.PARAMETER Json
  以 JSON 输出，供 release-gate.ps1 或 CI 消费。命中内容同样打码。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scan-sources.ps1 -Path . -ShowPreview

  发布前扫描整个项目，并显示打码预览。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scan-sources.ps1 -Staged

  提交前只扫暂存区，防止把密钥/PII 提交进仓库。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scan-sources.ps1 -Path . -Json -NoPii

  只查密钥类问题，JSON 输出，方便接入自动化。
#>
[CmdletBinding(DefaultParameterSetName = 'Path')]
param(
  [Parameter(ParameterSetName = 'Path', Position = 0, ValueFromRemainingArguments = $true)]
  [string[]] $Path = @('.'),

  [Parameter(ParameterSetName = 'Staged')]
  [switch] $Staged,

  [Parameter(ParameterSetName = 'Changed')]
  [string] $ChangedSince,

  [switch] $IncludeFixtures,

  [string[]] $Include = @('*.*'),

  [string[]] $Exclude = @(),

  [string] $Config,

  [switch] $NoPii,

  [switch] $ShowPreview,

  [switch] $Json
)

Set-StrictMode -Version 2.0

# Root：解析相对参数用（当前目录）。Base：报告里的「根目录」和命中文件的相对路径基准。
# 扫别的目录时两者不同，否则报告头会张冠李戴。
$script:Root = (Get-Location).Path
$script:Base = $script:Root
if ($PSCmdlet.ParameterSetName -eq 'Path' -and $Path.Count -gt 0) {
  $first = $Path[0]
  if (Test-Path -LiteralPath $first) {
    $resolved = (Resolve-Path -LiteralPath $first).Path
    if (Test-Path -LiteralPath $resolved -PathType Leaf) { $resolved = Split-Path -Parent $resolved }
    $script:Base = $resolved
  }
}
$script:MaxBytes = 2MB
$script:Findings = New-Object System.Collections.ArrayList
$script:IgnoredFiles = 0
$script:Scanned = 0
$script:ExitHard = $false

# ---------------------------------------------------------------------------
# 规则表
#   每条规则：id（稳定标识）、category（secret|pii|policy）、severity、regex、
#   title、advice。正则用「候选格式」宽匹配，再在 Get-FindingEvidence 里做
#   上下文校验/打码，避免把文档里的占位符当成真密钥。
# ---------------------------------------------------------------------------
function Get-Rules {
  $rules = @(
    # ---- 密钥：各云厂商/平台的高置信前缀 ----
    @{ id = 'aws-access-key-id'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'AWS Access Key ID'
       regex = '\b(?:AKIA|ASIA|AGPA|AIDA|AROA|ANPA|ANVA)[A-Z0-9]{16}\b'
       advice = '立即在 AWS 控制台吊销该密钥，改用 ~/.aws/credentials、实例角色或环境变量（AWS_ACCESS_KEY_ID），并重写历史提交。' }
    @{ id = 'github-token'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'GitHub Token'
       regex = '\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b|\bgithub_pat_[A-Za-z0-9_]{22,}\b'
       advice = '吊销该 Token（Settings → Developer settings），改用 GitHub Actions Secrets 或 env；提交历史用 git filter-repo/BFG 清理。' }
    @{ id = 'gitlab-token'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'GitLab Token'
       regex = '\bglpat-[A-Za-z0-9_\-]{20,}\b'
       advice = '吊销 Token 并改存 CI/CD Variables（masked + protected）。' }
    @{ id = 'openai-key'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'OpenAI 风格 API Key'
       regex = '\bsk-[A-Za-z0-9_\-]{20,}\b'
       advice = '吊销该 Key，改为环境变量 OPENAI_API_KEY；服务端代码不要有兜底真实值。' }
    @{ id = 'anthropic-key'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'Anthropic API Key'
       regex = '\bsk-ant-[A-Za-z0-9_\-]{20,}\b'
       advice = '吊销该 Key，改为环境变量 ANTHROPIC_API_KEY。' }
    @{ id = 'google-api-key'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'Google API Key'
       regex = '\bAIza[0-9A-Za-z_\-]{35}\b'
       advice = '在 Google Cloud Console 限制/吊销该 Key，改为服务端环境变量。' }
    @{ id = 'slack-token'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'Slack Token'
       regex = '\bxox[abposr]-[A-Za-z0-9\-]{10,}\b'
       advice = '在 Slack App 页面吊销 Token 并轮换。' }
    @{ id = 'stripe-key'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'Stripe 密钥（含 live 判定）'
       regex = '\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}\b'
       advice = 'live 密钥立即在 Stripe Dashboard 吊销；测试密钥也不要进仓库，用 env。' }
    @{ id = 'huggingface-token'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'Hugging Face Token'
       regex = '\bhf_[A-Za-z0-9]{30,}\b'
       advice = '在 HF 账号设置中吊销 Token。' }
    @{ id = 'sendgrid-key'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'SendGrid API Key'
       regex = '\bSG\.[A-Za-z0-9_\-]{16,}\.[A-Za-z0-9_\-]{16,}\b'
       advice = '吊销并轮换，改用 env。' }
    @{ id = 'npm-token'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'npm Token'
       regex = '\bnpm_[A-Za-z0-9]{36}\b'
       advice = '吊销 npm Token（npm token revoke），改用 CI Secret。' }
    @{ id = 'github-legacy-pat'; category = 'secret'; severity = 'high'; scope = 'line'
       title = 'GitHub 早期个人访问令牌'
       regex = '\b[a-f0-9]{40}\b'
       onlyIn = 'config'
       advice = '确认是否为真实 Token；是则吊销。该模式仅在 .env/.yml/.json 等配置文件中启用。' }
    @{ id = 'private-key-block'; category = 'secret'; severity = 'high'; scope = 'file'
       title = '私钥文件内容（PRIVATE KEY 块）'
       regex = '-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY(?: BLOCK)?-----'
       advice = '私钥不得进入发布物。移除文件、轮换密钥，并检查是否已推送。' }
    @{ id = 'jwt'; category = 'secret'; severity = 'medium'; scope = 'line'
       title = 'JWT（可能含真实签名）'
       regex = '\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\b'
       advice = '若为真实签发令牌，立即作废；示例请使用 eyJhbGciOi... 这类明显占位值。' }
    @{ id = 'connection-string'; category = 'secret'; severity = 'high'; scope = 'line'
       title = '含口令的连接串'
       regex = '(?i)\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis|amqp|mssql|sqlserver)://[^\s''"<>]{0,64}:[^\s''"<>/@]{6,}@'
       advice = '连接串中的口令改为环境变量注入（如 DATABASE_URL），并轮换该口令。' }
    @{ id = 'generic-assignment'; category = 'secret'; severity = 'medium'; scope = 'line'
       title = '疑似硬编码口令/密钥赋值'
       regex = '(?i)\b(?:api[_-]?key|apikey|secret[_-]?key|client[_-]?secret|access[_-]?token|auth[_-]?token|private[_-]?key|password|passwd|pwd|db[_-]?pass)\b\s*[:=]\s*[''"]?([A-Za-z0-9_\-\.\!@#$%^&*+=]{8,})'
       advice = '改为从环境变量读取；代码中保留占位符（如 YOUR_API_KEY_HERE），不要兜底真实值。' }

    # ---- 策略：不该出现在发布物里的文件 ----
    @{ id = 'env-file'; category = 'policy'; severity = 'high'; scope = 'path'
       title = '真实 .env / 凭据文件进入发布物'
       regex = '(?i)(^|[\\/])\.env(\.(?!example|sample|template|dist)[A-Za-z0-9._-]+)?$'
       advice = '删除该文件、从发布包中排除；确认 .gitignore 已覆盖，并在需要时轮换其中的密钥。' }
    @{ id = 'key-material-file'; category = 'policy'; severity = 'high'; scope = 'path'
       title = '密钥/证书/凭据文件进入发布物'
       regex = '(?i)\.(pem|key|p12|pfx|jks|keystore|kdbx|ppk|asc|gpg)$|(^|[\\/])(id_rsa|id_ed25519|id_ecdsa|credentials|secret(s)?\.(json|ya?ml|txt)|\.npmrc|\.pypirc|\.netrc|service[-_]?account.*\.json)$'
       advice = '从发布物移除；私钥/凭据轮换。CI 中使用 Secrets，开发机使用系统钥匙串或受管配置文件。' }

    # ---- 真人信息 ----
    @{ id = 'email-personal'; category = 'pii'; severity = 'high'; scope = 'line'
       title = '私人邮箱'
       regex = '(?i)\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b'
       personalDomains = @('gmail.com','googlemail.com','qq.com','foxmail.com','163.com','126.com','yeah.net','sina.com','sina.cn','sohu.com','aliyun.com','outlook.com','hotmail.com','live.com','msn.com','yahoo.com','icloud.com','me.com','proton.me','protonmail.com','gmx.com','pm.me','yandex.com','mail.ru','zoho.com','hey.com','fastmail.com','tutanota.com','duck.com')
       advice = '换成 example.com / noreply@example.com 等占位邮箱；真实邮箱留在受管配置或文档之外的私密渠道。' }
    @{ id = 'cn-mobile'; category = 'pii'; severity = 'medium'; scope = 'line'
       title = '手机号（需上下文）'
       regex = '(?<!\d)1[3-9]\d{9}(?!\d)'
       requiresContext = $true
       advice = '替换为 138xxxx0000 这类脱敏占位；日志与测试数据都不应出现真实号码。' }
    @{ id = 'cn-id-card'; category = 'pii'; severity = 'high'; scope = 'line'
       title = '身份证号（含出生日期校验）'
       regex = '(?<![0-9A-Za-z])\d{17}[\dXx](?![0-9A-Za-z])'
       validate = 'cn-id'
       advice = '立即删除并确认来源；身份证号属于敏感个人信息，测试一律使用虚构号码。' }
    @{ id = 'cn-name'; category = 'pii'; severity = 'medium'; scope = 'line'
       title = '疑似真人姓名（需上下文）'
       regex = '(?i)(?:姓名|真实姓名|联系人|负责人|作者|开发者|签名|name|author)\s*[:：=]\s*([\u4e00-\u9fa5]{2,4})(?![\u4e00-\u9fa5])'
       validate = 'cn-name'
       advice = '改成角色化占位（如 张三/李四，或「项目负责人」）；真实姓名不要进入示例、截图与发布物。' }
    @{ id = 'en-name'; category = 'pii'; severity = 'low'; scope = 'line'
       title = '疑似英文人名（需上下文）'
       regex = "(?i)\b(?:author|developer|maintainer|owner|contact|created[ _-]?by)\s*[:=]\s*['`"]?([A-Z][a-z]{2,15}\s+[A-Z][a-z]{2,20})\b"
       validate = 'en-name'
       advice = '换成占位名（Jane Doe）或组织名；确认是否有必要公开个人姓名。' }
    @{ id = 'home-path'; category = 'pii'; severity = 'medium'; scope = 'line'
       title = '本机家目录绝对路径（暴露用户名）'
       regex = '(?i)(?:[A-Z]:[\\/]{1,2}Users[\\/]{1,2}|/home/|/Users/)([A-Za-z0-9._\-]+)'
       validate = 'home-path'
       advice = '改为相对路径、%APPDATA% / ~ / $HOME，或示例占位 C:\\Users\\<user>\\...。' }
    @{ id = 'abs-local-path'; category = 'pii'; severity = 'low'; scope = 'line'
       title = '绝对路径（可能暴露目录结构/用户名）'
       regex = '(?i)\b([A-Z]):[\\/]((?:[A-Za-z0-9._\- ]{1,64}[\\/]){1,}[A-Za-z0-9._\- ]{1,64})'
       validate = 'abs-path'
       advice = '发布物/文档里改成相对路径或 <项目目录>/<file> 占位；构建产物里不应出现开发机绝对路径。' }
    @{ id = 'hostname'; category = 'pii'; severity = 'low'; scope = 'line'
       title = '疑似本机主机名'
       regex = "(?i)\b(?:hostname|computer[ _-]?name|machine[ _-]?name)\b\s*[:=]\s*['`"]?([A-Za-z0-9][A-Za-z0-9\-]{2,30})"
       validate = 'hostname'
       advice = '换成 <host> 占位；主机名常与公司/个人绑定。' }
    @{ id = 'private-ip'; category = 'pii'; severity = 'low'; scope = 'line'
       title = '内网 IP 地址'
       regex = '(?<![\d.])(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?![\d.])'
       advice = '公开文档/示例改用 192.0.2.x、198.51.100.x、203.0.113.x（RFC 5737 保留段）。' }
  )
  if ($NoPii) { return @($rules | Where-Object { $_.category -ne 'pii' }) }
  return $rules
}

# ---------------------------------------------------------------------------
# 放行判断
# ---------------------------------------------------------------------------
function Test-Placeholder {
  param([string] $Value, $Rule)
  if ([string]::IsNullOrWhiteSpace($Value)) { return $true }
  $v = $Value.Trim()
  # 环境变量引用 / 模板引用
  if ($v -match '^(?i)(process\.env|os\.environ|ENV\[|System\.getenv|\$\{?[A-Z_]+\}?|%[A-Z_]+%|env:)') { return $true }
  # 明显的占位符（词边界，避免 "contest" 命中 "test"）
  if ($v -match '(?i)\b(your|my|xxx+|placeholder|example|sample|dummy|fake|mock|redacted|replace|insert|todo|fixme|none|null|undefined)\b') { return $true }
  if ($v -match '<[^>]+>|\{[^}]+\}|\*{3,}') { return $true }
  # 统一替换值：全是同一字符，或 abc123 序列
  if ($v -match '^(.)\1{6,}$') { return $true }
  if ($v -match '(?i)^(abc|123|test|key|token|secret|password|pass|admin|root)[0-9!@#]*$') { return $true }
  # 常见中文占位
  if ($v -match '^(密钥|令牌|口令|密码|你的.*|自己的.*|待填.*)$') { return $true }
  return $false
}

function Test-ContextRule {
  param([string] $Line, $Match, $Rule)
  # 手机号：必须附近出现电话语境，或本身在字段名后
  if ($Rule.id -eq 'cn-mobile') {
    $digits = $Match.Value
    if ($digits -match '(\d)\1{5,}') { return $false }
    if ($digits -match '(0123456789|1234567890|9876543210|2345678901)') { return $false }
    $idx = $Match.Index
    $start = [Math]::Max(0, $idx - 24)
    $end = [Math]::Min($Line.Length, $idx + $Match.Length + 24)
    $window = $Line.Substring($start, $end - $start)
    return ($window -match '(?i)(tel|phone|mobile|手机|电话|联系方式|呼我|拨打|短信|\+?86)')
  }
  return $true
}

function Test-CnIdCard {
  param([string] $Value)
  if ($Value -notmatch '^\d{17}[\dXx]$') { return $false }
  $birth = $Value.Substring(6, 8)
  $y = [int]$birth.Substring(0, 4)
  $m = [int]$birth.Substring(4, 2)
  $d = [int]$birth.Substring(6, 2)
  if ($y -lt 1900 -or $y -gt 2100) { return $false }
  if ($m -lt 1 -or $m -gt 12) { return $false }
  if ($d -lt 1 -or $d -gt 31) { return $false }
  # 校验位（GB 11643-1999）
  $w = @(7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2)
  $codes = '10X98765432'
  $sum = 0
  for ($i = 0; $i -lt 17; $i++) { $sum += ([int]$Value[$i] - 48) * $w[$i] }
  $expected = $codes[$sum % 11]
  return ([string]$expected -eq $Value.Substring(17, 1).ToUpperInvariant())
}

function Test-Suppressed {
  param([string] $Line)
  return ($Line -match '(?i)(security-selfcheck:\s*ignore|selfcheck:\s*ignore|ggignore)')
}

# ---------------------------------------------------------------------------
# 打码与证据
# ---------------------------------------------------------------------------
function Get-Masked {
  param([string] $Value, [string] $Kind)
  if ([string]::IsNullOrEmpty($Value)) { return '' }
  $v = $Value.Trim()
  if ($Kind -eq 'email') {
    $at = $v.IndexOf('@')
    if ($at -gt 0) {
      $local = $v.Substring(0, $at)
      $domain = $v.Substring($at)
      $head = if ($local.Length -le 2) { $local.Substring(0,1) } else { $local.Substring(0,2) }
      return "$head***$domain"
    }
  }
  if ($v.Length -le 6) { return ('*' * $v.Length) }
  return $v.Substring(0, 4) + ('*' * [Math]::Min(8, $v.Length - 6)) + $v.Substring($v.Length - 2)
}

function Get-FindingEvidence {
  param([string] $Line, $Match, $Rule, [string] $FilePath)

  $value = $Match.Value
  switch ($Rule.id) {
    'generic-assignment' {
      $value = $Match.Groups[1].Value
      if (Test-Placeholder -Value $value -Rule $Rule) { return $null }
      # 纯数字、纯小写单词等低熵值不报
      if ($value -notmatch '[A-Za-z]' -or $value -notmatch '[0-9]') { return $null }
    }
    'stripe-key' {
      if ($value -match '_test_') { $sev = 'medium' } else { $sev = 'high' }
      return [pscustomobject]@{ Value = $value; Evidence = (Get-Masked $value 'secret'); Severity = $sev }
    }
    'email-personal' {
      $domain = ($value.ToLowerInvariant() -split '@')[-1]
      $isPersonal = $false
      foreach ($d in $Rule.personalDomains) { if ($domain -eq $d -or $domain.EndsWith('.' + $d)) { $isPersonal = $true; break } }
      if (-not $isPersonal) { return $null }
      return [pscustomobject]@{ Value = $value; Evidence = (Get-Masked $value 'email'); Severity = $Rule.severity }
    }
    'cn-id-card' {
      if (-not (Test-CnIdCard $value)) { return $null }
      return [pscustomobject]@{ Value = $value; Evidence = ($value.Substring(0,4) + '**********' + $value.Substring($value.Length - 4)); Severity = $Rule.severity }
    }
    'cn-name' {
      $name = $Match.Groups[1].Value
      if (Test-Placeholder -Value $name -Rule $Rule) { return $null }
      if ($name -match '^(张三|李四|王五|赵六|小明|小红|示例|某某)$') { return $null }
      return [pscustomobject]@{ Value = $name; Evidence = ($name.Substring(0,1) + '**'); Severity = $Rule.severity }
    }
    'en-name' {
      $name = $Match.Groups[1].Value
      if ($name -match '(?i)^(John Doe|Jane Doe|John Smith|Jane Smith|Your Name|Full Name)$') { return $null }
      return [pscustomobject]@{ Value = $name; Evidence = (($name -split ' ')[0].Substring(0,1) + '. ***'); Severity = $Rule.severity }
    }
    'home-path' {
      $user = $Match.Groups[1].Value
      if ($user -match '(?i)^(<|\{|\[|user|username|your|name|xxx|\.\.\.|public|default|shared|administrator$)') { return $null }
      if ($user.Length -lt 2) { return $null }
      return [pscustomobject]@{ Value = $user; Evidence = ('<home>/' + $user.Substring(0,1) + '***'); Severity = $Rule.severity }
    }
    'abs-local-path' {
      $drive = $Match.Groups[1].Value.ToUpperInvariant()
      $leaf = $Match.Groups[2].Value
      $fsDrive = (Get-Location).Drive.Name.ToUpperInvariant()
      # 与当前盘符一致、且是常见系统目录时不报，减少本机开发噪声
      if ($drive -eq $fsDrive -and $Match.Value -match '(?i)\\(Windows|Program Files|ProgramData|Users|Temp)\b') { return $null }
      if ($leaf -match '(?i)^(Windows|Program|System32|Users)$') { return $null }
      return [pscustomobject]@{ Value = $Match.Value; Evidence = ($drive + ':\...\' + ($leaf -split '[\\/]')[-1]); Severity = $Rule.severity }
    }
    'hostname' {
      $hostName = $Match.Groups[1].Value
      if (Test-Placeholder -Value $hostName -Rule $Rule) { return $null }
      if ($hostName -match '(?i)^(localhost|host|machine|your-?host|<.*>)$') { return $null }
      return [pscustomobject]@{ Value = $hostName; Evidence = (Get-Masked $hostName 'secret'); Severity = $Rule.severity }
    }
    default {
      if (Test-Placeholder -Value $value -Rule $Rule) { return $null }
      return [pscustomobject]@{ Value = $value; Evidence = (Get-Masked $value 'secret'); Severity = $Rule.severity }
    }
  }
  return [pscustomobject]@{ Value = $value; Evidence = (Get-Masked $value 'secret'); Severity = $Rule.severity }
}

# ---------------------------------------------------------------------------
# 文件筛选
# ---------------------------------------------------------------------------
function Convert-WildcardToRegex {
  param([string] $Pattern)
  $p = $Pattern -replace '\\', '/'
  $p = [regex]::Escape($p)
  $p = $p -replace '\\\*\\\*', '.*'
  $p = $p -replace '\\\*', '[^/]*'
  $p = $p -replace '\\\?', '.'
  return '(?i)' + $p
}

$script:DefaultExcludeRegexes = @(
  '(^|/)\.git/',
  '(^|/)\.hg/',
  '(^|/)\.svn/',
  '(^|/)node_modules/',
  '(^|/)(dist|build|out|target|bin|obj|coverage|\.next|\.nuxt|\.cache|\.venv|venv|__pycache__|\.pytest_cache|\.mypy_cache|\.turbo|\.parcel-cache)/',
  '(^|/)package-lock\.json$',
  '(^|/)pnpm-lock\.yaml$',
  '(^|/)yarn\.lock$',
  '(^|/)Cargo\.lock$',
  '(^|/)poetry\.lock$',
  '\.min\.(js|css)$',
  '\.map$',
  '\.(png|jpe?g|gif|webp|bmp|ico|svg|woff2?|ttf|otf|eot|mp[34]|wav|ogg|webm|pdf|zip|7z|rar|gz|tgz|exe|dll|pdb|so|dylib|bin|dat|onnx|pt|safetensors|pyc|class|jar)$'
)

$script:FixtureRegexes = @(
  '(^|/)(fixtures?|snapshots?|__fixtures__|testdata|test-data|e2e)(/|$)',
  '(^|/)(test|tests|spec|specs|__tests__|demo|demos|examples?|samples?|mocks?)(/|$)',
  '(?i)(^|/)[^/]*(\.(test|spec)\.|_test\.|\.example\.|\.sample\.|\.template\.)',
  '(^|/)_selftest/'
  # 本 skill 的合成样例目录；-IncludeFixtures 时放行
)

function Test-PathExcluded {
  param([string] $FullPath, [string[]] $ExtraExclude = @())
  $rel = $FullPath
  if ($FullPath.StartsWith($script:Base, [System.StringComparison]::OrdinalIgnoreCase)) {
    $rel = $FullPath.Substring($script:Base.Length).TrimStart('\', '/')
  }
  $norm = '/' + ($rel -replace '\\', '/')
  foreach ($re in $script:DefaultExcludeRegexes) { if ($norm -match $re) { return $true } }
  if (-not $IncludeFixtures) {
    # 只对发布前扫描生效：跳过明显的假数据目录/文件（本 skill 自检样例也在此列）
    foreach ($re in $script:FixtureRegexes) { if ($norm -match $re) { return $true } }
  }
  foreach ($pattern in $ExtraExclude) {
    $re = Convert-WildcardToRegex $pattern
    if ($norm -match $re -or $norm -match ($re -replace '^\(\?i\)', '(?i)^')) { return $true }
  }
  return $false
}

function Test-TextFile {
  param([string] $FullPath)
  if (-not (Test-Path -LiteralPath $FullPath -PathType Leaf)) { return $false }
  $info = Get-Item -LiteralPath $FullPath -Force
  if ($info.Length -gt $script:MaxBytes) { return $false }
  if ($info.Length -eq 0) { return $false }
  try {
    $bytes = [System.IO.File]::ReadAllBytes($FullPath)
  } catch {
    return $false
  }
  $probe = [Math]::Min($bytes.Length, 8192)
  for ($i = 0; $i -lt $probe; $i++) {
    if ($bytes[$i] -eq 0) { return $false }
  }
  return $true
}

function Get-CandidateFiles {
  param([string[]] $Roots, [string[]] $ExtraExclude = @(), [string] $GitRef)
  $result = New-Object System.Collections.Generic.List[string]
  if ($GitRef -eq 'staged') {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $git) { throw '需要 git 才能使用 -Staged/-ChangedSince；请改用 -Path 指定要扫描的目录。' }
    $gitArgs = if ($GitRef -eq 'staged') { @('diff', '--cached', '--name-only', '--diff-filter=ACMR') } else { @('diff', '--name-only', '--diff-filter=ACMR', $GitRef) }
    $out = & git @gitArgs 2>$null
    if ($LASTEXITCODE -ne 0) { throw "git $($gitArgs -join ' ') 执行失败。" }
    foreach ($line in $out) {
      if ([string]::IsNullOrWhiteSpace($line)) { continue }
      $full = Join-Path $script:Root $line
      if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
      if (Test-PathExcluded -FullPath $full -ExtraExclude $ExtraExclude) { $script:IgnoredFiles++; continue }
      $result.Add($full)
    }
    return $result
  }

  foreach ($root in $Roots) {
    $resolved = $root
    if (-not [System.IO.Path]::IsPathRooted($resolved)) { $resolved = Join-Path $script:Root $resolved }
    if (-not (Test-Path -LiteralPath $resolved)) { throw "扫描路径不存在：$root" }
    if (Test-Path -LiteralPath $resolved -PathType Leaf) {
      if (Test-TextFile $resolved) { $result.Add((Resolve-Path -LiteralPath $resolved).Path) }
      continue
    }
    $files = Get-ChildItem -LiteralPath $resolved -Recurse -File -Force -ErrorAction SilentlyContinue
    foreach ($f in $files) {
      if (Test-PathExcluded -FullPath $f.FullName -ExtraExclude $ExtraExclude) { $script:IgnoredFiles++; continue }
      $matched = $false
      foreach ($inc in $Include) {
        if ($f.Name -like $inc) { $matched = $true; break }
      }
      if (-not $matched) { continue }
      if (-not (Test-TextFile $f.FullName)) { continue }
      $result.Add($f.FullName)
    }
  }
  return $result
}

# ---------------------------------------------------------------------------
# 扫描
# ---------------------------------------------------------------------------
function Add-Finding {
  param([string] $FilePath, [int] $LineNo, [string] $LineText, [string] $RuleId, [string] $Category, [string] $Severity, [string] $Title, [string] $Evidence, [string] $Advice)
  $rel = $FilePath
  if ($FilePath.StartsWith($script:Base, [System.StringComparison]::OrdinalIgnoreCase)) {
    $rel = $FilePath.Substring($script:Base.Length).TrimStart('\', '/')
  }
  $item = [pscustomobject]@{
    file     = $rel
    line     = $LineNo
    rule     = $RuleId
    category = $Category
    severity = $Severity
    title    = $Title
    evidence = $Evidence
    advice   = $Advice
    preview  = if ($ShowPreview -and $LineText) { (Get-MaskedPreview $LineText) } else { $null }
  }
  [void]$script:Findings.Add($item)
}

function Get-MaskedPreview {
  param([string] $Line)
  $t = $Line.Trim()
  if ($t.Length -gt 160) { $t = $t.Substring(0, 160) + '…' }
  # 预览里把长串字母数字再打一层码，避免终端/日志落盘真实值
  $t = [regex]::Replace($t, '[A-Za-z0-9_\-]{8,}', { param($m) Get-Masked $m.Value 'secret' })
  return $t
}

function Scan-File {
  param([string] $FullPath, $Rules, [string[]] $ExtraExclude)
  $rel = $FullPath
  if ($FullPath.StartsWith($script:Base, [System.StringComparison]::OrdinalIgnoreCase)) {
    $rel = $FullPath.Substring($script:Base.Length).TrimStart('\', '/')
  }

  # 路径级规则
  foreach ($rule in $Rules) {
    if ($rule.scope -ne 'path') { continue }
    if ($rel -match $rule.regex) {
      Add-Finding -FilePath $FullPath -LineNo 0 -LineText $null -RuleId $rule.id -Category $rule.category -Severity $rule.severity -Title $rule.title -Evidence ($rel -replace '\\', '/') -Advice $rule.advice
    }
  }

  $isConfig = ($rel -match '(?i)\.(env|ya?ml|yml|json|toml|ini|conf|cfg|properties|xml|ps1|sh|bat|cmd|py|js|ts|tsx|jsx|cs|go|rs|java|rb|php)$') -or ($rel -match '(?i)(^|/)\.env')
  $isDocLike = ($rel -match '(?i)\.(md|markdown|txt|rst|adoc|html?|ya?ml|json|xml|cfg|ini|conf|properties|log)$')
  $lines = $null
  try {
    $lines = [System.IO.File]::ReadAllLines($FullPath, [System.Text.Encoding]::UTF8)
  } catch {
    return
  }
  $script:Scanned++

    $lineRules = New-Object System.Collections.ArrayList
  foreach ($r in $Rules) { if ($r.scope -ne 'path') { [void]$lineRules.Add($r) } }
  for ($i = 0; $i -lt $lines.Length; $i++) {
    $line = $lines[$i]
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    if ($line.Length -gt 20000) { continue }
    if (Test-Suppressed $line) { continue }
    foreach ($rule in $lineRules) {
      if ($rule.id -eq 'abs-local-path' -and -not $isDocLike) { continue }
      if ($rule.id -eq 'github-legacy-pat' -and -not $isConfig) { continue }
      $matches = [regex]::Matches($line, $rule.regex)
      if ($matches.Count -eq 0) { continue }
      foreach ($m in $matches) {
        if (-not (Test-ContextRule -Line $line -Match $m -Rule $rule)) { continue }
        $evidence = Get-FindingEvidence -Line $line -Match $m -Rule $rule -FilePath $FullPath
        if ($null -eq $evidence) { continue }
        $sev = $rule.severity
        if ($evidence.PSObject.Properties['Severity'] -and $evidence.Severity) { $sev = $evidence.Severity }
Add-Finding -FilePath $FullPath -LineNo ($i + 1) -LineText $line -RuleId $rule.id -Category $rule.category -Severity $sev -Title $rule.title -Evidence $evidence.Evidence -Advice $rule.advice
        break   # 同一行同一规则只报一次
      }
    }
  }
}

# ---------------------------------------------------------------------------
# 配置
# ---------------------------------------------------------------------------
function Read-ScanConfig {
  param([string] $ConfigPath, [string[]] $Roots)
  $candidates = @()
  if ($ConfigPath) { $candidates += $ConfigPath }
  else {
    foreach ($root in $Roots) {
      $r = $root
      if (-not [System.IO.Path]::IsPathRooted($r)) { $r = Join-Path $script:Root $r }
      if (Test-Path -LiteralPath $r -PathType Leaf) { $r = Split-Path -Parent (Resolve-Path -LiteralPath $r).Path }
      $candidates += (Join-Path $r '.security-selfcheck.json')
    }
  }
  foreach ($c in $candidates) {
    if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
      try {
        return [pscustomobject]@{
          Path    = (Resolve-Path -LiteralPath $c).Path
          Content = (Get-Content -LiteralPath $c -Raw -Encoding UTF8 | ConvertFrom-Json)
        }
      } catch {
        throw "配置文件无法解析：$c（$($_.Exception.Message)）"
      }
    }
  }
  return $null
}

# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------
$roots = @($Path)
$cfg = Read-ScanConfig -ConfigPath $Config -Roots $roots
$extraExclude = @($Exclude)
$allowPatterns = @()
if ($null -ne $cfg) {
  if ($cfg.Content.PSObject.Properties['excludePaths']) { $extraExclude += @($cfg.Content.excludePaths) }
  if ($cfg.Content.PSObject.Properties['allowPatterns']) { $allowPatterns = @($cfg.Content.allowPatterns) }
  if ($cfg.Content.PSObject.Properties['pii'] -and $cfg.Content.pii -and $cfg.Content.pii.enabled -eq $false) { $NoPii = $true }
}

$rules = Get-Rules

$gitRef = $null
if ($Staged) { $gitRef = 'staged' }
elseif ($ChangedSince) { $gitRef = $ChangedSince }

try {
  $files = @(Get-CandidateFiles -Roots $roots -ExtraExclude $extraExclude -GitRef $gitRef)
} catch {
  Write-Host ('扫描失败：{0}' -f $_.Exception.Message) -ForegroundColor Red
  exit 2
}

foreach ($f in $files) {
  $relative = $f
  if ($f.StartsWith($script:Root, [System.StringComparison]::OrdinalIgnoreCase)) {
    $relative = $f.Substring($script:Root.Length).TrimStart('\', '/')
  }
  $allowed = $false
  foreach ($p in $allowPatterns) {
    try { if ($relative -match $p) { $allowed = $true; break } } catch { }
  }
  if ($allowed) { continue }
  Scan-File -FullPath $f -Rules $rules -ExtraExclude $extraExclude
}

# 同文件同规则同证据去重（保留首次出现）
$seen = @{}
$dedup = New-Object System.Collections.ArrayList
foreach ($finding in $script:Findings) {
  $key = '{0}|{1}|{2}|{3}' -f $finding.file, $finding.rule, $finding.evidence, $finding.line
  if ($seen.ContainsKey($key)) { continue }
  $seen[$key] = $true
  [void]$dedup.Add($finding)
}
$findings = @($dedup)

$sevRank = @{ 'high' = 3; 'medium' = 2; 'low' = 1 }
if ($null -ne $cfg -and $cfg.Content.PSObject.Properties['severityFloor'] -and $cfg.Content.severityFloor) {
  $floor = [string]$cfg.Content.severityFloor
  if ($sevRank.ContainsKey($floor)) { $findings = @($findings | Where-Object { $sevRank[$_.severity] -ge $sevRank[$floor] }) }
}

$counts = [pscustomobject]@{
  high   = @($findings | Where-Object { $_.severity -eq 'high' }).Count
  medium = @($findings | Where-Object { $_.severity -eq 'medium' }).Count
  low    = @($findings | Where-Object { $_.severity -eq 'low' }).Count
}
$exitCode = if ($counts.high -gt 0 -or $counts.medium -gt 0 -or $counts.low -gt 0) { 1 } else { 0 }

if ($Json) {
  $payload = [pscustomobject]@{
    tool       = 'security-selfcheck/scan-sources'
    version    = 1
    scannedAt  = (Get-Date).ToString('o')
    root       = $script:Base
    filesScanned = $script:Scanned
    filesIgnored = $script:IgnoredFiles
    config     = if ($null -ne $cfg) { $cfg.Path } else { $null }
    counts     = $counts
    findings   = $findings
    exitCode   = $exitCode
  }
  $payload | ConvertTo-Json -Depth 6
  exit $exitCode
}

# 人类可读输出
Write-Host ''
Write-Host '脱敏检查 · scan-sources（离线，内容已打码）' -ForegroundColor Cyan
Write-Host ('  根目录：{0}' -f $script:Base)
Write-Host ('  扫描文件：{0} 个；跳过：{1} 个' -f $script:Scanned, $script:IgnoredFiles)
if ($null -ne $cfg) { Write-Host ('  配置：{0}' -f $cfg.Path) }
Write-Host ''

if ($findings.Count -eq 0) {
  Write-Host '✓ 未发现需要处理的问题。' -ForegroundColor Green
  Write-Host ''
  Write-Host '提醒：本脚本只做离线规则匹配，不能替代 GitGuardian 的 600+ 密钥检测；'
  Write-Host '      发布前仍需执行 references/gitguardian.md 中的第二步闸门。'
  exit 0
}

$order = @{ 'high' = 0; 'medium' = 1; 'low' = 2 }
$sorted = @($findings | Sort-Object -Property @{ Expression = { $order[$_.severity] } }, @{ Expression = { $_.file } }, @{ Expression = { $_.line } })
$labels = @{ 'high' = 'BLOCK'; 'medium' = 'FIX'; 'low' = 'WARN' }
$colors = @{ 'high' = 'Red'; 'medium' = 'Yellow'; 'low' = 'DarkYellow' }

foreach ($f in $sorted) {
  $label = $labels[$f.severity]
  $loc = if ($f.line -gt 0) { '{0}:{1}' -f $f.file, $f.line } else { $f.file }
  Write-Host ('[{0}] {1}' -f $label, $f.title) -ForegroundColor $colors[$f.severity]
  Write-Host ('      位置：{0}' -f $loc)
  Write-Host ('      证据：{0}   规则：{1}' -f $f.evidence, $f.rule)
  if ($f.preview) { Write-Host ('      预览：{0}' -f $f.preview) -ForegroundColor DarkGray }
  Write-Host ('      处理：{0}' -f $f.advice)
  Write-Host ''
}

Write-Host ('汇总：BLOCK {0} · FIX {1} · WARN {2}' -f $counts.high, $counts.medium, $counts.low) -ForegroundColor Cyan
if ($counts.high -gt 0) {
  Write-Host '结论：存在阻断项，发布/提交前必须处理（或在本脚本确认误报后调整规则/配置）。' -ForegroundColor Red
} else {
  Write-Host '结论：无阻断项；FIX/WARN 建议在发布前清理。' -ForegroundColor Yellow
}
exit 1
