# Vehicle Configuration Profiles

Pishtaz vehicle dynamics are shared. Each vehicle is selected by assigning a different `VehicleConfig` Resource to `VehicleController.vehicle_config`; the physics engine does not hard-code FWD, RWD, AWD, engine output, gearbox, mass, tyre or suspension values.

## Included Peugeot Pars profiles

- `peugeot_pars_tu5_be4.tres`: TU5JP4L4, five-speed manual BE4, FWD.
- `peugeot_pars_xu7_be3.tres`: XU7JPL3, five-speed manual BE3, FWD.

## Factory-published values used

The 2007-era TU5 profile uses the earlier Pars owner's-manual baseline of 1587 cc, 142 Nm at 4000 rpm, 108 hp at 5600 rpm, five-speed manual BE4, 1185 kg reference curb mass and 195/60 R15 tyre option. Later manual editions list 105 hp, so the exact manual revision matters.

The XU7 profile uses the owner's-manual baseline of 1761 cc, 153 Nm at 3000 rpm, 100 hp at 6000 rpm, five-speed manual BE3 and 1165 kg reference curb mass.

## BE4 gearbox reference and theoretical gear speeds

The Pars TU5 profile now uses the BE4 five-speed gearset published in an Iranian BE4 technical-training reference for Pars/405/Samand applications:

| Gear | Ratio | Theoretical speed at 5,600 rpm |
|---|---:|---:|
| 1 | 3.445 | 41.6 km/h |
| 2 | 1.850 | 77.5 km/h |
| 3 | 1.280 | 112.0 km/h |
| 4 | 0.968 | 148.1 km/h |
| 5 | 0.756 | 189.6 km/h |
| Reverse | 3.330 | — |

Final drive is 4.529. Speeds are calculated from the selected ratio, final drive, nominal 195/60 R15 rolling radius and engine RPM. They are kinematic reference values, not per-gear speed limiters. Real road speed still depends on engine load, available power, aerodynamic drag, tyre slip and road grade. The owner's-manual stated maximum speed (about 190 km/h for the cited manual TU5 version) is therefore a validation reference for the full vehicle, not a hard-coded speed cap.

## Reference sources and model-year notes

- [Iran Khodro Pars owner's manual — technical data, weights and tyre sizes](https://manualzz.com/doc/53328320/iran-khodro-pars-owner-s-manual): lists the TU5JP4L4 with a five-speed BE4 manual gearbox, 1185 kg reference mass, 195/60 R15 tyre option and 190 km/h manual maximum speed. A newer Pars manual edition lists 105 hp at 5600 rpm and 142 Nm at 4000 rpm; older editions list 108 hp at 5600 rpm for TU5. This profile follows the newer 105 hp rating.
- [Iran Khodro after-sales service — Pars LX electrical service guide](https://cargeek.live/docs/IKCO_ParsLX_Electronics_ManualService.pdf): identifies the Pars LX with TU5 and is used as the model-specific application reference.
- [BE4 technical training reference — gear ratios](https://cargeek.live/docs/%DA%A9%D8%A7%D8%B1%DA%AF%D8%A7%D9%87%20%D8%A7%D9%86%D8%AA%D9%82%D8%A7%D9%84%20%D9%82%D8%AF%D8%B1%D8%AA%20-%20%D9%81%D8%B5%D9%84%20%D8%B3%D9%87.pdf): lists the BE4 five-speed ratios and final-drive ratio used above. This is a technical training reference, not a gearset code/serial confirmation for every production year.

The owner's manual does not print the BE4 tooth-pair table. Gearbox families can have variants, so the exact gearbox stamping/serial on a particular vehicle remains the final authority if a specific production year or replacement gearbox must be matched.

## Engine braking, overrun and hill behaviour

The TU5 profile now has a separate closed-throttle engine-drag curve. It includes a below-idle compression-resistance approximation and an RPM-dependent pumping-loss region while the engine is turning. These values are simulation calibration, not factory-published measurements. In a coupled gear, engine RPM follows driven-wheel speed below idle instead of being clamped to idle; this allows lugging/near-stall resistance to reach the wheels.

With the accelerator released and the clutch pedal released, the clutch is commanded toward full coupling quickly. The launch-bite limiter is reserved for powered launches. The anti-stall clutch assist is now permitted only near standstill while the service brake or handbrake is held; it no longer opens the clutch just because the vehicle is rolling slowly downhill.

Engine-braking force depends on engine drag torque, selected ratio, final drive, drivetrain efficiency and tyre contact. A lower gear provides substantially more resistance than fifth. Fifth gear is not expected to hold a steep descent by itself: gravity may still accelerate the car, which is physically plausible. The Debug panel reports engine drag torque, estimated drivetrain braking force, gravity component along the road and estimated grade force so those competing forces can be inspected separately.

Regression checks cover closed-throttle torque in fifth and third, below-idle coupling, zero drag at zero RPM, calculated gravity force on a 5-degree grade, relative gear braking force, coasting clutch engagement, clutch-pedal override, brake-gated anti-stall assistance, correct drag direction during reverse wheel rotation, wheel-brake direction changes and open-differential counter-rotation. The Godot test suite and device validation still need to be run before calling the behaviour verified.


The engine-drag map deliberately reaches zero at zero RPM. It must not produce a constant resisting torque while the crankshaft is stopped, which would otherwise transmit a false drive force through the gearbox. For an open differential, engine speed follows the absolute value of the mean signed driven-wheel speed; this remains true when a driven wheel is airborne or the two wheels counter-rotate.

## Values requiring vehicle-specific calibration

The owner's manual does not publish the complete measured engine torque curve, static front axle weight fraction, centre-of-gravity height, exact track width, spring rates, damper curves or tyre Magic-Formula coefficients. The 142 Nm at 4,000 rpm and 108 hp at 5,600 rpm are the older 2007-era manual baseline; 108 hp at 5,600 rpm corresponds to about 137.3 Nm. Intermediate torque-curve samples, idle speed, the 6,500 rpm simulation cutoff, and chassis/suspension entries remain tunable simulation estimates, not claimed factory measurements. The editable static front-weight fraction also derives the longitudinal centre-of-mass position from wheelbase when `derive_longitudinal_center_of_mass_from_weight_distribution` is enabled, so the spring preload, axle balance and rigid-body moment balance stay consistent.

When a measured gearset or vehicle specification becomes available, only its Resource profile needs changing. The shared physics scripts remain reusable for other vehicles and drivetrain layouts.


## Lightweight suspension kinematics

The shared suspension model also supports per-wheel camber, toe and lateral wheel migration as functions of suspension travel. This is a lightweight kinematic approximation: it changes tire-force axes and visual wheel alignment without creating a rigid body for every control arm or ball joint.

The editable per-wheel fields are:
- `wheel_camber_static_rad` and `wheel_camber_gain_rad_per_m`
- `wheel_toe_static_rad` and `wheel_toe_gain_rad_per_m`
- `wheel_lateral_shift_per_m`

The included Pars coefficients are conservative initial tuning values, not factory-published suspension geometry. Measured control-arm and steering-link pickup points would be needed to claim vehicle-specific geometric accuracy.
