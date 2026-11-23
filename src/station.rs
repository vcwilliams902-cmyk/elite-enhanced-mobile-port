use std::f32::consts::{FRAC_PI_2, FRAC_PI_4, TAU};

use macroquad::prelude::*;

use crate::{
    draw_mesh_at,
    interior_gen::{build_interior, height_at, promenade_frame, ProceduralInterior, SurfaceKind},
    ship_mesh::MeshBuilder,
};

const HULL: Color = Color::new(0.48, 0.56, 0.64, 1.0);
const DARK: Color = Color::new(0.16, 0.21, 0.27, 1.0);
const TRIM: Color = Color::new(0.18, 0.36, 0.58, 1.0);
const FRAME: Color = Color::new(0.88, 0.52, 0.16, 1.0);
const INTERIOR: Color = Color::new(0.25, 0.28, 0.32, 1.0);
const WINDOW: Color = Color::new(0.43, 0.85, 1.0, 1.0);

const SEGMENTS: usize = 12;
const R_IN: f32 = 35.78;
const R_OUT: f32 = 42.0;

pub struct Station {
    pub position: Vec3,
    pub scale: f32,
    pub seed: u64,
    pub surface: SurfaceKind,
    hull: Mesh,
    counterweight: Mesh,
    interior: ProceduralInterior,
    pub hull_tris: usize,
    pub cw_tris: usize,
}

impl Station {
    pub fn new(position: Vec3, scale: f32, seed: u64) -> Self {
        let surface = SurfaceKind::Cylinder {
            radius: 35.6,
            z_min: -132.0,
            z_max: 122.0,
        };
        let hull = build_oneill_hull(scale);
        let counterweight = build_counterweight(scale);
        let hull_tris = hull.indices.len() / 3;
        let cw_tris = counterweight.indices.len() / 3;
        let interior = build_interior(surface, seed, scale);
        Self {
            position,
            scale,
            seed,
            surface,
            hull,
            counterweight,
            interior,
            hull_tris,
            cw_tris,
        }
    }

    pub fn spin_angle(&self, time: f64) -> f32 {
        // 0.5 RPM = 120 s per revolution
        (time * (f64::from(TAU) / 120.0)).rem_euclid(f64::from(TAU)) as f32
    }

    pub fn draw(&self, time: f64) {
        let spin = self.spin_angle(time);
        let rot_hull = Quat::from_rotation_z(spin);
        let rot_cw = Quat::from_rotation_z(-spin);
        draw_mesh_at(&self.hull, self.position, rot_hull);
        draw_mesh_at(&self.interior.mesh, self.position, rot_hull);
        draw_mesh_at(&self.counterweight, self.position, rot_cw);
    }

    /// World-space `(eye_pos, up, right, forward_z, clamped_u, clamped_z)` for a 1st-person player on the promenade.
    pub fn promenade_world_pose(
        &self,
        time: f64,
        u: f32,
        z: f32,
        eye_height_m: f32,
    ) -> (Vec3, Vec3, Vec3, Vec3, f32, f32) {
        let spin = self.spin_angle(time);
        let rot = Quat::from_rotation_z(spin);
        let (local_pos, local_up, local_right, uc, zc) =
            promenade_frame(self.surface, u, z, eye_height_m, self.scale, &self.interior.obstacles);
        (
            self.position + rot * local_pos,
            (rot * local_up).normalize(),
            (rot * local_right).normalize(),
            Vec3::Z,
            uc,
            zc,
        )
    }

