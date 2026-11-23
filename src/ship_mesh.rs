use macroquad::models::Vertex;
use macroquad::prelude::*;
use std::f32::consts::TAU;

/// Ship hull classes sharing the same procedural wedge + Alcubierre ring grammar.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ShipClass {
    /// Nimble Cobra/Viper-style wedge with a single aft Alcubierre warp ring.
    Courier,
    /// Sleek, wide-wing delta interceptor with twin coaxial warp rings.
    Interceptor,
    /// Heavy, broad-beamed wedge freighter with reinforced twin warp rings.
    Freighter,
}

impl ShipClass {
    pub fn name(self) -> &'static str {
        match self {
            ShipClass::Courier => "Courier",
            ShipClass::Interceptor => "Interceptor",
            ShipClass::Freighter => "Freighter",
        }
    }
}

/// Deterministic PRNG stream (ported from `baile_viewer/ship/seeded_rng.gd`).
struct SeededRng(u64);

impl SeededRng {
    fn new(seed: u64, salt: u64) -> Self {
        let mut s = seed ^ salt.wrapping_mul(0x9E37_79B9_7F4A_7C15);
        s ^= s >> 30;
        s = s.wrapping_mul(0xBF58_476D_1CE4_E5B9);
        s ^= s >> 27;
        s = s.wrapping_mul(0x94D0_49BB_1331_11EB);
        s ^= s >> 31;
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

/// Asymmetric chined cross-section for an *Elite*-style wedge hull.
/// Local coordinates: `-Z` nose, `+Z` tail, `+Y` up, `+X` right.
#[derive(Clone, Copy)]
struct WedgeSection {
    z: f32,
    /// Half-width at the sharp lateral chine.
    wing_w: f32,
    /// Half-width of the raised dorsal deck.
    deck_w: f32,
    /// Dorsal deck height (`+Y`).
    top_y: f32,
    /// Ventral belly depth (`-Y`, positive value = below origin).
    bot_y: f32,
    /// Chine vertical offset (`Y`) and aft sweep (`+Z` push at wingtips).
    chine_y: f32,
    sweep: f32,
}

impl WedgeSection {
    /// 6-vertex asymmetric chined hexagon:
    /// 0: right chine, 1: right dorsal, 2: left dorsal,
    /// 3: left chine, 4: left ventral, 5: right ventral.
    fn ring_points(self) -> [Vec3; 6] {
        [
            Vec3::new(self.wing_w, self.chine_y, self.z + self.sweep),
            Vec3::new(self.deck_w, self.top_y, self.z),
            Vec3::new(-self.deck_w, self.top_y, self.z),
            Vec3::new(-self.wing_w, self.chine_y, self.z + self.sweep),
            Vec3::new(-self.deck_w * 0.85, -self.bot_y, self.z),
            Vec3::new(self.deck_w * 0.85, -self.bot_y, self.z),
        ]
    }
}

/// Generated procedural ship mesh + metadata.
pub struct ShipModel {
    pub mesh: Mesh,
    pub tri_count: usize,
    pub class: ShipClass,
    pub seed: u64,
}

/// Builds a flat-shaded *Elite*-style wedge ship with coaxial Alcubierre warp ring(s),
/// swept pylons, faceted cockpit canopy, and recessed engine nacelles (~380–520 tris).
pub fn build_ship_model(seed: u64, class: ShipClass) -> ShipModel {
    let mut rng = SeededRng::new(seed, 0xA1C0_B1E2);

    let (base_len, base_span, ring_count) = match class {
        ShipClass::Courier => (18.0, 14.5, 1),
        ShipClass::Interceptor => (16.5, 17.5, 2),
        ShipClass::Freighter => (24.0, 16.0, 2),
    };

    let len = base_len * rng.range(0.92, 1.10);
    let span = base_span * rng.range(0.92, 1.12);
    let half_w = span * 0.5;
    let thickness = rng.range(1.6, 2.2)
        * match class {
            ShipClass::Freighter => 1.35,
            ShipClass::Interceptor => 0.82,
            ShipClass::Courier => 1.0,
        };
    let wing_sweep = rng.range(1.4, 3.0);

    // Pick faction-inspired hull + warp glow palette.
    let palettes = [
        (Color::new(0.78, 0.81, 0.86, 1.0), Color::new(0.22, 0.78, 1.00, 1.0)), // Terran silver + cyan
        (Color::new(0.68, 0.24, 0.22, 1.0), Color::new(1.00, 0.62, 0.20, 1.0)), // Crimson + amber
        (Color::new(0.28, 0.52, 0.46, 1.0), Color::new(0.45, 1.00, 0.75, 1.0)), // Enclave teal + mint
        (Color::new(0.56, 0.50, 0.36, 1.0), Color::new(0.95, 0.82, 0.32, 1.0)), // Syndicate brass + gold
    ];
    let (hull_col, glow_col) = palettes[(seed as usize) % palettes.len()];
    let dark_metal = Color::new(0.22, 0.25, 0.30, 1.0);
    let canopy_col = Color::new(0.10, 0.22, 0.32, 1.0);

    let mut builder = MeshBuilder::new();

    // 1. Elite-style chined delta-wedge hull (nose at -len*0.5, tail at +len*0.5).
    let sections = [
        WedgeSection {
            z: -len * 0.50,
            wing_w: 0.25,
            deck_w: 0.15,
            top_y: 0.12,
            bot_y: 0.10,
            chine_y: 0.0,
            sweep: 0.0,
        },
        WedgeSection {
            z: -len * 0.18,
            wing_w: half_w * 0.38,
            deck_w: half_w * 0.22,
            top_y: thickness * 0.68,
            bot_y: thickness * 0.42,
            chine_y: -0.05,
            sweep: wing_sweep * 0.25,
        },
        WedgeSection {
            z: len * 0.22,
            wing_w: half_w,
            deck_w: half_w * 0.36,
            top_y: thickness * 0.82,
            bot_y: thickness * 0.52,
            chine_y: -0.10,
            sweep: wing_sweep,
        },
        WedgeSection {
            z: len * 0.46,
            wing_w: half_w * 0.82,
            deck_w: half_w * 0.32,
            top_y: thickness * 0.62,
            bot_y: thickness * 0.44,
            chine_y: -0.08,
            sweep: wing_sweep * 0.55,
        },
    ];
    builder.add_loft(&sections, hull_col, false);

    // 2. Faceted dorsal cockpit canopy.
    let canopy_sections = [
        WedgeSection {
            z: -len * 0.26,
            wing_w: 0.35,
            deck_w: 0.20,
            top_y: thickness * 0.55,
            bot_y: 0.0,
            chine_y: thickness * 0.45,
            sweep: 0.0,
        },
        WedgeSection {
            z: -len * 0.12,
            wing_w: 1.05,
            deck_w: 0.60,
            top_y: thickness * 1.18,
            bot_y: -thickness * 0.40,
            chine_y: thickness * 0.72,
            sweep: 0.2,
        },
        WedgeSection {
            z: len * 0.04,
            wing_w: 0.85,
            deck_w: 0.45,
            top_y: thickness * 0.88,
            bot_y: -thickness * 0.45,
            chine_y: thickness * 0.55,
            sweep: 0.0,
        },
    ];
    builder.add_loft(&canopy_sections, canopy_col, true);

    // 3. Twin aft thruster housings + glowing plumes.
    let eng_x = half_w * 0.24;
    for side in [-1.0_f32, 1.0] {
        builder.add_prism(
            Vec3::new(side * eng_x, 0.0, len * 0.38),
            Vec3::new(side * eng_x, 0.0, len * 0.52),
            0.78,
            6,
            dark_metal,
            false,
        );
        builder.add_prism(
            Vec3::new(side * eng_x, 0.0, len * 0.52),
            Vec3::new(side * eng_x, 0.0, len * 0.66),
            0.46,
            6,
            glow_col,
            true,
        );
    }

    // 4. Coaxial Alcubierre warp ring(s) around the aft waist + 3 swept pylons.
    let ring_r = half_w * rng.range(0.84, 0.96);
    let ring_tube = rng.range(0.42, 0.56);
    let ring_z0 = len * 0.20;
    let ring_spacing = 2.1;

    // Pylons at top (90 deg) and lower-left/right (210, 330 deg) connect hull to ring(s).
    let pylon_angles = [90.0_f32.to_radians(), 210.0_f32.to_radians(), 330.0_f32.to_radians()];
    for r_idx in 0..ring_count {
        let rz = ring_z0 + (r_idx as f32) * ring_spacing;
        // Outer metallic warp nacelle ring (14 segs x 6 sides = 168 tris).
        builder.add_coaxial_ring(rz, ring_r, ring_tube, 14, 6, dark_metal, false);
        // Inner glowing field-emitter band (14 segs x 4 sides = 112 tris, slightly smaller radius).
        builder.add_coaxial_ring(rz, ring_r - ring_tube * 0.55, ring_tube * 0.28, 14, 4, glow_col, true);

        if r_idx == 0 {
            for &ang in &pylon_angles {
                let dir = Vec3::new(ang.cos(), ang.sin(), 0.0);
                let inner = dir * (thickness * 0.55) + Vec3::new(0.0, 0.0, rz - 0.6);
                let outer = dir * (ring_r - ring_tube * 0.4) + Vec3::new(0.0, 0.0, rz);
                builder.add_prism(inner, outer, 0.30, 4, hull_col, false);
            }
        }
    }

    let mesh = builder.into_mesh();
    let tri_count = mesh.indices.len() / 3;

    ShipModel {
        mesh,
        tri_count,
        class,
        seed,
    }
}

pub(crate) struct MeshBuilder {
    vertices: Vec<Vertex>,
    indices: Vec<u16>,
}

impl MeshBuilder {
    pub(crate) fn new() -> Self {
        Self {
            vertices: Vec::new(),
            indices: Vec::new(),
        }
    }

    pub(crate) fn into_mesh(self) -> Mesh {
        Mesh {
            vertices: self.vertices,
            indices: self.indices,
            texture: None,
        }
    }

    pub(crate) fn push_tri(&mut self, a: Vec3, b: Vec3, c: Vec3, base_color: Color, emissive: bool) {
        let normal = (b - a).cross(c - a).normalize_or_zero();
        let shade = if emissive {
            1.0
        } else {
            let sun = Vec3::new(0.45, 0.78, -0.42).normalize();
            0.38 + 0.62 * normal.dot(sun).max(0.0)
        };
        let col: [u8; 4] = Color::new(
            (base_color.r * shade).min(1.0),
            (base_color.g * shade).min(1.0),
            (base_color.b * shade).min(1.0),
            base_color.a,
        )
        .into();

        let base = self.vertices.len() as u16;
        let norm4 = Vec4::new(normal.x, normal.y, normal.z, 1.0);
        for p in [a, b, c] {
            self.vertices.push(Vertex {
                position: p,
                uv: Vec2::ZERO,
                color: col,
                normal: norm4,
            });
        }
        self.indices.extend_from_slice(&[base, base + 1, base + 2]);
    }

    fn add_loft(&mut self, sections: &[WedgeSection], color: Color, emissive: bool) {
        let rings: Vec<[Vec3; 6]> = sections.iter().map(|s| s.ring_points()).collect();
        for i in 0..rings.len() - 1 {
            let a = rings[i];
            let b = rings[i + 1];
            for k in 0..6 {
                let k1 = (k + 1) % 6;
                self.push_tri(a[k], a[k1], b[k1], color, emissive);
                self.push_tri(a[k], b[k1], b[k], color, emissive);
            }
        }
        // Front & back caps
        let front = rings[0];
        let back = rings[rings.len() - 1];
        for k in 1..5 {
            self.push_tri(front[0], front[k + 1], front[k], color, emissive);
            self.push_tri(back[0], back[k], back[k + 1], color, emissive);
        }
    }

    fn add_coaxial_ring(
        &mut self,
        z_center: f32,
        major_r: f32,
        minor_r: f32,
        major_seg: usize,
        minor_sides: usize,
        color: Color,
        emissive: bool,
    ) {
        let mut grid = Vec::with_capacity(major_seg);
        for i in 0..major_seg {
            let phi = TAU * (i as f32) / (major_seg as f32);
            let radial = Vec3::new(phi.cos(), phi.sin(), 0.0);
            let mut row = Vec::with_capacity(minor_sides);
            for j in 0..minor_sides {
                let psi = TAU * (j as f32) / (minor_sides as f32);
                let p = radial * (major_r + minor_r * psi.cos())
                    + Vec3::new(0.0, 0.0, z_center + minor_r * psi.sin());
                row.push(p);
            }
            grid.push(row);
        }

        for i in 0..major_seg {
            let i1 = (i + 1) % major_seg;
            for j in 0..minor_sides {
                let j1 = (j + 1) % minor_sides;
                let a = grid[i][j];
                let b = grid[i1][j];
                let c = grid[i][j1];
                let d = grid[i1][j1];
                self.push_tri(a, c, d, color, emissive);
                self.push_tri(a, d, b, color, emissive);
            }
        }
    }

    pub(crate) fn add_prism(
        &mut self,
        from: Vec3,
        to: Vec3,
        radius: f32,
        sides: usize,
        color: Color,
        emissive: bool,
    ) {
        let dir = (to - from).normalize_or_zero();
        if dir == Vec3::ZERO {
            return;
        }
        let up = if dir.dot(Vec3::Y).abs() < 0.99 {
            Vec3::Y
        } else {
            Vec3::X
        };
        let x = up.cross(dir).normalize();
        let y = dir.cross(x);

        let mut a = Vec::with_capacity(sides);
        let mut b = Vec::with_capacity(sides);
        for k in 0..sides {
            let ang = TAU * (k as f32) / (sides as f32);
            let off = (x * ang.cos() + y * ang.sin()) * radius;
            a.push(from + off);
            b.push(to + off);
        }
        for k in 0..sides {
            let k1 = (k + 1) % sides;
            self.push_tri(a[k], a[k1], b[k1], color, emissive);
            self.push_tri(a[k], b[k1], b[k], color, emissive);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ship_generation_is_deterministic_and_low_poly() {
        let a = build_ship_model(42, ShipClass::Courier);
        let b = build_ship_model(42, ShipClass::Courier);
        assert_eq!(a.tri_count, b.tri_count);
        assert_eq!(a.mesh.vertices.len(), b.mesh.vertices.len());
        // GDD target: ~400-500 tris for single-ring courier, <= 750 for twin-ring ships.
        assert!(a.tri_count >= 250 && a.tri_count <= 550, "courier tris={}", a.tri_count);

        let heavy = build_ship_model(7, ShipClass::Freighter);
        assert!(heavy.tri_count <= 780, "freighter tris={}", heavy.tri_count);
    }
}
