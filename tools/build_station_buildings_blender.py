"""
Build 12 curated GTA-3 / San Andreas / Persona 3 / Akihabara / Frutiger Aero / Brutalist
PS2-era station buildings in Blender 5.3 with Screaming Brain Studios (SBS) photo textures
and box-projected UVs, ready for Godot's anime/PS2 shader (ps2_nagai.gdshader).

Exports:
  - assets/models/buildings/station_curated_buildings.blend (full showcase street)
  - assets/models/buildings/<name>.glb (12 individual origin-at-0,0,0 GLBs)
"""
import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

ROOT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
SBS = os.path.join(ROOT, "assets/textures/SBS Textures")
OUT_DIR = os.path.join(ROOT, "assets/models/buildings")
os.makedirs(OUT_DIR, exist_ok=True)

# Verified SBS photo-texture paths
TEX = {
    "concrete_clean": os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_01-512x512.png"),
    "concrete_raw":   os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_05-512x512.png"),
    "concrete_dark":  os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_07-512x512.png"),
    "metal_panel":    os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Metal/Photoreal_Metal_02-512x512.png"),
    "metal_dark":     os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Metal/Photoreal_Metal_06-512x512.png"),
    "tile_facade":    os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Tile/Photoreal_Tile_02-512x512.png"),
    "tile_cream":     os.path.join(SBS, "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Tile/Photoreal_Tile_05-512x512.png"),
    "wall_stucco":    os.path.join(SBS, "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Wall/Wall_02-256x256.png"),
    "wall_stone":     os.path.join(SBS, "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Wall/Wall_07-256x256.png"),
    "roof_slate":     os.path.join(SBS, "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Roof/Roof_04-256x256.png"),
    "brick_red":      os.path.join(SBS, "SBS - Tiny Texture Pack 2 - 256x256/256x256/Brick/Brick_03-256x256.png"),
    "brick_brown":    os.path.join(SBS, "SBS - Tiny Texture Pack 2 - 256x256/256x256/Brick/Brick_09-256x256.png"),
}

_IMG_CACHE = {}
_MAT_CACHE = {}


def _load_img(key):
    if key in _IMG_CACHE:
        return _IMG_CACHE[key]
    p = TEX.get(key)
    if not p or not os.path.exists(p):
        return None
    img = bpy.data.images.load(p, check_existing=True)
    try:
        img.pack()
    except Exception:
        pass
    _IMG_CACHE[key] = img
    return img


