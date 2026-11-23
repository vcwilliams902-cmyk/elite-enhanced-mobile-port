use std::f32::consts::{PI, TAU};

use macroquad::prelude::*;

use crate::ship_mesh::MeshBuilder;

// Hiroshi Nagai palette imported from Netronaut (region_ground.gd & region_streets.gd)
const NAGAI_LAWN: Color = Color::new(0.12, 0.62, 0.28, 1.0);
const NAGAI_LAWN_DARK: Color = Color::new(0.10, 0.52, 0.24, 1.0);
const NAGAI_WATER: Color = Color::new(0.10, 0.62, 0.78, 1.0);
const NAGAI_SIDEWALK: Color = Color::new(0.91, 0.68, 0.61, 1.0);
const NAGAI_ASPHALT: Color = Color::new(0.36, 0.39, 0.48, 1.0);
const NAGAI_WHITE: Color = Color::new(0.94, 0.94, 0.92, 1.0);
const NAGAI_PASTELS: [Color; 4] = [
    Color::new(0.95, 0.70, 0.72, 1.0), // pink
    Color::new(0.66, 0.86, 0.74, 1.0), // mint
    Color::new(0.40, 0.75, 0.78, 1.0), // turquoise
    Color::new(0.96, 0.90, 0.68, 1.0), // pale yellow
];
const ACCENT: Color = Color::new(0.95, 0.58, 0.18, 1.0);
const SPINE: Color = Color::new(0.98, 0.98, 1.0, 1.0);

/// Surface mapping shared between O'Neill cylinders and future planetary surface domes.
#[derive(Clone, Copy, Debug)]
pub enum SurfaceKind {
    Cylinder { radius: f32, z_min: f32, z_max: f32 },
    #[allow(dead_code)]
    Dome { radius: f32 },
}

/// Deterministic PRNG for procedural lot/building placement.
struct LotRng(u64);

impl LotRng {
    fn new(seed: u64) -> Self {
        let mut s = seed ^ 0x9E37_79B9_7F4A_7C15;
        s ^= s >> 30;
        s = s.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        s ^= s >> 27;
        Self(s)
    }

    fn next_f32(&mut self) -> f32 {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        ((self.0 >> 32) as u32) as f32 / (u32::MAX as f32)
    }

    fn range(&mut self, lo: f32, hi: f32) -> f32 {
        lo + (hi - lo) * self.next_f32()
    }
}

/// Axis-aligned `(u, z)` footprint in unscaled station coordinates for 1st-person collision.
#[derive(Clone, Copy, Debug)]
pub struct PromenadeObstacle {
    pub u_min: f32,
    pub u_max: f32,
    pub z_min: f32,
    pub z_max: f32,
}

pub struct ProceduralInterior {
    pub mesh: Mesh,
    pub tri_count: usize,
    pub obstacles: Vec<PromenadeObstacle>,
}

/// Reserved promenade + landing pad zone at the bottom (-Y) of the forward bore.
pub const PROM_U_CENTER: f32 = -PI * 0.5;
pub const PROM_Z_CENTER: f32 = 68.0;
const PROM_U_HALF: f32 = 0.015;
const PROM_Z_HALF: f32 = 1.2;
const WATER_LEVEL: f32 = 1.1;

fn in_promenade(u: f32, z: f32) -> bool {
    let uw = u.sin().atan2(u.cos());
    (uw - PROM_U_CENTER).abs() <= PROM_U_HALF * 2.5 && (z - PROM_Z_CENTER).abs() <= PROM_Z_HALF * 2.5
}

pub fn height_at(u: f32, z: f32, seed: u64) -> f32 {
    if in_promenade(u, z) {
        return 1.6;
    }
    let phase = (seed % 97) as f32 * 0.37;
    let cu = u.cos();
    let su = u.sin();
    let h = 1.4
        + 1.3 * (2.0 * u + 0.5 + phase).sin() * (z * 0.035).cos()
        + 0.9 * (3.0 * u - z * 0.04 + phase * 0.5).cos()
        + 0.6 * (5.0 * cu + 3.0 * su + z * 0.06).sin();
    h.max(0.0)
}

