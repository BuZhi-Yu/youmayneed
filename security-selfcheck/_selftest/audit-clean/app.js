// 干净示例：密钥一律从环境变量读取
const key = process.env.OPENAI_API_KEY
if (!key) throw new Error('OPENAI_API_KEY is required')
module.exports = { key }
