# Renders the pallet loads of Delirium-Heating as PZ 2x tile frames (128x256)
# at 4x, cargo only; compose.py puts them on the vanilla pallet sprite.
#   blender --background --factory-startup --python render_pallets.py -- <out_dir> [name ...]
#
# The scene, camera and ropes are the pallet pipeline of Delirium-Items
# (Delirium-Items/art/render_pallets.py), copied so this mod renders on its
# own; the pipes are painted like the network's (art/render_heat.py).
#
# PZ camera: orthographic, 2:1 dimetric = elevation 30 deg, azimuth 45 deg.
# 1 world unit = 1 tile = 128 px wide on screen. World origin is the centre of
# the pallet deck TOP, so every load is built standing on z = 0. The "ref"
# pass renders a box the size of the vanilla pallet; compose.py lines the
# renders up with the real sprite by it.
import bpy, sys, math, os
from mathutils import Vector, Euler

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = os.path.abspath(argv[0])
WANT = argv[1:]
SCALE = 4
PX_PER_UNIT = 128 / math.sqrt(2)

PAL = 0.953          # vanilla pallet is 122 px across -> 122/128 units
PAL_H = 0.166        # deck top to floor

sc = bpy.context.scene


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)


def new_material(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for node in list(nt.nodes):
        nt.nodes.remove(node)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return m, nt, bsdf


def paint(name, colour, rough=0.75, metal=0.0):
    m, nt, bsdf = new_material(name)
    bsdf.inputs["Base Color"].default_value = (*colour, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def mottled(name, colour_a, colour_b, scale, rough, metal, threshold=0.5):
    # Two colours mixed by noise in world space: rust on steel (render_heat.py).
    m, nt, bsdf = new_material(name)
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 6
    nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = threshold - 0.12
    ramp.color_ramp.elements[0].color = (*colour_a, 1)
    ramp.color_ramp.elements[1].position = threshold + 0.12
    ramp.color_ramp.elements[1].color = (*colour_b, 1)
    nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def box(sx, sy, sz, x, y, z, m):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, z))
    o = bpy.context.object
    o.scale = (sx, sy, sz)
    o.data.materials.append(m)
    return o


def cyl(r, length, x, y, z, side, cap, verts=16):
    """Cylinder lying along y, side material on the shell, cap on the ends."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=length,
                                        location=(x, y, z), rotation=(math.radians(90), 0, 0))
    o = bpy.context.object
    o.data.materials.append(side)
    o.data.materials.append(cap)
    for p in o.data.polygons:
        if abs(p.normal.z) > 0.9:          # local z = the axis -> the caps
            p.material_index = 1
    return o


def straps(m, r=0.010, span=0.62):
    """Two ropes hooped around the load: measured off the real geometry, round
    section, tucked under the pallet deck."""
    bpy.context.view_layer.update()      # object matrices are stale otherwise
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    pts3 = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    mnx = min(p.x for p in pts3) - r * 0.35
    mxx = max(p.x for p in pts3) + r * 0.35
    mny = min(p.y for p in pts3)
    mxy = max(p.y for p in pts3)
    top = max(p.z for p in pts3) + r * 0.6
    low = -PAL_H * 0.8
    for sgn in (-1, 1):
        y = (mny + mxy) / 2 + sgn * (mxy - mny) / 2 * span
        pts = [(mnx, y, low), (mnx, y, top - 0.02), (mnx + 0.02, y, top),
               (mxx - 0.02, y, top), (mxx, y, top - 0.02), (mxx, y, low)]
        cu = bpy.data.curves.new("strap", "CURVE")
        cu.dimensions = "3D"
        cu.bevel_depth = r
        cu.bevel_resolution = 2
        sp = cu.splines.new("POLY")
        sp.points.add(len(pts) - 1)
        for i, (x, yy, z) in enumerate(pts):
            sp.points[i].co = (x, yy, z, 1)
        ob = bpy.data.objects.new("strap", cu)
        sc.collection.objects.link(ob)
        ob.data.materials.append(m)


def load_ref():
    # the pallet body hangs below the deck; the lift puts it on the floor
    box(PAL, PAL, PAL_H, 0, 0, -PAL_H / 2, paint("ref", (0.6, 0.45, 0.3)))


def load_pipes(steel):
    """50 pipes, 10 across x 5 high (DelHeat.Pipe / DelHeat.ColdPipe), as the
    metal pipe pallet of Delirium-Items."""
    cap = mottled("cap", (0.42, 0.43, 0.44), (0.40, 0.27, 0.18), 30.0, 0.5, 0.7, 0.6)
    hole = paint("hole", (0.05, 0.05, 0.06), 0.9)
    rope = paint("rope", (0.46, 0.38, 0.24))
    d = 0.085
    z = d / 2
    for row in range(5):
        for k in range(10):
            x = (k - 4.5) * d
            cyl(d / 2 * 0.99, 0.90, x, 0, z, steel, cap)
            for sy in (-1, 1):
                bpy.ops.mesh.primitive_circle_add(
                    vertices=16, radius=d / 2 * 0.62, fill_type="NGON",
                    location=(x, sy * 0.4505, z), rotation=(math.radians(90), 0, 0))
                bpy.context.object.data.materials.append(hole)
        z += d * 0.87
    straps(rope)


def load_pipe():
    load_pipes(mottled("Steel", (0.42, 0.43, 0.44), (0.40, 0.25, 0.16), 9.0, 0.55, 0.35, 0.56))


def load_coldpipe():
    load_pipes(mottled("ColdPipe", (0.33, 0.39, 0.47), (0.40, 0.25, 0.16), 9.0, 0.5, 0.3, 0.58))


LOADS = {"ref": load_ref, "pipe": load_pipe, "coldpipe": load_coldpipe}


def setup_camera():
    cd = bpy.data.cameras.new("Cam")
    cd.type = "ORTHO"
    cd.sensor_fit = "VERTICAL"
    cd.ortho_scale = 256 / PX_PER_UNIT
    cd.shift_y = 96 / 256
    cam = bpy.data.objects.new("Cam", cd)
    sc.collection.objects.link(cam)
    cam.rotation_euler = Euler((math.radians(60), 0, math.radians(45)))
    mx = cam.rotation_euler.to_matrix()
    fwd, right, up = mx @ Vector((0, 0, -1)), mx @ Vector((1, 0, 0)), mx @ Vector((0, 1, 0))
    cam.location = -fwd * 20
    sc.camera = cam

    sd = bpy.data.lights.new("Sun", "SUN")
    sd.energy = 2.6
    sun = bpy.data.objects.new("Sun", sd)
    sc.collection.objects.link(sun)
    frm = (-right * 0.7 + up * 0.9 - fwd * 0.5).normalized()
    sun.rotation_euler = (-frm).to_track_quat("-Z", "Y").to_euler()

    w = bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.35

    r = sc.render
    r.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 48
    try:
        sc.cycles.use_denoising = True
    except Exception:
        pass
    r.resolution_x = 128 * SCALE
    r.resolution_y = 256 * SCALE
    r.film_transparent = True
    r.image_settings.file_format = "PNG"
    r.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"


os.makedirs(OUT, exist_ok=True)
for name in (WANT or list(LOADS)):
    clear()
    LOADS[name]()
    # loads stand on z = 0; the tile floor is the pallet's FOOT
    for o in list(bpy.data.objects):
        if o.parent is None:
            o.location.z += PAL_H
    setup_camera()
    sc.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED", name)
