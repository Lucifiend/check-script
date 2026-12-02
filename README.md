# Linux Bring-Up Diagnostics

A lightweight POSIX `sh` diagnostic script for inspecting `systemd` unit/journal status, network interface/carrier/driver/error states, PCI/kernel messages, and GPU/Wayland session health during Linux bring-up and debugging.

## Usage

```sh
chmod +x bringup_check.sh
./bringup_check.sh [--all|--sys|--net|--hw|--gpu]
```
## flags
--all — Run all checks (default)

--sys — Check failed systemd units and recent err..alert journal entries

--net — Inspect /sys/class/net interface state, carrier, driver, speed, and error/drop counters

--hw — Check PCI display/3D devices and recent dmesg errors/warnings

--gpu — Inspect PCI GPU topology/drivers, loaded DRM/NVIDIA modules, nvidia-smi, and display session env
