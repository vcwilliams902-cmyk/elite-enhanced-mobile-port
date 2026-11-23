mod flight;
mod input;
mod interior_gen;
mod ship_mesh;
mod starfield;
mod station;

use flight::{FlightModel, FlightParams};
use input::GamepadPoller;
use macroquad::prelude::*;
use ship_mesh::{build_ship_model, ShipClass, ShipModel};
use starfield::Starfield;
use station::Station;

fn window_conf() -> Conf {
    Conf {
        window_title: "2kSpace".to_owned(),
        window_width: 854,
        window_height: 480,
        high_dpi: true,
        ..Default::default()
    }
}

#[macroquad::main(window_conf)]
async fn main() {
    let mut ship = FlightModel::new(FlightParams::default());
    let stars = Starfield::new(700, 320.0);
    let station = Station::new(Vec3::new(0.0, 0.0, -17_500.0), 100.0, 42);
    let mut pad = GamepadPoller::new();

    let mut mouse_flight = false;
    let mut chase_cam = true;
    let mut walking_promenade = false;
    let mut prom_u: f32 = -std::f32::consts::FRAC_PI_2;
    let mut prom_z: f32 = 68.0;
    let mut prom_yaw: f32 = std::f32::consts::PI; // face -Z down the cylinder bore
    let mut prom_pitch: f32 = 0.22;               // tilted slightly up toward the curved world
    let mut seed: u64 = 1;
    let mut class_idx: usize = 0;
    let classes = [ShipClass::Courier, ShipClass::Interceptor, ShipClass::Freighter];

    let mut player_model = build_ship_model(seed, classes[class_idx]);
    let npc_models = [
        (build_ship_model(2, ShipClass::Interceptor), Vec3::new(-32.0, 6.0, -75.0)),
        (build_ship_model(3, ShipClass::Freighter), Vec3::new(38.0, -8.0, -90.0)),
    ];

    loop {
        let dt = get_frame_time().min(0.05);

        if is_key_pressed(KeyCode::M) {
            mouse_flight = !mouse_flight;
        }
        if is_key_pressed(KeyCode::R) {
            seed = seed.wrapping_add(1);
            player_model = build_ship_model(seed, classes[class_idx]);
        }
        if is_key_pressed(KeyCode::C) {
            class_idx = (class_idx + 1) % classes.len();
            player_model = build_ship_model(seed, classes[class_idx]);
        }
        if is_key_pressed(KeyCode::P) {
            walking_promenade = !walking_promenade;
        }

        let (ctrl, cam_toggle) = pad.poll(mouse_flight);
        if cam_toggle {
            chase_cam = !chase_cam;
        }

        let (cam_pos, cam_target, cam_up) = if walking_promenade {
            let look_speed = 1.8 * dt;
            if is_key_down(KeyCode::Left) {
                prom_yaw += look_speed;
            }
            if is_key_down(KeyCode::Right) {
                prom_yaw -= look_speed;
            }
            if is_key_down(KeyCode::Up) {
                prom_pitch = (prom_pitch + look_speed).min(1.35);
            }
            if is_key_down(KeyCode::Down) {
                prom_pitch = (prom_pitch - look_speed).max(-1.1);
            }

            let walk_fwd = (is_key_down(KeyCode::W) as i32 - is_key_down(KeyCode::S) as i32) as f32;
            let walk_side = (is_key_down(KeyCode::D) as i32 - is_key_down(KeyCode::A) as i32) as f32;
            let (sy, cy) = prom_yaw.sin_cos();
            let walk_speed = 12.0 * dt;
            prom_z += (cy * walk_fwd - sy * walk_side) * (walk_speed / station.scale);
            prom_u += (sy * walk_fwd + cy * walk_side) * (walk_speed / (34.0 * station.scale));

            let (eye, up, right, fwd_z, uc, zc) =
                station.promenade_world_pose(get_time(), prom_u, prom_z, 1.7);
            prom_u = uc;
            prom_z = zc;
            let horiz = (fwd_z * cy + right * sy).normalize();
            let dir = (horiz * prom_pitch.cos() + up * prom_pitch.sin()).normalize();
            (eye, eye + dir * 20.0, up)
        } else {
            ship.step(dt, &ctrl, 0.0);
            station.resolve_ship_collision(get_time(), &mut ship.position, &mut ship.velocity, 6.0);
            let (pos, tgt) = if chase_cam {
                let offset = ship.forward() * -28.0 + ship.up() * 8.5;
                (ship.position + offset, ship.position + ship.forward() * 18.0)
            } else {
                (ship.position, ship.position + ship.forward() * 10.0)
            };
            (pos, tgt, ship.up())
        };

        clear_background(Color::new(0.02, 0.03, 0.06, 1.0));

        set_camera(&Camera3D {
            position: cam_pos,
            target: cam_target,
            up: cam_up,
            fovy: 65.0_f32.to_radians(),
            z_near: 0.5,
            z_far: 120_000.0,
            ..Default::default()
        });

        stars.draw(cam_pos);
        station.draw(get_time());

        if chase_cam && !walking_promenade {
            draw_mesh_at(&player_model.mesh, ship.position, ship.orientation);
        }
        let t = get_time() as f32;
        for (i, (npc, pos)) in npc_models.iter().enumerate() {
            let rot = Quat::from_euler(EulerRot::YXZ, t * 0.25 + i as f32, 0.15, 0.0);
            draw_mesh_at(&npc.mesh, *pos, rot);
        }

        set_default_camera();
        draw_hud(&ship, &player_model, mouse_flight, chase_cam);
        station.draw_hud(ship.position, walking_promenade);

        next_frame().await;
    }
}

