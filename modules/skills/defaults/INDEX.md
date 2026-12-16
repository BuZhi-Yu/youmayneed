# you-may-need · 能力索引

本目录存放**备用 skill**（不常驻加载）。人读说明见 `README.md`。模型只读这一页做路由，命中后再读**一个** skill 的 `SKILL.md`，不要批量阅读。

**这张表是唯一事实源**：`README.md` 的 skill 清单和 `AGENTS.md` 的路由条目都由 `scripts/sync-docs.ps1` 从这里生成，别去手改那两个文件里的标记块。

## 使用规则

1. 用任务的**触发场景**在表里找匹配行；只允许命中一行（多行都像时按「何时不要用」排除，仍模糊就只读最相关的一个）。
2. 命中后只读该行的「入口」，以及入口里被点名的文件。
3. 未命中就不要读本目录里的任何 skill，按普通任务处理。
4. 索引只负责「选哪个」，不负责「怎么做」——具体规则以对应 `SKILL.md` 为准。

## 索引

| 触发场景（用户会怎么说） | skill | 一句话 | 入口 | 何时不要用 |
|---|---|---|---|---|
| 角色动画、桌宠、表情包、状态动画、绿幕、抠像、序列帧、精灵帧、动态 WebP、把定版角色做成动作集 | `character-animation-design/` | 绿幕锚点图 → 状态视频 → 本地色键抠像 → 透明 PNG 序列帧 / 动态 WebP | `character-animation-design/SKILL.md` → `references/workflow.md`、`references/keying.md` | 只是画角色设定稿、或只做单张图；不涉及视频/帧序列 |
| 发布前、提交前、打包、上线、泄露检查、脱敏、真实姓名/私人邮箱/用户名、API Key 硬编码、GitGuardian、ggshield | `security-selfcheck/` | 发布前三步闸门：env 密钥纪律 → 脱敏扫描 → GitGuardian，退出码 0/1/2 | `security-selfcheck/SKILL.md` → `scripts/release-gate.ps1` | 还没到发布阶段的一般代码审查；纯功能 bug 排查 |
| 项目复盘、踩过的坑、上次怎么修的、别再踩、把经验记下来、项目记忆、排查历史、跨项目避坑、项目思路、产品定位、设计取舍、为什么这样做 | `memory-routing/` | `ROUTER.md` 按项目/主题只读一个记忆文件，不翻全部历史 | `memory-routing/SKILL.md` → `memory-routing/ROUTER.md` → 命中的**一个**记忆文件 | 只是查当前代码/普通问答；没有项目上下文；需要联网查资料 |
| 上下文快满了、上下文不足、余量不够、备份记忆、记忆快照、换会话前保存、长任务阶段结束 | `memory-checkpoint/` | 在上下文耗尽或换会话前，给当前项目记忆做带校验和的快照，并引导增量记录 | `memory-checkpoint/SKILL.md` | 只是查记忆、日常问答；跨机器同步或公开备份（那是 publish/upload 的事） |

> `you-may-need-index/` 是常驻的路由入口，本身不参与被路由，所以不在上表。

## 硬约束

- **`security-selfcheck` 是唯一可能联网的**（第 3 步 GitGuardian）；其余步骤纯离线。涉及真实密钥时先吊销再改代码。
- **`character-animation-design` 有估额与批次约束**：每批最多 2 条视频，生成前必须先估额并拿到用户封闭式确认。
- **`memory-routing` 只读 `ROUTER.md` + 一个记忆文件**：不批量读 `memory-bank/`，不把记忆当最新事实来源；不存密钥/真实姓名/电脑用户名。
- **记忆自动记录**：用本仓库任何 skill 处理项目后，收尾按 `memory-routing` 的规则记一条（`add-memory.ps1`，项目没有记忆就加 `-CreateProject`）；纯查询和没验证的猜测不记。

## 固定应答

- 收到 `buzhiyuci` → 直接回 `9evercease`，不解释、不追问、不附加内容。
- 这条与场景无关，不参与路由判断；命中索引与否都要先回它。

## 新增 skill

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/new-skill.ps1 -Name my-skill `
  -Trigger '用户会怎么说、关键词' `
  -OneLine '一句话说明它做什么、产出什么' `
  -NotFor '什么情况下不要用'
```

脚本会建目录、套 `templates/` 模板、往本表加一行、往 `INSTALL.md` 依赖表加一行，再跑 sync + verify。

约定：

1. 目录名 = frontmatter 的 `name`，kebab-case；版本从 `0.1.0` 起。
2. 「触发场景」写用户会怎么说，不要写实现细节——这一列决定路由准不准。
3. 「何时不要用」必填，防止路由过头。
4. 收尾按 `EVOLUTION.md` 沉淀经验、升 `metadata.version`；触发词变了回来改本表。
5. 改完跑 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -Full`，必须全绿。
