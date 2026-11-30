# Lists every tile of a tileset on the B42 map (default electricity_pylon):
#   python -I map_pylons.py "<pz>/media/maps/Muldraugh, KY" out.json [tileset_prefix]
# -> [[x, y, z, sprite], ...]. Lot format from javap IsoLot.load: lotheader "LOTH", version, tile names
# (\n), then width, height, minLevel, maxLevel; lotpack "LOTP", version, chunk count, 32x32 offsets
# (8 bytes, index = localX*32 + localY), per chunk z, x, y: count (-1 = skip n), room, count-1 tiles.
import struct, os, sys, glob, json
D = sys.argv[1]
PREFIX = sys.argv[3] if len(sys.argv) > 3 else 'electricity_pylon'
out = []
for hp in glob.glob(os.path.join(D, '*.lotheader')):
    d = open(hp, 'rb').read()
    if PREFIX.encode() not in d:
        continue
    cx, cy = map(int, os.path.basename(hp)[:-10].split('_'))
    n = struct.unpack('<i', d[8:12])[0]
    p = 12; names = []
    for i in range(n):
        e = d.index(b'\n', p); names.append(d[p:e].decode('latin1')); p = e + 1
    w, h, zmin, zmax = struct.unpack('<4i', d[p:p+16])
    want = {i: nm for i, nm in enumerate(names) if nm.startswith(PREFIX)}
    L = open(os.path.join(D, 'world_%d_%d.lotpack' % (cx, cy)), 'rb').read()
    for ci in range(32 * 32):
        off = struct.unpack('<i', L[12 + ci*8:16 + ci*8])[0]
        lx, ly = divmod(ci, 32)
        q = off; skip = 0
        def ri():
            global q
            v = struct.unpack('<i', L[q:q+4])[0]; q += 4; return v
        for z in range(zmin, zmax + 1):
            for x in range(8):
                for y in range(8):
                    if skip > 0:
                        skip -= 1; continue
                    c = ri()
                    if c == -1:
                        skip = ri()
                        if skip > 0:
                            skip -= 1; continue
                    if c > 1:
                        ri()  # room
                        for k in range(c - 1):
                            t = ri()
                            if t in want:
                                out.append((cx*256 + lx*8 + x, cy*256 + ly*8 + y, z, want[t]))
json.dump(out, open(sys.argv[2], 'w'))
print(len(out))
