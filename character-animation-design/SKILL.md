---
name: character-animation-design
description: "为已定版虚拟角色 / IP 制作桌面宠物或表情包状态动画：生成纯平绿幕锚点图，按状态做图生视频动作（待机、行走、坐下、站起、爬墙、睡觉、招手、害羞等），本地色键抠除绿幕，导出透明 PNG 序列帧或动态 WebP。当用户需要把角色拆成可循环播放的逐帧动画、抠绿幕背景、导出精灵帧序列、或建立角色状态动画资产目录时使用。"
metadata:
  version: 1.0.0
  updated: 2026-12-05
---

# Character Animation Design

把一个定版角色做成分状态的可播放动画集：锚点绿幕图 → 状态视频 → 抠像 → 序列帧 / 动态 WebP 落盘。

## 工作流导航

1. **全流程规则**（身份锁定、状态命名、视频分批、估额确认、目录约定、交付校验）：先读 [references/workflow.md](references/workflow.md)。
2. **抠像与编码**（脚本用法、阈值调优、校验清单、白底兜底、已知不可用链路、排错）：见 [references/keying.md](references/keying.md)。

## 快速路径

- 角色外观以定版设定稿为准，不临场改设定；所有视频用同一张绿幕全身锚点图作身份参考。
- 视频生成每批最多 2 条；先 `video_token_compute` 估额，用户封闭式确认后再生成；云端临时链接及时另存本地 raw 缓存。
- 抠像三步：采样背景 hex → 跑 `key_png_seq.py`（序列帧）或 `key_webp.py`（动态 WebP）→ 按校验清单抽样复核。

## 脚本一览

| 脚本 | 作用 |
|---|---|
| `scripts/sample_bg.py` | 从视频首帧四角采样背景色，输出 hex |
| `scripts/key_png_seq.py` | 绿幕 MP4 → 透明 PNG 序列帧（`--solid-bg` 可出不透明纯色底） |
| `scripts/key_webp.py` | 绿幕 MP4 → 透明循环动态 WebP |

脚本参数与阈值调优细节见 keying.md；新增状态动作前对照 workflow.md 的命名与批次规则。

## 使用后进化（收尾必做）

- 任务结束时在 `LESSONS.md` 追加一条：项目、卡点、有效做法、通用性。
- 同一教训 ≥2 次且跨项目成立 → 并入本文件或 `references/` 对应小节，删掉 LESSONS 原条目，`metadata.version` +0.1、更新 `updated`。
- 只影响单个项目的留在 `LESSONS.md`；触发范围变了就同步 `../INDEX.md`。
- 协议见 `../EVOLUTION.md`：只收可复用步骤，不把单次项目细节写进本文件。
