# ODrive-Kalico session log — 2026-07-05 → 2026-07-06

Running log of what's been done, what's live, and what's in flight, for
continuity across context resets. See also memory files at
`/home/pi/.claude/projects/-home-pi-claude-kalico/memory/` (esp.
`project_odrive_kalico_status.md`) for the same info in a different
format — this file is the fuller/more narrative version.

## Repos

- `lordbagel42/kalico` — the Klipper/Kalico fork, checked out at `/home/pi/klipper` (yes, that path name is stale/misleading, it's actually the kalico checkout). Backend: `klippy/extras/odrive/`.
- `lordbagel42/mainsail` — fork of the Mainsail web frontend, deployed live on this Pi via Moonraker's `[update_manager mainsail]` (`type: web`, points at this fork, releases tagged `v2.18.0-odrive.N`). Deployed to `/home/pi/mainsail`, served by nginx.
- `lordbagel42/claude-kalico` (this repo) — home base / workspace, not the actual firmware.

## Hardware state

Real ODrive v3.6 (or close clone) on USB, firmware 0.5.1, connected via the
host-Linux-process-MCU trick (see `hardware-bringup/README.md` in this repo)
since there's no physical Klipper MCU. **No motor or encoder attached** —
power + brake resistor only, status-only bring-up. `printer.cfg` has
`[odrive drive0]` with no `[odrive_axis]` section (yet).

## What's shipped and merged (both repos, both deployed)

### Mainsail — full ODrive UI, Phases M1-M5 of `docs/ODrive_Mainsail_Integration_Plan.md`

- Dashboard card: board name/state badge/fw/hw/vbus + compact per-axis lines (went through 3 revisions: full detail → too-minimal name+badge only → current "detailed but compact" version, per owner feedback each time).
- Dedicated `/odrive` left-nav page with cards: board status, calibration wizard (M2, `ODRIVE_CALIBRATE`), tuning view (M3, `ODRIVE_TUNE` sliders + live chart), diagnostics (M4, property browser + session-scoped error log), Python REPL (M5, real unsandboxed `code.InteractiveConsole`).
- Telemetry graphs: board vbus/streaming-jitter, axis commanded-vs-actual current (`iq_setpoint`/`iq_measured`), following error (`pos_error`), FET/motor temperature — all client-side rolling buffers from already-subscribed data, no new backend endpoints.
- PR history (mainsail): #1 (M1 panel) → #2 (nav page) → #3 (M1 simplify to badge-only) → #4 (M2 calibration) → #5 (M1 revise to detailed-compact) → #6 (M3 tuning+chart, includes a same-PR fixup after catching a bad assumption) → #7 (M4 diagnostics) → #8 (fix bogus board-level `error` property) → #9 (M5 REPL) → #10 (fix tuning slider min bounds) → #11 (telemetry graphs). All merged to `develop`, all deployed, all verified live against real hardware via Playwright screenshots + actual HTTP calls, not just CI-green.
- Currently deployed release tag: `v2.18.0-odrive.11`.

### Kalico backend

- Original ODrive v3.6 implementation (PR #2/#3) predates this session — already on `main` when this session started.
- This session's doc-only PRs: #4 (dashboard-vs-page split), #5 (dashboard detail level), #6 (anti-cogging calibration spec — new `ODRIVE_ANTICOGGING_CALIBRATE`, not yet implemented in code, spec only), #7 (REPL Phase M5 spec).
- Code PRs: #8 (REPL backend, `klippy/extras/odrive/repl.py`, `code.InteractiveConsole`-based, `odrive/repl_exec`/`odrive/repl_reset` webhooks), #9 (**`scripts/odrive_mock.py`** — real ASCII-protocol mock ODrive over a pty, `test/test_odrive_mock.py`), #10 (**critical bug fix** — see below).

### The most important thing found this session

`scripts/odrive_mock.py` (built specifically because no real motor/encoder
was available to test with) caught a **guaranteed crash bug** on its very
first real exercise: `push_config()` and `ODRIVE_ARM`'s input-mode-reassert
step both did `properties.INPUT_MODE_CHOICES[self.input_mode_name]`, but
`self.input_mode_name` was already the *resolved* enum value (from
`config.getchoice()`), not the string key — so this was an unconditional
`KeyError` for **any** board with at least one configured `[odrive_axis]`.
This had never been caught because no hardware test before this session
had a configured axis (the only real bring-up was deliberately axis-less).
**This means calibration/arming would have crashed on real hardware too,
on the very first attempt, before this fix (kalico PR #10, merged).**
Verified fixed by running connect → `ODRIVE_STATUS` → `ODRIVE_CALIBRATE
TYPE=full` → `ODRIVE_ARM` against the mock, all succeeding.

Also found via manual audit (checking frontend gcode calls against actual
backend param validation): Mainsail's tuning sliders let you drag 5 of 6
gain/limit fields down to `0`, but the backend requires `above=0.0` for
those same 5 (only `VEL_INTEGRATOR_GAIN` allows `0`). Fixed (mainsail #10).

**Lesson applied repeatedly this session**: the integration-plan doc
describes some things the backend doesn't actually support (M3's chart
assumed a push-streaming endpoint that doesn't exist; M4's property
browser had one property that isn't real). Always cross-check a
frontend-facing spec claim against the real backend implementation, not
just the doc or green CI.

## In flight right now (background agents / not yet done)

1. **Sensorless velocity-mode debug support** (kalico backend) — owner has
   a motor but no encoder, wants to spin it via ODrive's native
   `enable_sensorless_mode` (back-EMF estimator, velocity-only, no position
   control possible). Scoped as **minimal debug tool** (owner's explicit
   choice over "full proper feature") — not a formal spec-doc addition,
   just: opt-in `sensorless: True` on `[odrive_axis]`, skips
   `encoder_cpr` requirement, requires new `sensorless_pm_flux_linkage`
   (motor-specific, no default possible), configures
   `axis0.config.enable_sensorless_mode` + `sensorless_ramp.{vel,accel,
   current}` (verified against ODrive's real 0.5.4-era docs — note the
   ramp vel/accel *unit* is inconsistent across ODrive's own doc versions,
   rad/s vs erev/s, flagged as "tune empirically" not asserted), forces
   `CONTROL_MODE_VELOCITY_CONTROL` (already defined in `properties.py`,
   never used before now), extends `ODRIVE_AXIS_MOVE VEL=` for a
   continuous velocity-hold (via the `v` ASCII command) instead of
   trapezoidal position moves. Real documented ODrive limitation being
   surfaced, not hidden: **sensorless mode can't stop or reverse via a
   velocity command** — stopping requires disarm, not `VEL=0`. A sensorless
   axis must refuse `[stepper_x] odrive_axis:` binding (no position
   feedback to give kinematics). No new Mainsail UI planned for this —
   drive it from the console or the already-built Python REPL.
   Agent dispatched, not yet returned. **When it lands: test the full
   connect → calibrate(motor-only) → arm → spin sequence against
   `scripts/odrive_mock.py` myself first** (same rigor as the input_mode
   bug), before the owner tries it on the real motor.

2. **REPL: make it a real `odrivetool`-style proxy** — owner wants bare
   attribute-chain property access (`odrv0.axis0.motor.config.pole_pairs`,
   no quotes, no `read()`/`write()` calls) instead of today's
   `read('axis0.motor.config.pole_pairs')`. Plan: a proxy class in
   `klippy/extras/odrive/repl.py` overriding `__getattr__`/`__setattr__` to
   build the dotted path and call the existing `read`/`write` helpers,
   bound into the REPL namespace as `odrv0` (matching real `odrivetool`
   naming) alongside the existing `board`/`axis0`/`axis1` names (kept for
   backward compat). **Real, load-bearing limitation to document, not
   paper over**: the ASCII protocol only supports property `r`/`w`, not
   function/method calls (that's the native/Fibre protocol's job, deliberately
   not used here per the original design spec) — so this can only proxy
   property get/set, never things like `odrv0.reboot()`. Also can't
   replicate `odrivetool`'s recursive subtree-dump `repr()` for
   intermediate nodes (no schema-enumeration endpoint exists) — leaf
   property read/write will feel like real `odrivetool`; poking at an
   intermediate node like `odrv0.axis0.motor` alone won't.
   **Not yet dispatched as of this log entry** — about to be.

3. **ODrive tab styling pass** — owner: "feels kinda shoved in and bland"
   vs. the rest of Mainsail's consistent styling (headers, font sizes, how
   graphs look). Needs a frontend agent to audit real reference
   panels/pages elsewhere in Mainsail for the actual house style (card
   header typography, spacing, chart theming conventions) and bring every
   ODrive component in line — plausible drift accumulated because M1-M5 +
   graphs were each built by separate agent dispatches over one long
   session. **Not yet dispatched as of this log entry** — about to be.

4. **Nav position fix** — move the ODrive left-nav entry from after
   "Machine" (`position: 100`) to between "Dashboard" (`position: 10`) and
   "Console" (`position: 30`). Trivial fix (`src/routes/index.ts`,
   `position: 15`), I was mid-way through doing this myself directly
   (not agent-dispatched) when this log was written — branch
   `fix/odrive-nav-position` created, edit applied, `npm ci` running.
   **Needs**: finish lint/build verification, commit, PR, merge, deploy.

## How to resume / verify state if context was lost

- `gh pr list --repo lordbagel42/mainsail --state all` / `--repo lordbagel42/kalico` to see exact current PR numbers/status (numbers above may drift if more land).
- `gh run list` / `gh pr checks <N>` for CI status on anything still open.
- Task list (`TaskList` tool) has the authoritative in-session task tracking, if the harness session itself survived.
- The live printer/Mainsail state can always be checked directly: `curl http://localhost:7125/printer/info`, `curl http://localhost:7125/machine/update/status` (mainsail version), and just loading `http://localhost/` in a browser (or via the Playwright scripts left under `/home/pi/.claude/jobs/*/tmp/pw-check/`, though job tmp dirs are ephemeral/may be gone).
- `/home/pi/klipper` (kalico checkout) and wherever mainsail was last cloned for building are the working trees — check `git log -1` / `git status` in each to see what's actually checked out vs. what's merged upstream.
