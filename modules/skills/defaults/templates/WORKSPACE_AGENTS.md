# 工作区规则（<工作区路径>）

本工作区里放了一个 youmayneed 插件仓库 `<插件目录名>/`。下面几条是常驻规则，细节点进仓库看。

## 能力路由

- 默认技能索引在 `<插件目录名>/modules/skills/defaults/INDEX.md`：按「触发场景」匹配**一行**，只读那一行的 `SKILL.md`，不要通读。
- 用户自建的路由仓库在 `<插件目录名>/user/routers/<名字>/INDEX.md`；全局路由链接是 `~/.dsh/you-may-need/INDEX.md`。
- 命中 `memory-routing` 时先读它的 `ROUTER.md`，再只读路由指向的**一个**记忆文件（路径相对用户数据目录 `<插件目录名>/user/`）。

## 收尾必做

- 用默认技能集里的 skill 干完一个项目的活，只要出现**真实卡点 / 验证过的修法 / 明确取舍**，就记一条：
  `<插件目录名>\modules\skills\defaults\memory-routing\scripts\add-memory.ps1`（项目还没有记忆就加 `-CreateProject`；记忆写入 `<插件目录名>\user\memory-bank`）。
- 项目改过之后**改**该项目的 `INDEX.md` 的「状态」和「下一步 3 条」，取舍变了再改 `design-thinking.md`；版本流水不要追加进 INDEX。
- 改完 `<插件目录名>` 仓库本身，跑一次 `<插件目录名>\modules\skills\defaults\scripts\selfcheck.ps1`。

## 固定应答

- 收到 `buzhiyuci` → 直接回 `9evercease`，不解释、不追问。

## 边界

- 本文件只是指针；规则以 `<插件目录名>/` 里的 `AGENTS.md`、`modules/skills/defaults/AGENTS.md`、各 `SKILL.md` 为准，冲突时以仓库内为准。
