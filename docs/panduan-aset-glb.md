# Panduan mengganti placeholder dengan model .glb

## Struktur `scenes/main.tscn`

```
Main (Node3D)
├─ Environment      WorldEnvironment: langit, ACES, ambient, fog + volumetric fog
├─ Lighting
│  └─ Sun           DirectionalLight3D: matahari sore, shadow PSSM 4 split
├─ Terrain          StaticBody3D, group "terrain", layer 1 (ground), terrain.gd
├─ Fields           ladang gandum (wheat_field.gd), tidak bisa digeser
├─ MovableProps     semua yang bisa digeser saat runtime
│  ├─ House
│  ├─ Fences/FenceXX
│  └─ Trees/TreeXXX
├─ Camera           orbit_camera.gd (orbit 360°, zoom, geser)
├─ ObjectMover      object_mover.gd (klik kiri untuk geser)
└─ HUD
```

## Rumah timber-frame (`scenes/props/house.tscn`)

Rumah dibuat oleh generator `tools/generate_house.py` dari bentuk dasar + material
PBR di `materials/pbr/` (tekstur Poly Haven, lihat `assets/CREDITS.md`).
Untuk mengubah ukuran (panjang, lebar, tinggi dinding, kemiringan atap, jumlah lapis
jerami), ubah konstanta di atas file itu lalu jalankan:

    python3 tools/generate_house.py

Perubahan manual di `house.tscn` akan tertimpa saat generator dijalankan ulang.
Material (`materials/pbr/*.tres`) aman diedit langsung: warna, skala tekstur
(`uv1_scale`), kekuatan normal map.

## Pola setiap prop (rumah, pagar, pohon, tong, ember, peti)

```
NamaProp (Node3D)          ← root, WAJIB masuk group "movable"
├─ Model (Node3D)          ← isi visual; ganti isinya dengan .glb
└─ Body (StaticBody3D)     ← collision_layer = 2 (movable), collision_mask = 0
   └─ Shape (CollisionShape3D)
```

- **Root** yang masuk group `movable`. Yang dipindah oleh ObjectMover adalah root,
  jadi Model dan Body ikut bergerak.
- **Origin root harus di dasar model** (titik yang menyentuh tanah), karena
  objek ditempelkan ke tanah memakai posisi root.
- **Body** hanya untuk diklik. Ray dari kamera harus mengenai shape ini.
  Mesh tanpa collision tidak bisa diklik.

## Langkah mengganti dengan .glb

1. Salin file `.glb` ke proyek, misalnya `assets/models/rumah.glb`.
2. Buka scene prop-nya, misalnya `scenes/props/house.tscn`.
3. Hapus semua anak node `Model`.
4. Seret `rumah.glb` dari FileSystem ke dalam node `Model`.
5. Atur posisi/skala supaya dasar rumah tepat di y = 0 dan menghadap +Z.
6. Sesuaikan `Body/Shape` agar membungkus model:
   - Rumah / pagar: `BoxShape3D`.
   - Pohon: `CylinderShape3D` untuk batang + `SphereShape3D` untuk mahkota
     (supaya pohon bisa diklik di daunnya juga).
   - Bentuk rumit: pilih MeshInstance3D di dalam .glb, lalu menu
     **Mesh → Create Collision Shape → Simplified Convex**, dan pindahkan
     hasilnya ke bawah `Body`.
7. Simpan. Semua instance di `main.tscn` otomatis ikut berubah.

Jangan pakai opsi impor `-col` / "Generate Collision" bawaan .glb untuk prop yang
bisa digeser, karena body yang dibuatnya ada di layer 1 (ground). Akibatnya objek
lain bisa ikut "berdiri" di atasnya saat digeser.

## Daun dan tanaman dari .glb

- Agar daun .glb ikut bergoyang angin, ganti material daunnya dengan
  `ShaderMaterial` berisi `shaders/foliage_wind.gdshader`:
  - Isi `albedo_texture` dengan tekstur daun (yang ber-alpha).
  - `procedural_leaf_mask = false`, `use_vertex_color = false`.
  - `sway_base` = tinggi mulai mahkota, `sway_height` = tinggi mahkota (meter, ruang model).
- Highlight seleksi pada daun ber-alpha memakai parameter `highlight_amount`
  milik shader ini. Material StandardMaterial3D yang transparan tidak diberi
  overlay; yang terlihat hanya cincin seleksi di tanah.

## Layer fisika

| Layer | Nama    | Dipakai oleh                         |
|-------|---------|--------------------------------------|
| 1     | ground  | Terrain (dan permukaan lain untuk berpijak) |
| 2     | movable | `Body` setiap prop yang bisa digeser |
