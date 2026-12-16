"""绿幕视频 -> 透明底动态 WebP（本地 v2 色键 + libwebp_anim 编码保留 Alpha）。
用法: python key_webp.py <input.mp4> <bg_hex> <output.webp> [size] [quality]
注意: 动态 WebP 仅在 Chromium 内核浏览器等支持端播放；Windows 照片/资源管理器预览不动属正常现象。
"""
import os, sys, subprocess, shutil, math, tempfile
from PIL import Image, ImageFilter

def get_ffmpeg():
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return os.environ.get("FFMPEG_PATH", "ffmpeg")

def hex_rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

def key_frame(im, bg, t1=30.0, t2=75.0):
    im = im.convert('RGBA')
    px = im.load()
    br, bg_, bb = bg
    w, h = im.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            d = math.sqrt((r - br) ** 2 + (g - bg_) ** 2 + (b - bb) ** 2)
            if d <= t1:
                na = 0
            elif d >= t2:
                na = 255
            else:
                na = int((d - t1) / (t2 - t1) * 255)
            m = max(r, b)
            if g > m:
                g = m + 4
            if g > r + 15 and g > b + 15 and g < 170:
                na = 0
            px[x, y] = (r, g, b, na)
    a = im.getchannel('A').filter(ImageFilter.MinFilter(3))
    im.putalpha(a)
    return im

def main():
    src, bg_hex, out = sys.argv[1], sys.argv[2], sys.argv[3]
    size = int(sys.argv[4]) if len(sys.argv) > 4 else 480
    quality = int(sys.argv[5]) if len(sys.argv) > 5 else 75
    bg = hex_rgb(bg_hex)

    tmp = tempfile.mkdtemp(prefix='petkey_')
    raw_dir = os.path.join(tmp, 'raw')
    proc_dir = os.path.join(tmp, 'proc')
    os.makedirs(raw_dir); os.makedirs(proc_dir)

    subprocess.run([get_ffmpeg(), '-y', '-i', src, '-vf', f'scale={size}:{size}',
                    '-pix_fmt', 'rgba', '-f', 'image2',
                    os.path.join(raw_dir, '%04d.png')], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    frames = sorted(os.listdir(raw_dir))
    for fn in frames:
        key_frame(Image.open(os.path.join(raw_dir, fn)), bg).save(
            os.path.join(proc_dir, fn))

    subprocess.run([get_ffmpeg(), '-y', '-framerate', '24',
                    '-i', os.path.join(proc_dir, '%04d.png'),
                    '-c:v', 'libwebp_anim', '-lossless', '0', '-q:v', str(quality),
                    '-loop', '0', '-an', out], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shutil.rmtree(tmp, ignore_errors=True)
    print('saved', out, os.path.getsize(out) // 1024, 'KB,', len(frames), 'frames')

if __name__ == '__main__':
    main()
