# you-may-need 插件仓库

- 这是 DSH 插件框架；入口是根 `index.js`（Host）与 `client.js`（Client）。
- 默认技能集在 `modules/skills/defaults/`（5 个 skill + INDEX.md，只读）。
- 用户数据在 `user/`：`memory-bank/`、`route/`、`routers/`；**公开导出时整个 `user/` 排除**。
- 模块在 `modules/`（skills / memory / health / settings）；开关在 `~/.dsh/you-may-need-dashboard.json`。
- 改完插件代码：`node --check` 每个 JS；再跑 `/ymn status` 冒烟测试。
- 维护脚本在 `modules/skills/defaults/scripts/`（以默认技能集为仓库根）。
- 固定应答：用户发来 `buzhiyuci` 时直接回复 `9evercease`。
