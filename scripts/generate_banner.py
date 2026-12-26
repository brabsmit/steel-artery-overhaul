"""Generate workshop/preview.jpg (1280x720) purely from authentic in-game assets,
with subtle native-pixel-grid modifications directly to the train in bg_mainmenu.png
reflecting the overhaul's late-game train architecture:
  - Verdant Dome botanical glass car on the viaduct
  - Grand Observatory brass telescope dome
  - Cathedral of the Iron Rail twin spire & stained-glass rose window
  - Imperial Dynamo twin copper coils & subtle cyan arc on the power car
  - Subtle Leviathan IV electrification glow & insulator coils on the main locomotive
"""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

W, H = 1280, 720
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

bg_path = os.path.join(ROOT, "extracted", "resources", "graphics", "background", "bg_mainmenu.png")
logo_path = os.path.join(ROOT, "extracted", "resources", "logo.png")
font_bold = os.path.join(ROOT, "extracted", "resources", "fonts", "notosans-bold.ttf")


def modify_native_train(bg_native):
    """Apply subtle, native-pixel-aligned late-game architectural upgrades directly
    onto the 752x353 bg_mainmenu.png pixel art before nearest-neighbor scaling."""
    img = bg_native.copy().convert("RGBA")
    d = ImageDraw.Draw(img)

    # Palette sampled to harmonize seamlessly with bg_mainmenu.png
    OUTLINE = (24, 30, 48, 255)
    STEEL_DK = (48, 59, 80, 255)
    STEEL_MD = (74, 92, 114, 255)
    STEEL_LT = (112, 134, 152, 255)
    BRASS_DK = (138, 94, 36, 255)
    BRASS_MD = (196, 148, 62, 255)
    BRASS_LT = (238, 204, 112, 255)
    COPPER_DK = (128, 66, 36, 255)
    COPPER_LT = (194, 114, 62, 255)
    GLASS_DK = (82, 142, 174, 235)
    GLASS_LT = (148, 212, 232, 235)
    LEAF_DK = (36, 86, 52, 255)
    LEAF_MD = (58, 128, 66, 255)
    LEAF_LT = (96, 168, 86, 255)
    CYAN_GLOW = (118, 232, 255, 255)
    CYAN_CORE = (224, 252, 255, 255)

    # ------------------------------------------------------------------
    # 1. VERDANT DOME CAR on the viaduct (x=155..193, sitting on deck y=246)
    # ------------------------------------------------------------------
    vx1, vy_deck, vw, vh = 156, 245, 36, 24
    # Fill dome interior sky-glass arch
    d.pieslice([vx1, vy_deck - vh, vx1 + vw, vy_deck + vh], 180, 360, fill=GLASS_DK, outline=OUTLINE)
    d.pieslice([vx1 + 2, vy_deck - vh + 2, vx1 + vw - 2, vy_deck + vh - 2], 180, 360, fill=GLASS_LT)
    # Lush botanical trees inside the dome
    d.ellipse([vx1 + 5, vy_deck - 13, vx1 + 17, vy_deck - 1], fill=LEAF_DK)
    d.ellipse([vx1 + 12, vy_deck - 18, vx1 + 26, vy_deck - 2], fill=LEAF_MD)
    d.ellipse([vx1 + 20, vy_deck - 13, vx1 + 31, vy_deck - 1], fill=LEAF_DK)
    d.ellipse([vx1 + 14, vy_deck - 16, vx1 + 23, vy_deck - 7], fill=LEAF_LT)
    d.ellipse([vx1 + 7, vy_deck - 11, vx1 + 14, vy_deck - 5], fill=LEAF_MD)
    # Tiny golden fruit pixels
    for fx, fy in [(vx1 + 16, vy_deck - 12), (vx1 + 21, vy_deck - 9), (vx1 + 10, vy_deck - 8), (vx1 + 25, vy_deck - 7)]:
        d.point((fx, fy), fill=BRASS_LT)
    # Glass specular highlight + brass arch ribs + base sill
    d.arc([vx1, vy_deck - vh, vx1 + vw, vy_deck + vh], 180, 360, fill=OUTLINE, width=2)
    d.arc([vx1 + 1, vy_deck - vh + 1, vx1 + vw - 1, vy_deck + vh - 1], 180, 360, fill=BRASS_MD, width=1)
    for rx in (vx1 + 12, vx1 + 18, vx1 + 24):
        d.line([(rx, vy_deck - vh + 3), (rx, vy_deck - 1)], fill=BRASS_DK, width=1)
    # Base iron & brass planter beam flush with viaduct car deck
    d.rectangle([vx1 - 1, vy_deck - 3, vx1 + vw + 1, vy_deck + 2], fill=STEEL_DK, outline=OUTLINE)
    d.line([(vx1, vy_deck - 1), (vx1 + vw, vy_deck - 1)], fill=BRASS_MD, width=1)

    # ------------------------------------------------------------------
    # 2. GRAND OBSERVATORY DOME flush on the terracotta car roof (y=241)
    # ------------------------------------------------------------------
    ox, oy_base, ow, oh = 234, 241, 24, 14
    # Brass telescope barrel angled up-right out of the dome
    d.line([(ox + 15, oy_base - 8), (ox + 25, oy_base - 18)], fill=OUTLINE, width=5)
    d.line([(ox + 15, oy_base - 8), (ox + 24, oy_base - 17)], fill=BRASS_MD, width=3)
    d.line([(ox + 16, oy_base - 9), (ox + 23, oy_base - 16)], fill=BRASS_LT, width=1)
    d.point((ox + 25, oy_base - 18), fill=GLASS_LT)
    # Hemispherical slate-and-brass observatory dome seated flush into the roof
    d.pieslice([ox, oy_base - oh, ox + ow, oy_base + oh], 180, 360, fill=STEEL_MD, outline=OUTLINE)
    d.pieslice([ox + 2, oy_base - oh + 2, ox + ow - 6, oy_base + oh - 2], 185, 315, fill=STEEL_LT)
    d.arc([ox + 1, oy_base - oh + 1, ox + ow - 1, oy_base + oh - 1], 180, 360, fill=BRASS_MD, width=1)
    # Base drum collar flush with roof ridge
    d.rectangle([ox - 1, oy_base - 2, ox + ow + 1, oy_base + 3], fill=STEEL_DK, outline=OUTLINE)
    d.line([(ox, oy_base - 1), (ox + ow, oy_base - 1)], fill=BRASS_MD, width=1)

    # ------------------------------------------------------------------
    # 3. IMPERIAL DYNAMO COILS seated flush atop the twin boiler domes (y=229)
    # ------------------------------------------------------------------
    for cx in (293, 314):
        d.rectangle([cx - 3, 219, cx + 3, 229], fill=COPPER_DK, outline=OUTLINE)
        for cy in (221, 224, 227):
            d.line([(cx - 2, cy), (cx + 2, cy)], fill=COPPER_LT, width=1)
        # Glowing cyan orb cap
        d.rectangle([cx - 2, 215, cx + 2, 218], fill=CYAN_GLOW, outline=OUTLINE)
        d.point((cx, 216), fill=CYAN_CORE)
    # Crisp 1-pixel cyan electric arc bridging the twin coils
    arc_pts = [(296, 216), (300, 213), (304, 217), (308, 214), (311, 216)]
    for i in range(len(arc_pts) - 1):
        d.line([arc_pts[i], arc_pts[i + 1]], fill=CYAN_GLOW, width=1)
    for px, py in [(300, 214), (304, 216), (308, 214)]:
        d.point((px, py), fill=CYAN_CORE)
    # Subtle cyan dynamo window glow on the wheel car below
    for wx in (286, 297, 309):
        d.rectangle([wx, 234, wx + 2, 237], fill=CYAN_GLOW)
        d.point((wx + 1, 235), fill=CYAN_CORE)

    # ------------------------------------------------------------------
    # 4. CATHEDRAL OF THE IRON RAIL spire flush on gothic gable (y=203)
    # ------------------------------------------------------------------
    d.polygon([(359, 203), (364, 169), (369, 203)], fill=STEEL_DK, outline=OUTLINE)
    d.line([(363, 174), (362, 201)], fill=STEEL_LT, width=1)
    d.line([(364, 163), (364, 169)], fill=BRASS_LT, width=1)
    d.line([(362, 165), (366, 165)], fill=BRASS_MD, width=1)
    # Glowing stained-glass rose window on the gothic hall facade
    d.ellipse([361, 209, 367, 215], fill=OUTLINE)
    d.ellipse([362, 210, 366, 214], fill=(224, 170, 56, 255))
    d.point((364, 212), fill=(228, 78, 72, 255))
    d.point((363, 211), fill=CYAN_GLOW)
    d.point((365, 213), fill=CYAN_GLOW)

    # ------------------------------------------------------------------
    # 5. MAIN LOCOMOTIVE (RIGHT) — Subtle Leviathan IV Electrification & Copper Coils
    # ------------------------------------------------------------------
    # Twin compact copper insulator coils seated flush on the riveted iron shoulder collar
    for cx, cy_top in [(527, 74), (635, 74)]:
        d.rectangle([cx - 3, cy_top, cx + 3, cy_top + 11], fill=COPPER_DK, outline=OUTLINE)
        for ry in (cy_top + 2, cy_top + 5, cy_top + 8):
            d.line([(cx - 2, ry), (cx + 2, ry)], fill=COPPER_LT, width=1)
        d.rectangle([cx - 2, cy_top - 4, cx + 2, cy_top - 1], fill=CYAN_GLOW, outline=OUTLINE)
        d.point((cx, cy_top - 3), fill=CYAN_CORE)

    # Subtle electric cyan tint & glow inside the main central headlamp & coil tips
    halo = Image.new("RGBA", img.size, (0, 0, 0, 0))
    hd = ImageDraw.Draw(halo)
    hd.ellipse([562, 120, 602, 160], fill=(105, 232, 255, 78))
    hd.ellipse([520, 64, 535, 79], fill=(105, 232, 255, 75))
    hd.ellipse([627, 64, 642, 79], fill=(105, 232, 255, 75))
    hd.ellipse([285, 208, 322, 228], fill=(105, 232, 255, 68))
    # Subtle warm gold lantern light on the two front bow lanterns
    hd.ellipse([484, 206, 502, 224], fill=(255, 218, 120, 75))
    hd.ellipse([664, 206, 682, 224], fill=(255, 218, 120, 75))
    halo = halo.filter(ImageFilter.GaussianBlur(5))
    img = Image.alpha_composite(img, halo)

    return img


