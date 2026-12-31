"""Generate AirPing's 1024x1024 app icon (no external assets)."""
from PIL import Image, ImageDraw, ImageFilter
import math

S = 4  # supersample factor (work at 4096, downsample to 1024)
N = 1024 * S
CX = N // 2
CY = N // 2


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rounded_rect_mask(size, box, radius):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle(box, radius=radius, fill=255)
    return m


img = Image.new("RGBA", (N, N), (0, 0, 0, 255))
draw = ImageDraw.Draw(img)

# Vertical gradient background
top = (7, 19, 38)
bottom = (12, 62, 104)
pix = img.load()
for y in range(N):
    t = y / (N - 1)
    c = lerp(top, bottom, t)
    for x in range(N):
        pix[x, y] = (c[0], c[1], c[2], 255)
draw = ImageDraw.Draw(img)

# Soft radial glow behind the device
glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
for r, a in [(900, 46), (650, 60), (420, 70)]:
    gd.ellipse((CX - r, CY - r, CX + r, CY + r), fill=(60, 170, 235, a))
glow = glow.filter(ImageFilter.GaussianBlur(120))
img = Image.alpha_composite(img, glow)
draw = ImageDraw.Draw(img)

# Sonar rings
for i, r in enumerate([380, 520, 660, 800]):
    w = 20 - i * 2
    a = 120 - i * 26
    draw.ellipse((CX - r, CY - r, CX + r, CY + r), outline=(120, 205, 255, a), width=w)
    # small bold arcs on the ring for a radar feel
    draw.arc((CX - r, CY - r, CX + r, CY + r), start=-95 + i * 20, end=-60 + i * 20,
             fill=(190, 235, 255, min(255, a + 90)), width=w)

# Phone body
pw, ph = 360 * S, 660 * S
px0, py0 = CX - pw // 2, CY - ph // 2
draw.rounded_rectangle((px0, py0, px0 + pw, py0 + ph), radius=64 * S,
                       fill=(246, 250, 255, 255))

# Screen
pad = 22 * S
draw.rounded_rectangle((px0 + pad, py0 + pad + 12 * S, px0 + pw - pad, py0 + ph - pad),
                       radius=46 * S, fill=(9, 28, 50, 255))

# Screen gradient glow
scr = Image.new("RGBA", (N, N), (0, 0, 0, 0))
sd = ImageDraw.Draw(scr)
sd.ellipse((CX - 240 * S, CY - 150 * S, CX + 240 * S, CY + 330 * S),
           fill=(20, 120, 180, 110))
scr = scr.filter(ImageFilter.GaussianBlur(60 * S))
img = Image.alpha_composite(img, scr)
draw = ImageDraw.Draw(img)

# Location pin on the screen
pin_c = (CX, CY - 20 * S)
pr = 74 * S
draw.ellipse((pin_c[0] - pr, pin_c[1] - pr, pin_c[0] + pr, pin_c[1] + pr),
             fill=(52, 211, 153, 255))
draw.polygon([(pin_c[0] - 60 * S, pin_c[1] + 50 * S),
              (pin_c[0] + 60 * S, pin_c[1] + 50 * S),
              (pin_c[0], pin_c[1] + 150 * S)], fill=(52, 211, 153, 255))
draw.ellipse((pin_c[0] - 30 * S, pin_c[1] - 30 * S, pin_c[0] + 30 * S, pin_c[1] + 30 * S),
             fill=(9, 28, 50, 255))

# Small signal waves beside the pin
for k, r in enumerate([120 * S, 180 * S, 240 * S]):
    draw.arc((pin_c[0] - r, pin_c[1] - r, pin_c[0] + r, pin_c[1] + r),
             start=-70, end=-10, fill=(180, 235, 255, 200 - k * 45), width=12 * S)

# Speaker dots at bottom of phone
draw.rounded_rectangle((CX - 28 * S, py0 + ph - 14 * S - 4 * S, CX + 28 * S, py0 + ph - 14 * S),
                       radius=3 * S, fill=(150, 170, 190, 255))

# Downsample
out = img.convert("RGB").resize((1024, 1024), Image.LANCZOS)
out.save(r"Z:\Workspaces\App\airping-ios\AirPing\Assets.xcassets\AppIcon.appiconset\AppIcon-1024.png", "PNG")
print("icon written")
