# you-may-need dashboard

DSH 插件：在右侧栏加一个页面，显示 `you-may-need` 仓库的**技能路由**、**项目记忆**和**四项一致性检查**，并能导入 skill、改触发词、开关仓库与全局路由。

不联网、不读 token、不跑发布。会写文件的部分：导入、改触发词会改仓库；两个开关写状态文件和 `~/.dsh`。

## 装

1. DSH → **Plugins** → **Add plugin**，选这个目录（`<仓库>/plugin`）。
2. 新开一个会话。
3. 右侧栏的引导页里点 **you-may-need** 卡片，或点输入框旁的 `you-may-need` 小按钮。

> 需要先有会话：右侧栏在没有 session 时没有显示位置。

## 数据从哪来

Host 半注册一条命令 `/ymn`，读取仓库和 DSH 的技能目录；Client 半只负责渲染它返回的 JSON。

```text
/ymn status                 整份数据（JSON）
/ymn open <仓库内相对路径>   读一个文件（截断到 20000 字符）
/ymn refresh                等同 status
/ymn probe <技能目录>        只读检查一个 skill，返回 JSON（不写任何文件）
/ymn import <JSON>          导入 skill：{"source","trigger","oneLine","notFor","upstream","license","install"}
/ymn set-trigger <JSON>     改路由行的触发词/一句话/边界：{"skill","trigger","oneLine","notFor"}
/ymn repo on|off            开关：插件读不读这个仓库（默认开；关了只显示 DSH 目录）
/ymn global on|off          让路由在所有工作区生效：复制 you-may-need-index 到 ~/.dsh/skills，
                            并建 ~/.dsh/you-may-need → 仓库的 junction
```

「仓库」开关和「全局路由」标记保存在 `~/.dsh/you-may-need-dashboard.json`（每个 DSH 安装一份，profile 内全局生效）。`global` 关闭时只删插件自己建的 junction，不会碰用户自己的目录。

## 来源

| 来源 | 怎么来 |
|---|---|
| 本仓库 | `config.repoPath` → `YMN_REPO` → 插件目录上一级 → `~/you-may-need`，第一个含 `INDEX.md` 的胜出 |
| 其它库 | `config.repos`（`[{label, path}]`）里的仓库；`config.skillDirs` 里的裸 skill 目录 |
| DSH 目录 | `ctx.skills.list()` 已发现的技能；没进路由的标「未纳入路由」 |

## 导入 skill

面板里点「导入 skill」：选来源（从 DSH 已发现的技能里选，或填路径）→ 检查 → 填使用场景 → 确认导入。

它调用仓库的 `scripts/import-skill.ps1`（命令行和面板同一套逻辑）：复制内容、写 `PROVENANCE.md`、加 `INDEX.md` 和 `INSTALL.md` 行、跑自检。勾选「同时复制到 ~/.dsh/skills」还会让 DSH 直接发现这个 skill。

只导入允许你再分发的 skill。

## 改触发词

每个本仓库/其它库的技能卡片上有「改场景」：改触发场景、一句话、边界，保存后重写 `INDEX.md` 的行并跑 `sync-docs` + `verify`。DSH 目录里未纳入路由的技能，先在「导入 skill」里导入后才能改。

## 面板显示什么

| 区块 | 内容 |
|---|---|
| 顶部 | 仓库 开/关、全局路由 开/关、刷新 |
| 摘要 | skill 数（路由 / DSH 目录 / 其它库）、项目数、仓库路径 |
| 健康 | INDEX 覆盖所有 skill 目录；每个 SKILL.md 存在；每个项目有 INDEX.md；记忆不落后于项目 |
| 技能 | 来源筛选 + 卡片（触发词、版本、行数、来源标签）；可改触发词 |
| 项目记忆 | 每个项目的状态、下一步 3 条、文件列表；点文件名预览内容 |
| 预览 | 被点开的文件的原文 |
| 导入 skill | 来源、检查、场景、确认 |

记忆新鲜度读 `memory-bank/.local.json`（本机路径映射，不随仓库发布）；没有映射的项目按「不早于」处理显示 `FRESH`。

## 限制

- 面板按会话显示，不是全局常驻。
- 数据是每次打开的即时快照，没有文件监听；点「刷新」重取。
- 每次 `/ymn` 调用会在对话里留一行命令记录（命令通道的固有行为）。
- 导入/改触发词依赖仓库里的 PowerShell 脚本（Windows；其他平台需 `pwsh`）。
- 只在 DSH Web 端加载（`platform: web`）。
- 命令返回的是文本 JSON，超大仓库需要自己控制返回体积。
