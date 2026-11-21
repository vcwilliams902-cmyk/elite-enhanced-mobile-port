use macroquad::prelude::{Quat, Vec3};

/// Ship flight tuning parameters, ported from `baile_viewer/ship/profile_baile.json`.
#[derive(Clone, Debug)]
pub struct FlightParams {
    pub main_accel: f32,
    pub reverse_accel: f32,
    pub lateral_accel: f32,
    pub damp_max: f32,
    pub assist_gain: f32,
    pub max_speed: f32,
    pub lateral_speed: f32,
    pub reverse_throttle_min: f32,
    pub throttle_rate: f32,
    pub max_rate_rad: f32,
    pub angular_accel_rad: f32,
    pub level_rate_rad: f32,
    pub boost_accel_mult: f32,
    pub boost_speed_mult: f32,
    pub boost_time: f32,
    pub boost_cooldown: f32,
}

impl Default for FlightParams {
    /// Defaults matching `baile_courier_01` (160 t hull, 1,800 kN main thrust).
    fn default() -> Self {
        let main_accel = 11.25; // 1800 kN / 160,000 kg
        Self {
            main_accel,
            reverse_accel: main_accel * 0.5,
            lateral_accel: main_accel * 0.5,
            damp_max: 25.0,
            assist_gain: 1.0,
            max_speed: 221.0,
            lateral_speed: 40.0,
            reverse_throttle_min: -0.25,
            throttle_rate: 0.6,
            max_rate_rad: 70.0_f32.to_radians(),
            angular_accel_rad: 180.0_f32.to_radians(),
            level_rate_rad: 30.0_f32.to_radians(),
            boost_accel_mult: 2.0,
            boost_speed_mult: 1.457,
            boost_time: 4.0,
            boost_cooldown: 8.0,
        }
    }
}

/// Pilot control snapshot for one fixed simulation step.
#[derive(Clone, Copy, Debug, Default)]
pub struct FlightInput {
    /// Throttle change rate in [-1, 1].
    pub throttle: f32,
    /// Strafe right (+1) / left (-1).
    pub strafe: f32,
    /// Vertical up (+1) / down (-1).
    pub vertical: f32,
    /// Pitch up (+1) / down (-1).
    pub pitch: f32,
    /// Yaw right (+1) / left (-1).
    pub yaw: f32,
    /// Roll right (+1) / left (-1).
    pub roll: f32,
    pub throttle_zero: bool,
    pub assist_toggle: bool,
    pub boost: bool,
}

/// Newtonian-Lite 6DoF ship dynamics using quaternion orientation.
///
/// Local axes: `-Z` forward, `+Y` up, `+X` right.
#[derive(Clone, Debug)]
pub struct FlightModel {
    pub params: FlightParams,
    pub position: Vec3,
    pub orientation: Quat,
    pub velocity: Vec3,
    /// Local angular velocity in rad/s (x: pitch, y: yaw, z: roll).
    pub angular_velocity: Vec3,
    /// Target throttle fraction in `[reverse_throttle_min, 1.0]`.
    pub throttle: f32,
    pub assist: bool,
    pub assist_available: bool,
    pub boost_left: f32,
    pub boost_cooldown: f32,
    pub acceleration: Vec3,
}

impl FlightModel {
    pub fn new(params: FlightParams) -> Self {
        Self {
            params,
            position: Vec3::ZERO,
            orientation: Quat::IDENTITY,
            velocity: Vec3::ZERO,
            angular_velocity: Vec3::ZERO,
            throttle: 0.0,
            assist: true,
            assist_available: true,
            boost_left: 0.0,
            boost_cooldown: 0.0,
            acceleration: Vec3::ZERO,
        }
    }

    pub fn assist_active(&self) -> bool {
        self.assist && self.assist_available
    }

    pub fn boosting(&self) -> bool {
        self.boost_left > 0.0
    }

    pub fn forward(&self) -> Vec3 {
        self.orientation * Vec3::NEG_Z
    }

    pub fn up(&self) -> Vec3 {
        self.orientation * Vec3::Y
    }

    pub fn right(&self) -> Vec3 {
        self.orientation * Vec3::X
    }

    /// Velocity in ship axes with `+Z` forward for HUD readouts.
    pub fn local_velocity(&self) -> Vec3 {
        let v = self.orientation.conjugate() * self.velocity;
        Vec3::new(v.x, v.y, -v.z)
    }

