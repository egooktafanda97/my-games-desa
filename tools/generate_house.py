"""Generator rumah timber-frame beratap jerami -> scenes/props/house.tscn.

Jalankan dari root proyek:  python3 tools/generate_house.py
Ubah konstanta di bawah untuk mengubah bentuk rumah, lalu jalankan ulang.
Semua bagian berupa node MeshInstance3D biasa, jadi tetap bisa diedit di editor
(tapi akan tertimpa kalau generator dijalankan lagi).
"""
import math
from pathlib import Path

# --- Ukuran rumah (meter) ---
L = 8.0            # panjang (sumbu X, searah bubungan)
D = 5.5            # lebar (sumbu Z), pintu menghadap +Z
PLINTH = 0.5       # tinggi fondasi batu
H = 2.8            # tinggi dinding di atas fondasi
PITCH = math.radians(47)   # kemiringan atap
EAVE = 0.45        # atap menjorok di sisi depan/belakang
GABLE_OH = 0.45    # atap menjorok di sisi gable (ujung)
T = 0.42           # tebal jerami
WALL_T = 0.25      # tebal dinding
BEAM = 0.16        # tebal balok kayu

WALL_TOP = PLINTH + H
RISE = (D / 2) * math.tan(PITCH)
RIDGE_Y = WALL_TOP + RISE
S, C = math.sin(PITCH), math.cos(PITCH)

MATERIALS = {
    'thatch': 'res://materials/pbr/thatch.tres',
    'plaster': 'res://materials/pbr/plaster.tres',
    'timber': 'res://materials/pbr/timber.tres',
    'planks': 'res://materials/pbr/planks.tres',
    'stone': 'res://materials/pbr/stone.tres',
    'window': 'res://materials/pbr/window_dark.tres',
    'logs': 'res://materials/pbr/pine_needles_bark.tres',
}

sub_resources = {}   # kunci -> (id, teks)
nodes = []


def vec(v):
    return ', '.join(f'{x:.4f}' for x in v)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(v):
    n = math.sqrt(sum(x * x for x in v))
    return tuple(x / n for x in v)


def transform(x_axis, y_axis, z_axis, origin):
    # Transform3D di .tscn ditulis per baris basis.
    rows = [(x_axis[i], y_axis[i], z_axis[i]) for i in range(3)]
    return f'Transform3D({vec(rows[0])}, {vec(rows[1])}, {vec(rows[2])}, {vec(origin)})'


def mesh_resource(kind, size_key, material, props):
    key = (kind, size_key, material)
    if key not in sub_resources:
        rid = f'{kind.lower()}_{len(sub_resources)}'
        body = '\n'.join(f'{k} = {v}' for k, v in props.items())
        sub_resources[key] = (rid, f'[sub_resource type="{kind}" id="{rid}"]\n'
                                   f'material = ExtResource("{material}")\n{body}\n')
    return sub_resources[key][0]


def box(name, parent, size, material, origin, axes=((1, 0, 0), (0, 1, 0), (0, 0, 1))):
    rid = mesh_resource('BoxMesh', tuple(round(s, 4) for s in size), material,
                        {'size': f'Vector3({vec(size)})'})
    nodes.append(f'[node name="{name}" type="MeshInstance3D" parent="{parent}"]\n'
                 f'transform = {transform(*axes, origin)}\n'
                 f'mesh = SubResource("{rid}")\n')


def beam(name, parent, p0, p1, normal, thickness=BEAM, material='timber'):
    """Balok dari p0 ke p1; sumbu Y lokal searah balok (serat kayu ikut arah ini)."""
    d = tuple(b - a for a, b in zip(p0, p1))
    length = math.sqrt(sum(x * x for x in d))
    y_axis = norm(d)
    x_axis = norm(cross(y_axis, normal))
    z_axis = cross(x_axis, y_axis)
    center = tuple((a + b) / 2 for a, b in zip(p0, p1))
    box(name, parent, (thickness, length, thickness), material, center, (x_axis, y_axis, z_axis))


counter = {}


def uid(prefix):
    counter[prefix] = counter.get(prefix, 0) + 1
    return f'{prefix}{counter[prefix]:02d}'


