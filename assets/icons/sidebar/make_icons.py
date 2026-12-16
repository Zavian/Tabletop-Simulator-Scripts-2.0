"""Sidebar tab icons for the Cast and Notes tabs: flat gold glyphs matching
the garden's book tab (Icons8 id 38390, colour f2cf74). Run: python make_icons.py"""
from pathlib import Path
from PIL import Image, ImageDraw

GOLD = (0xF2, 0xCF, 0x74, 255)
S = 400  # drawn at 4x, saved at 100 px
OUT = Path(__file__).parent


def person(d, cx, top, w, fill):
    head = w * 0.42
    d.ellipse([cx - head / 2, top, cx + head / 2, top + head], fill=fill)
    st = top + head + w * 0.07
    d.rounded_rectangle([cx - w / 2, st, cx + w / 2, st + w * 0.62], radius=w * 0.42, fill=fill,
                        corners=(True, True, False, False))


def cast():
    im = Image.new("RGBA", (S, S))
    d = ImageDraw.Draw(im)
    person(d, 272, 52, 180, GOLD)  # behind, right
    # gap around the front figure, then the front figure
    mask = Image.new("L", (S, S))
    md = ImageDraw.Draw(mask)
    person(md, 145, 110, 220, 255)
    grow = Image.new("L", (S, S))
    gd = ImageDraw.Draw(grow)
    for dx in range(-16, 17, 4):
        for dy in range(-16, 17, 4):
            if dx * dx + dy * dy <= 256:
                grow.paste(255, (dx, dy), mask)
    im.paste((0, 0, 0, 0), (0, 0), grow)
    person(d, 145, 110, 220, GOLD)
    return im.crop((0, 0, S, S))


def notes():
    im = Image.new("RGBA", (S, S))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([60, 40, 300, 360], radius=24, fill=GOLD)
    for y in (110, 170, 230):
        d.rounded_rectangle([100, y, 260, y + 22], radius=11, fill=(0, 0, 0, 0))
    d.rounded_rectangle([100, 290, 200, 312], radius=11, fill=(0, 0, 0, 0))
    # pencil across the lower right corner, with a cut-out gap around it
    pencil = Image.new("RGBA", (S, S))
    pd = ImageDraw.Draw(pencil)
    gap = Image.new("L", (S, S))
    gd = ImageDraw.Draw(gap)
    body = [(230, 330), (340, 150), (380, 175), (270, 355)]
    tip = [(230, 330), (270, 355), (222, 385)]
    gd.polygon(body + tip, fill=255)
    gap = gap.resize((S, S))
    big = Image.new("L", (S, S))
    for dx in range(-18, 19, 3):
        for dy in range(-18, 19, 3):
            if dx * dx + dy * dy <= 324:
                big.paste(255, (dx, dy), gap)
    im.paste((0, 0, 0, 0), (0, 0), big)
    pd.polygon(body, fill=GOLD)
    pd.polygon(tip, fill=GOLD)
    im.alpha_composite(pencil)
    return im


for name, make in (("cast", cast), ("notes", notes)):
    make().resize((100, 100), Image.LANCZOS).save(OUT / f"tab_{name}.png")
    print("wrote", OUT / f"tab_{name}.png")
