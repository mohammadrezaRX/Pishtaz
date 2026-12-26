# Vehicle Configuration Profiles

Pishtaz vehicle dynamics are shared. Each vehicle is selected by assigning a different `VehicleConfig` Resource to `VehicleController.vehicle_config`; the physics engine does not hard-code FWD, RWD, AWD, engine output, gearbox, mass, tyre or suspension values.

## Included Peugeot Pars profiles

- `peugeot_pars_tu5_be4.tres`: TU5JP4L4, five-speed manual BE4, FWD.
- `peugeot_pars_xu7_be3.tres`: XU7JPL3, five-speed manual BE3, FWD.

## Factory-published values used

The TU5 profile uses the owner's-manual baseline of 1587 cc, 142 Nm at 4000 rpm, 105 hp at 5600 rpm, five-speed manual BE4, 1185 kg reference curb mass and 195/60 R15 tyre option.

The XU7 profile uses the owner's-manual baseline of 1761 cc, 153 Nm at 3000 rpm, 100 hp at 6000 rpm, five-speed manual BE3 and 1165 kg reference curb mass.

## Values requiring vehicle-specific calibration

The owner manual does not publish the complete engine torque curve, BE3/BE4-R2 gear tooth ratios/final drive, static front axle weight fraction, centre-of-gravity height, exact track width, spring rates, damper curves or tyre Magic-Formula coefficients. Those profile entries are exposed as editable values and clearly marked as initial simulation calibration, not factory specifications. The editable static front-weight fraction also derives the longitudinal centre-of-mass position from wheelbase when `derive_longitudinal_center_of_mass_from_weight_distribution` is enabled, so the spring preload, axle balance and rigid-body moment balance stay consistent.

When a measured gearset or vehicle specification becomes available, only its Resource profile needs changing. The shared physics scripts remain reusable for other vehicles and drivetrain layouts.


## Lightweight suspension kinematics

The shared suspension model also supports per-wheel camber, toe and lateral wheel migration as functions of suspension travel. This is a lightweight kinematic approximation: it changes tire-force axes and visual wheel alignment without creating a rigid body for every control arm or ball joint.

The editable per-wheel fields are:
- `wheel_camber_static_rad` and `wheel_camber_gain_rad_per_m`
- `wheel_toe_static_rad` and `wheel_toe_gain_rad_per_m`
- `wheel_lateral_shift_per_m`

The included Pars coefficients are conservative initial tuning values, not factory-published suspension geometry. Measured control-arm and steering-link pickup points would be needed to claim vehicle-specific geometric accuracy.