    /// Advance the 6DoF simulation by `dt` seconds.
    pub fn step(&mut self, dt: f32, input: &FlightInput, level_strength: f32) {
        if input.throttle_zero {
            self.throttle = 0.0;
        }
        self.throttle = (self.throttle + input.throttle * self.params.throttle_rate * dt)
            .clamp(self.params.reverse_throttle_min, 1.0);

        if input.assist_toggle {
            self.assist = !self.assist;
        }
        if input.boost && self.boost_cooldown <= 0.0 {
            self.boost_left = self.params.boost_time;
            self.boost_cooldown = self.params.boost_time + self.params.boost_cooldown;
        }
        self.boost_left = (self.boost_left - dt).max(0.0);
        self.boost_cooldown = (self.boost_cooldown - dt).max(0.0);

        let level = if self.assist_active() {
            level_strength
        } else {
            0.0
        };
        self.step_rotation(dt, input, level);
        self.step_translation(dt, input);
    }

    fn step_translation(&mut self, dt: f32, input: &FlightInput) {
        let main = self.params.main_accel
            * if self.boosting() {
                self.params.boost_accel_mult
            } else {
                1.0
            };
        let lat = self.params.lateral_accel;

        let local_accel = if self.assist_active() {
            let local_v = self.orientation.conjugate() * self.velocity;
            let top = self.params.max_speed
                * if self.boosting() {
                    self.params.boost_speed_mult
                } else {
                    1.0
                };
            let target = Vec3::new(
                input.strafe * self.params.lateral_speed,
                input.vertical * self.params.lateral_speed,
                -self.throttle * top,
            );
            let want = (target - local_v) * self.params.assist_gain;
            let damp = self.params.damp_max;

            let ax = if input.strafe != 0.0 {
                want.x.clamp(-lat, lat)
            } else {
                want.x.clamp(-damp, damp)
            };
            let ay = if input.vertical != 0.0 {
                want.y.clamp(-lat, lat)
            } else {
                want.y.clamp(-damp, damp)
            };
            let az = want.z.clamp(-main, self.params.reverse_accel);
            Vec3::new(ax, ay, az)
        } else {
            let az = if self.throttle >= 0.0 {
                -self.throttle * main
            } else {
                (self.throttle / self.params.reverse_throttle_min) * self.params.reverse_accel
            };
            Vec3::new(input.strafe * lat, input.vertical * lat, az)
        };

        self.acceleration = self.orientation * local_accel;
        self.velocity += self.acceleration * dt;
        self.position += self.velocity * dt;
    }

    fn step_rotation(&mut self, dt: f32, input: &FlightInput, level_strength: f32) {
        let rate = self.params.max_rate_rad;
        let mut target = Vec3::new(
            input.pitch * rate,
            -input.yaw * rate,
            -input.roll * rate,
        );

        if level_strength > 0.0 {
            let fix = self.orientation.conjugate()
                * self.up().cross(Vec3::Y)
                * self.params.level_rate_rad
                * 2.0
                * level_strength;
            if input.pitch == 0.0 {
                target.x += fix.x;
            }
            if input.roll == 0.0 {
                target.z += fix.z;
            }
        }

        self.angular_velocity =
            move_toward_vec3(self.angular_velocity, target, self.params.angular_accel_rad * dt);
        let w = self.angular_velocity.length();
        if w > 0.0 {
            let delta = Quat::from_axis_angle(self.angular_velocity / w, w * dt);
            self.orientation = (self.orientation * delta).normalize();
        }
    }
}

fn move_toward_vec3(current: Vec3, target: Vec3, max_delta: f32) -> Vec3 {
    let diff = target - current;
    let dist = diff.length();
    if dist <= max_delta || dist == 0.0 {
        target
    } else {
        current + diff / dist * max_delta
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forward_throttle_accelerates_along_neg_z() {
        let mut fm = FlightModel::new(FlightParams::default());
        fm.throttle = 1.0;
        fm.step(1.0 / 60.0, &FlightInput::default(), 0.0);
        assert!(fm.local_velocity().z > 0.0);
    }

    #[test]
    fn boost_increases_top_speed_and_cools_down() {
        let mut fm = FlightModel::new(FlightParams::default());
        let input = FlightInput {
            boost: true,
            ..Default::default()
        };
        fm.step(0.1, &input, 0.0);
        assert!(fm.boosting());
        assert!(fm.boost_cooldown > 0.0);
    }
}
