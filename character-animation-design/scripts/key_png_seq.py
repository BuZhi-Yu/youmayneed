"""绿幕视频 -> PNG 序列帧。默认透明底 RGBA；--solid-bg 可输出不透明纯色底。
用法:
  python key_png_seq.py <input.mp4> <bg_hex> <out_dir> [size]
  python key_png_seq.py <input.mp4> <bg_hex> <out_dir> --solid-bg FFFFFF [size]
输出: <out_dir>/frame_0001.png ...，文件名按帧号零填充 4 位。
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
    """v2 色键：RGB 距离键控 + 强去绿溢色 + 强绿抠透 + alpha 1px 腐蚀。"""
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
    solid = None
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if '--solid-bg' in sys.argv:
        solid = hex_rgb(sys.argv[sys.argv.index('--solid-bg') + 1])
    src, bg_hex, out_dir = args[0], args[1], args[2]
    size = int(args[3]) if len(args) > 3 else 480
    bg = hex_rgb(bg_hex)

    tmp = tempfile.mkdtemp(prefix='petpng_')
    raw_dir = os.path.join(tmp, 'raw')
    os.makedirs(raw_dir)
    subprocess.run([get_ffmpeg(), '-y', '-i', src, '-vf', f'scale={size}:{size}',
                    '-pix_fmt', 'rgba', '-f', 'image2',
                    os.path.join(raw_dir, '%04d.png')], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    frames = sorted(os.listdir(raw_dir))
    os.makedirs(out_dir, exist_ok=True)
    for i, fn in enumerate(frames, start=1):
        im = key_frame(Image.open(os.path.join(raw_dir, fn)), bg)
        if solid is not None:
            base = Image.new('RGBA', im.size, solid + (255,))
            base.alpha_composite(im)
            im = base.convert('RGB')
        im.save(os.path.join(out_dir, f'frame_{i:04d}.png'))
    shutil.rmtree(tmp, ignore_errors=True)
    print('saved', out_dir, len(frames), 'frames',
          'solid=' + str(solid) if solid else 'transparent')

if __name__ == '__main__':
    main()
