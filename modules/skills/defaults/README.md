# you-may-need · 使用说明

> 位置：本目录是插件里的默认技能集（原技能仓库根）。下面写 `scripts/...`、`<skill>/...`、`INDEX.md` 的路径都相对本目录；用户数据（`memory-bank/`、`route/`、自建路由仓库）在插件根 `user/` 下。

一个**技能仓库 + 项目记忆库**，解决两件事：

1. **skill 不常驻**：常用能力归档在这里，平时只占索引里的一行；命中场景后才加载那一个 skill 的全文。
2. **项目经验不丢**：踩过的坑、验证过的修法、明确的取舍，按项目存在插件根 `user/memory-bank/`；下次只读一个文件就能接上。

另外有一套脚本保证「文档、索引、记忆」三者不漂移，以及**发布到公开仓库时自动剔除隐私文件**。

## 30 秒上手

```powershell
# 1) 体检：文档、索引、记忆、编码、发布排除项
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1 -Full

# 2) 记一条项目经验（项目还没有记忆就加 -CreateProject）
powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\add-memory.ps1 `
  -Project <项目> -Topic <主题> -Scene '<一句话场景>' -Symptom '<症状>' `
  -Cause '<根因>' -Fix '<做法1；做法2>' -Keywords '<触发词>'

# 3) 导出一份可公开的干净副本（自动剔除隐私 + 脱敏扫描）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\publish.ps1 -Force
```

## 目录里每个文件是干什么的

「公开」列说明导出到 GitHub 时会不会带上（见下面「发布」一节）。

### 入口与说明

| 文件 | 作用 | 公开 |
|---|---|---|
| `INDEX.md` | **主入口**：触发场景 → skill 的路由表。模型只读这一页决定用哪个 skill，也是 skill 清单的唯一事实源 | ✅ |
| `AGENTS.md` | 给其它 agent / 编辑器的路由块，内容由 `INDEX.md` 生成；没有 skill 目录的工具复制这个文件就能用 | ✅ |
| `README.md` | 本文件：人读的说明书 | ✅ |
| `INSTALL.md` | 换环境怎么装（DSH / Claude Code / Cursor / 网页）、依赖、排错 | ✅ |
| `EVOLUTION.md` | 经验升级协议：记到 `LESSONS.md` → 蒸馏进 `SKILL.md` → 升版本 → 同步索引 | ✅ |
| `publish-exclude.txt` | 发布排除表，`publish.ps1` 按它导出，`.gitignore` 保持同一份 | ✅ |
| `.gitignore` | git 忽略规则；公开排除项与上一行同步，`verify.ps1` 会检查 | ✅ |
| `.gitguardian.yaml` | 让 GitGuardian 忽略 `_selftest` 里的合成样例，避免误报 | ✅ |
| `.env.example` | 环境变量清单模板（只有占位，没有真值） | ✅ |
| `<插件根>/.github/workflows/verify.yml` | push / PR 时跑本目录的 `verify.ps1 -Full`（文件在插件根；公开导出排除 `.github/`） | ❌ |

### skill

| 目录 | 能干什么 | 公开 |
|---|---|---|
| `you-may-need-index/` | 常驻的路由 skill：找 `INDEX.md` → 命中一行 → 只读那一个 skill。复制到 `.dsh/skills/` 生效 | ✅ |
| `character-animation-design/` | 角色状态动画：绿幕锚点图 → 状态视频 → 抠像 → 透明序列帧 / 动态 WebP | ✅ |
| `security-selfcheck/` | 发布前安全闸门：密钥纪律 → 脱敏扫描 → GitGuardian | ✅ |
| `memory-routing/` | 项目记忆的路由与写入：`ROUTER.md` 决定读哪个文件，`scripts/` 负责建和记 | ✅ |

每个 skill 目录里的分工是一样的：

| 文件 | 作用 |
|---|---|
| `SKILL.md` | **只有这个会被加载**：做什么、怎么做、边界、资源清单 |
| `references/` | 深入手册（抠像参数、密钥规范、脱敏规则等），`SKILL.md` 点名才读 |
| `scripts/` | 可直接跑的实现，用 `SKILL.md` 里的命令调用 |
| `templates/` `assets/` | 复制用的模板 / 片段 |
| `_selftest/` | 合成样例与自检脚本（`security-selfcheck` 有） |
| `LESSONS.md` | 这个 skill 用过之后的经验库。**含项目细节，不公开** |

