"""从绿幕视频首帧四角采样背景色，输出 hex 供抠像脚本使用。
用法: python sample_bg.py <input.mp4> [frame_index]
输出: 四个角平均后的背景 hex（如 41BE40）
"""
import os, sys, subprocess, tempfile, statistics
from PIL import Image

def get_ffmpeg():
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return os.environ.get("FFMPEG_PATH", "ffmpeg")

def main():
    src = sys.argv[1]
    idx = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    tmp = tempfile.mkdtemp(prefix="bgsample_")
    out = os.path.join(tmp, "f.png")
    subprocess.run([get_ffmpeg(), "-y", "-i", src, "-vf", f"select=eq(n\\,{idx})",
                    "-frames:v", "1", out], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    im = Image.open(out).convert("RGB")
    w, h = im.size
    s = max(4, min(w, h) // 32)
    corners = [(0, 0), (w - s, 0), (0, h - s), (w - s, h - s)]
    rs, gs, bs = [], [], []
    for x0, y0 in corners:
        for x in range(x0, x0 + s):
            for y in range(y0, y0 + s):
                r, g, b = im.getpixel((x, y))
                rs.append(r); gs.append(g); bs.append(b)
    r, g, b = round(statistics.mean(rs)), round(statistics.mean(gs)), round(statistics.mean(bs))
    print(f"{r:02X}{g:02X}{b:02X}")

if __name__ == "__main__":
    main()