def get_mat(name, color, tex_key=None, rough=0.72, metal=0.05, emit=0.0):
    if name in _MAT_CACHE:
        return _MAT_CACHE[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit > 0.0:
        bsdf.inputs["Emission Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit
    img = _load_img(tex_key) if tex_key else None
    if img is not None:
        tex_n = nt.nodes.new("ShaderNodeTexImage")
        tex_n.image = img
        mix_n = nt.nodes.new("ShaderNodeMix")
        mix_n.data_type = "RGBA"
        mix_n.blend_type = "MULTIPLY"
        mix_n.inputs["Factor"].default_value = 1.0
        mix_n.inputs["B"].default_value = (color[0], color[1], color[2], 1.0)
        nt.links.new(tex_n.outputs["Color"], mix_n.inputs["A"])
        nt.links.new(mix_n.outputs["Result"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    _MAT_CACHE[name] = mat
    return mat


def init_materials():
    _MAT_CACHE.clear()
    _IMG_CACHE.clear()
    return {
        "brick_warm":   get_mat("M_BrickWarm",    (0.76, 0.42, 0.32), "brick_red",     0.82, 0.0),
        "brick_brown":  get_mat("M_BrickBrown",   (0.58, 0.38, 0.28), "brick_brown",   0.84, 0.0),
        "stucco_cream": get_mat("M_StuccoCream",  (0.95, 0.90, 0.80), "wall_stucco",   0.78, 0.0),
        "stucco_peach": get_mat("M_StuccoPeach",  (0.94, 0.78, 0.64), "wall_stucco",   0.78, 0.0),
        "stone_mall":   get_mat("M_StoneMall",    (0.84, 0.80, 0.72), "wall_stone",    0.76, 0.0),
        "tile_white":   get_mat("M_TileWhite",    (0.94, 0.96, 0.98), "tile_cream",    0.55, 0.05),
        "tile_akiba":   get_mat("M_TileAkiba",    (0.78, 0.82, 0.86), "tile_facade",   0.62, 0.08),
        "conc_clean":   get_mat("M_ConcClean",    (0.84, 0.86, 0.88), "concrete_clean",0.74, 0.04),
        "conc_brutal":  get_mat("M_ConcBrutal",   (0.52, 0.50, 0.48), "concrete_raw",  0.88, 0.04),
        "conc_dark":    get_mat("M_ConcDark",     (0.32, 0.33, 0.35), "concrete_dark", 0.86, 0.08),
        "metal_trim":   get_mat("M_MetalTrim",    (0.46, 0.50, 0.56), "metal_panel",   0.42, 0.65),
        "metal_dark":   get_mat("M_MetalDark",    (0.24, 0.26, 0.30), "metal_dark",    0.52, 0.65),
        "metal_rust":   get_mat("M_MetalRust",    (0.58, 0.30, 0.18), "metal_dark",    0.76, 0.35),
        "roof_dark":    get_mat("M_RoofDark",     (0.32, 0.35, 0.40), "roof_slate",    0.82, 0.05),
        "wood_bar":     get_mat("M_WoodBar",      (0.38, 0.22, 0.12), "wall_stucco",   0.68, 0.0),
        "aero_white":   get_mat("M_AeroWhite",    (0.96, 0.99, 1.00), None,            0.18, 0.08),
        "glass_aqua":   get_mat("M_GlassAqua",    (0.22, 0.78, 0.94), None,            0.12, 0.15, 0.35),
        "glass_warm":   get_mat("M_GlassWarm",    (1.00, 0.82, 0.46), None,            0.18, 0.05, 1.35),
        "glass_office": get_mat("M_GlassOffice",  (0.32, 0.52, 0.72), None,            0.15, 0.25, 0.22),
        "awning_red":   get_mat("M_AwningRed",    (0.86, 0.22, 0.20), None,            0.70, 0.0),
        "awning_teal":  get_mat("M_AwningTeal",   (0.14, 0.66, 0.62), None,            0.70, 0.0),
        "awning_blue":  get_mat("M_AwningBlue",   (0.18, 0.42, 0.84), None,            0.70, 0.0),
        "neon_cyan":    get_mat("M_NeonCyan",     (0.18, 0.92, 1.00), None,            0.20, 0.0, 2.2),
        "neon_pink":    get_mat("M_NeonPink",     (1.00, 0.22, 0.62), None,            0.20, 0.0, 2.2),
        "neon_amber":   get_mat("M_NeonAmber",    (1.00, 0.66, 0.14), None,            0.20, 0.0, 2.2),
        "neon_green":   get_mat("M_NeonGreen",    (0.22, 0.96, 0.54), None,            0.20, 0.0, 2.0),
        "neon_red":     get_mat("M_NeonRed",      (1.00, 0.24, 0.18), None,            0.20, 0.0, 2.2),
    }


class BuildingBuilder:
    """Clean per-primitive BMesh builder -> zero non-manifold welds, box-projected UVs."""

    def __init__(self, name, mats):
        self.name = name
        self.mats = mats
        self.mat_list = []
        self.mat_idx = {}
        self.bm = bmesh.new()

    def _mi(self, key):
        if key not in self.mat_idx:
            self.mat_idx[key] = len(self.mat_list)
            self.mat_list.append(self.mats[key])
        return self.mat_idx[key]

    def _append_tmp(self, tmp, mat_key, xf=None):
        if xf is not None:
            bmesh.ops.transform(tmp, matrix=xf, verts=tmp.verts)
        mi = self._mi(mat_key)
        vmap = {}
        for v in tmp.verts:
            vmap[v] = self.bm.verts.new(v.co)
        for f in tmp.faces:
            try:
                nf = self.bm.faces.new([vmap[v] for v in f.verts])
                nf.material_index = mi
                nf.smooth = False
            except ValueError:
                pass
        tmp.free()

    def box(self, cx, cy, z0, sx, sy, sz, mat_key, rot_z=0.0):
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        xf = Matrix.Translation((cx, cy, z0 + sz * 0.5)) @ Matrix.Rotation(rot_z, 4, "Z") @ Matrix.Diagonal((sx, sy, sz, 1.0))
        self._append_tmp(tmp, mat_key, xf)

    def cyl(self, cx, cy, z0, r, sz, segs, mat_key, rot_z=0.0):
        tmp = bmesh.new()
        bmesh.ops.create_cone(tmp, cap_ends=True, cap_tris=False, segments=segs, radius1=r, radius2=r, depth=sz)
        xf = Matrix.Translation((cx, cy, z0 + sz * 0.5)) @ Matrix.Rotation(rot_z, 4, "Z")
        self._append_tmp(tmp, mat_key, xf)

    def wedge_awning(self, cx, cy, z0, sx, sy, sz, mat_key, facing_neg_y=True):
        """Sloped storefront awning projecting along -Y (front) or +Y."""
        tmp = bmesh.new()
        hx, hy = sx * 0.5, sy * 0.5
        if facing_neg_y:
            # Back at +hy is taller (sz), front at -hy is lower (sz * 0.25)
            verts = [
                tmp.verts.new((-hx, -hy, 0.0)),
                tmp.verts.new(( hx, -hy, 0.0)),
                tmp.verts.new(( hx,  hy, 0.0)),
                tmp.verts.new((-hx,  hy, 0.0)),
                tmp.verts.new((-hx, -hy, sz * 0.25)),
                tmp.verts.new(( hx, -hy, sz * 0.25)),
                tmp.verts.new(( hx,  hy, sz)),
                tmp.verts.new((-hx,  hy, sz)),
            ]
        else:
            verts = [
                tmp.verts.new((-hx, -hy, 0.0)),
                tmp.verts.new(( hx, -hy, 0.0)),
                tmp.verts.new(( hx,  hy, 0.0)),
                tmp.verts.new((-hx,  hy, 0.0)),
                tmp.verts.new((-hx, -hy, sz)),
                tmp.verts.new(( hx, -hy, sz)),
                tmp.verts.new(( hx,  hy, sz * 0.25)),
                tmp.verts.new((-hx,  hy, sz * 0.25)),
            ]
        faces = [
            (0, 3, 2, 1), (4, 5, 6, 7),
            (0, 1, 5, 4), (2, 3, 7, 6),
            (0, 4, 7, 3), (1, 2, 6, 5),
        ]
        for fi in faces:
            tmp.faces.new([verts[i] for i in fi])
        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
        self._append_tmp(tmp, mat_key, Matrix.Translation((cx, cy, z0)))

    def window_row(self, y_face, z_base, xs, w, h, glass_key="glass_warm", frame_key="metal_dark", normal_neg_y=True):
        """Projecting framed window row cleanly offset from wall so zero z-fighting."""
        sgn = -1.0 if normal_neg_y else 1.0
        for x in xs:
            self.box(x, y_face + sgn * 0.09, z_base, w + 0.24, 0.16, h + 0.24, frame_key)
            self.box(x, y_face + sgn * 0.18, z_base + 0.10, w, 0.06, h, glass_key)
            # Window sill
            self.box(x, y_face + sgn * 0.20, z_base - 0.10, w + 0.36, 0.28, 0.12, frame_key)

    def side_window_row(self, x_face, z_base, ys, w, h, glass_key="glass_warm", frame_key="metal_dark", normal_pos_x=True):
        sgn = 1.0 if normal_pos_x else -1.0
        for y in ys:
            self.box(x_face + sgn * 0.09, y, z_base, 0.16, w + 0.24, h + 0.24, frame_key)
            self.box(x_face + sgn * 0.18, y, z_base + 0.10, 0.06, w, h, glass_key)

    def hvac_unit(self, cx, cy, z0, sx=1.6, sy=1.2, sz=0.95):
        self.box(cx, cy, z0, sx, sy, sz, "metal_trim")
        self.box(cx, cy, z0 + sz, sx * 0.72, sy * 0.72, 0.12, "metal_dark")

    def finalize(self, collection):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        bmesh.ops.dissolve_degenerate(self.bm, dist=0.001, edges=self.bm.edges)
        uv_layer = self.bm.loops.layers.uv.verify()
        scale = 0.28  # ~3.5 m per tile
        for f in self.bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for l in f.loops:
                co = l.vert.co
                if az >= ax and az >= ay:
                    l[uv_layer].uv = (co.x * scale, co.y * scale)
                elif ax >= ay:
                    l[uv_layer].uv = (co.y * scale, co.z * scale)
                else:
                    l[uv_layer].uv = (co.x * scale, co.z * scale)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for m in self.mat_list:
            mesh.materials.append(m)
        obj = bpy.data.objects.new(self.name, mesh)
        collection.objects.link(obj)
        return obj


# ---------------------------------------------------------------------------
# 12 Curated GTA-Style PS2 Station Buildings (Front faces -Y, Ground Z = 0)
# ---------------------------------------------------------------------------

def build_spacer_bar(mats, col):
    b = BuildingBuilder("Bldg_SpacerBar_Corner", mats)
    # Ground-floor dark wood tavern base + 2 upper brick floors
    b.box(0, 0, 0.0, 14.0, 11.0, 4.2, "wood_bar")
    b.box(0, 0, 4.2, 13.8, 10.8, 7.6, "brick_warm")
    # Projecting stone cornice & parapet
    b.box(0, 0, 11.8, 14.4, 11.4, 0.65, "stone_mall")
    b.box(0, 0, 12.45, 13.6, 10.6, 0.45, "roof_dark")
    # Ground-floor bar entrance & warm pub windows
    b.box(-3.6, -5.62, 0.0, 2.4, 0.24, 3.0, "metal_dark")
    b.box(-3.6, -5.74, 0.15, 1.9, 0.08, 2.65, "glass_warm")
    b.window_row(-5.5, 1.0, [0.4, 3.8], 2.4, 2.1, "glass_warm", "wood_bar")
    # Striped red pub awning across front
    b.wedge_awning(0.0, -6.35, 3.3, 13.2, 1.7, 1.05, "awning_red")
    # Upper floor brick apartment windows (front + right side)
    b.window_row(-5.4, 5.2, [-4.2, -1.4, 1.4, 4.2], 1.5, 1.9, "glass_warm", "stone_mall")
    b.window_row(-5.4, 8.6, [-4.2, -1.4, 1.4, 4.2], 1.5, 1.9, "glass_office", "stone_mall")
    b.side_window_row(6.9, 5.2, [-2.4, 1.8], 1.5, 1.9, "glass_warm", "stone_mall")
    b.side_window_row(6.9, 8.6, [-2.4, 1.8], 1.5, 1.9, "glass_office", "stone_mall")
    # Vertical glowing neon BAR blade sign + rooftop marquee
    b.box(-6.9, -5.8, 4.8, 0.45, 1.3, 5.2, "metal_dark")
    b.box(-7.05, -6.1, 5.0, 0.20, 0.9, 4.8, "neon_amber")
    b.box(0.0, -5.5, 12.6, 8.2, 0.45, 1.8, "metal_dark")
    b.box(0.0, -5.78, 12.8, 7.6, 0.12, 1.4, "neon_pink")
    b.hvac_unit(3.2, 1.8, 12.9)
    return b.finalize(col)


def build_mahjong_parlor(mats, col):
    b = BuildingBuilder("Bldg_MahjongParlor", mats)
    # 4-story Shinjuku / Akihabara tiled commercial tower
    b.box(0, 0, 0.0, 12.0, 12.0, 16.0, "tile_akiba")
    b.box(0, 0, 15.92, 12.4, 12.4, 0.63, "metal_dark")
    # Recessed glowing ground-floor entrance + marquee canopy
    b.box(0.0, -6.02, 0.02, 5.4, 0.36, 3.38, "metal_dark")
    b.box(0.0, -6.18, 0.15, 4.6, 0.16, 3.0, "glass_warm")
    b.box(0.0, -6.85, 3.5, 11.4, 2.2, 0.95, "metal_dark")
    b.box(0.0, -7.96, 3.65, 10.8, 0.16, 0.65, "neon_green")
    # Glowing 2nd/3rd/4th floor parlor windows
    for zf, gk in [(5.6, "glass_warm"), (9.4, "glass_warm"), (13.0, "glass_office")]:
        b.window_row(-6.0, zf, [-3.6, 0.0, 3.6], 2.3, 2.0, gk, "metal_dark")
    # Stacked Akihabara vertical neon signboards on left & right edges
    for sx, nc in [(-6.20, "neon_red"), (6.20, "neon_cyan")]:
        b.box(sx, -5.6, 5.0, 0.65, 1.4, 9.8, "metal_dark")
        b.box(sx + (-0.28 if sx < 0 else 0.28), -5.8, 5.3, 0.18, 1.0, 9.2, nc)
    # Rooftop glowing neon sign frame
    b.box(0.0, -4.6, 16.45, 9.0, 0.6, 3.3, "metal_dark")
    b.box(0.0, -4.88, 16.85, 8.2, 0.18, 2.6, "neon_amber")
    b.hvac_unit(-2.6, 2.5, 16.45)
    b.hvac_unit(2.6, 2.5, 16.45)
    return b.finalize(col)


def build_frutiger_atrium(mats, col):
    b = BuildingBuilder("Bldg_FrutigerAtrium", mats)
    # Glossy Frutiger Aero white curved-octagonal glass gallery & aquarium pavilion
    b.cyl(0, 0, 0.0, 8.6, 1.08, 12, "aero_white")
    b.cyl(0, 0, 0.92, 7.6, 10.68, 12, "glass_aqua")
    # Glossy white sculptural floor rings & roof halo (embedded cleanly into glass core)
    for zr in [1.15, 4.8, 8.4, 11.25]:
        b.cyl(0, 0, zr, 8.4, 0.55, 12, "aero_white")
    b.cyl(0, 0, 11.65, 6.2, 2.75, 12, "glass_aqua")
    b.cyl(0, 0, 14.20, 6.8, 0.55, 12, "aero_white")
    # Glowing cyan Frutiger Aero halo ring at crown
    b.cyl(0, 0, 14.65, 4.4, 0.42, 12, "neon_cyan")
    # Cantilevered front entrance portico
    b.box(0, -8.1, 0.04, 6.8, 3.8, 4.16, "aero_white")
    b.box(0, -9.96, 0.2, 4.8, 0.22, 3.2, "glass_warm")
    b.box(0, -9.98, 3.6, 6.2, 0.22, 0.35, "neon_cyan")
    return b.finalize(col)


def build_apartment_tower(mats, col):
    b = BuildingBuilder("Bldg_ApartmentTower", mats)
    # 6-story sunny Mediterranean/Tokyo mid-rise apartment with cantilevered balconies
    b.box(0, 0, 0.0, 15.0, 12.0, 3.9, "stone_mall")
    b.box(0, 0, 3.8, 14.6, 11.6, 18.3, "stucco_cream")
    b.box(0, 0, 21.95, 15.2, 12.2, 0.72, "stucco_peach")
    # Ground-floor lobby portico + teal canopy
    b.box(0, -6.02, 0.02, 4.8, 0.36, 3.18, "metal_dark")
    b.box(0, -6.18, 0.15, 4.0, 0.16, 2.85, "glass_warm")
    b.wedge_awning(0, -6.70, 3.0, 6.4, 1.65, 0.75, "awning_teal")
    # 5 floors of balconies with sliding glass doors & railing slabs
    for fl in range(5):
        zf = 4.4 + fl * 3.4
        for bx in [-4.4, 0.0, 4.4]:
            b.box(bx, -6.35, zf, 3.6, 1.6, 0.22, "conc_clean")
            b.box(bx, -7.08, zf + 0.16, 3.6, 0.16, 1.0, "stucco_peach")
            b.box(bx, -5.82, zf + 0.22, 2.6, 0.18, 2.35, "glass_warm" if (fl + int(bx)) % 2 == 0 else "glass_office")
    # Rooftop penthouse studio & solar collector
    b.box(0, 1.0, 22.55, 8.6, 6.4, 3.3, "stucco_cream")
    b.window_row(-2.2, 23.4, [-2.2, 2.2], 2.2, 1.8, "glass_warm", "metal_dark")
    b.hvac_unit(-4.8, 2.0, 22.55)
    return b.finalize(col)


def build_konbini_shop(mats, col):
    b = BuildingBuilder("Bldg_KonbiniShop", mats)
    # 3-story corner block with bright 24H Space Konbini on ground floor
    b.box(0, 0, 0.0, 13.0, 10.5, 3.9, "tile_white")
    b.box(0, 0, 3.8, 12.8, 10.3, 7.3, "stucco_cream")
    b.box(0, 0, 10.95, 13.2, 10.7, 0.58, "conc_clean")
    # Wide glowing konbini storefront glass + tri-color glowing fascia
    b.box(0, -5.22, 0.2, 11.2, 0.24, 2.65, "glass_warm")
    b.box(0, -5.75, 3.1, 13.4, 1.4, 0.85, "aero_white")
    b.box(0, -6.42, 3.62, 13.2, 0.16, 0.22, "neon_cyan")
    b.box(0, -6.42, 3.36, 13.2, 0.16, 0.22, "neon_green")
    b.box(0, -6.42, 3.12, 13.2, 0.16, 0.20, "neon_amber")
    # Upper apartment windows + wall AC units
    b.window_row(-5.15, 4.8, [-3.8, 0.0, 3.8], 2.0, 1.8, "glass_office", "metal_trim")
    b.window_row(-5.15, 8.0, [-3.8, 0.0, 3.8], 2.0, 1.8, "glass_warm", "metal_trim")
    b.hvac_unit(-4.2, -5.35, 4.4, 0.85, 0.55, 0.6)
    b.hvac_unit(4.2, -5.35, 7.6, 0.85, 0.55, 0.6)
    b.hvac_unit(0.0, 1.5, 11.45)
    return b.finalize(col)


def build_akiba_pencil(mats, col):
    b = BuildingBuilder("Bldg_AkibaPencil", mats)
    # Tall, narrow 6-story Akihabara hobby & electronics pencil tower
    b.box(0, 0, 0.0, 8.4, 10.0, 22.0, "tile_akiba")
    b.box(0, 0, 22.0, 8.8, 10.4, 0.55, "metal_dark")
    # Ground-floor neon shopfront
    b.box(0, -5.12, 0.15, 6.6, 0.14, 3.0, "glass_warm")
    b.box(0, -5.65, 3.3, 8.6, 1.2, 0.75, "awning_blue")
    # Dense upper facade windows + layered vertical neon blades
    for fl in range(5):
        zf = 5.0 + fl * 3.3
        b.window_row(-5.0, zf, [-2.0, 2.0], 2.4, 1.8, "glass_aqua" if fl % 2 == 0 else "glass_warm", "metal_dark")
    # 3 staggered neon billboards on facade & sides
    b.box(-4.55, -4.4, 5.2, 0.45, 1.4, 14.0, "metal_dark")
    b.box(-4.82, -4.6, 5.6, 0.12, 1.0, 13.2, "neon_pink")
    b.box(4.55, -4.4, 7.8, 0.45, 1.4, 12.2, "metal_dark")
    b.box(4.82, -4.6, 8.2, 0.12, 1.0, 11.4, "neon_cyan")
    # Tall rooftop billboard tower
    b.box(0, -3.6, 22.55, 7.4, 0.6, 4.8, "metal_dark")
    b.box(0, -3.96, 22.85, 6.8, 0.12, 4.2, "neon_amber")
    return b.finalize(col)


def build_paulownia_arcade(mats, col):
    b = BuildingBuilder("Bldg_PaulowniaArcade", mats)
    # Persona 3 Paulownia Mall-inspired 2-story classical colonnade & boutique strip
    b.box(0, 0, 0.0, 18.0, 10.0, 9.2, "stone_mall")
    b.box(0, 0, 9.2, 18.6, 10.6, 0.75, "stucco_cream")
    b.box(0, 0, 9.95, 17.6, 9.6, 0.45, "roof_dark")
    # Classical stone pilasters framing 4 shop bays
    for px in [-8.4, -4.2, 0.0, 4.2, 8.4]:
        b.box(px, -5.28, 0.0, 0.72, 0.56, 9.2, "stucco_cream")
    # Ground-floor boutique windows & alternating awnings
    for idx, sx in enumerate([-6.3, -2.1, 2.1, 6.3]):
        b.box(sx, -4.98, 0.25, 3.1, 0.26, 2.8, "glass_warm")
        b.wedge_awning(sx, -5.55, 3.25, 3.4, 1.65, 0.75, "awning_blue" if idx % 2 == 0 else "awning_teal")
        # Illuminated shop nameplate
        b.box(sx, -5.04, 4.15, 2.8, 0.26, 0.55, "neon_cyan" if idx % 2 == 0 else "neon_amber")
    # Warm 2nd-floor mall windows
    b.window_row(-5.0, 5.4, [-6.3, -2.1, 2.1, 6.3], 2.5, 2.4, "glass_warm", "stucco_cream")
    return b.finalize(col)


def build_coalition_civic(mats, col):
    b = BuildingBuilder("Bldg_CoalitionCivic", mats)
    # Clean Starfleet / Coalition white concrete & brushed steel operations pavilion
    b.box(0, 0, 0.0, 18.0, 13.0, 1.0, "conc_clean")
    b.box(0, 0.6, 1.0, 16.0, 11.0, 9.5, "aero_white")
    # Dramatic cantilevered roof wing
    b.box(0, -0.6, 10.5, 19.6, 14.8, 1.1, "conc_clean")
    b.box(0, -8.06, 10.85, 18.4, 0.12, 0.35, "neon_cyan")
    # Front colonnade pillars
    for px in [-7.2, -3.6, 3.6, 7.2]:
        b.box(px, -6.2, 1.0, 0.85, 0.85, 9.5, "metal_trim")
    # Wide glass civic entrance + upper ops windows
    b.box(0, -5.02, 1.0, 6.2, 0.18, 4.2, "glass_aqua")
    b.window_row(-4.9, 6.0, [-5.2, 0.0, 5.2], 3.8, 2.4, "glass_office", "metal_trim")
    # Rooftop comms mast
    b.cyl(5.2, 2.0, 11.6, 0.45, 5.8, 8, "metal_trim")
    b.cyl(5.2, 2.0, 17.4, 0.22, 0.45, 8, "neon_cyan")
    return b.finalize(col)


def build_nyc_brownstone(mats, col):
    b = BuildingBuilder("Bldg_NYC_Brownstone", mats)
    # Classic 4-story Manhattan corner brick/limestone block + wooden rooftop water tower
    b.box(0, 0, 0.0, 15.0, 12.0, 3.8, "stone_mall")
    b.box(0, 0, 3.8, 14.8, 11.8, 12.0, "brick_brown")
    b.box(0, 0, 15.8, 15.6, 12.6, 0.85, "stone_mall")
    # Ground-floor deli/exchange storefront
    b.box(-3.2, -5.98, 0.15, 4.2, 0.26, 2.8, "glass_warm")
    b.box(3.2, -5.98, 0.15, 4.2, 0.26, 2.8, "glass_warm")
    b.wedge_awning(0, -6.60, 3.1, 13.8, 1.65, 0.75, "awning_red")
    # 3 upper floors of multi-pane NYC windows + fire-escape balcony rails
    for fl in range(3):
        zf = 4.8 + fl * 3.5
        b.window_row(-5.9, zf, [-4.8, -1.6, 1.6, 4.8], 1.7, 2.1, "glass_warm" if fl == 0 else "glass_office", "stone_mall")
        b.box(0.0, -6.55, zf - 0.15, 6.4, 1.1, 0.16, "metal_dark")
        b.box(0.0, -7.06, zf, 6.4, 0.10, 0.85, "metal_dark")
    # Classic NYC rooftop water tower
    for lx, ly in [(3.2, 1.2), (5.0, 1.2), (3.2, 3.0), (5.0, 3.0)]:
        b.box(lx, ly, 16.65, 0.24, 0.24, 2.4, "metal_dark")
    b.cyl(4.1, 2.1, 19.05, 1.65, 2.8, 10, "wood_bar")
    b.cyl(4.1, 2.1, 21.85, 1.85, 0.65, 10, "roof_dark")
    return b.finalize(col)


def build_nyc_artdeco_tower(mats, col):
    b = BuildingBuilder("Bldg_NYC_ArtDecoTower", mats)
    # 7-story stepped Art-Deco corporate tower with glowing holo-ad wrap
    b.box(0, 0, 0.0, 16.0, 14.0, 12.0, "conc_clean")
    b.box(0, 0, 12.0, 13.0, 11.4, 10.0, "conc_clean")
    b.box(0, 0, 22.0, 9.6, 8.6, 7.0, "stone_mall")
    # Vertical Art-Deco pilasters
    for px in [-6.8, -2.4, 2.4, 6.8]:
        b.box(px, -7.15, 0.0, 0.75, 0.35, 12.0, "stone_mall")
    # Ground-floor grand lobby
    b.box(0, -7.12, 0.2, 5.4, 0.16, 4.0, "glass_warm")
    # Recessed office window bands
    for zf in [5.4, 8.8]:
        b.window_row(-7.0, zf, [-4.6, 0.0, 4.6], 2.8, 2.0, "glass_office", "metal_dark")
    for zf in [13.4, 16.8, 19.6]:
        b.window_row(-5.7, zf, [-3.6, 0.0, 3.6], 2.4, 1.8, "glass_aqua", "metal_dark")
    # Giant glowing commercial holo-billboard wrap at setback
    b.box(0, -7.20, 11.2, 14.8, 0.55, 2.6, "metal_dark")
    b.box(0, -7.45, 11.45, 14.0, 0.18, 2.1, "neon_cyan")
    b.box(0, -4.28, 25.4, 8.2, 0.26, 2.0, "neon_pink")
    # Crown spire
    b.cyl(0, 0, 29.0, 0.45, 6.5, 8, "metal_trim")
    b.cyl(0, 0, 35.5, 0.25, 0.5, 8, "neon_amber")
    return b.finalize(col)


def build_brutalist_foundry(mats, col):
    b = BuildingBuilder("Bldg_BrutalistFoundry", mats)
    # Monolithic poured-concrete brutalist operations block with heavy buttresses
    b.box(0, 0, 0.0, 16.0, 13.0, 13.5, "conc_brutal")
    b.box(0, 0, 13.5, 16.8, 13.8, 1.2, "conc_dark")
    # Heavy projecting concrete buttresses
    for px in [-7.2, -2.4, 2.4, 7.2]:
        b.box(px, -7.0, 0.0, 1.4, 1.2, 13.5, "conc_dark")
    # Steel roll-up cargo bay door
    b.box(-4.8, -6.62, 0.0, 3.6, 0.24, 4.2, "metal_dark")
    b.box(4.8, -6.62, 0.0, 3.6, 0.24, 4.2, "metal_dark")
    # Deep recessed brutalist slit windows + amber work-light strip
    b.window_row(-6.5, 6.8, [-4.8, 0.0, 4.8], 2.8, 1.2, "glass_warm", "conc_dark")
    b.window_row(-6.5, 10.2, [-4.8, 0.0, 4.8], 2.8, 1.2, "glass_office", "conc_dark")
    b.box(0, -7.68, 4.8, 15.2, 0.16, 0.35, "neon_amber")
    # Rooftop industrial exhaust stacks
    b.cyl(-4.2, 2.2, 14.7, 0.85, 4.4, 8, "metal_dark")
    b.cyl(-1.8, 2.2, 14.7, 0.85, 3.8, 8, "metal_dark")
    b.hvac_unit(3.6, 1.5, 14.7, 3.2, 2.4, 1.6)
    return b.finalize(col)


def build_industrial_dive_bar(mats, col):
    b = BuildingBuilder("Bldg_IndustrialDiveBar", mats)
    # Gritty frontier outpost bar & broker: concrete + rusted corrugated steel blockhouse
    b.box(0, 0, 0.0, 13.0, 10.0, 4.8, "conc_brutal")
    b.box(1.5, 0.5, 4.8, 9.0, 8.2, 3.4, "metal_rust")
    # Rusted overhang canopy + steel posts
    b.box(0, -6.1, 3.6, 12.6, 2.4, 0.32, "metal_rust")
    for px in [-5.6, 5.6]:
        b.box(px, -7.1, 0.0, 0.28, 0.28, 3.6, "metal_dark")
    # Warm smoky dive-bar doorway & porthole windows
    b.box(-2.8, -5.12, 0.0, 2.2, 0.24, 2.8, "metal_dark")
    b.box(-2.8, -5.24, 0.15, 1.7, 0.08, 2.45, "glass_warm")
    b.window_row(-5.0, 1.2, [1.2, 4.0], 2.0, 1.6, "glass_warm", "metal_dark")
    # Glowing amber & red frontier bar neon
    b.box(0.0, -7.24, 3.85, 8.8, 0.24, 0.72, "neon_amber")
    b.box(1.5, -3.58, 6.2, 5.8, 0.26, 1.2, "neon_red")
    # Side fuel/cryo tank connected via manifold pipe
    b.cyl(-7.55, 1.0, 0.0, 1.15, 4.4, 10, "metal_trim")
    b.box(-6.6, 1.0, 2.2, 1.2, 0.35, 0.35, "metal_dark")
    return b.finalize(col)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"

    # Showcase collection
    col = bpy.data.collections.new("Curated_Station_Buildings")
    scene.collection.children.link(col)

    mats = init_materials()
    builders = [
        build_spacer_bar,
        build_mahjong_parlor,
        build_frutiger_atrium,
        build_apartment_tower,
        build_konbini_shop,
        build_akiba_pencil,
        build_paulownia_arcade,
        build_coalition_civic,
        build_nyc_brownstone,
        build_nyc_artdeco_tower,
        build_brutalist_foundry,
        build_industrial_dive_bar,
    ]

    objs = []
    for fn in builders:
        obj = fn(mats, col)
        objs.append(obj)

    # Export each building individually at origin (0,0,0) as a clean GLB
    exported = []
    for obj in objs:
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        glb_path = os.path.join(OUT_DIR, f"{obj.name}.glb")
        bpy.ops.export_scene.gltf(
            filepath=glb_path,
            export_format="GLB",
            use_selection=True,
            export_apply=True,
            export_yup=True,
            export_materials="EXPORT",
            export_image_format="AUTO",
        )
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        exported.append((obj.name, tris, os.path.getsize(glb_path)))

    # Arrange all 12 buildings in a clean 2-row showcase street for visual inspection in Blender
    for idx, obj in enumerate(objs):
        row = idx // 6
        col_i = idx % 6
        obj.location = (col_i * 22.0 - 55.0, row * 22.0 - 11.0, 0.0)

    # Save showcase .blend
    blend_path = os.path.join(OUT_DIR, "station_curated_buildings.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    print("=== EXPORTED 12 CURATED STATION BUILDINGS ===")
    total_tris = 0
    for name, tris, sz in exported:
        total_tris += tris
        print(f"  {name:26s} | {tris:5d} tris | {sz/1024:6.1f} KB")
    print(f"TOTAL: {len(exported)} buildings, {total_tris} tris -> {OUT_DIR}")


if __name__ == "__main__":
    main()
