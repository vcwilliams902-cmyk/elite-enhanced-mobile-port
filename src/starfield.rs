use macroquad::prelude::*;

pub struct Star {
    pub pos: Vec3,
    pub color: Color,
    pub size: f32,
}

/// Deterministic 3D starfield wrapped around the player so 6DoF motion is always legible.
pub struct Starfield {
    pub stars: Vec<Star>,
    pub extent: f32,
}

impl Starfield {
    pub fn new(count: usize, extent: f32) -> Self {
        let mut state: u64 = 0x2A5F_91D3_7C04_E8B1;
        let mut next_f32 = || -> f32 {
            state = state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            ((state >> 32) as u32) as f32 / (u32::MAX as f32)
        };

        let mut stars = Vec::with_capacity(count);
        for _ in 0..count {
            let pos = Vec3::new(
                (next_f32() * 2.0 - 1.0) * extent,
                (next_f32() * 2.0 - 1.0) * extent,
                (next_f32() * 2.0 - 1.0) * extent,
            );
            let tint = next_f32();
            let color = if tint < 0.15 {
                Color::new(0.70, 0.82, 1.00, 1.0)
            } else if tint < 0.30 {
                Color::new(1.00, 0.88, 0.68, 1.0)
            } else {
                Color::new(0.92, 0.94, 0.98, 1.0)
            };
            let size = 0.22 + next_f32() * 0.25;
            stars.push(Star { pos, color, size });
        }

        Self { stars, extent }
    }

    pub fn draw(&self, origin: Vec3) {
        let span = self.extent * 2.0;
        for star in &self.stars {
            let wrapped = Vec3::new(
                wrap_axis(star.pos.x - origin.x, span) + origin.x,
                wrap_axis(star.pos.y - origin.y, span) + origin.y,
                wrap_axis(star.pos.z - origin.z, span) + origin.z,
            );
            draw_cube(wrapped, Vec3::splat(star.size), None, star.color);
        }
    }
}

fn wrap_axis(delta: f32, span: f32) -> f32 {
    let half = span * 0.5;
    ((delta + half).rem_euclid(span)) - half
}
