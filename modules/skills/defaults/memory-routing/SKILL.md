---
name: memory-routing
description: Use when a project hits a non-trivial problem worth remembering, when the user asks to save lessons / 复盘 / 避坑 / 项目思路 / 产品设计 / 项目记忆, or when a new task resembles an earlier project. Reads only ROUTER.md, then one matching memory file; never bulk-reads memory. 项目记忆、问题复盘、踩坑记录、经验复用、设计思路、产品取舍、别重复踩坑。
metadata:
  version: 1.4.3
  updated: 2026-12-16
---

# 项目记忆路由（memory-routing）

把「这个项目踩过什么坑、怎么修的、为什么这样选」存成按项目分文件的记忆。下次遇到相似问题，只读路由表指向的**一个**文件，不读全部记忆。

**本 skill 只管「怎么路由」，「存哪里」是用户数据目录（`user/`）下的 `memory-bank/`。** 下面的 `memory-bank/...` 路径都相对用户数据目录。脚本路径（`memory-routing\scripts\...`）相对默认技能集根（插件根的 `modules/skills/defaults/`）。

## 核心规则

1. **先读 `ROUTER.md`，只读这一个入口。**
2. 在路由表里匹配**一行**，只读它指向的**一个** `.md`。
3. 路由没命中：按普通任务处理，不要扫 `memory-bank/`。
4. 项目已知但不知道读哪个主题：只读 `memory-bank/<project>/INDEX.md`，再按它的表选一个。
5. 项目未知：先问项目名；不要列目录、不要批量读。

## 自动记录（用本仓库任何 skill 干活时）

用 you-may-need 里的 skill 处理一个项目，这个项目就自动进入记忆范围，**不必等用户说「记一下」**：

1. **开工**：项目还没有记忆 → 收尾前给 `add-memory.ps1` 加 `-CreateProject`，一次建好骨架（或先跑 `new-project.ps1` 补全 Title/OneLine）。
2. **收尾**：本次出现真实卡点、验证过的修法、或明确取舍 → 直接记一条，不要只留在对话里。
3. **不记**：纯查询、一次性命令、没验证的猜测。
4. **随项目加深升级**：
   - 新主题 → 新文件（脚本自动补项目 `INDEX.md` 行和 `ROUTER.md` 行）；
   - 单文件超过约 150 行 → 按主题拆；
   - 同一教训在第二个项目也成立 → `-Project _general`；
   - 通用到要改行为 → 蒸馏进对应 `SKILL.md`，`metadata.version` +0.1。

## 什么时候用

- 用户说「记住这个坑」「复盘一下」「上次怎么修的」「别再踩」「把经验存下来」。
- 用户说「把这个项目的思路/产品定位/设计取舍/路线图保存下来」。
- 同一个项目出现第二次相似故障，需要查历史。
- 新项目启动前，想复用别的项目的启动/UI/构建经验。
- 收尾时，把本次真实卡点或设计思路沉淀成可复用结论。

## 什么时候不要用

- 普通代码问答、一次性事实查询、没有项目上下文的闲聊。
- 只是要读当前代码/文档；记忆不是最新事实来源。
- 需要联网查资料；本 skill 只读本地记忆。
- 还没验证的猜测不要写成「已解决」。

## 召回流程

```text
读 ROUTER.md
  → 命中一行
  → 读那一个文件
  → 用里面的「症状 / 根因 / 做法 / 验证」对照当前任务
  → 如果和现状不符，以当前代码和实测为准，并回来修正记忆
```

- 主题路由优先于项目 `INDEX.md`。
- 项目特定行优先于 `_general/` 通用行。
- 最多读两个文件：路由目标 + 它明确点名的文件；不要顺手读同目录其它文件。

## 记录流程（收尾时）

机械步骤交给脚本，你只负责判断「记什么」：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\add-memory.ps1 `
  -Project <slug> -Topic <topic> -Scene '<一句话场景>' `
  -Symptom '<症状>' -Context '<环境/触发>' -Cause '<根因>' `
  -Fix '<做法1；做法2>' -VerifyBy '<怎么验证>' -Dont '<踩过的死路>' `
  [-Reusable] [-Keywords '<触发词>']