def group(name, parent='Model'):
    nodes.append(f'[node name="{name}" type="Node3D" parent="{parent}"]\n')
    return f'{parent}/{name}'


# --- Fondasi & dinding ------------------------------------------------------
box('Plinth', 'Model', (L + 0.25, PLINTH, D + 0.25), 'stone', (0, PLINTH / 2, 0))
box('DoorStep', 'Model', (1.4, 0.25, 0.5), 'stone', (0, 0.125, D / 2 + 0.375))

walls = group('Walls')
wy = PLINTH + H / 2
box('Front', walls, (L, H, WALL_T), 'plaster', (0, wy, D / 2 - WALL_T / 2))
box('Back', walls, (L, H, WALL_T), 'plaster', (0, wy, -D / 2 + WALL_T / 2))
box('Left', walls, (WALL_T, H, D - 2 * WALL_T), 'plaster', (-L / 2 + WALL_T / 2, wy, 0))
box('Right', walls, (WALL_T, H, D - 2 * WALL_T), 'plaster', (L / 2 - WALL_T / 2, wy, 0))

# Dinding segitiga di ujung (gable). PrismMesh: segitiga di bidang XY lokal.
for side, sx in (('GableLeft', -1), ('GableRight', 1)):
    rid = mesh_resource('PrismMesh', 'gable', 'plaster', {'size': f'Vector3({vec((D, RISE, WALL_T))})'})
    nodes.append(f'[node name="{side}" type="MeshInstance3D" parent="{walls}"]\n'
                 f'transform = {transform((0, 0, 1), (0, 1, 0), (-1, 0, 0), (sx * (L / 2 - WALL_T / 2), WALL_TOP + RISE / 2, 0))}\n'
                 f'mesh = SubResource("{rid}")\n')

# --- Rangka kayu ------------------------------------------------------------
frame = group('TimberFrame')
y_sill = PLINTH + BEAM / 2 + 0.02
y_top = WALL_TOP - BEAM / 2
y_mid = 1.55
win_sill, win_head = 1.6, 2.45


def wall_frame(prefix, point, normal, posts, door=None, windows=(), braces=(), mids=()):
    """Rangka satu dinding. point(u, y) -> titik 3D; u = posisi sepanjang dinding."""
    a, b = posts[0], posts[-1]
    if door:
        beam(uid(prefix + 'Sill'), frame, point(a, y_sill), point(door[0], y_sill), normal)
        beam(uid(prefix + 'Sill'), frame, point(door[1], y_sill), point(b, y_sill), normal)
        beam(uid(prefix + 'DoorHead'), frame, point(door[0], 2.62), point(door[1], 2.62), normal)
    else:
        beam(uid(prefix + 'Sill'), frame, point(a, y_sill), point(b, y_sill), normal)
    beam(uid(prefix + 'TopPlate'), frame, point(a - 0.08, y_top), point(b + 0.08, y_top), normal)
    for u in posts:
        beam(uid(prefix + 'Post'), frame, point(u, y_sill), point(u, y_top), normal)
    for u0, u1 in braces:
        beam(uid(prefix + 'Brace'), frame, point(u0, y_sill), point(u1, y_top), normal, 0.13)
    for u0, u1 in mids:
        beam(uid(prefix + 'Rail'), frame, point(u0, y_mid), point(u1, y_mid), normal, 0.13)
    for c in windows:
        u0, u1 = c - 0.45, c + 0.45
        beam(uid(prefix + 'WinSill'), frame, point(u0 - 0.2, win_sill), point(u1 + 0.2, win_sill), normal, 0.14)
        beam(uid(prefix + 'WinHead'), frame, point(u0 - 0.2, win_head), point(u1 + 0.2, win_head), normal, 0.14)
        beam(uid(prefix + 'WinJamb'), frame, point(u0, win_sill), point(u0, win_head), normal, 0.1)
        beam(uid(prefix + 'WinJamb'), frame, point(u1, win_sill), point(u1, win_head), normal, 0.1)
        for bar in (-0.15, 0.15):
            beam(uid(prefix + 'WinBar'), frame, point(c + bar, win_sill), point(c + bar, win_head), normal, 0.045)
        # Kaca gelap (ruang dalam yang tidak terlihat).
        pane = point(c, (win_sill + win_head) / 2)
        box(uid(prefix + 'WinPane'), frame, (0.8, win_head - win_sill, 0.02), 'window',
            tuple(p - n * 0.02 for p, n in zip(pane, normal)),
            (norm(cross((0, 1, 0), normal)), (0, 1, 0), normal))