    /// Resolves ship collision against the outer hull, docking throat, interior terrain, and light spine.
    pub fn resolve_ship_collision(
        &self,
        time: f64,
        ship_pos: &mut Vec3,
        ship_vel: &mut Vec3,
        ship_radius: f32,
    ) -> bool {
        let rot = Quat::from_rotation_z(self.spin_angle(time));
        let inv_rot = rot.conjugate();
        let mut local = inv_rot * (*ship_pos - self.position);
        let mut local_vel = inv_rot * *ship_vel;

        let s = self.scale;
        let z_unscaled = local.z / s;
        if !(-160.0 * s - ship_radius..=168.0 * s + ship_radius).contains(&local.z) {
            return false;
        }

        let xy = Vec2::new(local.x, local.y);
        let r_xy = xy.length();
        let r_dir = if r_xy > 1e-4 { xy / r_xy } else { Vec2::X };
        let mut hit = false;

        // Inside the hollow bore (-135..+125 unscaled)
        if (-135.0..=125.0).contains(&z_unscaled) && r_xy < (R_IN + 1.0) * s {
            let u = local.y.atan2(local.x);
            let h = height_at(u, z_unscaled, self.seed);
            let max_r = (35.6 - h) * s - ship_radius;
            let spine_r = 1.6 * s + ship_radius;

            if r_xy > max_r {
                local.x = r_dir.x * max_r;
                local.y = r_dir.y * max_r;
                let v_rad = local_vel.x * r_dir.x + local_vel.y * r_dir.y;
                if v_rad > 0.0 {
                    local_vel.x -= r_dir.x * v_rad * 1.25;
                    local_vel.y -= r_dir.y * v_rad * 1.25;
                }
                hit = true;
            } else if r_xy < spine_r && z_unscaled > -117.0 && z_unscaled < 107.0 {
                local.x = r_dir.x * spine_r;
                local.y = r_dir.y * spine_r;
                let v_rad = local_vel.x * r_dir.x + local_vel.y * r_dir.y;
                if v_rad < 0.0 {
                    local_vel.x -= r_dir.x * v_rad * 1.25;
                    local_vel.y -= r_dir.y * v_rad * 1.25;
                }
                hit = true;
            }

            let min_z = -135.0 * s + ship_radius;
            if local.z < min_z {
                local.z = min_z;
                if local_vel.z < 0.0 {
                    local_vel.z = -local_vel.z * 0.25;
                }
                hit = true;
            }
        } else if (125.0..=160.0).contains(&z_unscaled) && r_xy < 16.5 * s {
            // Forward docking throat
            let throat_r = (12.0 * s - ship_radius).max(1.0);
            if r_xy > throat_r {
                local.x = r_dir.x * throat_r;
                local.y = r_dir.y * throat_r;
                let v_rad = local_vel.x * r_dir.x + local_vel.y * r_dir.y;
                if v_rad > 0.0 {
                    local_vel.x -= r_dir.x * v_rad * 1.25;
                    local_vel.y -= r_dir.y * v_rad * 1.25;
                }
                hit = true;
            }
        } else if (-135.0..=125.0).contains(&z_unscaled) {
            // Exterior hull + counterweight collar
            let outer_r = if (-10.0..=10.0).contains(&z_unscaled) {
                56.0 * s + ship_radius
            } else {
                R_OUT * s + ship_radius
            };
            if r_xy < outer_r && r_xy > (R_IN + 1.0) * s {
                local.x = r_dir.x * outer_r;
                local.y = r_dir.y * outer_r;
                let v_rad = local_vel.x * r_dir.x + local_vel.y * r_dir.y;
                if v_rad < 0.0 {
                    local_vel.x -= r_dir.x * v_rad * 1.25;
                    local_vel.y -= r_dir.y * v_rad * 1.25;
                }
                hit = true;
            }
        }

        if hit {
            *ship_pos = self.position + rot * local;
            *ship_vel = rot * local_vel;
        }
        hit
    }

    pub fn draw_hud(&self, ship_position: Vec3, walking: bool) {
        let range = ship_position.distance(self.position);
        let mode = if walking { "PROMENADE (P: UNDOCK)" } else { "P: WALK PROMENADE" };
        draw_text(
            &format!(
                "BABYLON-3 O'NEILL  |  {range:.0} m  |  HULL {}t + INT {}t  |  {mode}",
                self.hull_tris + self.cw_tris,
                self.interior.tri_count,
            ),
            16.0,
            76.0,
            17.0,
            WINDOW,
        );
    }
}

