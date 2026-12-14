# INSTALL · 在别的环境 / 别的模型上使用

本仓库只有 Markdown 和脚本，不绑定具体模型。差别只在「怎么让 agent 找到它」。

## 0. 先放好文件

```bash
git clone <你的仓库地址>
```

没装 git 就直接在 GitHub 上 `Code → Download ZIP` 解压，效果一样。

把里面的 `you-may-need/` 放在你的**工作区根目录**（和要处理的项目同级）。后面的路径都以此为准；放别处也可以，把下文路径改成实际位置。

## 1. DSH（本项目原生）

```powershell
# 路由 skill 放进任意一个技能根
New-Item -ItemType Directory -Force "$env:USERPROFILE\.dsh\skills" | Out-Null
Copy-Item '<仓库>\you-may-need-index' "$env:USERPROFILE\.dsh\skills\" -Recurse
```

`you-may-need/` 留在工作区根即可。新开对话后，技能列表应出现 `you-may-need-index`。

> 只放项目内（`<项目>\.dsh\skills\`）则只对该项目生效。

### 可选：可视化面板插件

DSH 的 **Plugins → Add plugin** 选 `<仓库>\plugin`，重启后右侧栏会出现 `you-may-need` 页签。

- 面板顶部点 **全局路由：开**，等价于下一节的手动安装（复制 router skill + 建 `~/.dsh/you-may-need` 链接）；点 **仓库：关** 可只看 DSH 当前技能、不读这个仓库。
- 面板里的「导入 skill」会调用 `scripts/import-skill.ps1`，把别人的 skill 复制进仓库并接到路由。

## 2. Claude Code / 兼容 Agent Skills 的工具

它们认 `SKILL.md` + frontmatter `name`/`description`，格式与本仓库一致：

```bash
mkdir -p .claude/skills
cp -r you-may-need/security-selfcheck        .claude/skills/
cp -r you-may-need/character-animation-design .claude/skills/
cp -r you-may-need-index                      .claude/skills/
```

`metadata` 字段对方可能忽略，无害。

## 3. 用规则文件的工具（Cursor / Cline / Aider / Codex CLI / Gemini CLI）

没有 skill 目录，把仓库根 [AGENTS.md](AGENTS.md) 的路由块复制进对应文件：

| 工具 | 放哪 |
|---|---|
| Codex CLI / Aider | `AGENTS.md`（项目根） |
| Cursor | `.cursor/rules/you-may-need.mdc` |
| Gemini CLI | `GEMINI.md` |
| Claude Code 项目级 | `CLAUDE.md` |

要点只有一句：命中场景就读**一个** SKILL.md，不通读。

## 4. 纯网页对话（ChatGPT / Claude 网页版）

没有文件系统，路由机制失效。可行做法：

- 把要用的那一个 `SKILL.md` 直接贴进对话；
- 或把 `INDEX.md` + 对应 `SKILL.md` 作为项目知识库附件上传。

## 依赖

| skill | 必需 | 可选 |
|---|---|---|
| `security-selfcheck` | PowerShell 5.1+（Windows 自带）或 pwsh 7+（macOS/Linux） | git（暂存区扫描）、ggshield + `GITGUARDIAN_API_KEY`（GitGuardian 那一步） |
| `character-animation-design` | Python 3 + Pillow + ffmpeg | — |
| `memory-routing` | PowerShell 5.1+（`scripts/*.ps1` 用来建记忆和校验，只读写本地 md） | — |
| `you-may-need-index` | 无（只有 Markdown） | — |
| `memory-checkpoint` | PowerShell 5.1+（只读写本地文件） | — |

非 Windows 上把命令里的 `powershell` 换成 `pwsh`。

## 验证装好了

```powershell
# 0) 仓库自身一致性（推荐先跑）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\you-may-need\scripts\verify.ps1" -Full

# 1) 脚本能跑
powershell -NoProfile -ExecutionPolicy Bypass -File ".\you-may-need\security-selfcheck\scripts\release-gate.ps1" -ProjectPath . -SkipGitGuardian

# 2) 自检
powershell -NoProfile -ExecutionPolicy Bypass -File ".\you-may-need\security-selfcheck\_selftest\run-selftest.ps1"
```

`verify.ps1 -Full` 会顺带跑 1、2 和脱敏自扫描；只要它全绿，装好就能用。

agent 侧验证：新开对话问「发布前要查什么」，它应当只加载 `security-selfcheck` 并照 `SKILL.md` 回答；问「帮角色做动画」应当只加载 `character-animation-design`。

## 排错

| 现象 | 原因 | 处理 |
|---|---|---|
| 技能列表里没有 `you-may-need-index` | 没复制到技能根，或复制到了项目内但项目不同 | 放到 `~/.dsh/skills/` 验证一次 |
| 模型读了路由但找不到 `INDEX.md` | `you-may-need/` 不在工作区根 | 移动目录，或改路由 skill 里的候选路径 |
| `-File ... does not exist` | 路径写错/没解压完整 | 用 `Test-Path` 确认入口脚本存在 |
| `pwsh` 找不到 | 只有 Windows PowerShell | 装 PowerShell 7，或全部改用 `powershell` |
| 扫描器报「本机家目录绝对路径」 | 文档里写了真实 `C:\Users\<你的名字>` | 改成 `<user>` 或 `%LOCALAPPDATA%` |
