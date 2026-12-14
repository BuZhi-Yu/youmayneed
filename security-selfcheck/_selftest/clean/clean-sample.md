# 干净样例：发布前扫描应当零命中（用于验证误报）
# 这里只允许出现占位符与示例域。

## 配置
OPENAI_API_KEY=${OPENAI_API_KEY}
DATABASE_URL=postgres://app:${DB_PASSWORD}@db$(host):5432/app
API_BASE=https://api.example.com/v1
SUPPORT_EMAIL=noreply@example.com
ADMIN_EMAIL=admin@example.org
CALLBACK=https://example.com/hooks/release

## 文档
发布流程见 [README](./README.md)。密钥由运维注入，仓库内不含真实密钥。
示例账号：user@example.com，示例电话 13800000000（占位）。
本机路径示例：C:\Users\<user>\project 或 /home/<user>/project。
内网示例地址使用 192.0.2.10（RFC 5737 保留段）。

## 代码
```js
const key = process.env.OPENAI_API_KEY
const pwd = os.environ['DB_PASSWORD']
if (!key) throw new Error('OPENAI_API_KEY is required')
```
