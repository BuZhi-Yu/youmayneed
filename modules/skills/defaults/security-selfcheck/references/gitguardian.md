# GitGuardian（ggshield）：发布前的第二道闸

`scan-sources.ps1` 是离线规则匹配，覆盖常见格式；GitGuardian 的检测引擎覆盖 600+ 种密钥特征，并持续更新。两者**都要跑**：离线查 PII 与明显密钥，ggshield 查商业引擎能识别的泄露。

## 1. 安装与认证（一次性）

**Windows**

```powershell
# 推荐：官方安装脚本（会顺带进入认证流程）
irm https://raw.githubusercontent.com/GitGuardian/ggshield/main/scripts/install/install.ps1 | iex

# 或者：Chocolatey / pipx / 独立 zip
choco install ggshield
pipx install ggshield
```

**macOS / Linux**

```bash
brew install ggshield                        # macOS
curl -sSfL https://raw.githubusercontent.com/GitGuardian/ggshield/main/scripts/install/install.sh | bash
pipx install ggshield                        # 通用
```

**认证**（本机开发机推荐）

```powershell
ggshield auth login          # 浏览器登录，自动写入本机配置
ggshield api-status          # 确认连通
```

CI 里不要用 `auth login`（需要交互）——把 token 放进 `GITGUARDIAN_API_KEY` 环境变量或仓库 Secrets：

```powershell
$env:GITGUARDIAN_API_KEY = '<your-token>'   # 只在本机会话里设置，不要写进文件
```

> 企业/自托管实例：设置 `GITGUARDIAN_INSTANCE`。
> 限制：单文件超过 1MB 不会被扫描；仓库超过 20 个文件会分多次 API 调用。
> 敏感仓库注意：ggshield 通过 GitGuardian 公共 API 扫描，官方说明只存元数据、不存文件内容；如果合规不允许外发，改用同一检测引擎的自托管/离线方案（如 gitleaks）作为替代，并在发布单里注明。

## 2. 发布前必跑的三条命令

```powershell
# ① 提交前：只扫暂存区（最快，阻止密钥进仓库）
ggshield secret scan pre-commit

# ② 推送前：扫即将推送的 commit
ggshield secret scan pre-push

# ③ 发布前：扫整个仓库历史（最彻底，覆盖旧提交）
ggshield secret scan repo .

# 只扫发布产物目录（例如 dist/、release/）
ggshield secret scan path --recursive --yes ./dist
```

本 skill 的 `scripts/release-gate.ps1` 会自动按上面的策略选择：给了 `-Target` 用 `scan path`，否则用 `scan repo`；需要 `GITGUARDIAN_API_KEY`（或本机已 `auth login`），未配置时如实标记为 skipped，不假装通过。

## 3. 退出码（决定 CI 怎么判）

| 退出码 | 含义 | 发布闸门处理 |
|---:|---|---|
| 0 | 未发现问题 | 放行 |
| 1 | 发现泄露的密钥 | **阻断** |
| 2 | 参数错误 | 修正命令 |
| 3 | 认证失败（Key 无效/过期） | 阻断，修 Key |
| 4 | 服务不可达或未扫描 | 不能当通过；重跑或明确记录风险 |
| 128 | 未预期错误 | 检查日志 |

## 4. 自动安装 git hook

```powershell
ggshield install --mode local     # 只在当前仓库
ggshield install --mode global    # 所有仓库
```

Windows 注意：Git 自带的 hook 执行环境可能找不到 `ggshield`，需要把 `ggshield.exe` 所在目录加进系统 PATH；否则 hook 静默跳过。模板见 `templates/git-hook-pre-commit.sh.tpl`。

## 5. CI 集成

- GitHub Actions：复制 `templates/github-actions-gitguardian.yml` 到 `.github/workflows/`；Key 存仓库 Secrets，命名为 `GITGUARDIAN_API_KEY`；把 `GitGuardian scan` 设为 Required status check。
- GitLab CI：在 CI/CD Variables 里加 `GITGUARDIAN_API_KEY`（masked + protected），job 里执行 `ggshield secret scan ci`。
- 其它平台：`ggshield secret scan ci` 读取 `GITHUB_*`/CI 环境变量判断扫描范围。

## 6. 误报处理

```text
# 行内放行（只对当前行生效）
token = "ghp_..."   # ggignore

# 配置级放行：仓库根 .gitguardian.yaml（或全局 %USERPROFILE%\.gitguardian.yaml）
```

```yaml
version: 2                              # 必须写，否则按已废弃的 v1 解析
secret:
  ignored_paths:                        # 按 glob 排除路径
    - 'docs/**'
    - 'tests/fixtures/**'
  ignored_matches:                      # 按 SHA256 或密钥原文放行单条
    - name: 示例文档里的假 Key
      match: sk-test-EXAMPLE
  ignored_detectors: []                 # 例如 [Generic Password]
```

**原则**：放行必须附带原因和范围，不能用 `--exit-zero` 把整次扫描的失败吞掉。`--show-secrets` 只在受控终端里用，且不要录屏/截图。
