"""Builds the cast book: two OBJ meshes (closed, open) sharing one texture atlas.

Run:  python assets/cast-book/make_book.py
Out:  book_closed.obj, book_open.obj, book_atlas.jpg (next to this file)

Units are TTS inches. Origin at the bottom center, y up. The open book's flat
page surfaces sit at y = PAGE_TOP, which the Lua page UI relies on; the pages
curve down into a shared gutter and step down at their outer edges, so the
page stack shows from above.

Cover art comes from art/ (the country crests, a corner flourish and two divider
ornaments); the title font is Bookinsanity when installed, else Georgia.
"""
import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

OUT = Path(__file__).parent
ART = OUT / "art"
SIZE = 2048
rng = np.random.default_rng(7)

CRESTS = ["avryn", "calis", "delgos", "trent"]
FONTS = [
    Path(os.environ.get("LOCALAPPDATA", "")) / "Microsoft/Windows/Fonts/BookinsanityRemakeBold.otf",
    Path("C:/Windows/Fonts/georgia.ttf"),
]

# Closed book
W, D, H = 8.4, 10.6, 1.6          # width (x), length (z), thickness (y)
BOARD = 0.15                      # cover board thickness
INSET = 0.15                      # page block inset from the boards' edges
# Open book
PAGE_TOP = 0.85                   # flat page surface height
HALF_W = 8.3                      # one page block, gutter to outer edge
GUTTER = 0.7                      # width of the curve into the gutter
GUTTER_Y = BOARD + 0.32           # page height at the spine
STEPS, STEP_W, STEP_DROP = 7, 0.05, 0.04  # page stack steps at the outer edges

# Atlas regions in pixels (x0, y0, x1, y1), y down. The cover keeps the
# closed book's aspect (8.4 x 10.6) so the art is not stretched.
PX = {
    "cover": (0, 0, 1024, 1292),
    "page": (1024, 0, 2048, 1248),
    "leather": (0, 1292, 1024, 2048),
    "edge": (1024, 1248, 2048, 1648),
    "spine": (1024, 1648, 2048, 2048),
}
PAD = 6  # pixels kept off each region's border, so mip levels don't bleed


def uv(name):
    x0, y0, x1, y1 = PX[name]
    return ((x0 + PAD) / SIZE, 1 - (y1 - PAD) / SIZE, (x1 - PAD) / SIZE, 1 - (y0 + PAD) / SIZE)


# --------------------------------------------------------------------------
# Texture
# --------------------------------------------------------------------------