fn build_oneill_hull(scale: f32) -> Mesh {
    // Profile (radius, z, color, emissive) matching the Blender prototype at 1:100 Island Three scale
    let profile: [(f32, f32, Color, bool); 16] = [
        (0.0, -135.0, INTERIOR, false),
        (R_IN, -135.0, INTERIOR, false),
        (R_IN, 125.0, DARK, false),
        (12.0, 148.0, FRAME, true),
        (12.0, 160.0, FRAME, true),
        (16.5, 160.0, TRIM, false),
        (36.0, 138.0, HULL, false),
        (R_OUT, 112.0, HULL, false),
        (R_OUT, 25.0, DARK, false),
        (38.0, 20.0, TRIM, false),
        (38.0, -20.0, DARK, false),
        (R_OUT, -25.0, HULL, false),
        (R_OUT, -125.0, DARK, false),
        (26.0, -145.0, DARK, false),
        (16.0, -160.0, FRAME, true),
        (0.0, -160.0, FRAME, true),
    ];

    let mut mb = MeshBuilder::new();
    let rings: Vec<Vec<Vec3>> = profile
        .iter()
        .map(|&(r, z, _, _)| {
            if r == 0.0 {
                vec![Vec3::new(0.0, 0.0, z * scale)]
            } else {
                (0..SEGMENTS)
                    .map(|i| radial(TAU * i as f32 / SEGMENTS as f32, r * scale, z * scale))
                    .collect()
            }
        })
        .collect();

    for idx in 0..profile.len() - 1 {
        let (_, _, color, emissive) = profile[idx];
        let r0 = &rings[idx];
        let r1 = &rings[idx + 1];
        if r0.len() == 1 {
            for i in 0..SEGMENTS {
                let ni = (i + 1) % SEGMENTS;
                mb.push_tri(r0[0], r1[ni], r1[i], color, emissive);
            }
        } else if r1.len() == 1 {
            for i in 0..SEGMENTS {
                let ni = (i + 1) % SEGMENTS;
                mb.push_tri(r0[i], r0[ni], r1[0], color, emissive);
            }
        } else {
            for i in 0..SEGMENTS {
                let ni = (i + 1) % SEGMENTS;
                quad(&mut mb, [r0[i], r0[ni], r1[ni], r1[i]], color, emissive);
            }
        }
    }

    // 4 Babylon-5 aft radiator/solar fins
    for k in 0..4 {
        let ang = k as f32 * FRAC_PI_2 + FRAC_PI_4;
        add_radial_wedge(&mut mb, ang, 30.0, 74.0, -85.0, -142.0, -105.0, -148.0, 1.2, 0.5, scale, TRIM, false);
    }

    // 4 forward docking guide pylons
    for k in 0..4 {
        let ang = k as f32 * FRAC_PI_2;
        add_radial_wedge(&mut mb, ang, 12.5, 16.5, 160.0, 160.0, 168.0, 168.0, 1.4, 0.8, scale, FRAME, true);
    }

    mb.into_mesh()
}

fn build_counterweight(scale: f32) -> Mesh {
    let cw_profile: [(f32, f32, Color); 4] = [
        (48.0, 10.0, DARK),
        (56.0, 7.0, TRIM),
        (56.0, -7.0, TRIM),
        (48.0, -10.0, DARK),
    ];

    let mut mb = MeshBuilder::new();
    let rings: Vec<Vec<Vec3>> = cw_profile
        .iter()
        .map(|&(r, z, _)| {
            (0..SEGMENTS)
                .map(|i| radial(TAU * i as f32 / SEGMENTS as f32, r * scale, z * scale))
                .collect()
        })
        .collect();

    for idx in 0..cw_profile.len() {
        let r0 = &rings[idx];
        let r1 = &rings[(idx + 1) % cw_profile.len()];
        let color = cw_profile[idx].2;
        for i in 0..SEGMENTS {
            let ni = (i + 1) % SEGMENTS;
            quad(&mut mb, [r0[i], r0[ni], r1[ni], r1[i]], color, false);
        }
    }

    // 2 opposing counterweight ballast pods
    for k in 0..2 {
        let ang = k as f32 * std::f32::consts::PI;
        add_radial_wedge(&mut mb, ang, 54.0, 65.0, 11.0, -11.0, 8.0, -8.0, 5.0, 3.0, scale, FRAME, false);
    }

    mb.into_mesh()
}

