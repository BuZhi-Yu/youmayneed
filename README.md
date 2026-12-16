# you-may-need 插件框架

DSH 插件：一个**以插件为根本的框架**，功能按模块划分、可单独开关；自带一套默认技能集，用户数据集中放在 `user/`。

## 结构

```
you-may-need/
├── package.json / cordis.patch.yml / index.js / client.js / icon.svg
├── core/                     框架核心：状态、配置、Markdown 解析、技能目录
├── modules/
│   ├── skills/               技能仓库模块
│   │   ├── index.js
│   │   └── defaults/         ← 默认技能集（当前 5 个 skill + INDEX.md）
│   ├── memory/               项目记忆模块
│   ├── health/               体检模块
│   └── settings/             设置模块（模块开关、路由仓库、全局路由）
├── locale/  docs/            文案与详情页
├── user/                     ← 用户数据（公开时整目录排除）
│   ├── memory-bank/          项目记忆
│   ├── route/                设计记录
│   └── routers/              用户自建的路由仓库
└── scripts/                  仓库维护脚本
```

## 模块与开关

| 模块 | 负责 | 默认 |
|---|---|---|
| skills | 路由表、默认技能集、DSH 技能目录、导入、改触发词、路由仓库构建器 | 开 |
| memory | 项目记忆（`user/memory-bank/`）、新鲜度、预览 | 开 |
| health | 四项一致性检查 | 开 |
| settings | 模块开关、路由仓库选择、全局路由 | 开（不可关） |

开关状态在 `~/.dsh/you-may-need-dashboard.json`（`modules` / `activeRouter` / `globalLink`）。停用的模块命令和面板区块都会隐藏。

## 装着用

1. DSH → **Plugins** → **Add plugin**，选本目录。
2. 新开会话，右侧栏的引导页里点 **you-may-need**，或点输入框旁的 `you-may-need` 按钮。
3. 面板默认显示默认技能集（只读）；在 **设置** 里开关模块、切换路由仓库；在 **路由仓库** 里用「新建路由仓库」把扫描到的技能搭配成自己的库。

首次使用或换数据目录：设环境变量 `YMN_USER_DIR`（默认 `<插件根>/user`）。

## 默认技能集

`modules/skills/defaults/` 里放着当前 5 个 skill（character-animation-design、security-selfcheck、memory-routing、memory-checkpoint、you-may-need-index）和 `INDEX.md`，只读；它是技能仓库模块的默认来源。想改触发词或加技能，用「新建路由仓库」把它复制成 `user/routers/<名字>/` 再改。

## 路由仓库构建器

在用户数据目录下生成一个自己的路由仓库：

1. 起名（kebab-case，如 `my-routes`）。
2. 扫描：DSH 技能目录 + 默认技能集 + 其它来源，全部列出。
3. 勾选技能，每个填「什么时候用 / 一句话 / 什么时候不要用」。
4. 生成 `user/routers/<slug>/INDEX.md`，并把选中的 skill 目录复制进去。
5. 生成后切为当前路由仓库（可再切回默认集）。

## 命令

```text
/ymn status                          汇总（按已启用模块）
/ymn skills scan                     扫描可用技能
/ymn skills import <JSON>            导入到当前路由仓库
/ymn skills set-trigger <JSON>       改触发词（当前路由仓库）
/ymn skills create-router <JSON>     用扫描结果新建路由仓库
/ymn skills probe <路径>             只读检查一个 skill
/ymn settings module <模块> on|off   模块开关
/ymn settings router <default|名字>  切换路由仓库
/ymn settings global on|off          全局路由（所有工作区生效）
/ymn open <相对路径>                  读 user/ 下的文件
```

## 用户数据

- 全部在 `user/`：`memory-bank/`（项目记忆）、`route/`（设计史）、`routers/`（自建路由仓库）。
- 默认技能集在模块里，属于框架，可以公开。
- 公开导出时不带 `user/`。
- 写入范围：`user/`、状态文件 `~/.dsh/you-may-need-dashboard.json`；安装 skill 时写 `~/.dsh/skills/<name>`；开启全局路由时写 `~/.dsh/skills/you-may-need-index` 并建 `~/.dsh/you-may-need` junction。

## 开发与维护

- 旧技能库的维护脚本在 `modules/skills/defaults/scripts/`（`verify.ps1`、`selfcheck.ps1` 等），以默认技能集为仓库根运行；公开导出用根 `scripts/export-public.ps1`。
- 改插件代码后：`node --check` 每个 JS 文件；再跑 `/ymn status` 冒烟。
