# Linux Bring-Up Diagnostics

A lightweight POSIX `sh` diagnostic script for inspecting `systemd` unit/journal status, network interface/carrier/driver/error states, PCI/kernel messages, and GPU/Wayland session health during Linux bring-up and debugging.

## Usage

```sh
chmod +x bringup_check.sh
./bringup_check.sh [--all|--sys|--net|--hw|--gpu]
