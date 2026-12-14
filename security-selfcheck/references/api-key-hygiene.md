# API Key 纪律：写代码时的做法

目标：仓库、发布包、日志、截图里都不出现真实密钥。真实值只存在于「运行环境」——本机 `.env`、CI Secrets、云厂商密钥管理服务。

## 1. 三层放置策略

| 环境 | 真实值放哪 | 谁来注入 |
|---|---|---|
| 本机开发 | 项目根 `.env`（被 `.gitignore` 忽略），或系统钥匙串 | `dotenv` 类库、启动脚本 |
| CI / 服务器 | 平台 Secrets（GitHub Actions Secrets、GitLab CI Variables、K8s Secret） | 平台在运行时注入环境变量 |
| 团队共享 | 密钥管理服务（Vault、AWS Secrets Manager、1Password） | 启动时拉取，不落盘 |

仓库里只提交 `.env.example`：变量名 + 占位值，作为「需要配哪些变量」的清单。

## 2. 各语言的读取方式

```js
// Node.js（服务端）—— 启动时校验，缺了就崩，别给真实兜底值
const key = process.env.OPENAI_API_KEY
if (!key) throw new Error('OPENAI_API_KEY is required')
```

```python
# Python
import os
key = os.environ["OPENAI_API_KEY"]  # 缺失时 KeyError，比静默兜底安全
```

```csharp
// C# / .NET
var key = Environment.GetEnvironmentVariable("OPENAI_API_KEY")
    ?? throw new InvalidOperationException("OPENAI_API_KEY is required");
```

```powershell
# PowerShell / 启动脚本
$key = $env:OPENAI_API_KEY
if (-not $key) { throw 'OPENAI_API_KEY is required' }
```

**不要**为了让示例「能跑」而写 `process.env.OPENAI_API_KEY || "sk-真实值"` —— 兜底真实值是最常见的泄露源。

## 3. 前端项目（Vite / Next / CRA）

构建期注入的变量会被打进前端产物，等同于公开。命名上区分：

- 可公开：`VITE_PUBLIC_*`、`NEXT_PUBLIC_*`
- 绝对不要以公开前缀命名任何密钥；真正的密钥调用放在服务端/边缘函数。

## 4. 新项目 10 分钟落地清单

1. 从 `assets/gitignore-snippet.txt` 复制忽略规则到 `.gitignore`；
2. 从 `templates/.env.example.tpl` 创建 `.env.example`，列全变量名和占位值；
3. 本地 `cp .env.example .env`，填入真实值，确认 `git status` 里看不到 `.env`；
4. 代码里只读 `process.env` / `os.environ` / `Environment.GetEnvironmentVariable`；
5. 跑一遍 `scripts/audit-env.ps1 -ProjectPath .`，全 PASS 再写业务代码；
6. 在 CI 里加 `templates/github-actions-gitguardian.yml` 和对应 Secret。

## 5. 已经泄露了怎么办（顺序不能反）

1. **先吊销/轮换**：去签发方控制台删除或滚动该密钥。泄露值在 git 历史里通常已被抓取，删文件不等于安全。
2. **再清理工作区**：从代码、`.env`、日志、构建产物中移除；把真实值改为占位符。
3. **再清理历史**：`git filter-repo --path-glob '*.env' --invert-paths` 或 BFG Repo-Cleaner；强推后通知协作者重新克隆。
4. **最后复盘**：为什么没被 `.gitignore` / pre-commit / CI 拦住？把对应检查补上，避免同类问题再发生。

## 6. 常见反模式

| 反模式 | 后果 | 正确做法 |
|---|---|---|
| 把 `.env` 提交进仓库「方便同事」 | 密钥进历史，永久可查 | 提交 `.env.example`，真实值各自配 |
| 在 `docker-compose.yml` 里写死口令 | 发布包/镜像层泄露 | `environment: - DB_PASSWORD=${DB_PASSWORD}` |
| 把 Key 写进前端 `VITE_*` | 打进 bundle，任何人可读 | 服务端代理调用 |
| 密钥只放在 `.env` 但没忽略 `.env.local` | 变体文件漏网 | `.env.*` + `!.env.example` |
| 报错时打印完整配置 | 日志系统长期留存 | 日志脱敏，只打前缀 |
