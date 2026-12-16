# skill 进化协议

> 位置：本目录是插件里的默认技能集（原技能仓库根）。下面写 `scripts/...`、`<skill>/...`、`INDEX.md` 的路径都相对本目录；用户数据（`memory-bank/`、`route/`、自建路由仓库）在插件根 `user/` 下。

目标：skill 随项目使用变准，但**不随使用变胖**。每个项目用一次，就多一条经验；只有反复成立的经验才配写进 `SKILL.md`。

## 四步循环

1. **记录**：任务收尾时，在 `<skill>/LESSONS.md` 追加一条（模板见下）。
2. **蒸馏**：同一教训出现 ≥2 次且跨项目成立 → 改进 `SKILL.md` 对应小节，删掉 LESSONS 里的原始条目。
3. **升版**：改 `SKILL.md` 后更新 frontmatter 的 `metadata.version`（语义化：加规则 +0.1，改结构 +1.0，改错字 +0.0.1）和 `metadata.updated`。
4. **同步索引**：触发范围变了（新增关键词、新场景、不再适用某场景）就改 `../INDEX.md` 对应行。

## LESSONS 条目模板

```markdown
## 2026-12-05 · <项目名> · <一句话场景>
- 卡点：<具体现象，含报错原文更好>
- 有效做法：<下次直接照做的那一步>
- 通用性：项目特定 / 可复用（出现第 2 次就升级进 SKILL.md）
```

## 蒸馏规则（防膨胀）

- **只收可复用步骤**：写成「下次遇到 X 就做 Y」，不写这次项目的过程叙述。
- **删过时条目**：被新规则覆盖的、环境已变的，蒸馏时直接删。
- **不超过 20 条 / 150 行**：超了先蒸馏，不准只追加。
- **`SKILL.md` 只增规则**：单个项目的一次性细节留在 LESSONS，不进 `SKILL.md`。
- **不删用户约束**：用户写死的边界（如「每批最多 2 条视频」）只能加严，不能为省事放宽。
- **不中途改**：任务进行中不改 `SKILL.md`，收尾且用户确认后再改，避免行为漂移。

## 每次升级后自检

- `SKILL.md` 仍能解析（frontmatter 的 `name` 与目录名一致）。
- 新增规则没有和已有规则冲突；冲突以新规则为准并删旧的。
- `INDEX.md` 的触发词仍能命中真实说法。
- 跑 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -Full`，必须全绿（上面能机器判定的部分它都查）。

## 新增 skill 时

- 用 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/new-skill.ps1` 起骨架：目录、`SKILL.md`、`LESSONS.md`、`INDEX.md` 一行、`INSTALL.md` 依赖一行都由它摆好。
- 版本从 `0.1.0` 起；`README.md` / `AGENTS.md` 的清单由 `scripts/sync-docs.ps1` 从 `INDEX.md` 生成，不要手抄。

## 项目记忆（memory-routing）

- 项目内的具体问题先留在 `user/memory-bank/<project>/`，**不按 skill 蒸馏**：同项目重复就合并，文件超长就按主题拆。
- 同一教训在**第二个项目**再次成立，才蒸馏进 `user/memory-bank/_general/`，并删掉项目里的重复叙述。
- `memory-routing/LESSONS.md` 只记「路由机制本身」的卡点（表结构、读取范围、链接失效），不记具体项目 bug。
- 改 `ROUTER.md` 触发词或项目结构后，跑 `memory-routing/scripts/verify.ps1`。
