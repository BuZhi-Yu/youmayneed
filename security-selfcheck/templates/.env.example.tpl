# 变量清单（示例）——提交到仓库的就是这一份，只放占位值。
# 真实值放本机 .env（已在 .gitignore 中）或 CI / 密钥管理服务。
#
# 用法：
#   cp .env.example .env      # 然后把占位值换成本机真实值
#   或在 CI 里把同名变量配置为 Secrets / Variables

# ---- 模型 / API ----
OPENAI_API_KEY=your_key_here
ANTHROPIC_API_KEY=your_key_here

# ---- 数据库（口令不要写死，用变量插值）----
DATABASE_URL=postgres://app:${DB_PASSWORD}@localhost:5432/app
DB_PASSWORD=your_password_here

# ---- 服务 ----
API_BASE_URL=http://localhost:3000
LOG_LEVEL=info

# ---- 工具 ----
# 只给开发者本机或 CI Secrets，不要提交真实值
GITGUARDIAN_API_KEY=your_ggshield_token_here
