import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 2048           # vẽ ở 2048 rồi thu về 1024 cho nét mịn
CX, CY, R = S / 2, 860, 560
SPIN, TILT = 0.55, 0.38

def grad_x(stops, w, h):
    xs = np.linspace(0, 1, w)
    out = np.zeros((h, w, 3), dtype=np.float32)
    for c in range(3):
        out[:, :, c] = np.interp(xs, [s[0] for s in stops], [s[1][c] for s in stops])[None, :]
    return out

def project(la, lo):
    x = math.cos(la) * math.sin(lo + SPIN)
    y = math.sin(la)
    z = math.cos(la) * math.cos(lo + SPIN)
    y2 = y * math.cos(TILT) - z * math.sin(TILT)
    z2 = y * math.sin(TILT) + z * math.cos(TILT)
    return CX + x * R, CY - y2 * R, z2

def draw_curve(front, back, pts, wf, wb):
    for (x0, y0, z0), (x1, y1, z1) in zip(pts, pts[1:]):
        z = (z0 + z1) / 2
        if z > 0:
            front.line([(x0, y0), (x1, y1)], fill=255, width=wf)
        else:
            back.line([(x0, y0), (x1, y1)], fill=255, width=wb)

def render(variant):
    # nền
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    d = np.sqrt(((xx - S / 2) / S) ** 2 + ((yy - S * 0.42) / S) ** 2)
    if variant == "light":
        inner, outer = np.array([46, 28, 104], np.float32), np.array([9, 7, 30], np.float32)
    elif variant == "dark":
        inner, outer = np.array([22, 14, 54], np.float32), np.array([3, 2, 12], np.float32)
    else:
        inner, outer = np.array([0, 0, 0], np.float32), np.array([0, 0, 0], np.float32)
    t = np.clip(d / 0.75, 0, 1)[..., None]
    bg = inner * (1 - t) + outer * t

    # các lớp mặt nạ
    front = Image.new("L", (S, S), 0); back = Image.new("L", (S, S), 0)
    fd, bd = ImageDraw.Draw(front), ImageDraw.Draw(back)
    for k in range(6):                                   # kinh tuyến
        lo = k * math.pi / 6 * 2 / 2
        pts = [project(math.radians(la), lo) for la in range(-90, 91, 3)]
        draw_curve(fd, bd, pts, 15, 9)
        pts = [project(math.radians(la), lo + math.pi) for la in range(-90, 91, 3)]
        draw_curve(fd, bd, pts, 15, 9)
    for la in (-60, -30, 0, 30, 60):                     # vĩ tuyến
        pts = [project(math.radians(la), math.radians(lo)) for lo in range(0, 361, 4)]
        draw_curve(fd, bd, pts, 15 if la == 0 else 12, 8)
    fd.ellipse([CX - R, CY - R, CX + R, CY + R], outline=255, width=20)   # viền cầu

    # đế chiếu và chùm sáng
    base = Image.new("L", (S, S), 0); bsd = ImageDraw.Draw(base)
    by = CY + R * 1.32
    for i in range(3):
        rx, ry = R * (0.62 + 0.3 * i), R * (0.10 + 0.045 * i)
        bsd.ellipse([CX - rx, by - ry, CX + rx, by + ry], outline=int(255 - i * 55), width=11)
    beam = Image.new("L", (S, S), 0)
    ImageDraw.Draw(beam).polygon([(CX - R * .6, by), (CX + R * .6, by), (CX + R * .95, CY + R * .5), (CX - R * .95, CY + R * .5)], fill=70)
    beam = beam.filter(ImageFilter.GaussianBlur(40))

    # điểm tâm trạng
    mx, my = CX + 0.42 * R, CY - 0.28 * R
    dotm = Image.new("L", (S, S), 0); dd = ImageDraw.Draw(dotm)
    dd.ellipse([mx - 52, my - 52, mx + 52, my + 52], fill=255)
    ring = Image.new("L", (S, S), 0)
    ImageDraw.Draw(ring).ellipse([mx - 110, my - 110, mx + 110, my + 110], outline=210, width=10)

    A = lambda im: np.asarray(im, np.float32)[..., None] / 255.0
    if variant == "tinted":
        col = np.ones((S, S, 3), np.float32) * 255
    else:
        col = grad_x([(0.0, (99, 102, 241)), (0.5, (217, 70, 239)), (1.0, (251, 146, 60))], S, S)
        col = np.roll(col, 0, axis=1)
        # chuyển gradient chạy trong phạm vi quả cầu
        xs = np.clip((np.arange(S) - (CX - R)) / (2 * R), 0, 1)
        for c in range(3):
            col[:, :, c] = np.interp(xs, [0, .5, 1], [(99, 217, 251)[c], (217, 70, 239)[0] * 0 + (217, 70, 239)[c] if False else (217, 70, 239)[c], (251, 146, 60)[c]])[None, :]
            col[:, :, c] = np.interp(xs, [0, .5, 1], [[99, 102, 241][c], [217, 70, 239][c], [251, 146, 60][c]])[None, :]

    lines = np.clip(A(front) + 0.38 * A(back) + A(base), 0, 1)
    glow_src = lines + 0.8 * A(dotm)
    glow = np.asarray(Image.fromarray((np.clip(glow_src[..., 0], 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(34)), np.float32)[..., None] / 255
    glow2 = np.asarray(Image.fromarray((np.clip(glow_src[..., 0], 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(90)), np.float32)[..., None] / 255

    out = bg.copy()
    out += col * (A(beam) * 0.5)
    out += col * glow * 0.85 + col * glow2 * 0.55
    out = out * (1 - lines * 0.9) + col * lines * 0.95 * 1.0 + (np.ones_like(col) * 255) * 0
    out = np.where(lines > 0.02, np.maximum(out, col * lines), out)
    out += np.array([255, 255, 255], np.float32) * (A(ring) * 0.55)
    wh = A(dotm)
    out = out * (1 - wh) + 255 * wh
    img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGB")
    if variant == "tinted":
        img = img.convert("L").convert("RGB")
    return img.resize((1024, 1024), Image.LANCZOS)

if __name__ == "__main__":
    for v, name in (("light", "icon-1024.png"), ("dark", "icon-1024-dark.png"), ("tinted", "icon-1024-tinted.png")):
        render(v).save(name)
        print("ok", name)