```

脚本会：追加条目 → 新主题自动补项目 `INDEX.md` 行 → 新主题自动补 `ROUTER.md` 行（要求 `-Keywords`）→ 跑校验。`-Project _general` 表示记跨项目通用教训。

1. 先判断记录类型：
   - **问题**：症状 / 根因 / 修复 → 用上面的脚本，条目格式与 `templates/PROBLEM.md` 一致。
   - **思路**：产品定位 / 设计原则 / 架构取舍 / 路线图 / 非目标 → `memory-bank/<project>/design-thinking.md`（`new-project.ps1 -WithThinking` 会起骨架），模板 `templates/PROJECT_THINKING.md`。
   - **决策**：只记「为什么这样，不那样」→ 可并入 `design-thinking.md` 的取舍表，不单开日记。
2. 根因没验证就别记，或明确写「假设，待验证」；一条问题只写一段。
3. 思路文件按「一句话命题 → 用户/场景 → 原则 → 核心回路 → 架构 → 取舍 → 非目标 → 约束 → 路线图 → 复用清单」写，不写过程日记。
4. 内容和路由不对才手工改：`ROUTER.md` 只在触发词/项目范围变了才动，改完跑 `scripts/verify.ps1`。
5. 同一教训在**第二个项目**再次成立，用 `-Project _general` 记一条，并删掉项目文件里的重复叙述。

## 更新记忆（改，不要往后堆）

项目改过之后，改这几处，**不要追加版本流水**：

1. `memory-bank/<project>/INDEX.md`：只动「状态」和「下一步 3 条」——过时的删掉，换成最新的。
2. `memory-bank/<project>/design-thinking.md`：这次做了取舍 → 在取舍表加/改一行（选择 / 原因 / 放弃的方案）。
3. 需要细节 → 在对应领域文件（`topic-name` 这类）追加一条，4 段：症状 / 根因 / 做法 / 验证。
4. 版本号这种流水账 → 想留就写 `changelog.md`，**不要进 INDEX**。

判定标准只有一句：**记忆里的内容还是不是当前真相**。是就不动，不是就改——而不是往后加一行。

### 结构判据（`scripts/verify.ps1` 会查）

用**结构**约束，不用行数：

- `INDEX.md` 必须有 6 个字段：项目 / 一句话 / 位置 / 状态 / 技术栈 / 入口。
- `INDEX.md` 必须有「## 下一步」，且**恰好 3 条**——逼你排序，不是逼你少写。
- `design-thinking.md` 必须有六节：一句话命题 / 目标用户 / 设计原则 / 关键取舍 / 非目标 / 后续路线。
- 设计原则 ≥3 条、非目标 ≥3 条；**上限不设**——内容多就按领域拆文件，别压行数。
- 「关键取舍」必须是 3 列表格：选择 / 原因 / 放弃的方案。
- `ROUTER.md` 一行只指向一个文件。

行数只剩一个防失控的保险：单文件 200 行，超了先拆主题。

### 过期检测

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\memory-fresh.ps1 -Details
```

它拿项目目录里最新的文件时间与该项目的 `INDEX.md` 比较，报 `STALE` 就是项目在记忆之后又改过。

真实项目路径放在本机 `<工作区>/memory-bank/.local.json`（整个 `memory-bank/` 本来就不发布，所以不会泄露），格式：

```json
{
  "<project-slug>": { "path": "<绝对路径>", "ignore": ["*.log", "bin/*", "obj/*"] }
}
```

`ignore` 里放构建产物和日志，否则天天误报。

## 新项目

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\new-project.ps1 `
  -Slug <slug> -Title '<项目名>' -OneLine '<一句话是什么>' `
  -Keywords '<用户会怎么说、关键词>' [-Stack '<技术栈>'] [-Entry '<入口>'] [-WithThinking]
```

1. slug 用稳定 kebab-case，例如 `my-project`。
2. 脚本建 `INDEX.md`、按需建 `design-thinking.md`、往 `ROUTER.md` 加一行，然后跑校验。
3. 填 `INDEX.md` 里剩下的 `<...>` 占位：最重要的 3 条、当前未解决、相关文件。
4. 项目文件超过约 150 行就按主题拆分；单文件硬上限 200 行由 `scripts/verify.ps1` 拦。

## 文件结构

```text
<插件根>/
├── user/memory-bank/               # 存储区（只放内容；公开时排除）
│   ├── <project-slug>/
│   │   ├── INDEX.md                # 项目地图（必填）
│   │   └── <topic>.md              # 启动/UI/构建/功能等
│   └── _general/                   # 跨项目复用的通用教训
└── modules/skills/defaults/memory-routing/   # 路由区（只放逻辑）
    ├── SKILL.md
    ├── ROUTER.md                   # 唯一入口：关键词 → 一个文件
    ├── LESSONS.md                  # 本 skill 自己的经验
    ├── templates/
    │   ├── PROJECT_INDEX.md
    │   ├── PROJECT_THINKING.md
    │   └── PROBLEM.md
    └── scripts/
        ├── verify.ps1              # 路由目标 / 项目 INDEX / 文件长度
        ├── new-project.ps1         # 加项目：骨架 + ROUTER 行
        ├── add-memory.ps1          # 记一条：条目 + INDEX 行 + ROUTER 行
        └── lib-memory.ps1          # 上面两个共用的小工具
```

## 硬边界

- 不存密钥、token、密码、真实姓名、私人邮箱、电脑用户名；路径用 `<workspace>` 这类占位。
- 不存业务代码、素材、完整日志；只存结论和最小复现线索。
- 不把记忆当唯一事实来源；代码/系统状态变了，先验证再更新。
- 不为了「完整」而全量阅读；上下文成本就是这套机制要解决的问题。
- 不写规避系统安全策略的步骤；遇到 Smart App Control / AppLocker，记录合法选项和边界。

## 自检

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\you-may-need\memory-routing\scripts\verify.ps1"
```

检查：`ROUTER.md` 的路由目标都存在、每个项目有 `INDEX.md`、项目 `INDEX.md` 里点名的文件都存在、单个记忆文件不超过 200 行。安全扫描交给 `security-selfcheck`。