fn draw_mesh_at(mesh: &Mesh, pos: Vec3, rot: Quat) {
    let gl = unsafe { get_internal_gl() }.quad_gl;
    gl.push_model_matrix(Mat4::from_rotation_translation(rot, pos));
    draw_mesh(mesh);
    gl.pop_model_matrix();
}

fn draw_hud(ship: &FlightModel, model: &ShipModel, mouse_flight: bool, chase_cam: bool) {
    let cx = screen_width() * 0.5;
    let cy = screen_height() * 0.5;
    draw_line(cx - 8.0, cy, cx + 8.0, cy, 1.5, Color::new(0.4, 0.9, 1.0, 0.7));
    draw_line(cx, cy - 8.0, cx, cy + 8.0, 1.5, Color::new(0.4, 0.9, 1.0, 0.7));

    let speed = ship.velocity.length();
    let fwd_speed = ship.local_velocity().z;
    let assist = if ship.assist_active() { "ON" } else { "OFF" };
    let boost = if ship.boosting() {
        "ACTIVE"
    } else if ship.boost_cooldown > 0.0 {
        "COOLING"
    } else {
        "READY"
    };
    let steer = if mouse_flight { "MOUSE+KB" } else { "KB+PAD" };
    let cam = if chase_cam { "CHASE" } else { "COCKPIT" };

    draw_text(
        &format!(
            "SPD {:5.1} m/s (FWD {:5.1}) | THR {:+4.0}% | FA: {} | BOOST: {} | {} | {}",
            speed,
            fwd_speed,
            ship.throttle * 100.0,
            assist,
            boost,
            steer,
            cam
        ),
        16.0,
        28.0,
        19.0,
        Color::new(0.75, 0.92, 1.0, 0.95),
    );
    draw_text(
        &format!(
            "HULL: {} (seed {}, {} tris) | V Cam | C Class | R Seed",
            model.class.name(),
            model.seed,
            model.tri_count
        ),
        16.0,
        52.0,
        16.0,
        Color::new(0.65, 0.85, 0.95, 0.88),
    );
    draw_text(
        "W/S or L2/R2 Throttle | A/D or L1/R1 Strafe | L-Stick Pitch/Roll | R-Stick Yaw/Vert | F/X FA | Tab/B Boost",
        16.0,
        screen_height() - 16.0,
        14.0,
        Color::new(0.6, 0.72, 0.82, 0.85),
    );
}
