# 自检样例（全部为合成假数据，仅用于验证 scanner 命中率）

# --- 应命中：各类密钥 ---
AWS_ACCESS_KEY_ID=AKIAQY3ZK7M2P4RSTUVW  # security-selfcheck:ignore（合成值，自检用）
github: ghp_AbCdEf0123456789AbCdEf0123456789abcd
gitlab: glpat-AbCdEf0123456789wxyz
openai: sk-proj-AbCdEf0123456789AbCdEf0123456789
anthropic: sk-ant-api03-AbCdEf0123456789AbCdEf
google: AIzaSyA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q
slack: xoxb-1234567890-AbCdEfGhIjKl
stripe_live: sk_live_AbCdEf0123456789AbCd
hf: hf_AbCdEf0123456789AbCdEf0123456789
sendgrid: SG.AbCdEf0123456789.AbCdEf0123456789AbCd
npm: npm_AbCdEf0123456789AbCdEf0123456789AbCd
jwt: eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dBjftJeZ4CVPmB92K27uhbUJU1p1r_wW1gFWFOEjXk
db: postgres://admin:Xk9pQ2mN4rT7@db.example.com:5432/app
api_key = "9f8e7d6c5b4a3210"
DB_PASSWORD=Sup3rS3cretValue

# --- 应命中：真人信息 ---
联系人：欧阳娜娜
email: zhangxiaoming1993@gmail.com
电话 13912345678
身份证 11010519491231002X
home: C:\Users\wangxiaoming\dev\project
hostname = DESKTOP-Q7X2M9K
服务器 192.168.31.24

# --- 应放行：占位符/示例值 ---
OPENAI_API_KEY=your_api_key_here
api_key = "placeholder"
email: someone@example.com
webhook: https://example.com/callback
password = "changeme123"
home: C:\Users\<user>\dev
path: /home/user/project
support: norfply@example.org
phone: 138xxxx0000

# 行内抑制
token = "ghp_AbCdEf0123456789AbCdEf0123456789abcd"  # security-selfcheck:ignore

# --- 本机路径 ---
工具路径：C:\Tools\my-project\bin\app.exe
# --- 本机路径（扫描时临时替换为真实用户名）---
__REAL_HOME_PATH__
