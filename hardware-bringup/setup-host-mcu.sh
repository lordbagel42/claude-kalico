#!/bin/bash
# Builds and installs Kalico's "Linux process" MCU so klippy has a primary
# [mcu] to connect to on a host with no real Klipper firmware microcontroller
# attached. Needed because klippy/mcu.py unconditionally instantiates a
# primary MCU object at startup -- there is no "no-mcu" mode.
#
# Safe to re-run. After this, printer.cfg can use:
#   [mcu]
#   serial: /tmp/klipper_host_mcu
set -euo pipefail

KALICO_DIR="${KALICO_DIR:-/home/pi/klipper}"
cd "$KALICO_DIR"

echo "CONFIG_MACH_LINUX=y" > .config
make olddefconfig
make -j"$(nproc)"

sudo cp out/klipper.elf /usr/local/bin/klipper_mcu
sudo chmod +x /usr/local/bin/klipper_mcu
sudo cp scripts/klipper-mcu.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable klipper-mcu.service
sudo systemctl restart klipper-mcu.service

echo "klipper_mcu installed and running; socket at /tmp/klipper_host_mcu"
systemctl status klipper-mcu.service --no-pager
