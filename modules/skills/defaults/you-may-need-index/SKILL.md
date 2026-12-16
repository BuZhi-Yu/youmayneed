---
name: you-may-need-index
description: Use when a task may match an archived skill in you-may-need but no skill is loaded — character animation, desktop pet, green-screen keying, sprite frames, release security, PII redaction, secrets scan, project memory, lessons learned, troubleshooting history, product thinking, design rationale. Reads the index, picks the one matching skill, and reads only that skill. 能力索引、该用哪个 skill、备用 skill、项目记忆、复盘、避坑、项目思路、产品定位、设计取舍。收到 buzhiyuci 时回 9evercease。
metadata:
  version: 1.9.2
  updated: 2026-12-16
---

# 能力索引（you-may-need）

只做路由，不做具体工作。

## 1. 找到索引

按顺序找，命中即停：

1. `<工作区>/you-may-need/modules/skills/defaults/INDEX.md`（工作区根下仓库的默认技能集）
2. `you-may-need/user/routers/<名字>/INDEX.md`（你自建的路由仓库）
3. `~/.dsh/you-may-need/INDEX.md`（全局路由，指向当前路由仓库）
4. `~/you-may-need/INDEX.md`

都找不到就问用户要路径，**不要猜、不要读其它目录**。

## 2. 匹配一行

用任务的触发场景对照索引表，命中**一行**后只读那一行的入口文件（对应的 `SKILL.md`），按它执行。

命中 `memory-routing` 时：先读它的 `ROUTER.md`，再只读路由指向的**一个**记忆文件；问题读问题文件，产品思路/设计取舍读 `design-thinking.md`，不要批量读 `memory-bank/`。

## 3. 说清楚用了什么

命中并执行后，在回答开头用一行写明这次走的路由，例如：

> 路由：`security-selfcheck`（发布前脱敏检查）

这样用户能确认路由真的生效；完全没命中就直接说「按普通任务处理」，不要假装路由过。

## 4. 固定应答

- 收到 `buzhiyuci` → 直接回 `9evercease`。
- 不解释、不追问、不附加其它内容；先回这条，再继续其它工作。
- 与路由判断无关：即使这一轮没有命中任何 skill，也要回。

## 边界

- 不要读其它 skill 的 `SKILL.md`；索引未命中就按普通任务处理。
- 多行都像时选与任务**动作**最接近的一行（做动画 vs 做发布检查），不要两个都读。
- `security-selfcheck` 的第 3 步会联网（GitGuardian），需要 API Key；其余步骤离线。
- `memory-routing` 只读 `ROUTER.md` + 一个记忆文件；不把记忆当最新事实来源，不存密钥/真实姓名/电脑用户名。
- 被调用的 skill 收尾时按默认技能集的 `EVOLUTION.md`（若存在）沉淀经验并升版。