# 1. Load & subtly upgrade the native train art before crisp nearest-neighbor scaling
bg_native = Image.open(bg_path).convert("RGBA")
bg_upgraded = modify_native_train(bg_native)

bw, bh = bg_upgraded.size
scale = max(W / bw, H / bh)
nw, nh = int(round(bw * scale)), int(round(bh * scale))
bg_scaled = bg_upgraded.resize((nw, nh), Image.NEAREST)
left = max(0, nw - W)
top = max(0, (nh - H) // 2)
canvas = bg_scaled.crop((left, top, left + W, top + H)).convert("RGBA")

# 2. Subtle atmospheric gradient vignette behind title block and bottom ribbon
overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
od = ImageDraw.Draw(overlay)
for y in range(0, 410):
    for x in range(0, 810):
        dx = max(0.0, (x - 40) / 750.0)
        dy = max(0.0, (y - 20) / 370.0)
        dist = (dx * dx + dy * dy) ** 0.5
        if dist < 1.0:
            a = int(122 * ((1.0 - dist) ** 1.6))
            od.point((x, y), fill=(10, 18, 34, a))
for y in range(H - 115, H):
    t = (y - (H - 115)) / 115.0
    a = int(195 * (t ** 1.15))
    od.line([(0, y), (W, y)], fill=(12, 18, 30, a))
canvas = Image.alpha_composite(canvas, overlay)

# 3. Official pixel-art logo.png (nearest-neighbor scaled cleanly in upper-left sky)
logo = Image.open(logo_path).convert("RGBA")
lw, lh = logo.size
target_lw = 700
target_lh = int(round(lh * (target_lw / lw)))
logo_scaled = logo.resize((target_lw, target_lh), Image.NEAREST)

shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
logo_mask = logo_scaled.split()[3]
shadow_block = Image.new("RGBA", logo_scaled.size, (8, 12, 22, 185))
shadow.paste(shadow_block, (46, 38), logo_mask)
shadow = shadow.filter(ImageFilter.GaussianBlur(8))
canvas = Image.alpha_composite(canvas, shadow)
canvas.paste(logo_scaled, (42, 32), logo_scaled)

# 4. Ornate Imperial Overhaul Plaque directly under logo (matching logo.png palette)
draw = ImageDraw.Draw(canvas)
px1, py1, px2, py2 = 54, 32 + target_lh + 14, 730, 32 + target_lh + 114
draw.rectangle([px1 - 4, py1 - 4, px2 + 4, py2 + 4], fill=(16, 20, 34, 245))
draw.rectangle([px1 - 2, py1 - 2, px2 + 2, py2 + 2], fill=(244, 190, 68, 255))
draw.rectangle([px1 + 2, py1 + 2, px2 - 2, py2 - 2], fill=(150, 92, 24, 255))
draw.rectangle([px1 + 5, py1 + 5, px2 - 5, py2 - 5], fill=(112, 19, 41, 245))
for rx in (px1 + 12, px2 - 16):
    for ry in (py1 + 12, py2 - 16):
        draw.rectangle([rx, ry, rx + 4, ry + 4], fill=(248, 210, 96, 255))

f_title = ImageFont.truetype(font_bold, 34)
f_sub = ImageFont.truetype(font_bold, 18)
f_pill = ImageFont.truetype(font_bold, 16)

title_text = "GRAND RAIL-EMPIRE OVERHAUL"
tb = draw.textbbox((0, 0), title_text, font=f_title)
tx = (px1 + px2 - (tb[2] - tb[0])) // 2
ty = py1 + 14
draw.text((tx + 2, ty + 2), title_text, font=f_title, fill=(20, 8, 12, 255))
draw.text((tx, ty), title_text, font=f_title, fill=(252, 214, 102, 255))

sub_text = "COMMUNITY EDITION  v2.0  •  17-PHASE EXPANSION"
sb = draw.textbbox((0, 0), sub_text, font=f_sub)
sx = (px1 + px2 - (sb[2] - sb[0])) // 2
sy = py1 + 60
draw.text((sx + 1, sy + 1), sub_text, font=f_sub, fill=(18, 10, 14, 255))
draw.text((sx, sy), sub_text, font=f_sub, fill=(224, 236, 244, 255))

# 5. Bottom Feature Ribbon (brass-bordered navy pills with balanced margins)
pills = [
    "25 NEW BUILDINGS",
    "SOVEREIGN WONDER ENDGAME",
    "4 SEASONS & LIVE MARKETS",
    "CARRIAGE DISTRICTS",
    "FACTIONS & PROTOCOLS",
]
pill_pad_x = 13
pill_h = 36
pill_gap = 10
pill_widths = []
for p in pills:
    b = draw.textbbox((0, 0), p, font=f_pill)
    pill_widths.append((b[2] - b[0]) + pill_pad_x * 2)
total_pw = sum(pill_widths) + pill_gap * (len(pills) - 1)
cur_x = (W - total_pw) // 2
pill_y = H - 58

for p, pw in zip(pills, pill_widths):
    draw.rectangle([cur_x - 2, pill_y - 2, cur_x + pw + 2, pill_y + pill_h + 2], fill=(14, 18, 30, 240))
    draw.rectangle([cur_x, pill_y, cur_x + pw, pill_y + pill_h], fill=(226, 174, 62, 255))
    draw.rectangle([cur_x + 2, pill_y + 2, cur_x + pw - 2, pill_y + pill_h - 2], fill=(16, 52, 84, 240))
    b = draw.textbbox((0, 0), p, font=f_pill)
    tw_p = b[2] - b[0]
    th_p = b[3] - b[1]
    draw.text((cur_x + (pw - tw_p) // 2 + 1, pill_y + (pill_h - th_p) // 2 - 2 + 1), p, font=f_pill, fill=(10, 14, 24, 255))
    draw.text((cur_x + (pw - tw_p) // 2, pill_y + (pill_h - th_p) // 2 - 2), p, font=f_pill, fill=(248, 224, 144, 255))
    cur_x += pw + pill_gap

# Outer iron + burnished gold frame
draw.rectangle([0, 0, W - 1, H - 1], outline=(16, 20, 34, 255), width=4)
draw.rectangle([4, 4, W - 5, H - 5], outline=(232, 180, 66, 255), width=2)

out_jpg = os.path.join(ROOT, "workshop", "preview.jpg")
os.makedirs(os.path.dirname(out_jpg), exist_ok=True)
canvas.convert("RGB").save(out_jpg, "JPEG", quality=92, optimize=True)
print(f"Generated {out_jpg} ({os.path.getsize(out_jpg)} bytes)")
