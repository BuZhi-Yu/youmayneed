# 绿幕抠像与编码参考

本地 ffmpeg + Pillow 色键管线；不依赖云端抠像服务。

## 目录

1. 依赖与环境
2. 脚本用法
3. 色键参数与调优
4. 校验清单
5. 兜底方案：不透明纯色底
6. 已知死路（实测不可用）
7. 常见问题

## 1. 依赖与环境

- Python 包：`Pillow`、`imageio-ffmpeg`（提供 ffmpeg 二进制）。
- ffmpeg 路径由脚本内 `imageio_ffmpeg.get_ffmpeg_exe()` 自动解析；未装 imageio-ffmpeg 时回退环境变量 `FFMPEG_PATH` 或系统 `ffmpeg`。
- 仅处理绿幕（纯平绿背景）；蓝幕 / 其他颜色需改背景色采样与距离阈值。

## 2. 脚本用法

### 采样背景色（先做这步）

```bash
python scripts/sample_bg.py <input.mp4> [frame_index]
# 输出 hex，如 41BE40；不同片段背景绿有偏差，逐片采样
```

### 导出透明 PNG 序列帧

```bash
python scripts/key_png_seq.py <input.mp4> <bg_hex> <out_dir> [size]
# size 默认 480；输出 <out_dir>/frame_XXXX.png，RGBA 透明底
```

### 导出透明动态 WebP

```bash
python scripts/key_webp.py <input.mp4> <bg_hex> <output.webp> [size] [quality]
# size 默认 480，quality 默认 75；libwebp_anim 编码并保留 Alpha、循环播放
```

## 3. 色键参数与调优

脚本内 `key_frame(im, bg, t1=30.0, t2=75.0)`：

- 像素到背景色的 RGB 距离 `d`：`d ≤ t1` 抠透（alpha=0），`d ≥ t2` 保留（alpha=255），中间线性渐变。
- 去绿溢色：绿通道压到 `max(红, 蓝) + 4`；偏绿但主体为浅色时不要把余量调太大，避免发白。
- 强绿残留（绿明显高于红/蓝且明度偏低）直接抠透。
- alpha 用 `MinFilter(3)` 腐蚀 1px，去掉紧贴轮廓的绿边；需要更干净边缘可加大腐蚀，但会损失细发丝。
- **浅色衣袍风险**：高相似度 chromakey 会把米白/浅灰衣袍一起抠穿；本管线用 RGB 距离 + 保守阈值，发现衣袍被抠穿时先调低 `t1`，再收紧强绿判定。

## 4. 校验清单

抽样第 1 / 中段 / 末段帧：

- 四角 `alpha = 0`；主体中心 `alpha = 255`。
- 扫描强绿像素（`g > r+15 且 g > b+15 且 g < 170`）计数为 0。
- 合成到灰色底与白色底各目检一次：轮廓无绿边、无半透明绿雾；衣袍、毛发颜色正常。

## 5. 兜底方案：不透明纯色底

透明底边缘实在去不干净、且目标引擎只吃不透明图时，输出纯色底 RGB（无 alpha）：

```bash
python scripts/key_png_seq.py <input.mp4> <bg_hex> <out_dir> --solid-bg FFFFFF [size]
```

`--solid-bg` 后跟 hex（FFFFFF 为白）；帧为 RGB 三通道，不保留透明通道。

## 6. 已知死路（实测不可用，不要重复尝试）

- 云端 MediaKit 绿幕 / 人像视频抠像：不移除绿幕，只回 h264 MP4，无 Alpha 通道；`--format WEBM/MOV` 不生效。
- 本地 `libvpx-vp9` / `libvpx`(VP8) 编码：输出 `yuv420p`，丢弃 Alpha，得不到透明 WebM。
- Pillow 直接保存动态 WebP：丢 Alpha 通道；动态 WebP 必须走 ffmpeg `libwebp_anim`。
- 透明 WebM 在本地编码链路与云端抠像两侧均不可得。
- Windows 照片 / 资源管理器预览不解码动态 WebP；动效验证用 Edge / Chrome 打开。

## 7. 常见问题

- **轮廓一圈绿边**：提高去溢色力度；alpha 腐蚀从 1px 加到 2px；复查背景 hex 是否采样偏色。
- **浅色衣袍被抠出洞**：调低 `t1`；放宽强绿判定；确认背景绿采样没把衣袍色算进去。
- **尾部/下摆残留一线淡绿**：多为原片半透明边缘；目检不明显可保留，明显时在该片段单独收紧阈值。
- **序列帧体积过大**：PNG 为无损格式；引擎支持时可改 WebP 帧或后续合成精灵图集。