fn map_point(surface: SurfaceKind, u: f32, z: f32, h: f32, scale: f32) -> Vec3 {
    match surface {
        SurfaceKind::Cylinder { radius, .. } => {
            let r = (radius - h) * scale;
            Vec3::new(r * u.cos(), r * u.sin(), z * scale)
        }
        SurfaceKind::Dome { radius } => {
            let x = u * radius * 0.25 * scale;
            Vec3::new(x, h * scale, z * scale)
        }
    }
}

/// Clamps and projects `(u, z)` onto the promenade deck for 1st-person walking at human eye height.
pub fn promenade_frame(
    surface: SurfaceKind,
    u: f32,
    z: f32,
    eye_height_m: f32,
    scale: f32,
    obstacles: &[PromenadeObstacle],
) -> (Vec3, Vec3, Vec3, f32, f32) {
    let mut uc = u.clamp(PROM_U_CENTER - PROM_U_HALF + 0.001, PROM_U_CENTER + PROM_U_HALF - 0.001);
    let mut zc = z.clamp(PROM_Z_CENTER - PROM_Z_HALF + 0.03, PROM_Z_CENTER + PROM_Z_HALF - 0.03);

    // Push player out of concourse building footprints
    let pad_u = 0.0005;
    let pad_z = 0.015;
    for ob in obstacles {
        if uc > ob.u_min - pad_u
            && uc < ob.u_max + pad_u
            && zc > ob.z_min - pad_z
            && zc < ob.z_max + pad_z
        {
            let du_l = (uc - (ob.u_min - pad_u)).abs();
            let du_r = ((ob.u_max + pad_u) - uc).abs();
            let dz_b = (zc - (ob.z_min - pad_z)).abs();
            let dz_t = ((ob.z_max + pad_z) - zc).abs();
            let min_d = du_l.min(du_r).min(dz_b).min(dz_t);
            if min_d == du_l {
                uc = ob.u_min - pad_u;
            } else if min_d == du_r {
                uc = ob.u_max + pad_u;
            } else if min_d == dz_b {
                zc = ob.z_min - pad_z;
            } else {
                zc = ob.z_max + pad_z;
            }
        }
    }

    let deck_h = 1.65 + eye_height_m / scale;
    let pos = map_point(surface, uc, zc, deck_h, scale);
    let up = match surface {
        SurfaceKind::Cylinder { .. } => Vec3::new(-uc.cos(), -uc.sin(), 0.0),
        SurfaceKind::Dome { .. } => Vec3::Y,
    };
    let right = Vec3::new(-uc.sin(), uc.cos(), 0.0);
    (pos, up, right, uc, zc)
}

/// Netronaut `lot_scheme`: area pastel accent with mostly Nagai white + pastel trim.
fn nagai_lot_colors(u: f32, z: f32, rng: &mut LotRng) -> (Color, Color) {
    let rx = (u * 3.0).floor() as i32;
    let rz = (z / 25.0).floor() as i32;
    let h = (rx.wrapping_mul(73856093) ^ rz.wrapping_mul(19349663) ^ 0x5f3759df) as u32;
    let hue = (h & 3) as usize;
    let secondary = (hue + 1) % 4;
    let roll = rng.next_f32();
    let primary = NAGAI_PASTELS[hue];
    let second = NAGAI_PASTELS[secondary];
    if roll < 0.62 {
        (NAGAI_WHITE, primary)
    } else if roll < 0.88 {
        (primary, NAGAI_WHITE)
    } else {
        (second, NAGAI_WHITE)
    }
}

fn push_quad(mb: &mut MeshBuilder, v: [Vec3; 4], color: Color, emissive: bool) {
    mb.push_tri(v[0], v[1], v[2], color, emissive);
    mb.push_tri(v[0], v[2], v[3], color, emissive);
}