def noise(h, w, scale):
    """Smooth value noise in [0, 1]."""
    small = rng.random((max(2, h // scale), max(2, w // scale)))
    img = Image.fromarray((small * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def tint(base, amount):
    return np.clip(np.array(base, np.float32)[None, None, :] * amount[..., None], 0, 255)


def leather(h, w):
    grain = 0.75 + 0.25 * noise(h, w, 6) + 0.12 * noise(h, w, 2) - 0.06
    mottle = 0.85 + 0.3 * noise(h, w, 90)
    return tint((92, 52, 30), grain * mottle)


def paper(h, w):
    """Clean cream paper: faint fibre, a soft shadow at the gutter (x = 0)."""
    fibre = 1 + 0.025 * (noise(h, w, 2) - 0.5) + 0.03 * (noise(h, w, 80) - 0.5)
    u = np.linspace(0, 1, w)[None, :]
    v = np.linspace(0, 1, h)[:, None]
    gutter = 1 - 0.30 * np.exp(-u / 0.04)
    rim = (1 - 0.05 * np.exp(-(1 - u) / 0.015)) * (1 - 0.04 * np.exp(-v / 0.012)) * (1 - 0.04 * np.exp(-(1 - v) / 0.012))
    return tint((243, 235, 214), fibre * gutter * rim)


def page_edges(h, w):
    """Page edges seen side-on: thin horizontal lines, one per few pages."""
    rows = 0.9 + 0.1 * rng.random(h // 2)
    gaps = rng.random(h // 2) < 0.35
    rows[gaps] *= 0.82
    rows = np.repeat(rows, 2)[:h, None] * (0.97 + 0.06 * noise(h, w, 30))
    return tint((232, 222, 198), rows)


def spine(h, w):
    # made at the spine's real aspect (10.6 x 1.6), then fitted, so the grain isn't stretched
    img = Image.fromarray(leather(242, 1600).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    arr = np.asarray(img, np.float32).copy()
    for t in (0.18, 0.32, 0.68, 0.82):              # raised gold bands across the spine
        x = int(t * w)
        arr[8:h - 8, x - 8:x + 8] = (201, 162, 82)
    return arr


# ---- cover art -------------------------------------------------------------

GOLD_DARK = np.array((112, 78, 32), np.float32)
GOLD_BRIGHT = np.array((238, 200, 116), np.float32)


def font(size):
    for f in FONTS:
        if f.exists():
            return ImageFont.truetype(str(f), size)
    return ImageFont.load_default()


def art(name):
    return Image.open(ART / name).convert("RGBA")


def crest_layers(img, box):
    """A crest fitted into `box`: (mask, tone) images. Tone keeps the crest's own
    light/dark split, so a two-colour crest stays readable in one metal."""
    img = ImageOps.contain(img, (box, box), Image.LANCZOS)
    a = np.asarray(img, np.float32)
    alpha = a[..., 3] / 255
    lum = (0.3 * a[..., 0] + 0.59 * a[..., 1] + 0.11 * a[..., 2]) / 255
    solid = lum[alpha > 0.5]
    lo, hi = (np.percentile(solid, 2), np.percentile(solid, 98)) if solid.size else (0, 1)
    tone = 0.35 + 0.6 * np.clip((lum - lo) / (hi - lo), 0, 1) if hi - lo > 0.1 else np.full_like(lum, 0.8)
    return alpha, tone


class Cover:
    """Leather with gold-foil and blind-tooled layers, composed in float arrays."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.base = leather(h, w)
        self.gold = np.zeros((h, w), np.float32)    # foil coverage
        self.tone = np.full((h, w), 0.8, np.float32)
        self.blind = np.zeros((h, w), np.float32)   # tooled without foil

    def put(self, mask, tone, x, y):
        """Pastes a foil layer with its top-left at (x, y)."""
        h, w = mask.shape
        sl = (slice(y, y + h), slice(x, x + w))
        keep = mask > self.gold[sl]
        self.tone[sl] = np.where(keep, tone, self.tone[sl])
        self.gold[sl] = np.maximum(self.gold[sl], mask)

    def draw(self, fn, tone=0.8, blind=False):
        """Draws with PIL at 2x into a mask, for antialiased lines and text."""
        big = Image.new("L", (self.w * 2, self.h * 2))
        fn(ImageDraw.Draw(big), 2)
        m = np.asarray(big.resize((self.w, self.h), Image.LANCZOS), np.float32) / 255
        if blind:
            self.blind = np.maximum(self.blind, m)
        else:
            self.put(m, np.full_like(m, tone), 0, 0)

    def render(self):
        g, b = self.gold, self.blind
        shift = lambda m, d: np.roll(np.roll(m, d, 0), d, 1)
        # the tooling presses into the leather: a shadow below-right of every mark
        shadow = np.asarray(Image.fromarray((np.maximum(g, b) * 255).astype(np.uint8)).filter(
            ImageFilter.GaussianBlur(2)), np.float32) / 255
        leather_rgb = self.base * (1 - 0.45 * shift(shadow, 2)[..., None]) * (1 - 0.35 * b[..., None])
        sheen = 0.88 + 0.24 * noise(self.h, self.w, 160) + 0.06 * noise(self.h, self.w, 2)
        metal = GOLD_DARK + (GOLD_BRIGHT - GOLD_DARK) * self.tone[..., None]
        metal = metal * sheen[..., None]
        edge = np.clip(g - shift(g, 2), 0, 1)       # lit upper-left rims
        metal = metal + 70 * edge[..., None]
        out = leather_rgb * (1 - g[..., None]) + metal * g[..., None]
        return np.clip(out, 0, 255)


def cover_art(w, h):
    c = Cover(w, h)
    cx = w // 2

    # blind-tooled outer rule, then a double gold frame
    c.draw(lambda d, s: d.rectangle((34 * s, 34 * s, (w - 34) * s, (h - 34) * s), outline=255, width=3 * s), blind=True)
    c.draw(lambda d, s: (d.rectangle((58 * s, 58 * s, (w - 58) * s, (h - 58) * s), outline=255, width=7 * s),
                         d.rectangle((76 * s, 76 * s, (w - 76) * s, (h - 76) * s), outline=255, width=3 * s)))

    # corner flourishes, mirrored into each corner
    sw = art("swirly.png")
    a = np.asarray(ImageOps.contain(sw, (150, 150), Image.LANCZOS), np.float32)[..., 3] / 255
    for fx, fy in ((False, False), (True, False), (False, True), (True, True)):
        m = a[:, ::-1] if fx else a
        m = m[::-1, :] if fy else m
        x = (w - 84 - m.shape[1]) if fx else 84
        y = (h - 84 - m.shape[0]) if fy else 84
        c.put(m, np.full_like(m, 0.85), x, y)

    # title and its divider
    def lettered(text, size, y, track):       # spaced capitals, centered
        f = font(size * 2)

        def fn(d, s):
            widths = [d.textlength(ch, font=f) for ch in text]
            x = cx * s - (sum(widths) + track * s * (len(text) - 1)) / 2
            for ch, wd in zip(text, widths):
                d.text((x, y * s), ch, font=f, fill=255, anchor="lm")
                x += wd + track * s
        c.draw(fn, tone=0.9)
    lettered("THE ASTRAVIAN", 48, 152, 6)
    lettered("ANNALS", 104, 232, 16)
    for name, right in (("left ornament.png", False), ("right ornament.png", True)):
        o = ImageOps.contain(art(name), (300, 90), Image.LANCZOS)
        m = np.asarray(o, np.float32)[..., 3] / 255
        c.put(m, np.full_like(m, 0.85), cx if right else cx - m.shape[1], 292)

    # the realms: one crest per country on a gold ring, a compass star at its heart
    ry, R, disc = 800, 280, 110
    c.draw(lambda d, s: (d.ellipse(((cx - R) * s, (ry - R) * s, (cx + R) * s, (ry + R) * s), outline=255, width=6 * s),
                         d.ellipse(((cx - R + 16) * s, (ry - R + 16) * s, (cx + R - 16) * s, (ry + R - 16) * s), outline=255, width=2 * s)))

    def star(d, s):
        pts = []
        for i in range(16):
            ang = np.pi * i / 8 - np.pi / 2
            r = (120 if i % 4 == 0 else 46 if i % 2 == 0 else 26) * s
            pts.append((cx * s + r * np.cos(ang), ry * s + r * np.sin(ang)))
        d.polygon(pts, fill=255)
        d.ellipse(((cx - 150) * s, (ry - 150) * s, (cx + 150) * s, (ry + 150) * s), outline=255, width=3 * s)
    c.draw(star, tone=0.7)

    centers = []
    for k in range(len(CRESTS)):
        ang = -np.pi / 2 + k * 2 * np.pi / len(CRESTS)
        centers.append((int(cx + R * np.cos(ang)), int(ry + R * np.sin(ang))))
    # leather discs break the ring under each crest, with a gold rim of their own
    yy, xx = np.mgrid[0:h, 0:w]
    for x, y in centers:
        inside = (xx - x) ** 2 + (yy - y) ** 2 <= disc ** 2
        c.gold[inside] = 0
    c.draw(lambda d, s: [d.ellipse(((x - disc) * s, (y - disc) * s, (x + disc) * s, (y + disc) * s), outline=255, width=4 * s)
                         for x, y in centers])
    for name, (x, y) in zip(CRESTS, centers):
        m, t = crest_layers(art(name + ".png"), 168)
        c.put(m, t, x - m.shape[1] // 2, y - m.shape[0] // 2)
    return c.render()


def build_atlas():
    atlas = Image.new("RGB", (SIZE, SIZE))
    makers = {"cover": cover_art, "page": lambda w, h: paper(h, w), "leather": lambda w, h: leather(h, w),
              "edge": lambda w, h: page_edges(h, w), "spine": lambda w, h: spine(h, w)}
    for name, (x0, y0, x1, y1) in PX.items():
        arr = makers[name](x1 - x0, y1 - y0)
        atlas.paste(Image.fromarray(arr.astype(np.uint8)), (x0, y0))
    return atlas


# --------------------------------------------------------------------------
# Meshes
# --------------------------------------------------------------------------

def unit(v):
    v = np.asarray(v, float)
    return v / (np.linalg.norm(v) or 1)


class Mesh:
    def __init__(self):
        self.v, self.vt, self.vn, self.f = [], [], [], []

    def quad(self, corners, region, uvs=((0, 0), (1, 0), (1, 1), (0, 1)), normals=None, facing=None):
        """A quad; uvs are in region space. Winding is fixed up so the face points
        along `facing` (or the average of `normals`)."""
        corners, uvs = list(corners), list(uvs)
        normals = list(normals) if normals else None
        c = [np.asarray(p, float) for p in corners]
        n = np.cross(c[1] - c[0], c[2] - c[0])
        want = np.asarray(facing if facing is not None else np.sum(normals, axis=0), float)
        if np.dot(n, want) < 0:
            corners.reverse(); uvs.reverse()
            if normals:
                normals.reverse()
        if not normals:
            normals = [unit(want)] * 4
        u0, v0, u1, v1 = region
        idx = []
        for p, (a, b), nn in zip(corners, uvs, normals):
            self.v.append(tuple(p))
            self.vt.append((u0 + a * (u1 - u0), v0 + b * (v1 - v0)))
            self.vn.append(tuple(unit(nn)))
            k = len(self.v)
            idx.append((k, k, k))
        self.f += [(idx[0], idx[1], idx[2]), (idx[0], idx[2], idx[3])]

    def box(self, x0, x1, y0, y1, z0, z1, top, other, minus_x=None):
        """Axis-aligned box; `top` textures +y, `minus_x` (if given) the -x wall."""
        q = self.quad
        q([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], top, facing=(0, 1, 0))
        q([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], other, facing=(0, -1, 0))
        q([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], other, facing=(0, 0, 1))
        q([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], other, facing=(0, 0, -1))
        q([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], other, facing=(1, 0, 0))
        q([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], minus_x or other, facing=(-1, 0, 0))

    def write(self, path, name):
        lines = [f"# cast book: {name}", f"o {name}"]
        lines += [f"v {x:.4f} {y:.4f} {z:.4f}" for x, y, z in self.v]
        lines += [f"vt {u:.4f} {v:.4f}" for u, v in self.vt]
        lines += [f"vn {x:.4f} {y:.4f} {z:.4f}" for x, y, z in self.vn]
        lines += ["f " + " ".join(f"{a}/{b}/{c}" for a, b, c in tri) for tri in self.f]
        path.write_text("\n".join(lines) + "\n")


def closed_book():
    m = Mesh()
    L, E, P = uv("leather"), uv("edge"), uv("page")
    m.box(-W / 2, W / 2, 0, BOARD, -D / 2, D / 2, top=L, other=L)                 # back board
    m.box(-W / 2, W / 2, H - BOARD, H, -D / 2, D / 2, top=uv("cover"), other=L)   # front board
    m.box(-W / 2 + 0.1, W / 2 - INSET, BOARD, H - BOARD, -D / 2 + INSET, D / 2 - INSET, top=P, other=E)
    m.box(-W / 2 - 0.04, -W / 2 + 0.1, 0, H, -D / 2, D / 2, top=L, other=L, minus_x=uv("spine"))
    return m


def page_profile():
    """Cross-section of one page block from the gutter (x = 0) outward, as
    (x, y, kind) points; kind says what the segment after the point shows."""
    pts = []
    for i in range(10):                                   # the curve down into the gutter
        t = i / 9
        pts.append((GUTTER * t, PAGE_TOP - (PAGE_TOP - GUTTER_Y) * (1 - t) ** 2, "page"))
    x, y = HALF_W - STEPS * STEP_W, PAGE_TOP
    pts.append((x, y, "edge"))
    for _ in range(STEPS):                                # one step per few pages: tread, riser
        pts.append((x + STEP_W, y - STEP_DROP * 0.35, "edge"))
        x, y = x + STEP_W, y - STEP_DROP
        pts.append((x, y, "edge"))
    pts.append((HALF_W, BOARD, "end"))
    return pts


def page_block(m, sign, zp):
    P, E = uv("page"), uv("edge")
    prof = page_profile()
    flat_w = HALF_W - STEPS * STEP_W
    # smooth normals along the profile (pointing out of the page block)
    seg_n = []
    for (x0, y0, _), (x1, y1, _) in zip(prof, prof[1:]):
        seg_n.append(unit((-(y1 - y0) * sign, x1 - x0, 0)))
    for i, ((x0, y0, kind), (x1, y1, _)) in enumerate(zip(prof, prof[1:])):
        a, b = (sign * x0, y0), (sign * x1, y1)
        if kind == "page":
            n0 = unit(seg_n[i - 1] + seg_n[i]) if i else seg_n[i]
            n1 = unit(seg_n[i] + seg_n[i + 1])
            uvs = ((x0 / flat_w, 0), (x1 / flat_w, 0), (x1 / flat_w, 1), (x0 / flat_w, 1))
            m.quad([(a[0], a[1], -zp), (b[0], b[1], -zp), (b[0], b[1], zp), (a[0], a[1], zp)], P, uvs,
                   normals=[n0, n1, n1, n0])
        else:
            # page edges: the lines run along the spine, several pages per step
            uvs = ((0, 0), (0, 1), (1, 1), (1, 0))
            m.quad([(a[0], a[1], -zp), (b[0], b[1], -zp), (b[0], b[1], zp), (a[0], a[1], zp)], E, uvs,
                   facing=seg_n[i])
    # head and tail: the profile filled down to the board, edge lines horizontal
    span = PAGE_TOP - BOARD
    for z, nz in ((zp, 1), (-zp, -1)):
        for (x0, y0, _), (x1, y1, _) in zip(prof, prof[1:]):
            corners = [(sign * x0, BOARD, z), (sign * x1, BOARD, z), (sign * x1, y1, z), (sign * x0, y0, z)]
            uvs = ((x0 / HALF_W, 0), (x1 / HALF_W, 0), (x1 / HALF_W, (y1 - BOARD) / span), (x0 / HALF_W, (y0 - BOARD) / span))
            m.quad(corners, E, uvs, facing=(0, 0, nz))


def open_book():
    m = Mesh()
    L = uv("leather")
    ow = HALF_W + INSET
    m.box(-ow, ow, 0, BOARD, -D / 2, D / 2, top=L, other=L)    # one cover, spine and all
    zp = D / 2 - INSET
    for sign in (-1, 1):
        page_block(m, sign, zp)
    return m


if __name__ == "__main__":
    build_atlas().save(OUT / "book_atlas.jpg", quality=92)
    closed_book().write(OUT / "book_closed.obj", "book_closed")
    open_book().write(OUT / "book_open.obj", "book_open")
    print("wrote", *(p.name for p in sorted(OUT.glob("book_*"))))