fz = D / 2 + 0.03
fx = L / 2 + 0.03
e = L / 2 - 0.08
wall_frame('Front', lambda u, y: (u, y, fz), (0, 0, 1),
           posts=[-e, -2.7, -1.35, -0.6, 0.6, 1.35, 2.7, e], door=(-0.6, 0.6),
           windows=(-2.02, 2.02), braces=((-e, -2.7), (e, 2.7)), mids=((-1.35, -0.6), (0.6, 1.35)))
wall_frame('Back', lambda u, y: (-u, y, -fz), (0, 0, -1),
           posts=[-e, -2.7, -1.35, 0, 1.35, 2.7, e],
           windows=(-2.02, 2.02), braces=((-e, -2.7), (e, 2.7)), mids=((-1.35, 0), (0, 1.35)))
ez = D / 2 - 0.08
wall_frame('Right', lambda u, y: (fx, y, -u), (1, 0, 0),
           posts=[-ez, -0.9, 0.9, ez], windows=(0,), braces=((-ez, -0.9), (ez, 0.9)))
wall_frame('Left', lambda u, y: (-fx, y, u), (-1, 0, 0),
           posts=[-ez, -0.9, 0.9, ez], windows=(0,), braces=((-ez, -0.9), (ez, 0.9)))

# Rangka di dinding gable.
collar_y = WALL_TOP + 1.4
collar_half = (RISE - 1.4) / math.tan(PITCH)
for name, sx in (('GableL', -1), ('GableR', 1)):
    gx = sx * fx
    n = (sx, 0, 0)
    beam(uid(name + 'King'), frame, (gx, WALL_TOP, 0), (gx, RIDGE_Y - 0.2, 0), n)
    beam(uid(name + 'Collar'), frame, (gx, collar_y, -collar_half), (gx, collar_y, collar_half), n, 0.14)
    for z in (-0.9, 0.9):
        beam(uid(name + 'Stud'), frame, (gx, WALL_TOP, z), (gx, collar_y, z), n, 0.12)
    for z in (-D / 2, D / 2):
        beam(uid(name + 'Rake'), frame, (gx, WALL_TOP, z), (gx, RIDGE_Y - 0.1, 0), n)

# Pintu papan.
box('Door', 'Model', (1.08, 2.0, 0.06), 'planks', (0, PLINTH + 1.0 + 0.02, D / 2 + 0.01))

# --- Atap jerami --------------------------------------------------------------
roof = group('Roof')
span = D / 2 + EAVE                  # jarak horizontal bubungan -> tepi atap
slope_len = span / C + 0.25          # +0.25 agar dua sisi bertumpuk di bubungan
roof_len = L + 2 * GABLE_OH
COURSES = 4                          # jumlah lapisan jerami per sisi
COURSE_TILT = math.radians(4)        # tiap lapis sedikit lebih curam -> tepi menonjol
course_len = slope_len / COURSES * 1.25
for name, sz in (('Front', 1), ('Back', -1)):
    for i in range(COURSES):
        # Posisi lapis sepanjang lereng (s=0 di bubungan), lapis bawah sedikit lebih tebal.
        s_mid = -0.25 + (i + 0.5) * slope_len / COURSES
        thick = T * (0.8 + 0.12 * i)
        p = PITCH + COURSE_TILT
        sp, cp = math.sin(p), math.cos(p)
        down = (0, -sp, sz * cp)
        normal = (0, cp, sz * sp)
        base = (0, RIDGE_Y - S * s_mid, sz * C * s_mid)
        lift = T * 0.5 + 0.05 * i
        center = (0, base[1] + C * lift, base[2] + sz * S * lift)
        # Lapis bawah sedikit lebih lebar ke arah gable, seperti ikatan jerami.
        width = roof_len + 0.06 * i
        box(f'Thatch{name}{i + 1}', roof, (width, thick, course_len), 'thatch', center,
            ((sz, 0, 0), normal, down))