### 项目记忆

| 路径 | 作用 | 公开 |
|---|---|---|
| `user/memory-bank/`（插件根） | **记忆数据**：一个项目一个目录，入口是该项目的 `INDEX.md`；`_general/` 放跨项目通用教训 | ❌ |
| `memory-routing/ROUTER.md` | 记忆的路由表：用户会怎么说 → 读哪个文件（路径相对用户数据目录 `user/`） | ✅ |
| `memory-routing/templates/` | 新项目 / 新问题的骨架：`PROJECT_INDEX.md`、`PROJECT_THINKING.md`、`PROBLEM.md` | ✅ |
| `<插件根>` | 可视化面板插件 **v0.6**（右侧栏页签 + `/ymn` 命令，模块化：skills / memory / health / settings）：模块开关、路由仓库构建器、导入 skill、改触发词、全局路由开关；默认技能集只读 | ✅ |

### 工具脚本

| 文件 | 作用 |
|---|---|
| `scripts/ymn.ps1` | **统一入口**：`-Action check/smoke/verify/publish/new-skill/import-skill/memory-fresh/new-project/add-memory/backup-memory/scan-sources/audit-env/release-gate/sync-docs ...`；`-With` 传子脚本参数 |
| `scripts/memory-fresh.ps1` | 查项目记忆是否落后于项目本身（比对文件时间；真实路径放本机 `memory-bank/.local.json`） |
| `scripts/selfcheck.ps1` | **一条命令跑完体检**：仓库一致性 + 发布闸门 + 本机外泄面 +（`-Smoke`）冒烟 |
| `scripts/verify.ps1` | 全仓库自检：索引↔目录一致、frontmatter、引用存在、生成块同步、编码、发布排除一致；`-Full` 再跑各 skill 自检 |
| `scripts/sync-docs.ps1` | 从 `INDEX.md` 重新生成 `README.md` 的 skill 清单和 `AGENTS.md` 的路由块；`-Check` 只比对 |
| `scripts/new-skill.ps1` | 加**新** skill 脚手架：建目录、套模板、加索引行、加依赖行、同步、自检 |
| `scripts/import-skill.ps1` | **导入已有** skill：复制到仓库、写 `PROVENANCE.md`（来源/许可证）、接进 `INDEX.md` 与 `INSTALL.md`、自检 |
| `scripts/lib-index.ps1` | 上面几个脚本共用的表格解析函数 |
| `scripts/publish.ps1` | 导出副本：按排除表复制 + 脱敏扫描 + 可选打 zip；`-IncludePrivate` 出私有完整备份 |
| `scripts/upload-github.py` | 把导出目录推到 GitHub（Git Data API，不需要 git）；提交身份固定为 GitHub noreply，空仓库自动 bootstrap；默认镜像，`--keep-extra` 保留远端多余文件 |
| `memory-routing/scripts/new-project.ps1` | 加项目记忆：建 `INDEX.md`、可选 `design-thinking.md`、加 `ROUTER` 行 |
| `memory-routing/scripts/add-memory.ps1` | 记一条：追加条目、补项目 `INDEX.md` 行、新主题补 `ROUTER` 行 |
| `memory-routing/scripts/verify.ps1` | 记忆结构校验：路由目标存在、项目有索引、索引点名的文件存在、单文件 ≤200 行 |
| `memory-routing/scripts/lib-memory.ps1` | 记忆脚本共用的读写与表格函数 |

`templates/` 放新 skill 的两个骨架：`SKILL.tpl.md`、`LESSONS.tpl.md`；还有一份工作区常驻规则的模板 `WORKSPACE_AGENTS.md`（复制成工作区根的 `AGENTS.md`，把 `<仓库目录名>` 换成实际目录名）。

## 三个 skill 的分工