#[allow(clippy::too_many_arguments)]
fn add_radial_wedge(
    mb: &mut MeshBuilder,
    ang: f32,
    r_inner: f32,
    r_outer: f32,
    z_in_top: f32,
    z_in_bot: f32,
    z_out_top: f32,
    z_out_bot: f32,
    half_w_in: f32,
    half_w_out: f32,
    scale: f32,
    color: Color,
    emissive: bool,
) {
    let ca = ang.cos();
    let sa = ang.sin();
    let tx = -sa;
    let ty = ca;
    let pt = |r: f32, t: f32, z: f32| {
        Vec3::new((r * ca + t * tx) * scale, (r * sa + t * ty) * scale, z * scale)
    };
    let v = [
        pt(r_inner, -half_w_in, z_in_top),
        pt(r_inner, half_w_in, z_in_top),
        pt(r_inner, half_w_in, z_in_bot),
        pt(r_inner, -half_w_in, z_in_bot),
        pt(r_outer, -half_w_out, z_out_top),
        pt(r_outer, half_w_out, z_out_top),
        pt(r_outer, half_w_out, z_out_bot),
        pt(r_outer, -half_w_out, z_out_bot),
    ];
    quad(mb, [v[0], v[1], v[5], v[4]], color, emissive);
    quad(mb, [v[1], v[2], v[6], v[5]], color, emissive);
    quad(mb, [v[2], v[3], v[7], v[6]], color, emissive);
    quad(mb, [v[3], v[0], v[4], v[7]], color, emissive);
    quad(mb, [v[4], v[5], v[6], v[7]], color, emissive);
}

fn radial(angle: f32, radius: f32, z: f32) -> Vec3 {
    Vec3::new(angle.cos() * radius, angle.sin() * radius, z)
}

fn quad(mb: &mut MeshBuilder, v: [Vec3; 4], color: Color, emissive: bool) {
    mb.push_tri(v[0], v[1], v[2], color, emissive);
    mb.push_tri(v[0], v[2], v[3], color, emissive);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oneill_exterior_fits_ps2_tri_budget() {
        let st = Station::new(Vec3::ZERO, 100.0, 42);
        let exterior = st.hull_tris + st.cw_tris;
        assert!(
            (300..=700).contains(&exterior),
            "exterior tris={exterior} outside 300-700 budget"
        );
        assert!(st.interior.tri_count > 0);
    }

    #[test]
    fn ship_collides_with_interior_terrain_and_outer_hull() {
        let st = Station::new(Vec3::ZERO, 100.0, 42);
        let mut pos = Vec3::new(3550.0, 0.0, 0.0);
        let mut vel = Vec3::new(100.0, 0.0, 0.0);
        assert!(st.resolve_ship_collision(0.0, &mut pos, &mut vel, 6.0));
        assert!(pos.x < 3550.0);
        assert!(vel.x < 0.0);

        let mut ext_pos = Vec3::new(4190.0, 0.0, 5000.0);
        let mut ext_vel = Vec3::new(-50.0, 0.0, 0.0);
        assert!(st.resolve_ship_collision(0.0, &mut ext_pos, &mut ext_vel, 6.0));
        assert!(ext_pos.x >= 4206.0 - 1e-3);
    }
}