# Gulungan jerami di bubungan.
ridge_top = RIDGE_Y + T / C
rid = mesh_resource('CylinderMesh', 'ridge', 'thatch',
                    {'top_radius': '0.4', 'bottom_radius': '0.4', 'height': f'{roof_len + 0.1:.4f}', 'radial_segments': '16'})
nodes.append(f'[node name="RidgeCap" type="MeshInstance3D" parent="{roof}"]\n'
             f'transform = {transform((0, -1, 0), (1, 0, 0), (0, 0, 1), (0, ridge_top - 0.12, 0))}\n'
             f'mesh = SubResource("{rid}")\n')

# Kayu silang (X) di bubungan, khas rumah jerami.
riders = group('RidgeRiders', roof)
n_riders = 9
for i in range(n_riders):
    x = -L / 2 + i * L / (n_riders - 1)
    for sign in (-1, 1):
        th = math.radians(38) * sign
        axes = ((1, 0, 0), (0, math.cos(th), math.sin(th)), (0, -math.sin(th), math.cos(th)))
        box(uid('Rider'), riders, (0.07, 1.5, 0.07), 'timber', (x, ridge_top + 0.35, 0), axes)

# Cerobong batu.
chim_top = RIDGE_Y + 1.1
chim_h = chim_top - WALL_TOP
box('Chimney', 'Model', (0.8, chim_h, 0.8), 'stone', (L / 2 - 1.6, WALL_TOP + chim_h / 2, -0.7))
box('ChimneyCap', 'Model', (0.98, 0.14, 0.98), 'stone', (L / 2 - 1.6, chim_top + 0.07, -0.7))

# Asap dapur dari cerobong (partikel GPU, terbawa angin ke arah +X).
SMOKE_NODE = f'''[node name="ChimneySmoke" type="GPUParticles3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {L / 2 - 1.6:.3f}, {chim_top + 0.3:.3f}, -0.7)
cast_shadow = 0
amount = 36
lifetime = 9.0
preprocess = 9.0
visibility_aabb = AABB(-4, -1, -4, 14, 16, 8)
process_material = SubResource("smoke_process")
draw_pass_1 = SubResource("smoke_quad")
'''
SMOKE_RESOURCES = '''[sub_resource type="Gradient" id="smoke_gradient"]
offsets = PackedFloat32Array(0, 0.12, 0.55, 1)
colors = PackedColorArray(0.78, 0.76, 0.74, 0, 0.72, 0.7, 0.68, 0.5, 0.75, 0.75, 0.76, 0.28, 0.8, 0.8, 0.82, 0)

[sub_resource type="GradientTexture1D" id="smoke_ramp"]
gradient = SubResource("smoke_gradient")

[sub_resource type="Curve" id="smoke_curve"]
_data = [Vector2(0, 0.25), 0.0, 0.0, 0, 0, Vector2(1, 1), 0.0, 0.0, 0, 0]
point_count = 2

[sub_resource type="CurveTexture" id="smoke_scale"]
curve = SubResource("smoke_curve")

[sub_resource type="ParticleProcessMaterial" id="smoke_process"]
direction = Vector3(0, 1, 0)
spread = 10.0
initial_velocity_min = 0.5
initial_velocity_max = 0.9
gravity = Vector3(0.32, 0.16, 0.1)
damping_min = 0.1
damping_max = 0.3
angle_min = -180.0
angle_max = 180.0
angular_velocity_min = -12.0
angular_velocity_max = 12.0
scale_min = 0.9
scale_max = 1.5
scale_curve = SubResource("smoke_scale")
color_ramp = SubResource("smoke_ramp")
turbulence_enabled = true
turbulence_noise_strength = 0.5
turbulence_noise_scale = 3.5

[sub_resource type="StandardMaterial3D" id="smoke_material"]
transparency = 1
vertex_color_use_as_albedo = true
albedo_texture = ExtResource("smoke_tex")
billboard_mode = 3
billboard_keep_scale = true
particles_anim_h_frames = 1
particles_anim_v_frames = 1
proximity_fade_enabled = true
proximity_fade_distance = 0.6

[sub_resource type="QuadMesh" id="smoke_quad"]
material = SubResource("smoke_material")
size = Vector2(1.8, 1.8)
'''

