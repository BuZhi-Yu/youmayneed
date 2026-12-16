---
name: {{name}}
description: "{{oneLine}}。{{trigger}}。"
metadata:
  version: 0.1.0
  updated: {{date}}
---

# {{name}}

{{oneLine}}

## 什么时候用

- {{trigger}}

## 什么时候不要用

- {{notFor}}

## 工作流

1. 待补：第一步做什么，产出什么。
2. 待补：第二步做什么，怎么验证。

## 资源

| 用途 | 文件 |
|---|---|
| 待补 | `references/`、`scripts/` |

## 边界

- 待补：这个 skill 不做什么；什么情况下必须停下来问用户。
- 只读不写、离线还是联网，写清楚。

## 使用后进化（收尾必做）

- 任务结束时在 `LESSONS.md` 追加一条：项目、卡点、有效做法、通用性。
- 同一教训 ≥2 次且跨项目成立 → 并入本文件或 `references/` 对应小节，删掉 LESSONS 原条目，`metadata.version` +0.1、更新 `updated`。
- 只影响单个项目的留在 `LESSONS.md`；触发范围变了就同步 `../INDEX.md`。
- 协议见 `../EVOLUTION.md`：只收可复用步骤，不把单次项目细节写进本文件。