<!-- skills:begin · 由 scripts/sync-docs.ps1 从 INDEX.md 生成，勿手改 -->
| skill | 一句话 |
|---|---|
| [`character-animation-design/`](character-animation-design/SKILL.md) | 绿幕锚点图 → 状态视频 → 本地色键抠像 → 透明 PNG 序列帧 / 动态 WebP |
| [`security-selfcheck/`](security-selfcheck/SKILL.md) | 发布前三步闸门：env 密钥纪律 → 脱敏扫描 → GitGuardian，退出码 0/1/2 |
| [`memory-routing/`](memory-routing/SKILL.md) | `ROUTER.md` 按项目/主题只读一个记忆文件，不翻全部历史 |
| [`memory-checkpoint/`](memory-checkpoint/SKILL.md) | 在上下文耗尽或换会话前，给当前项目记忆做带校验和的快照，并引导增量记录 |
<!-- skills:end -->

> `you-may-need-index/` 是常驻的路由入口，不参与被路由，所以不在这张表里。

**三种用法**：

1. **说人话（推荐）**——「发布前帮我做一次脱敏检查」「这个角色做成待机动画」；命中路由就会加载那一个 skill。
2. **点名**——「用 you-may-need 里的 security-selfcheck 检查这个项目」，跳过路由直接读。
3. **直接跑脚本**——不想让模型介入时，脚本可单独用：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\security-selfcheck\scripts\release-gate.ps1 -ProjectPath . -SkipGitGuardian
```

## 项目记忆：自动记录、随项目升级

**不用专门喊「记一下」。** 只要用本仓库的 skill 干过一个项目的活，收尾就按下面的规则自动处理（规则写在 `AGENTS.md` 和 `memory-routing/SKILL.md` 里，任何 agent 读到都照做）：

- 出现**真实卡点 / 验证过的修法 / 明确取舍** → 记一条（`add-memory.ps1`）；项目还没有记忆就加 `-CreateProject`。
- **纯查询、一次性命令、没验证的猜测不记**；猜测要写就标「假设，待验证」。
- 随着项目变深：

| 情况 | 动作 |
|---|---|
| 出现新主题 | 新文件；脚本自动补项目 `INDEX.md` 行和 `ROUTER.md` 行 |
| 结构缺项（`verify` 会查） | `INDEX` 缺 6 个字段之一、「下一步」不是恰好 3 条、`design-thinking` 缺六节之一、取舍表不是 3 列、`ROUTER` 一行挂了多个文件 |
| 单文件超过约 150 行 | 按主题拆开（硬上限 200 行，`verify.ps1` 会拦）——**行数只是保险，不是目标** |
| 同一教训在第二个项目也成立 | `-Project _general`，并删掉项目里的重复叙述 |
| 通用到需要改行为 | 蒸馏进对应 `SKILL.md`，`metadata.version` +0.1 |

- **查**：直接说「上次那个启动失败怎么修的」；先读 `ROUTER.md`，命中一行后只读那一个文件。
- **加项目**：`memory-routing\scripts\new-project.ps1 -Slug <slug> -Title '<项目名>' -OneLine '<一句话>' -Keywords '<触发词>'`。

## 加一个新 skill

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\new-skill.ps1 -Name my-skill `
  -Trigger '用户会怎么说、关键词' -OneLine '一句话说明' -NotFor '什么情况下不要用'
```

建目录、套模板、往 `INDEX.md` 加一行、往 `INSTALL.md` 依赖表加一行，再同步 `README.md` / `AGENTS.md` 并自检。之后只要填 `SKILL.md` 里的「待补」。

## 导入别人写好的 skill

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\import-skill.ps1 `
  -Source '<技能目录或 .md 文件>' -Name pdf-compare `
  -Trigger 'PDF 对比、版本差异' -OneLine '把两版 PDF 的差异标出来' -NotFor '只做格式转换' `
  -Upstream 'https://github.com/someone/pdf-compare' -License 'MIT'
```

`-Source` 可以是含 `SKILL.md` 的目录，也可以是一个扁平的 `<name>.md`。脚本会复制内容、写一份 `PROVENANCE.md`（来源 / 上游 / 许可证 / 导入时间，本机路径已脱敏），再加索引行和依赖行并自检。

**只导入允许你再分发的 skill**；不确定就别放进公开库。

## 自检都查什么

**日常用这一条**——四段跑完给结论：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\selfcheck.ps1 -Smoke
```