#[allow(clippy::too_many_arguments)]
fn add_box(
    mb: &mut MeshBuilder,
    surface: SurfaceKind,
    u0: f32,
    u1: f32,
    z0: f32,
    z1: f32,
    h_base: f32,
    h_top: f32,
    scale: f32,
    wall_color: Color,
    roof_color: Color,
    emissive: bool,
) {
    let b = [
        map_point(surface, u0, z0, h_base, scale),
        map_point(surface, u1, z0, h_base, scale),
        map_point(surface, u1, z1, h_base, scale),
        map_point(surface, u0, z1, h_base, scale),
    ];
    let t = [
        map_point(surface, u0, z0, h_top, scale),
        map_point(surface, u1, z0, h_top, scale),
        map_point(surface, u1, z1, h_top, scale),
        map_point(surface, u0, z1, h_top, scale),
    ];
    push_quad(mb, [b[0], b[1], t[1], t[0]], wall_color, emissive);
    push_quad(mb, [b[1], b[2], t[2], t[1]], wall_color, emissive);
    push_quad(mb, [b[2], b[3], t[3], t[2]], wall_color, emissive);
    push_quad(mb, [b[3], b[0], t[0], t[3]], wall_color, emissive);
    push_quad(mb, [t[0], t[1], t[2], t[3]], roof_color, emissive);
}

