# Transformers with a signal lamp for the connected vanilla utility poles:
# green = the pole is connected and its network has power, dark = connected,
# no power. A connected pole gets one on its top square (level 2), over its
# own transformer or instead of one. Built from the vanilla transformers
# appliances_com_01_144..147 (taken from Tiles2x.pack with
# tools/TilePack/read-tilepack.py into art/vanilla).
#
# Eight orientations: four crossarms times two sides of the pole.
#   92 (pole 94): crossarm along x, the line runs along y
#   93 (pole 88): crossarm along y, the line runs along x
#   90 (pole 88): crossarm across the screen, the line runs NW-SE
#   91 (pole 88): crossarm along the line of sight, the line runs NE-SW
# On the map 92 carries 146 (front) or 144 (side), 93 carries 147 or 145;
# the diagonal crossarms carry none, so theirs are the same cans moved to
# the pole 88 (pole 94 stands 6 px further left) and, under 90, raised to
# its crossarm, 15 px higher than the others.
#   python art/lamp_transformers.py <out_dir> [preview.png]
#   -> transformer_<crossarm>_<side>_on.png / _off.png, 128x256 (2x)
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
VANILLA = os.path.join(HERE, "vanilla")

# (crossarm, side): (vanilla transformer, dx, dy, lamp centre on the
# vanilla sprite: the middle of the can's front, a little above its bottom)
VARIANTS = {
    (92, "a"): (146, 0, 0, (76, 227)),
    (92, "b"): (144, 0, 0, (39, 207)),
    (93, "a"): (147, 0, 0, (50, 226)),
    (93, "b"): (145, 0, 0, (85, 211)),
    (90, "a"): (147, 0, -12, (50, 226)),
    (90, "b"): (146, 6, -12, (76, 227)),
    (91, "a"): (144, 6, 0, (39, 207)),
    (91, "b"): (145, 0, 0, (85, 211)),
}
POLE = {92: 94, 93: 88, 90: 88, 91: 88}
ON = (70, 255, 90)
OFF = (60, 52, 48)


def vanilla(index):
    return Image.open(os.path.join(VANILLA, "appliances_com_01_%d.png" % index)).convert("RGBA")


def lamp(img, centre, lit):
    # A small dome: 5 px across with its dark rim, a soft glow when lit.
    x, y = centre
    if lit:
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(glow).ellipse((x - 4, y - 4, x + 4, y + 4), fill=ON + (110,))
        img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(1.5)))
    d = ImageDraw.Draw(img)
    d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=(28, 28, 28, 255))
    d.ellipse((x - 1, y - 1, x + 1, y + 1), fill=(ON if lit else OFF) + (255,))


def transformer(arm, side, lit):
    index, dx, dy, (lx, ly) = VARIANTS[(arm, side)]
    img = Image.new("RGBA", (128, 256), (0, 0, 0, 0))
    img.alpha_composite(vanilla(index), (dx, dy))
    lamp(img, (lx + dx, ly + dy), lit)
    return img


def preview(path):
    # Every variant on its pole, off and on, at 2x.
    cells = []
    for (arm, side) in VARIANTS:
        for lit in (False, True):
            img = Image.new("RGBA", (128, 640), (74, 86, 52, 255))
            for z, layer in ((0, vanilla(POLE[arm])), (1, vanilla(POLE[arm] + 1)), (2, vanilla(arm)),
                             (2, transformer(arm, side, lit))):
                img.alpha_composite(layer, (0, 384 - z * 192))
            cells.append(img.crop((0, 60, 128, 300)))
    # A column per variant: off above, on below.
    sheet = Image.new("RGB", (128 * 8, 240 * 2), (74, 86, 52))
    for i, cell in enumerate(cells):
        sheet.paste(cell.convert("RGB"), ((i // 2) * 128, (i % 2) * 240))
    sheet.save(path)


def main(out, preview_path=None):
    os.makedirs(out, exist_ok=True)
    for (arm, side) in VARIANTS:
        for state, lit in (("on", True), ("off", False)):
            transformer(arm, side, lit).save(os.path.join(out, "transformer_%d_%s_%s.png" % (arm, side, state)))
    if preview_path:
        preview(preview_path)


if __name__ == "__main__":
    main(*sys.argv[1:])
