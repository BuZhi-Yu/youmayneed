---
name: security-selfcheck
description: Release/publish security gate. Use before shipping or committing, or when code handles API keys. Enforces keys via env, scans for real names, personal emails, computer usernames, home paths and real-person test data, then runs GitGuardian secrets detection. 发布前脱敏检查、泄露检查、密钥检查。
metadata:
  version: 1.1.3
  updated: 2026-12-06
---

# 安全自检 · 发布前脱敏

三步闸门：env 密钥纪律 → 脱敏扫描 → GitGuardian。人只做确认与轮换。

## 边界

- 第 1、2 步纯离线不上传；只有第 3 步联网。
- 扫描器只读文件；证据一律打码，不要开 `--show-secrets` 或把密钥贴进对话。
- 发现真实密钥：**先吊销/轮换，再改代码，再清 git 历史**。
- 误报用行内 `# security-selfcheck:ignore` 或 `.security-selfcheck.json` 放行，不要删规则。

## 一键闸门

`$Skill` = 本 skill 目录。用下面的候选列表自动定位（归档在 `you-may-need` 时也能找到）：

```powershell
$cands = @('.\.dsh\skills\security-selfcheck', '.\you-may-need\security-selfcheck', "$env:USERPROFILE\.dsh\skills\security-selfcheck")
$Skill = @($cands | Where-Object { Test-Path "$_\scripts\release-gate.ps1" })[0]
if (-not $Skill) { throw "没找到 skill，试过：$($cands -join ', ')" }
$Skill = (Resolve-Path $Skill).Path
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$Skill\scripts\release-gate.ps1" `
  -ProjectPath . -Target .\dist -ReportPath .\release-check.md
```

退出码：0 PASS / 1 WARN / 2 BLOCK。

## 三步

1. **API Key 进 env**：`audit-env.ps1 -ProjectPath . -RequireGitGuardian`。查 `.gitignore`、残留 `.env`/私钥、`.env.example`、硬编码、CI Secrets。改法见 `references/api-key-hygiene.md`。
2. **发布前脱敏**：`scan-sources.ps1 -Path . -ShowPreview`（产物再扫一次 `-Path .\dist`）。查真名、私人邮箱、用户名/家目录、主机名、内网 IP、手机号、身份证、假数据、常见密钥、`.env` 误入。改法见 `references/redaction-rules.md`。
3. **GitGuardian**：`ggshield secret scan repo .`（或 `path --recursive .\dist`）。CI 复制 `templates/github-actions-gitguardian.yml`，Key 放 Secrets。详见 `references/gitguardian.md`。

## 报告怎么回话

逐条给「文件:行 → 问题 → 打码证据 → 怎么改」；涉及真实密钥先说吊销。只跑了离线部分就明说 GitGuardian 未跑，别把「没扫」当「没问题」。

## 使用后进化（收尾必做）

- 任务结束时在 `LESSONS.md` 追加一条：项目、卡点、有效做法、通用性。
- 同一教训 ≥2 次且跨项目成立 → 并入本文件对应小节，删掉 LESSONS 原条目，`metadata.version` +0.1、更新 `updated`。
- 只影响单个项目的留在 `LESSONS.md`；触发范围变了就同步 `../INDEX.md`。
- 协议见 `../EVOLUTION.md`：只收可复用步骤，`SKILL.md` 不为个案加规则。

## 资源

| 用途 | 文件 |
|---|---|
| 脱敏扫描器 | `scripts/scan-sources.ps1` |
| API Key 纪律检查 | `scripts/audit-env.ps1` |
| 一键闸门 + 报告 | `scripts/release-gate.ps1` |
| 密钥做法与泄露处置 | `references/api-key-hygiene.md` |
| 查什么/占位数据/误报 | `references/redaction-rules.md` |
| ggshield 命令与 CI | `references/gitguardian.md` |
| 模板与忽略规则 | `templates/`、`assets/gitignore-snippet.txt` |
| 自检 | `_selftest/run-selftest.ps1` |

## 限制

- 离线规则只覆盖常见格式；截图里的文字读不出，需人眼检查。
- 没装 git/ggshield 时相关检查标 skipped，不假装通过。