| 段 | 查什么 | 失败意味着 |
|---|---|---|
| 1 仓库一致性 | `verify.ps1 -Full` 的全部 7 项 + 3 个子自检 | 索引/文档/编码/记忆结构有漂移 |
| 2 发布闸门 | 脱敏扫描 + API Key 纪律（GitGuardian 未装则只提示） | 有 PII 或密钥问题，不能发布 |
| 3 本机外泄面 | 凭据文件、命令历史里的 token、TEMP 导出残留、仓库外副本 | 有东西落在不该落的地方 |
| 4 冒烟（`-Smoke`） | 临时副本里跑 new-project / add-memory / backup / verify | 脚本本身坏了 |

`-ReportPath .\selfcheck.md` 可以把汇总写成 Markdown；`-SkipSecurity` 跳过第 2 段；`-AllowWarn` 让 WARN 也算通过。

如果只想看结构、不跑安全闸门，用 `verify.ps1 -Full` 就够：

- skill 目录 ↔ `INDEX.md` 双向一致，索引指向的目录和入口文件都存在；
- 每个 `SKILL.md` 的 frontmatter 合法（`name` 与目录同名、有 `description`、版本号格式）；
- `SKILL.md` 里以反引号或 markdown 链接引用的相对路径都存在；
- `README.md` / `AGENTS.md` 的生成块没有落后于 `INDEX.md`；
- `INSTALL.md` 依赖表覆盖每个 skill；
- 含中文的 `.ps1` 必须带 UTF-8 BOM（Windows PowerShell 5.1 否则按 ANSI 解码出错）；
- `publish-exclude.txt` 的每条都在 `.gitignore` 里；
- 用户数据目录 `user/memory-bank/` 结构：项目有 `INDEX.md`、索引点名的文件存在、单文件 ≤200 行；
- 再跑 `security-selfcheck` 自检和对本仓库的一次脱敏自扫描。

## 发布 / 备份到 GitHub

> 插件框架的公开导出用插件根的 `scripts/export-public.ps1`；下面这套 `publish.ps1` 只用于默认技能集自身的导出/备份。

两种导出模式，同一个脚本：

| 模式 | 命令 | 带什么 |
|---|---|---|
| 公开版 | `publish.ps1 -Force` | 剔除 `memory-bank/`、所有 `LESSONS.md`、凭据、运行时垃圾 |
| 私有完整备份 | `publish.ps1 -Force -IncludePrivate` | 加上 `memory-bank/` 和 `LESSONS.md`；凭据仍然不带 |

导出后自动对副本跑脱敏扫描，有命中就退出码 1，不会假装成功。

**有 git**：`.gitignore` 与排除表同步，直接 `git add` 也不会带上隐私文件。

**没 git**（本机就是）：用 `scripts/upload-github.py` 走 Git Data API，不需要装 git。

```powershell
$env:GITHUB_TOKEN = 'ghp_...'      # 只放环境变量，别写进文件；用完去 GitHub 吊销
$env:GITHUB_REPO  = 'owner/name'   # 或用 --repo owner/name 指定目标仓库
python .\scripts\upload-github.py <导出目录> --repo owner/name            # 预演：只列差异
python .\scripts\upload-github.py <导出目录> --repo owner/name --apply    # 真写
```

- **仓库必须指定**：`--repo owner/name` 或环境变量 `GITHUB_REPO`；脚本没有内置默认仓库。

- **提交身份**：所有 commit（含空仓库的 bootstrap）显式使用 token 用户的 GitHub noreply 身份，不读取账号主邮箱；建完会校验 commit 的 author/committer。
- **空仓库**：首次 `--apply` 会先用 Contents API 写一个 bootstrap 提交（优先 README.md，否则最小的根文件），再写包含全部文件的正式提交；所以会多一个 bootstrap 提交。
- 远端有、导出没有的文件会让脚本停下来，必须显式选：`--prune` 删成镜像，`--keep-extra` 保留。
- token 需要该仓库的 Contents 读写。
- 机器上 `python` 是商店占位符时，用 DSH 自带的：`~/.dsh/dsh-runtimes/*/dependencies/python/python.exe`。

发布前建议再跑一遍 `security-selfcheck` 的 GitGuardian 那一步（`references/gitguardian.md`），离线规则只覆盖常见格式。

## 想让某个 skill 常驻

```powershell
New-Item -ItemType Directory -Force '.\.dsh\skills' | Out-Null
Copy-Item '.\security-selfcheck' '.\.dsh\skills\' -Recurse
```

