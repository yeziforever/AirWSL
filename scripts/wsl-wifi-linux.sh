#!/usr/bin/env bash
# wsl-wifi-linux.sh - Zero-compile USB Wi-Fi firmware + monitor mode helper for WSL2
set -euo pipefail

FW_DIR="/mnt/wsl/firmware"
CMD="${1:-status}"
NO_MONITOR="${2:-0}"

log_info() { echo "[*] $*"; }
log_ok()   { echo "[+] $*"; }
log_warn() { echo "[!] $*" >&2; }
log_err()  { echo "[-] $*" >&2; }

ensure_packages() {
    local missing=()
    command -v iw >/dev/null 2>&1 || missing+=(iw)
    command -v airmon-ng >/dev/null 2>&1 || missing+=(aircrack-ng)
    command -v lsusb >/dev/null 2>&1 || missing+=(usbutils)

    local need_fw=0
    if [ ! -d /lib/firmware/rtlwifi ] && [ ! -d /lib/firmware/rtw88 ] && [ ! -d /lib/firmware/mediatek ]; then
        need_fw=1
    fi

    if [ ${#missing[@]} -eq 0 ] && [ "$need_fw" -eq 0 ]; then
        return 0
    fi

    log_info "Installing missing wireless tools/firmware..."
    if command -v pacman >/dev/null 2>&1; then
        local pkgs=(iw aircrack-ng usbutils wireless-regdb zstd linux-firmware-realtek)
        pacman -Sy --noconfirm --needed "${pkgs[@]}"
    elif command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq iw aircrack-ng usbutils wireless-regdb zstd firmware-realtek 2>/dev/null \
            || apt-get install -y -qq iw aircrack-ng usbutils wireless-regdb zstd linux-firmware
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q iw aircrack-ng usbutils wireless-regdb zstd linux-firmware
    else
        log_warn "Unsupported package manager. Ensure iw, aircrack-ng, usbutils, and linux-firmware are installed."
    fi
}

stage_firmware() {
    mkdir -p "$FW_DIR"

    # Copy regulatory database if present
    for f in /lib/firmware/regulatory.db /lib/firmware/regulatory.db.p7s; do
        [ -f "$f" ] && cp -u "$f" "$FW_DIR/"
    done

    # Stage common USB Wi-Fi firmware directories (decompressing .zst if needed)
    local subdirs=(rtlwifi rtw88 mediatek ath9k_htc ath10k mt76)
    for sub in "${subdirs[@]}"; do
        if [ -d "/lib/firmware/$sub" ]; then
            mkdir -p "$FW_DIR/$sub"
            for f in "/lib/firmware/$sub"/*; do
                [ -f "$f" ] || continue
                local base
                base="$(basename "$f")"
                if [[ "$base" == *.zst ]]; then
                    local out="${FW_DIR}/${sub}/${base%.zst}"
                    if [ ! -f "$out" ]; then
                        zstd -d -q -f -c "$f" > "$out" 2>/dev/null || true
                    fi
                else
                    cp -u "$f" "$FW_DIR/$sub/" 2>/dev/null || true
                fi
            done
        fi
    done

    # Also stage top-level single-file USB Wi-Fi firmwares (e.g. htc_9271.fw, rt2870.bin)
    for pattern in 'htc_*.fw*' 'rt2870.bin*' 'rt73.bin*' 'carl9170*.fw*'; do
        for f in /lib/firmware/$pattern; do
            [ -f "$f" ] || continue
            local base
            base="$(basename "$f")"
            if [[ "$base" == *.zst ]]; then
                local out="${FW_DIR}/${base%.zst}"
                [ -f "$out" ] || zstd -d -q -f -c "$f" > "$out" 2>/dev/null || true
            else
                cp -u "$f" "$FW_DIR/" 2>/dev/null || true
            fi
        done
    done

    if [ -w /sys/module/firmware_class/parameters/path ]; then
        echo -n "$FW_DIR" > /sys/module/firmware_class/parameters/path
        log_ok "Configured kernel firmware_class.path -> $FW_DIR"
    else
        log_warn "Cannot write to /sys/module/firmware_class/parameters/path"
    fi
}

find_iface() {
    iw dev 2>/dev/null | awk '$1=="Interface"{print $2; exit}'
}

get_iface_driver() {
    local iface="$1"
    if [ -L "/sys/class/net/$iface/device/driver" ]; then
        basename "$(readlink -f "/sys/class/net/$iface/device/driver")"
    fi
}

reload_driver_if_needed() {
    local iface driver
    iface="$(find_iface || true)"
    [ -n "$iface" ] || return 0

    driver="$(get_iface_driver "$iface" || true)"
    [ -n "$driver" ] || return 0

    if dmesg | tail -n 40 | grep -qiE "Direct firmware load for .* failed|Selected firmware is not available|firmware.*failed"; then
        log_info "Firmware error detected in dmesg; reloading kernel module '$driver'..."
        modprobe -r "$driver" 2>/dev/null || true
        sleep 1
        modprobe "$driver"
        sleep 2
    fi
}

case "$CMD" in
    start)
        ensure_packages
        stage_firmware
        reload_driver_if_needed

        IFACE="$(find_iface || true)"
        if [ -z "$IFACE" ]; then
            log_err "No wireless interface detected in WSL2."
            log_err "Check 'lsusb' and 'dmesg | tail -n 20' to verify the USB adapter and driver."
            exit 1
        fi

        if [ "$NO_MONITOR" = "1" ]; then
            log_ok "Wireless interface '$IFACE' is ready (managed mode)."
        else
            CURRENT_TYPE="$(iw dev "$IFACE" info | awk '$1=="type"{print $2}')"
            if [ "$CURRENT_TYPE" = "monitor" ]; then
                log_ok "Interface '$IFACE' is already in monitor mode."
            else
                log_info "Enabling monitor mode on '$IFACE'..."
                airmon-ng start "$IFACE"
            fi
        fi

        echo ""
        iw dev
        ;;
    stop)
        IFACE="$(find_iface || true)"
        if [ -z "$IFACE" ]; then
            log_info "No wireless interface currently active in WSL2."
            exit 0
        fi
        CURRENT_TYPE="$(iw dev "$IFACE" info | awk '$1=="type"{print $2}')"
        if [ "$CURRENT_TYPE" = "monitor" ]; then
            log_info "Stopping monitor mode on '$IFACE'..."
            airmon-ng stop "$IFACE"
        else
            log_info "Interface '$IFACE' is already in '$CURRENT_TYPE' mode."
        fi
        ;;
    status)
        echo "=== USB Devices ==="
        lsusb 2>/dev/null || true
        echo ""
        echo "=== airmon-ng ==="
        airmon-ng 2>/dev/null || true
        echo "=== iw dev ==="
        iw dev 2>/dev/null || true
        ;;
    scan)
        IFACE="$(find_iface || true)"
        if [ -z "$IFACE" ]; then
            log_err "No wireless interface found. Run 'wsl-wifi.ps1 start' first."
            exit 1
        fi
        exec airodump-ng "$IFACE"
        ;;
    *)
        echo "Usage: $0 {start|stop|status|scan}"
        exit 1
        ;;
esac
