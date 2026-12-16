"""Ada uygulama ikonu: gün batımında denizin üstünde yüzen 'ada' (notch kapsülü)."""
import math, sys, os
import cairo

S = 1024

def squircle(ctx, x, y, w, h, r):
    # Süper elips (n=5) — macOS ikon köşelerine yakın, kesintisiz eğri
    n = 5.0
    cx, cy, a, b = x + w / 2, y + h / 2, w / 2, h / 2
    ctx.new_path()
    steps = 720
    for i in range(steps + 1):
        t = 2 * math.pi * i / steps
        ct, st = math.cos(t), math.sin(t)
        px = cx + a * (abs(ct) ** (2 / n)) * (1 if ct >= 0 else -1)
        py = cy + b * (abs(st) ** (2 / n)) * (1 if st >= 0 else -1)
        if i == 0:
            ctx.move_to(px, py)
        else:
            ctx.line_to(px, py)
    ctx.close_path()

def capsule(ctx, cx, cy, w, h):
    r = h / 2
    ctx.new_path()
    ctx.arc(cx - w / 2 + r, cy, r, math.pi / 2, 3 * math.pi / 2)
    ctx.arc(cx + w / 2 - r, cy, r, -math.pi / 2, math.pi / 2)
    ctx.close_path()

def render(path):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
    ctx = cairo.Context(surf)

    pad = 100
    X, Y, W, H, R = pad, pad, S - 2 * pad, S - 2 * pad, 185
    horizon = Y + H * 0.60

    # Gölge
    for i in range(18, 0, -1):
        ctx.save()
        squircle(ctx, X, Y + 10 + i * 0.6, W, H, R)
        ctx.set_source_rgba(0, 0, 0, 0.018)
        ctx.fill()
        ctx.restore()

    squircle(ctx, X, Y, W, H, R)
    ctx.save()
    ctx.clip()

    # Gökyüzü: derin lacivertten mor ve pembeye
    sky = cairo.LinearGradient(0, Y, 0, horizon)
    sky.add_color_stop_rgb(0.0, 0.07, 0.08, 0.22)
    sky.add_color_stop_rgb(0.45, 0.24, 0.14, 0.45)
    sky.add_color_stop_rgb(0.80, 0.78, 0.30, 0.48)
    sky.add_color_stop_rgb(1.0, 1.00, 0.55, 0.42)
    ctx.set_source(sky)
    ctx.rectangle(X, Y, W, horizon - Y)
    ctx.fill()

    # Yıldızlar
    import random
    random.seed(7)
    for _ in range(38):
        sx = X + random.random() * W
        sy = Y + random.random() * (horizon - Y) * 0.55
        sr = random.choice([1.4, 1.8, 2.4, 3.0])
        ctx.arc(sx, sy, sr, 0, 2 * math.pi)
        ctx.set_source_rgba(1, 1, 1, 0.25 + random.random() * 0.5)
        ctx.fill()

    # Güneş parıltısı (ufukta, adanın arkasında)
    cx = S / 2
    glow = cairo.RadialGradient(cx, horizon - 20, 0, cx, horizon - 20, 360)
    glow.add_color_stop_rgba(0.0, 1.0, 0.86, 0.55, 0.95)
    glow.add_color_stop_rgba(0.25, 1.0, 0.62, 0.40, 0.65)
    glow.add_color_stop_rgba(1.0, 1.0, 0.45, 0.45, 0.0)
    ctx.set_source(glow)
    ctx.rectangle(X, Y, W, horizon - Y)
    ctx.fill()

    # Güneş diski
    sun = cairo.LinearGradient(0, horizon - 190, 0, horizon)
    sun.add_color_stop_rgb(0, 1.0, 0.93, 0.66)
    sun.add_color_stop_rgb(1, 1.0, 0.56, 0.36)
    ctx.arc(cx, horizon, 170, math.pi, 2 * math.pi)
    ctx.set_source(sun)
    ctx.fill()

    # Deniz
    sea = cairo.LinearGradient(0, horizon, 0, Y + H)
    sea.add_color_stop_rgb(0.0, 0.36, 0.16, 0.42)
    sea.add_color_stop_rgb(0.5, 0.14, 0.10, 0.34)
    sea.add_color_stop_rgb(1.0, 0.05, 0.06, 0.18)
    ctx.set_source(sea)
    ctx.rectangle(X, horizon, W, Y + H - horizon)
    ctx.fill()

    # Dalga çizgileri
    ctx.set_line_width(5)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for row, (off, a) in enumerate([(70, 0.20), (150, 0.14), (230, 0.10)]):
        y0 = horizon + off
        ctx.new_path()
        x = X - 20
        ctx.move_to(x, y0)
        while x < X + W + 20:
            ctx.curve_to(x + 30, y0 - 12, x + 60, y0 - 12, x + 90, y0)
            ctx.curve_to(x + 120, y0 + 12, x + 150, y0 + 12, x + 180, y0)
            x += 180
        ctx.set_source_rgba(1, 1, 1, a)
        ctx.stroke()

    # ADA: ufukta yüzen notch kapsülü
    iw, ih = 470, 150
    icy = horizon - 6
    # yansıma
    ctx.save()
    capsule(ctx, cx, icy + ih * 0.95, iw * 0.96, ih * 0.55)
    refl = cairo.LinearGradient(0, icy + ih * 0.7, 0, icy + ih * 1.25)
    refl.add_color_stop_rgba(0, 0, 0, 0, 0.55)
    refl.add_color_stop_rgba(1, 0, 0, 0, 0.0)
    ctx.set_source(refl)
    ctx.fill()
    ctx.restore()

    # Güneşin denizdeki yansıması: yatay ışık çizgileri
    for i in range(8):
        ly = horizon + 96 + i * 22
        lw = 250 - i * 26
        alpha = 0.75 - i * 0.08
        capsule(ctx, cx, ly, max(lw, 40), 7)
        ctx.set_source_rgba(1.0, 0.76, 0.52, max(alpha, 0.12))
        ctx.fill()

    # kapsül gölgesi / parlaması
    for i in range(14, 0, -1):
        capsule(ctx, cx, icy + 6, iw + i * 6, ih + i * 6)
        ctx.set_source_rgba(0, 0, 0, 0.025)
        ctx.fill()

    capsule(ctx, cx, icy, iw, ih)
    body = cairo.LinearGradient(0, icy - ih / 2, 0, icy + ih / 2)
    body.add_color_stop_rgb(0, 0.10, 0.10, 0.12)
    body.add_color_stop_rgb(0.5, 0.02, 0.02, 0.03)
    body.add_color_stop_rgb(1, 0.0, 0.0, 0.0)
    ctx.set_source(body)
    ctx.fill_preserve()
    rim = cairo.LinearGradient(0, icy - ih / 2, 0, icy + ih / 2)
    rim.add_color_stop_rgba(0, 1, 1, 1, 0.28)
    rim.add_color_stop_rgba(0.5, 1, 1, 1, 0.04)
    rim.add_color_stop_rgba(1, 1, 0.7, 0.5, 0.22)
    ctx.set_source(rim)
    ctx.set_line_width(4)
    ctx.stroke()

    # Kapsül içi: solda kapak (gradient kare), sağda ekolayzer
    art = 86
    ax, ay = cx - iw / 2 + 34, icy - art / 2
    squircle(ctx, ax, ay, art, art, 24)
    ag = cairo.LinearGradient(ax, ay, ax + art, ay + art)
    ag.add_color_stop_rgb(0, 1.0, 0.62, 0.38)
    ag.add_color_stop_rgb(1, 0.85, 0.25, 0.60)
    ctx.set_source(ag)
    ctx.fill()

    bars = [0.45, 0.85, 0.6, 1.0, 0.5]
    bw, gap = 14, 12
    bx = cx + iw / 2 - 40 - len(bars) * (bw + gap) + gap
    for i, hgt in enumerate(bars):
        bh = 78 * hgt
        capsule_h = bh
        ctx.new_path()
        x0 = bx + i * (bw + gap)
        r = bw / 2
        ctx.arc(x0 + r, icy - capsule_h / 2 + r, r, math.pi, 2 * math.pi)
        ctx.arc(x0 + r, icy + capsule_h / 2 - r, r, 0, math.pi)
        ctx.close_path()
        eg = cairo.LinearGradient(0, icy - 40, 0, icy + 40)
        eg.add_color_stop_rgb(0, 0.55, 1.0, 0.75)
        eg.add_color_stop_rgb(1, 0.20, 0.80, 0.60)
        ctx.set_source(eg)
        ctx.fill()

    # Üst parlama (cam hissi)
    squircle(ctx, X, Y, W, H, R)
    gloss = cairo.LinearGradient(0, Y, 0, Y + H * 0.5)
    gloss.add_color_stop_rgba(0, 1, 1, 1, 0.10)
    gloss.add_color_stop_rgba(1, 1, 1, 1, 0.0)
    ctx.set_source(gloss)
    ctx.fill()

    ctx.restore()

    # İnce kenar
    squircle(ctx, X + 1, Y + 1, W - 2, H - 2, R)
    ctx.set_source_rgba(1, 1, 1, 0.10)
    ctx.set_line_width(2)
    ctx.stroke()

    surf.write_to_png(path)

if __name__ == "__main__":
    out = sys.argv[1]
    render(out)