# Tumpukan kayu bakar di dinding gable kanan (silang dengan dua tiang penahan).
woodpile = group('Woodpile')
pile_x = L / 2 + 0.55
pile_len = 2.6
rng_logs = __import__('random').Random(7)
log_r = 0.09
rows = 6
for row in range(rows):
    count = int(pile_len / (log_r * 2.1))
    for k in range(count):
        z = -pile_len / 2 + (k + 0.5 + (row % 2) * 0.5) * log_r * 2.1
        if z > pile_len / 2:
            continue
        r = log_r * rng_logs.uniform(0.8, 1.15)
        y = PLINTH * 0 + log_r + row * log_r * 1.8
        rid_log = mesh_resource('CylinderMesh', ('log', round(r, 3)), 'logs',
                                {'top_radius': f'{r:.3f}', 'bottom_radius': f'{r:.3f}', 'height': '0.62', 'radial_segments': '7', 'rings': '1'})
        # Kayu tidur searah X (ujung potongan menghadap keluar).
        jitter = rng_logs.uniform(-0.04, 0.04)
        nodes.append(f'[node name="{uid("Log")}" type="MeshInstance3D" parent="{woodpile}"]\n'
                     f'transform = {transform((0, -1, 0), (1, 0, 0), (0, 0, 1), (pile_x + jitter, y, z))}\n'
                     f'mesh = SubResource("{rid_log}")\n')
for z in (-pile_len / 2 - 0.08, pile_len / 2 + 0.08):
    box(uid('PileStake'), woodpile, (0.08, rows * log_r * 1.8 + 0.15, 0.08), 'timber',
        (pile_x, (rows * log_r * 1.8 + 0.15) / 2, z))

# --- Tulis scene ---------------------------------------------------------------
body_h = ridge_top + 0.5
out = ['[gd_scene format=3]\n']
for key, path in MATERIALS.items():
    out.append(f'[ext_resource type="Material" path="{path}" id="{key}"]')
out.append('[ext_resource type="Texture2D" path="res://assets/textures/decals/mud_patch.png" id="mud"]')
out.append('[ext_resource type="Texture2D" path="res://assets/textures/fx/smoke_puff.png" id="smoke_tex"]')
out.append('[ext_resource type="Texture2D" path="res://assets/textures/decals/mud_patch_nor.png" id="mud_nor"]')
out.append('')
for rid_, text in sub_resources.values():
    out.append(text)
out.append(SMOKE_RESOURCES)
out.append(f'''[sub_resource type="BoxShape3D" id="shape_house"]
size = Vector3({vec((roof_len, body_h, D + 2 * EAVE))})

[node name="House" type="Node3D" groups=["movable"]]

[node name="Model" type="Node3D" parent="."]
''')
out.extend(nodes)
out.append(SMOKE_NODE)
out.append(f'''[node name="MudDecal" type="Decal" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.2, 0.6)
size = Vector3({vec((L + 4.5, 1.6, D + 5.5))})
texture_albedo = ExtResource("mud")
texture_normal = ExtResource("mud_nor")
normal_fade = 0.3
upper_fade = 0.2
lower_fade = 0.4
cull_mask = 1

[node name="Body" type="StaticBody3D" parent="."]
collision_layer = 2
collision_mask = 0

[node name="Shape" type="CollisionShape3D" parent="Body"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {body_h / 2:.4f}, 0)
shape = SubResource("shape_house")
''')
dest = Path(__file__).resolve().parent.parent / 'scenes' / 'props' / 'house.tscn'
dest.write_text('\n'.join(out))
print(f'{dest}: {len(nodes)} node, {len(sub_resources)} mesh, bubungan {ridge_top:.2f} m')
