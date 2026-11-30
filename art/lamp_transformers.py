# Copies of the vanilla pole transformers (appliances_com_01_144..147, taken
# from Tiles2x.pack with tools/TilePack/read-tilepack.py into art/vanilla)
# with a signal lamp on the front of the can: green = the pole is connected
# and its network has power, dark = connected, no power. A connected pole
# gets one of these on its top square over (or instead of) its own
# transformer.
#   python art/lamp_transformers.py <out_dir>
#   -> transformer_<vanilla index>_on.png / _off.png, 128x256 (2x)
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
VANILLA = os.path.join(HERE, "vanilla")
# The lamp's centre on the front of the can (2x pixels), from the can's
# light-grey pixels: x in the middle, a little above the bottom.
LAMP = {144: (39, 207), 145: (85, 211), 146: (76, 227), 147: (50, 226)}
ON = (70, 255, 90)
OFF = (60, 52, 48)


def lamp(img, centre, lit):
    x, y = centre
    if lit:
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(glow)
        d.ellipse((x - 9, y - 9, x + 9, y + 9), fill=ON + (120,))
        glow = glow.filter(ImageFilter.GaussianBlur(3))
        img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    d.ellipse((x - 4, y - 4, x + 4, y + 4), fill=(28, 28, 28, 255))
    core = ON if lit else OFF
    d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=core + (255,))
    d.point((x - 1, y - 1), fill=(220, 255, 225, 255) if lit else (110, 100, 95, 255))


def main(out):
    os.makedirs(out, exist_ok=True)
    for index, centre in LAMP.items():
        src = Image.open(os.path.join(VANILLA, "appliances_com_01_%d.png" % index)).convert("RGBA")
        for state, lit in (("on", True), ("off", False)):
            img = src.copy()
            lamp(img, centre, lit)
            img.save(os.path.join(out, "transformer_%d_%s.png" % (index, state)))


if __name__ == "__main__":
    main(sys.argv[1])
