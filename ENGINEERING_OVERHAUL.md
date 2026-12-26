# PISHTAZ Engineering Overhaul — Acceptance Plan

This branch is the isolated engineering track. The main branch and complete asset archive are not changed by this work.

## Milestone 1 — Core vehicle simulation

- [x] Replace the player CharacterBody3D movement controller with a RigidBody3D chassis.
- [x] Add four independently sampled suspension points with spring and damper forces.
- [x] Add per-wheel angular velocity, longitudinal slip and slip angle state.
- [x] Add combined longitudinal/lateral tyre-force limiting and surface-friction scaling.
- [x] Add engine torque curve, automatic gear selection, differential layouts and brake bias.
- [x] Add first-pass ABS, traction-control and yaw-stability controllers.
- [x] Separate keyboard, touchscreen and gamepad input at the vehicle-controller boundary.
- [x] Add wheel/tyre/suspension telemetry (F3 in the test build).
- [ ] Pass the headless four-wheel grounding, propulsion and braking test.
- [ ] Verify handling, steering direction, weight transfer, curb impacts and jumps on a device.

## Milestone 2 — Renderer and camera

- [x] Separate the chase camera from scene construction.
- [x] Add smoothed chase positioning, speed-dependent distance/FOV, collision ray and independent look controls.
- [x] Set Forward+ as the desktop default and Mobile as the Android/mobile renderer override.
- [x] Enable 3D MSAA and anisotropic texture filtering.
- [ ] Verify camera collision and cinematic response on PC and Android.
- [x] Remove the low-quality imported vehicle GLBs and replace them with temporary procedural vehicle geometry.
- [x] Remove the imported vehicle materials responsible for the prototype's poor vehicle appearance.

## Milestone 3 — Environment and asset pipeline

- [x] Tag asphalt and grass physics surfaces with independent friction values.
- [ ] Add a GLB/LFS validation report including actual downloaded object size, mesh count, material count and bounds.
- [ ] Replace primitive roadside trees with licensed mesh assets.
- [ ] Add real road/terrain/building assets and a reusable PBR material library.
- [ ] Add a scene/asset validation pass before export.

## Milestone 4 — Validation and release

- [ ] Add reproducible acceleration, braking, constant-radius cornering, lane-change, bump, jump and collision tests.
- [ ] Compare fixed-tick determinism and numerical stability.
- [ ] Benchmark PC Forward+ and Android Mobile separately.
- [ ] Run regression tests before any optimization.
- [ ] Produce separate PC and Android builds with recorded artifact sizes.

## Engineering constraints

- Correctness and complete behavior before optimization.
- Keep source assets intact; any test-only staging must happen on the CI runner and must not delete repository assets.
- Do not mark a feature complete based on a successful export alone.
- Calibrate vehicle parameters against measured behavior; the initial values are provisional, not validated real-world specifications.
