# ODrive hardware bring-up notes

Real ODrive v3.6 hardware first connected successfully on 2026-07-05, with
no motor/encoder attached (power + brake resistor only). This directory
records how, since the setup is nonstandard: this Pi has no real Klipper
firmware microcontroller, only the ODrive over USB.

## The problem

Kalico's `mcu.py:add_printer_objects` unconditionally builds a primary
`MCU()` printer object at startup — there is no config that lets klippy
boot with zero MCUs. `[printer]` (kinematics/max_velocity/max_accel) is
similarly mandatory via `toolhead.py`.

## The fix

1. Run `setup-host-mcu.sh` once per host. It builds Kalico's own firmware
   for the "Linux process" architecture (`src/linux`) and installs it as
   `klipper_mcu`, run by `klipper-mcu.service`, listening on
   `/tmp/klipper_host_mcu`. This is normally documented for using RPi GPIOs
   as a *secondary* MCU (`docs/RPi_microcontroller.md`) — here it's used as
   the *only*/primary MCU purely to satisfy klippy's startup requirement.
   No GPIO pins are referenced anywhere in config, so it does nothing but
   exist.
2. `[printer] kinematics: none` (`klippy/kinematics/none.py`, an existing
   "developer testing" no-op kinematics) satisfies the mandatory
   `[printer]` section without implying any real axes.
3. `[odrive drive0]` connects over its own separate USB-CDC link, entirely
   independent of the host MCU. `printer.cfg.status-only` in this directory
   is the exact config used.

## Verified working (2026-07-05)

Via `ODRIVE_STATUS ODRIVE=drive0` and `printer/objects/query`:
firmware 0.5.1, hw 3.6, vbus ~23.6-23.7V, zero errors, streaming jitter
~0.5ms with 0 underruns. `serial_number` reads back `null` and all three
`capabilities` flags read `false` — both expected clone-firmware quirks the
implementation spec anticipated (undocumented/garbage serial number,
minimal capability probing on older firmware).

No code changes were needed in `klippy/extras/odrive/` — the implementation
already merged to `lordbagel42/kalico` main worked against real hardware
on the first try for the connect/status path.

## Not yet done

No motor or encoder is attached, so calibration (`ODRIVE_CALIBRATE`), arming
(`ODRIVE_ARM`), and any actual motion (`ODRIVE_AXIS_MOVE`, homing, or a real
`[stepper_x] odrive_axis:`) are untested. This board also has a 24V-class
supply — a 48V setup would need `vbus_max` raised in `[odrive drive0]`
(default is 26V).
