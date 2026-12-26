"""Generator jembatan kayu melengkung -> scenes/props/bridge.tscn.

Jalankan dari root proyek:  python3 tools/generate_bridge.py
Jembatan membentang di sumbu Z lokal (titik tengah di origin, origin = permukaan air).
"""
import math
import random
from pathlib import Path

LENGTH = 17.0        # panjang total (meter)
WIDTH = 2.4          # lebar lantai
ARCH = 0.75          # tinggi lengkungan di tengah di atas ujung
END_Y = 0.45         # tinggi lantai di ujung (di atas permukaan air)
PLANK = 0.3          # lebar satu papan
RAIL_H = 0.95        # tinggi pegangan
BED_DEPTH = 2.0      # kedalaman tiang ke dasar sungai

rng = random.Random(4)
sub_resources = {}
nodes = []


def vec(v):
    return ', '.join(f'{x:.4f}' for x in v)


def mesh(size, material):
    key = (tuple(round(s, 3) for s in size), material)
    if key not in sub_resources:
        rid = f'box_{len(sub_resources)}'
        sub_resources[key] = (rid, f'[sub_resource type="BoxMesh" id="{rid}"]\n'
                                   f'material = ExtResource("{material}")\nsize = Vector3({vec(size)})\n')
    return sub_resources[key][0]


def box(name, size, material, origin, rot_x=0.0, rot_y=0.0, rot_z=0.0):
    # Rotasi Euler (urutan Y, X, Z) -> baris basis.
    cx, sx = math.cos(rot_x), math.sin(rot_x)
    cy, sy = math.cos(rot_y), math.sin(rot_y)
    cz, sz = math.cos(rot_z), math.sin(rot_z)
    rx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    rz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]
    mul = lambda a, b: [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    m = mul(mul(ry, rx), rz)
    rows = ', '.join(vec(r) for r in m)
    nodes.append(f'[node name="{name}" type="MeshInstance3D" parent="Model"]\n'
                 f'transform = Transform3D({rows}, {vec(origin)})\n'
                 f'mesh = SubResource("{mesh(size, material)}")\n')


def deck_y(z):
    t = z / (LENGTH / 2)
    return END_Y + ARCH * (1 - t * t)


def deck_slope(z):
    return -2 * ARCH * z / (LENGTH / 2) ** 2


# Papan lantai melintang, sedikit acak supaya terlihat buatan tangan.
count = int(LENGTH / PLANK)
for i in range(count):
    z = -LENGTH / 2 + (i + 0.5) * PLANK
    w = WIDTH + rng.uniform(-0.12, 0.12)
    box(f'Plank{i:02d}', (w, 0.07, PLANK - 0.025), 'planks',
        (rng.uniform(-0.05, 0.05), deck_y(z), z),
        rot_x=-math.atan(deck_slope(z)), rot_y=rng.uniform(-0.03, 0.03))

# Gelagar di bawah lantai (dipotong per segmen mengikuti lengkungan).
segments = 8
for side in (-1, 1):
    for k in range(segments):
        z0 = -LENGTH / 2 + k * LENGTH / segments
        z1 = z0 + LENGTH / segments
        zm = (z0 + z1) / 2
        y0, y1 = deck_y(z0) - 0.15, deck_y(z1) - 0.15
        seg_len = math.hypot(z1 - z0, y1 - y0) + 0.05
        box(f'Beam{"L" if side < 0 else "R"}{k}', (0.18, 0.2, seg_len), 'timber',
            (side * (WIDTH / 2 - 0.3), (y0 + y1) / 2, zm), rot_x=-math.atan2(y1 - y0, z1 - z0))

# Tiang penyangga sampai dasar sungai + palang silang.
for z in (-LENGTH / 2 + 1.2, -2.4, 2.4, LENGTH / 2 - 1.2):
    top = deck_y(z) - 0.2
    for side in (-1, 1):
        h = top + BED_DEPTH
        box(f'Pile{z:+.1f}{"L" if side < 0 else "R"}', (0.2, h, 0.2), 'timber',
            (side * (WIDTH / 2 - 0.25), top - h / 2, z), rot_z=side * 0.04)
    box(f'Brace{z:+.1f}', (WIDTH - 0.3, 0.12, 0.1), 'timber', (0, top - 0.55, z))

# Pegangan: tiang setiap ~2 m dan balok atas mengikuti lengkungan.
posts = 9
for side in (-1, 1):
    x = side * (WIDTH / 2 - 0.05)
    prev = None
    for k in range(posts):
        z = -LENGTH / 2 + 0.3 + k * (LENGTH - 0.6) / (posts - 1)
        base = deck_y(z)
        box(f'RailPost{"L" if side < 0 else "R"}{k}', (0.12, RAIL_H, 0.12), 'timber',
            (x, base + RAIL_H / 2, z), rot_x=rng.uniform(-0.03, 0.03))
        top = (z, base + RAIL_H - 0.04)
        if prev:
            (pz, py), (cz_, cy_) = prev, top
            length = math.hypot(cz_ - pz, cy_ - py) + 0.12
            box(f'Rail{"L" if side < 0 else "R"}{k}', (0.1, 0.09, length), 'timber',
                (x, (py + cy_) / 2, (pz + cz_) / 2), rot_x=-math.atan2(cy_ - py, cz_ - pz))
            box(f'MidRail{"L" if side < 0 else "R"}{k}', (0.07, 0.07, length), 'timber',
                (x, (py + cy_) / 2 - RAIL_H * 0.45, (pz + cz_) / 2), rot_x=-math.atan2(cy_ - py, cz_ - pz))
        prev = top

out = ['[gd_scene format=3]\n',
       '[ext_resource type="Material" path="res://materials/pbr/planks.tres" id="planks"]',
       '[ext_resource type="Material" path="res://materials/pbr/timber.tres" id="timber"]', '']
out += [text for _, text in sub_resources.values()]
out.append(f'''[sub_resource type="BoxShape3D" id="deck_shape"]
size = Vector3({vec((WIDTH, 0.3, LENGTH))})

[node name="Bridge" type="Node3D"]

[node name="Model" type="Node3D" parent="."]
''')
out += nodes
out.append(f'''[node name="Body" type="StaticBody3D" parent="."]
collision_layer = 1
collision_mask = 0

[node name="Deck" type="CollisionShape3D" parent="Body"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {END_Y + ARCH * 0.6:.3f}, 0)
shape = SubResource("deck_shape")
''')
dest = Path(__file__).resolve().parent.parent / 'scenes' / 'props' / 'bridge.tscn'
dest.write_text('\n'.join(out))
print(f'{dest}: {len(nodes)} node')
