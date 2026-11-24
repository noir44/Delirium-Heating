# Puts the Blender cargo renders of render_pallets.py onto the vanilla pallet
# sprite (construction_01_5, taken out of Tiles2x.pack - vanilla/) and writes
# the 128x256 tile frames into art/frames plus the item icons.
#
#   blender --background --factory-startup --python render_pallets.py -- rend
#   python compose.py
#
# As in Delirium-Items/art/compose.py: the "ref" render (a box the size of the
# vanilla pallet) is lined up with the real sprite by its silhouette, and every
# load goes the same way, so nothing depends on guessing where Blender put it.
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
REND = os.path.join(HERE, "rend")
FRAMES = os.path.join(HERE, "..", "frames")
TEXTURES = os.path.join(HERE, "..", "..", "Contents", "mods", "DeliriumHeating", "42", "media", "textures")
VAN = Image.open(os.path.join(HERE, "vanilla", "construction_01_5.png")).convert("RGBA")

# vanilla Base.Mov_PalletEmpty (construction_01_5), measured off the sprite
LX, RX, BOT = 1, 123, 252

# load -> (tile index, item icon); the indices are DelHeat.SPRITE_PALLET in
# DH_Shared.lua and PALLET in cut_heat.py
LOADS = {"pipe": (65, "PalletPipe"), "coldpipe": (66, "PalletColdPipe")}


def marks(img):
    a = np.array(img)[:, :, 3] > 40
    ys, xs = np.nonzero(a)
    return float(xs.min()), float(xs.max()), float(ys.max())


def icon(tile, name):
    # 32x32, squared, like the other icons of the mod (cut_heat.py)
    crop = tile.crop(tile.getbbox())
    side = max(crop.size)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.alpha_composite(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
    square.resize((32, 32), Image.LANCZOS).save(os.path.join(TEXTURES, f"Item_DelHeat{name}.png"))


def main():
    names = sys.argv[1:] or list(LOADS)
    ref = Image.open(os.path.join(REND, "ref.png")).convert("RGBA")
    rxl, rxr, ryb = marks(ref)
    s = (RX - LX) / (rxr - rxl)
    w, h = ref.size
    nw, nh = int(round(w * s)), int(round(h * s))
    ox, oy = LX - rxl * s, BOT - ryb * s
    print("ref scale %.4f  offset %.1f %.1f" % (s, ox, oy))
    os.makedirs(FRAMES, exist_ok=True)
    for name in names:
        index, icon_name = LOADS[name]
        im = Image.open(os.path.join(REND, name + ".png")).convert("RGBA")
        im = im.resize((nw, nh), Image.LANCZOS)
        cargo = Image.new("RGBA", (128, 256), (0, 0, 0, 0))
        cargo.paste(im, (int(round(ox)), int(round(oy))), im)
        tile = VAN.copy()
        tile.alpha_composite(cargo)
        tile.save(os.path.join(FRAMES, "delheat_01_%d.png" % index))
        icon(tile, icon_name)
        print("composed", name, "->", index)


main()
