# Git hooks 参考片段 — 复制到 <项目>/.git/hooks/pre-commit 或 pre-push（去掉 .sample）
# 需要先安装 ggshield 并认证：ggshield auth login
# 也可以直接交给 ggshield：ggshield install --mode local

#!/bin/sh
set -e

if ! command -v ggshield >/dev/null 2>&1; then
  echo "[security-selfcheck] 未安装 ggshield，跳过 GitGuardian 检查（建议安装）。" >&2
  exit 0
fi

# 提交前只扫暂存区变更；exit 1 表示发现密钥，提交被阻止
ggshield secret scan pre-commit