pub fn build_interior(surface: SurfaceKind, seed: u64, scale: f32) -> ProceduralInterior {
    let mut mb = MeshBuilder::new();
    let (z_min, z_max) = match surface {
        SurfaceKind::Cylinder { z_min, z_max, .. } => (z_min, z_max),
        SurfaceKind::Dome { radius } => (-radius, radius),
    };

    const U_SEGS: usize = 20;
    const Z_SEGS: usize = 16;

    // 1. Wrapped heightmap terrain (Nagai lawn greens)
    let mut grid = Vec::with_capacity(Z_SEGS + 1);
    for j in 0..=Z_SEGS {
        let z = z_min + (z_max - z_min) * (j as f32 / Z_SEGS as f32);
        let mut row = Vec::with_capacity(U_SEGS);
        for i in 0..U_SEGS {
            let u = TAU * (i as f32 / U_SEGS as f32);
            let h = height_at(u, z, seed);
            row.push((map_point(surface, u, z, h, scale), h));
        }
        grid.push(row);
    }

    for j in 0..Z_SEGS {
        for i in 0..U_SEGS {
            let ni = (i + 1) % U_SEGS;
            let (v00, h00) = grid[j][i];
            let (v10, h10) = grid[j][ni];
            let (v11, h11) = grid[j + 1][ni];
            let (v01, h01) = grid[j + 1][i];
            let avg_h = 0.25 * (h00 + h10 + h11 + h01);
            let color = if avg_h > 2.4 { NAGAI_LAWN_DARK } else { NAGAI_LAWN };
            push_quad(&mut mb, [v00, v01, v11, v10], color, false);
        }
    }

    // 2. Nagai turquoise-blue water cylinder
    for i in 0..U_SEGS {
        let ni = (i + 1) % U_SEGS;
        let u0 = TAU * (i as f32 / U_SEGS as f32);
        let u1 = TAU * (ni as f32 / U_SEGS as f32);
        let a = map_point(surface, u0, z_min, WATER_LEVEL, scale);
        let b = map_point(surface, u0, z_max, WATER_LEVEL, scale);
        let c = map_point(surface, u1, z_max, WATER_LEVEL, scale);
        let d = map_point(surface, u1, z_min, WATER_LEVEL, scale);
        push_quad(&mut mb, [a, b, c, d], NAGAI_WATER, false);
    }

    // 3. Human-scale Salmon Promenade + Asphalt Landing Pad + Concourse Buildings
    let mut obstacles = Vec::new();
    add_box(
        &mut mb,
        surface,
        PROM_U_CENTER - PROM_U_HALF,
        PROM_U_CENTER + PROM_U_HALF,
        PROM_Z_CENTER - PROM_Z_HALF,
        PROM_Z_CENTER + PROM_Z_HALF,
        1.4,
        1.65,
        scale,
        NAGAI_SIDEWALK,
        NAGAI_SIDEWALK,
        true,
    );
    // Asphalt landing pad at north end of promenade
    add_box(
        &mut mb,
        surface,
        PROM_U_CENTER - 0.005,
        PROM_U_CENTER + 0.005,
        PROM_Z_CENTER + 0.55,
        PROM_Z_CENTER + 1.05,
        1.65,
        1.66,
        scale,
        NAGAI_ASPHALT,
        NAGAI_ASPHALT,
        true,
    );
    add_box(
        &mut mb,
        surface,
        PROM_U_CENTER - 0.0012,
        PROM_U_CENTER + 0.0012,
        PROM_Z_CENTER + 0.72,
        PROM_Z_CENTER + 0.88,
        1.66,
        1.665,
        scale,
        ACCENT,
        ACCENT,
        true,
    );

    // Concourse buildings flanking the promenade (human-scale ~8-16 m tall at 100x)
    let mut rng = LotRng::new(seed);
    for side in [-1.0_f32, 1.0_f32] {
        let uc = PROM_U_CENTER + side * 0.009;
        for (idx, dz_off) in [-0.75_f32, -0.15_f32, 0.45_f32].iter().enumerate() {
            let bz = PROM_Z_CENTER + *dz_off;
            let u0 = uc - 0.0025;
            let u1 = uc + 0.0025;
            let z0 = bz - 0.16;
            let z1 = bz + 0.16;
            let (wall, roof) = (NAGAI_WHITE, NAGAI_PASTELS[idx % 4]);
            let bh = 0.08 + 0.04 * (idx as f32);
            add_box(&mut mb, surface, u0, u1, z0, z1, 1.65, 1.65 + bh, scale, wall, roof, true);
            obstacles.push(PromenadeObstacle {
                u_min: u0,
                u_max: u1,
                z_min: z0,
                z_max: z1,
            });
        }
    }

    // 4. Netronaut-style Nagai city blocks on dry land around the cylinder
    for j in 2..(Z_SEGS - 1) {
        let z_lot = z_min + (z_max - z_min) * ((j as f32 + 0.5) / Z_SEGS as f32);
        for i in 0..U_SEGS {
            let u_lot = TAU * ((i as f32 + 0.5) / U_SEGS as f32);
            if in_promenade(u_lot, z_lot) {
                continue;
            }
            let h = height_at(u_lot, z_lot, seed);
            if h <= WATER_LEVEL + 0.25 || rng.next_f32() < 0.35 {
                continue;
            }
            let (wall, accent) = nagai_lot_colors(u_lot, z_lot, &mut rng);
            let du = rng.range(0.055, 0.095);
            let dz = rng.range(3.0, 5.5);
            let bh = rng.range(1.6, 5.2);
            add_box(
                &mut mb,
                surface,
                u_lot - du,
                u_lot + du,
                z_lot - dz,
                z_lot + dz,
                h - 0.2,
                h + bh,
                scale,
                wall,
                accent,
                true,
            );
        }
    }

    // 5. Central light spine (cylinder only)
    if let SurfaceKind::Cylinder { .. } = surface {
        mb.add_prism(
            Vec3::new(0.0, 0.0, (z_min + 15.0) * scale),
            Vec3::new(0.0, 0.0, (z_max - 15.0) * scale),
            1.6 * scale,
            8,
            SPINE,
            true,
        );
    }

    let mesh = mb.into_mesh();
    let tri_count = mesh.indices.len() / 3;
    ProceduralInterior {
        mesh,
        tri_count,
        obstacles,
    }
}
