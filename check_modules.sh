#!/usr/bin/env sh
set -u

PASS=0
WARN=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf "[PASS] %s\n" "$1"; }
warn() { WARN=$((WARN + 1)); printf "[WARN] %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "[FAIL] %s\n" "$1"; }

section() { printf "\n=== %s ===\n" "$1"; }

check_systemd() {
  section "Systemd & Logs"
  if ! command -v systemctl >/dev/null 2>&1; then
    warn "systemctl not found"
    return
  fi

  failed_units=$(systemctl --failed --no-legend 2>/dev/null | awk '{print $1}')
  if [ -z "$failed_units" ]; then
    pass "No failed systemd units"
  else
    fail "Failed units: $(echo "$failed_units" | tr '\n' ' ')"
  fi

  if command -v journalctl >/dev/null 2>&1; then
    err_count=$(journalctl -p err..alert -b --no-pager 2>/dev/null | grep -E -v '^\s*(--|No entries)' | wc -l | awk '{print $1}')
    if [ "${err_count:-0}" -eq 0 ]; then
      pass "No recent err..alert entries in journalctl for the past boot"
    else
      warn "$err_count recent err..alert log lines found"
	  journalctl -p err..alert -b -n 5 --no-pager 2>/dev/null \
      | grep -E -v '^\s*(--|No entries)' \
      | awk '{$1=$2=$3=""; sub(/^[[:space:]]+/, ""); printf "  - %s\n", $0}'
    fi
  fi
}

check_network() {
  section "Network Interfaces"
  for dev_path in /sys/class/net/*; do
    [ -e "$dev_path" ] || continue
    iface=$(basename "$dev_path")
    [ "$iface" = "lo" ] && continue

    operstate=$(cat "$dev_path/operstate" 2>/dev/null || echo "unknown")
    rx_dropped=$(cat "$dev_path/statistics/rx_dropped" 2>/dev/null || echo "0")
    tx_dropped=$(cat "$dev_path/statistics/tx_dropped" 2>/dev/null || echo "0")
    rx_errors=$(cat "$dev_path/statistics/rx_errors" 2>/dev/null || echo "0")
    tx_errors=$(cat "$dev_path/statistics/tx_errors" 2>/dev/null || echo "0")

    carrier="0"
    if [ -r "$dev_path/carrier" ]; then
      carrier=$(cat "$dev_path/carrier" 2>/dev/null || echo "0")
    fi

    driver="unknown"
    if [ -L "$dev_path/device/driver" ]; then
      driver=$(basename "$(readlink "$dev_path/device/driver" 2>/dev/null)")
    fi

    if [ "$operstate" = "up" ]; then
      speed_info=""
      if [ -r "$dev_path/speed" ]; then
        spd=$(cat "$dev_path/speed" 2>/dev/null || echo "")
        [ -n "$spd" ] && speed_info=" speed=${spd}Mb/s"
      fi
      pass "$iface ($driver): state=up$speed_info rx_err=$rx_errors tx_err=$tx_errors rx_drop=$rx_dropped tx_drop=$tx_dropped"
    elif [ "$carrier" = "0" ]; then
      printf "[INFO] %s (%s): state=%s (no carrier / unplugged) rx_err=%s tx_err=%s\n" \
        "$iface" "$driver" "$operstate" "$rx_errors" "$tx_errors"
    else
      warn "$iface ($driver): state=$operstate carrier=$carrier rx_err=$rx_errors tx_err=$tx_errors"
    fi
  done
}

check_hardware() {
  section "Hardware & Kernel Ring Buffer"
  if command -v lspci >/dev/null 2>&1; then
    vga_count=$(lspci 2>/dev/null | grep -E -i 'vga|3d|display' | wc -l | awk '{print $1}')
    pass "PCI display/3D controllers detected: ${vga_count:-0}"
  fi

  if command -v dmesg >/dev/null 2>&1; then
    dmesg_warn=$(dmesg --level=err,warn 2>/dev/null | tail -n 50 | grep -E -i 'firmware|drm|usb|eth|enp|wlan|input' | wc -l | awk '{print $1}')
    if [ "${dmesg_warn:-0}" -eq 0 ]; then
      pass "No recent device/driver warnings in dmesg"
    else
      warn "$dmesg_warn recent device/driver error/warn lines in dmesg"
    fi
  fi
}

check_gpu() {
  section "GPU & Display Stack"

  if command -v lspci >/dev/null 2>&1; then
    lspci -nnk 2>/dev/null | awk '
      /VGA compatible controller|3D controller|Display controller/ {
        if (block != "") print block
        block = $0
        in_gpu = 1
        next
      }
      in_gpu && /^[[:space:]]+Kernel (driver|modules) in use:/ {
        block = block "\n" $0
        next
      }
      in_gpu && /^[^[:space:]]/ {
        print block
        block = ""
        in_gpu = 0
      }
      END {
        if (in_gpu && block != "") print block
      }
    ' | while IFS= read -r line; do
      printf "  %s\n" "$line"
    done
  else
    warn "lspci not installed; skipping PCI GPU topology check"
  fi

  for mod in i915 nvidia nvidia_drm nvidia_modeset; do
    if grep -q "^${mod}[[:space:]]" /proc/modules 2>/dev/null; then
      pass "Kernel module loaded: $mod"
    fi
  done

  if command -v nvidia-smi >/dev/null 2>&1; then
    if nvidia-smi >/dev/null 2>&1; then
      gpu_summary=$(nvidia-smi --query-gpu=index,name,driver_version,utilization.gpu,memory.used,memory.total --format=csv,noheader 2>/dev/null)
      pass "nvidia-smi active: $gpu_summary"
    else
      warn "nvidia-smi present, but query failed (driver unloaded, suspended, or permission/offload issue)"
    fi
  else
    warn "nvidia-smi not found"
  fi

  if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    pass "Wayland session active (WAYLAND_DISPLAY=$WAYLAND_DISPLAY)"
  elif [ -n "${DISPLAY:-}" ]; then
    pass "X11 session active (DISPLAY=$DISPLAY)"
  else
    warn "No WAYLAND_DISPLAY or DISPLAY detected in current shell"
  fi
}
mode="${1:-all}"
case "$mode" in
  --sys) check_systemd ;;
  --net) check_network ;;
  --hw)  check_hardware ;;
  --gpu)  check_gpu;;
  all|--all)
    check_systemd
    check_network
    check_hardware
	check_gpu
    ;;
  *)
    printf "Usage: %s [--all|--sys|--net|--hw|--gpu]\n" "$0"
    exit 2
    ;;
esac

printf "\nSummary: %d PASS, %d WARN, %d FAIL\n" "$PASS" "$WARN" "$FAIL"
[ "$FAIL" -eq 0 ]

