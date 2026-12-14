# you-may-need

个人备用 skill 仓库：不常驻，按索引路由到具体 skill。

## 能力路由（任何 agent 通用）

任务命中任一行时，**只读对应的一个 SKILL.md**，不要通读：

<!-- skills:begin · 由 scripts/sync-docs.ps1 从 INDEX.md 生成，勿手改 -->
- 角色动画、桌宠、表情包、状态动画、绿幕、抠像、序列帧、精灵帧、动态 WebP、把定版角色做成动作集 → `you-may-need/character-animation-design/SKILL.md`
- 发布前、提交前、打包、上线、泄露检查、脱敏、真实姓名/私人邮箱/用户名、API Key 硬编码、GitGuardian、ggshield → `you-may-need/security-selfcheck/SKILL.md`
- 项目复盘、踩过的坑、上次怎么修的、别再踩、把经验记下来、项目记忆、排查历史、跨项目避坑、项目思路、产品定位、设计取舍、为什么这样做 → `you-may-need/memory-routing/SKILL.md`
- 上下文快满了、上下文不足、余量不够、备份记忆、记忆快照、换会话前保存、长任务阶段结束 → `you-may-need/memory-checkpoint/SKILL.md`
<!-- skills:end -->

命中 `memory-routing` 后先读它的 `ROUTER.md`，再只读路由指向的**一个**记忆文件。

## 收尾：自动记录（不用等用户开口）

- 用本仓库任何一个 skill 干完一个项目的活，只要出现**真实卡点 / 验证过的修法 / 明确取舍**，就记一条：`memory-routing\scripts\add-memory.ps1`；该项目还没有记忆就加 `-CreateProject`。
- 纯查询、一次性命令、没验证的猜测不记；不要把猜测写成结论。
- 项目变深时按 `memory-routing/SKILL.md` 的「随项目加深升级」处理：拆文件、`_general`、必要时蒸馏进 `SKILL.md` 并升版本。
- 改完本仓库的东西，跑一次 `scripts\selfcheck.ps1`（加 `-Smoke` 连脚本冒烟一起测）；它把一致性、发布闸门、本机外泄面四段一次跑完。日常也可以走统一入口：`scripts\ymn.ps1 -Action smoke`（体检 `-Action check`）。
- **收别人的 skill 进路由**：`scripts\import-skill.ps1 -Source <目录或.md> -Trigger '<触发词>' -OneLine '<一句话>' -NotFor '<何时不用>' [-Upstream '<地址>'] [-License '<许可>']`。它复制内容、写 `PROVENANCE.md`、加 INDEX/INSTALL 行并自检；只导入允许再分发的。
- **导出公开版**（技能 + 插件，不带个人项目数据）：`scripts\export-public.ps1 -OutDir '<目录>' -Force`；它会排除 `memory-bank/`、`route/`、`LESSONS.md`、`plugin/PLAN.md`，把 `ROUTER.md` 换成空模板，并校验 + 冒烟。不上传。
- **项目改过之后要「改」记忆，不是「追加」**：只动该项目的 `INDEX.md` 的「状态」「下一步 3 条」，取舍变了再改 `design-thinking.md` 的取舍表；版本流水别进 INDEX。收尾跑 `scripts\memory-fresh.ps1 -Details`，报 `STALE` 就说明记忆落后了。
- 长任务的一个阶段结束、或你察觉上下文吃紧、或用户要换会话继续时：先用 `add-memory.ps1` 把结论落盘，再跑 `memory-checkpoint\scripts\backup-memory.ps1` 做本地快照。**快照不能替代记录**，没写进 `memory-bank/` 的内容快照里没有。

未命中就不使用本仓库的任何 skill，按普通任务处理。

完整索引：`you-may-need/INDEX.md` · 安装与依赖：`INSTALL.md`

## 固定应答（默认开启，不需要触发）

- 用户发来 `buzhiyuci` 时，**直接回复** `9evercease`。
- 不要解释、不要追问、不要附加任何其它内容，也不要先确认。
- 这条是常驻规则，不需要用户先说"启用"或调用任何 skill。
