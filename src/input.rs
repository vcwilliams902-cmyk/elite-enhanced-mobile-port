use macroquad::prelude::*;

use crate::flight::FlightInput;

const STICK_DEADZONE: f32 = 0.12;

/// Cross-platform gamepad poller.
/// Uses `gilrs` on native Linux/Desktop/Android and provides a clean stub on `wasm32`.
pub struct GamepadPoller {
    #[cfg(not(target_arch = "wasm32"))]
    gilrs: Option<gilrs::Gilrs>,
    #[cfg(not(target_arch = "wasm32"))]
    prev_assist: bool,
    #[cfg(not(target_arch = "wasm32"))]
    prev_boost: bool,
    #[cfg(not(target_arch = "wasm32"))]
    prev_zero: bool,
    #[cfg(not(target_arch = "wasm32"))]
    prev_cam: bool,
}

impl GamepadPoller {
    pub fn new() -> Self {
        #[cfg(not(target_arch = "wasm32"))]
        {
            Self {
                gilrs: gilrs::Gilrs::new().ok(),
                prev_assist: false,
                prev_boost: false,
                prev_zero: false,
                prev_cam: false,
            }
        }
        #[cfg(target_arch = "wasm32")]
        {
            Self {}
        }
    }

    /// Returns `(FlightInput, camera_toggle_pressed)` combining keyboard, mouse, and gamepad.
    pub fn poll(&mut self, mouse_flight: bool) -> (FlightInput, bool) {
        let mut input = read_keyboard_mouse(mouse_flight);
        let mut cam_toggle = is_key_pressed(KeyCode::V);

        #[cfg(not(target_arch = "wasm32"))]
        if let Some(gilrs) = &mut self.gilrs {
            while let Some(_ev) = gilrs.next_event() {}

            if let Some((_id, pad)) = gilrs.gamepads().next() {
                use gilrs::{Axis, Button};

                let lx = apply_deadzone(pad.value(Axis::LeftStickX), STICK_DEADZONE);
                let ly = apply_deadzone(pad.value(Axis::LeftStickY), STICK_DEADZONE);
                let rx = apply_deadzone(pad.value(Axis::RightStickX), STICK_DEADZONE);
                let ry = apply_deadzone(pad.value(Axis::RightStickY), STICK_DEADZONE);

                // Retroid Pocket 6 / Dual-Stick mapping (GDD Section 5A):
                // Left Stick = Pitch & Roll; Right Stick = Yaw & Vertical Thrust.
                input.roll = (input.roll + lx).clamp(-1.0, 1.0);
                input.pitch = (input.pitch + ly).clamp(-1.0, 1.0);
                input.yaw = (input.yaw + rx).clamp(-1.0, 1.0);
                input.vertical = (input.vertical + ry).clamp(-1.0, 1.0);

                // L2 / R2 = Analog Reverse / Forward Throttle.
                let l2 = pad
                    .button_data(Button::LeftTrigger2)
                    .map(|d| d.value())
                    .unwrap_or(0.0);
                let r2 = pad
                    .button_data(Button::RightTrigger2)
                    .map(|d| d.value())
                    .unwrap_or(0.0);
                if l2 > 0.05 || r2 > 0.05 {
                    input.throttle = (input.throttle + (r2 - l2)).clamp(-1.0, 1.0);
                }

                // L1 / R1 = Lateral Strafe.
                let l1 = if pad.is_pressed(Button::LeftTrigger) { 1.0 } else { 0.0 };
                let r1 = if pad.is_pressed(Button::RightTrigger) { 1.0 } else { 0.0 };
                input.strafe = (input.strafe + (r1 - l1)).clamp(-1.0, 1.0);

                // Edge-triggered face buttons.
                let assist_now = pad.is_pressed(Button::West);
                let boost_now = pad.is_pressed(Button::East);
                let zero_now = pad.is_pressed(Button::DPadDown);
                let cam_now = pad.is_pressed(Button::North);

                if assist_now && !self.prev_assist {
                    input.assist_toggle = true;
                }
                if boost_now && !self.prev_boost {
                    input.boost = true;
                }
                if zero_now && !self.prev_zero {
                    input.throttle_zero = true;
                }
                if cam_now && !self.prev_cam {
                    cam_toggle = true;
                }

                self.prev_assist = assist_now;
                self.prev_boost = boost_now;
                self.prev_zero = zero_now;
                self.prev_cam = cam_now;
            }
        }

        (input, cam_toggle)
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn apply_deadzone(v: f32, dz: f32) -> f32 {
    if v.abs() < dz {
        0.0
    } else {
        ((v.abs() - dz) / (1.0 - dz)).copysign(v)
    }
}

/// Reads desktop keyboard controls (mirrored from `baile_viewer/controls.gd`)
/// plus optional virtual-cursor mouse steering (*Freelancer*-style).
fn read_keyboard_mouse(mouse_flight: bool) -> FlightInput {
    let mut input = FlightInput::default();

    if is_key_down(KeyCode::W) {
        input.throttle += 1.0;
    }
    if is_key_down(KeyCode::S) {
        input.throttle -= 1.0;
    }
    input.throttle_zero = is_key_pressed(KeyCode::X);

    if is_key_down(KeyCode::D) {
        input.strafe += 1.0;
    }
    if is_key_down(KeyCode::A) {
        input.strafe -= 1.0;
    }

    if is_key_down(KeyCode::Space) {
        input.vertical += 1.0;
    }
    if is_key_down(KeyCode::LeftShift) || is_key_down(KeyCode::RightShift) {
        input.vertical -= 1.0;
    }

    if is_key_down(KeyCode::E) {
        input.roll += 1.0;
    }
    if is_key_down(KeyCode::Q) {
        input.roll -= 1.0;
    }

    if is_key_down(KeyCode::Right) {
        input.yaw += 1.0;
    }
    if is_key_down(KeyCode::Left) {
        input.yaw -= 1.0;
    }

    if is_key_down(KeyCode::Up) {
        input.pitch += 1.0;
    }
    if is_key_down(KeyCode::Down) {
        input.pitch -= 1.0;
    }

    if mouse_flight {
        let (mx, my) = mouse_position();
        let nx = ((mx / screen_width()) * 2.0 - 1.0).clamp(-1.0, 1.0);
        let ny = ((my / screen_height()) * 2.0 - 1.0).clamp(-1.0, 1.0);
        let deadzone = 0.08;
        if nx.abs() > deadzone {
            input.yaw = (input.yaw + nx).clamp(-1.0, 1.0);
        }
        if ny.abs() > deadzone {
            input.pitch = (input.pitch - ny).clamp(-1.0, 1.0);
        }
    }

    input.assist_toggle = is_key_pressed(KeyCode::F);
    input.boost = is_key_pressed(KeyCode::Tab);

    input
}