复制回去后 DSH 会自动刷新技能列表。`verify.ps1` 会比对「已安装的路由 skill」和仓库副本，不一致时给提示。

## 在**别的对话 / 别的项目**里用它

DSH 从一个固定的根列表发现 skill（`dsh-skill-filesystem`，按优先级）：

| 优先级 | 位置 | 生效范围 |
|---|---|---|
| 100 | `<项目根>/.dsh/skills` | 只有这个项目 |
| 200 | `<项目根>/.agents/skills` | 只有这个项目 |
| 300 | `customSkillDirs`（配置） | 配置到的范围 |
| 400 | `~/.dsh/skills` | **所有项目** |
| 500 | `~/.agents/skills` | 所有 agent |

「项目根」= 最近的 `.git` 祖先；没有 `.git` 时是会话启动的当前目录。所以只把 skill 放在某个工作区的 `.dsh/skills` 里，**只有项目根是那个目录的对话能看到它**。

要让所有对话都用上，两步：

```powershell
# 先把仓库路径填成你自己的
$repo = '<本目录路径>'      # 默认技能集目录：<工作区>\you-may-need\modules\skills\defaults

# 1) 路由 skill 装到用户级（所有项目可见）
New-Item -ItemType Directory -Force "$env:USERPROFILE\.dsh\skills" | Out-Null
Copy-Item "$repo\you-may-need-index" "$env:USERPROFILE\.dsh\skills\" -Recurse -Force

# 2) 把仓库挂到 home 下，让任意工作区都能找到 INDEX.md
cmd /c mklink /J "%USERPROFILE%\you-may-need" "$repo"
```

第 2 步是目录联接（junction），不占空间、也不会产生两份副本；仓库搬家后要重建。

> 装了插件的可以省掉这两步：在面板的「设置」里点 **全局路由：开**，它会自动把 router skill 复制到 `~/.dsh/skills`，并建 `~/.dsh/you-may-need` 指向当前路由仓库的 junction。点「关」会撤回（只删自己建的链接）。

**怎么确认真的用上了**：

1. **看目录**——新开一个对话，技能列表里应该有 `you-may-need-index`。没有就是没被发现（复制路径错，或 frontmatter 不合法）。
2. **发口令**——单独发一条 `buzhiyuci`，应该只回 `9evercease`。这是最快的一条探针：回对了说明本仓库的 `AGENTS.md` 确实在生效范围内。
3. **看调用**——DSH 的 transcript 会显示 `skill`、`read` 这类调用；能看到它读了 `INDEX.md` 就是真的走了路由。
4. **看回答**——路由 skill 要求在回答开头写一行「路由：`security-selfcheck`（…）」；有这行就是命中了。
5. **canary 问题**——问一个只有仓库里才有答案的问题，例如「`INDEX.md` 索引表里第三条 skill 是什么」。答得出来 = 真读了；答不出或含糊 = 没读到。
6. **反向验证**——故意问一个不在索引里的事，它应该说「按普通任务处理」，而不是硬套一个 skill。

非 DSH 的工具（Cursor / Codex / Aider）没有 skill 目录，把 `AGENTS.md` 的路由块复制到项目的规则文件里即可。

## 注意

- **归档 ≠ 失效**：文件都在，只是不再自动出现在技能列表；路由 skill 仍能按索引找到它们。
- **别把业务代码/素材放进来**：这里只放 skill 本体和记忆。
- **索引的「触发场景」决定路由准不准**：写用户会说的话，不要写实现细节。
- `README.md` / `AGENTS.md` 里 `skills:begin` 到 `skills:end` 之间由脚本生成，手改会被覆盖。
- 记忆里不存密钥、真实姓名、私人邮箱、电脑用户名；路径用 `<workspace>` 这类占位。

## 给别人用 / 换模型

| 场景 | 看哪 |
|---|---|
| 别人下载后怎么装 | `INSTALL.md`（DSH / Claude Code / Cursor / 网页四种装法） |
| 任何 agent 都能读的路由块 | `AGENTS.md`（由 `INDEX.md` 生成） |
| 路由 skill 本体 | `you-may-need-index/SKILL.md`（复制到对应 skill 根） |

一句话：内容（SKILL.md + 脚本 + 记忆）是通用的；入口机制各家不同，按 `INSTALL.md` 放对位置即可。
