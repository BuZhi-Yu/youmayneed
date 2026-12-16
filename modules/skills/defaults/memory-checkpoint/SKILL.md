---
name: memory-checkpoint
description: "上下文快满、即将被压缩或要换会话前，给当前项目的 memory-bank 做一次带 SHA256 校验和的本地快照，避免这轮排查结论丢失；也用于长任务阶段收尾留检查点。快照只写本地，不联网。上下文余量不足、备份记忆、记忆快照、换会话前保存。"
metadata:
  version: 0.1.2
  updated: 2026-12-16
---

# 记忆检查点（memory-checkpoint）

在「这轮对话可能保不住」之前，把项目记忆复制成一份带校验和的快照；同时提醒把还没落盘的结论先用 `add-memory.ps1` 写进去。

## 关键事实：快照 ≠ 记录

快照只保护**已经写进 `memory-bank/` 的东西**。对话里还没写下来的结论，快照里没有。
所以顺序永远是：**先记，再快照。**

## 什么时候用

- 上下文快满、即将被压缩、模型提示余量不足。
- 要换会话、换模型、重启客户端继续同一件事。
- 长任务的一个阶段刚结束，下一步风险较高（大改、批量重构）。
- 用户说「先存一下，别丢了」。

## 什么时候不要用

- 只是查记忆 → 用 `memory-routing`。
- 要跨机器或公开备份 → 用 `scripts/publish.ps1` + `scripts/upload-github.py`。
- 本轮没有任何未落盘结论 → 重点在记录，别只做快照。

## 工作流

1. **先把结论落盘**（这是真正防丢的一步）：

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-routing\scripts\add-memory.ps1 `
     -Project <slug> -Topic <topic> -Scene '<一句话场景>' `
     -Symptom '<症状>' -Cause '<根因>' -Fix '<做法1；做法2>' [-CreateProject]
   ```

2. **再做快照**：

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\memory-checkpoint\scripts\backup-memory.ps1
   ```

   只备份某个项目：`-Project my-project`；看已有快照：`-List`；改保留份数：`-Keep 20`。

3. **回报**：快照路径、文件数、字节数、当前保留几份。

## 上下文余量能自动判断吗

**skill 做不到。** skill 是被动文本，没有事件、也读不到 token 用量。真正能自动的是 DSH 插件——它可以用 `tokenMeter` 与 `session.requestContext().contextWindow` 算余量，或监听 `compaction/start`。

所以本 skill 的「自动」是协约式的：

- 能看到余量数字 → 低于 10% 时立刻执行上面的工作流；
- 看不到 → 在长任务的阶段边界、以及换会话前执行；
- 宁可多跑一次（纯本地、几秒钟），也别等被截断。

## 资源

| 用途 | 文件 |
|---|---|
| 快照脚本 | `scripts/backup-memory.ps1` |
| 记录入口 | `../memory-routing/scripts/add-memory.ps1` |
| 记忆结构 | `../memory-routing/SKILL.md` |

## 边界

- 只写本地，不联网；不参与 `publish-exclude.txt` 那套发布逻辑。
- 快照目录默认在插件根外（`<插件根父目录>\.backups\you-may-need`），不污染 git、不被自检扫描。
- 不替代 `publish.ps1`：快照是「防丢失」，发布是「备份到远端」。
- 保留份数默认 10，超出按时间删最旧的。

## 使用后进化（收尾必做）

- 任务结束时在 `LESSONS.md` 追加一条：项目、卡点、有效做法、通用性。
- 同一教训 ≥2 次且跨项目成立 → 并入本文件或 `references/` 对应小节，删掉 LESSONS 原条目，`metadata.version` +0.1、更新 `updated`。
- 只影响单个项目的留在 `LESSONS.md`；触发范围变了就同步 `../INDEX.md`。
- 协议见 `../EVOLUTION.md`：只收可复用步骤，不把单次项目细节写进本文件。
