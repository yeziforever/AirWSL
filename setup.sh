#!/usr/bin/env bash
# AirWSL setup - makes USB Wi-Fi adapters work natively with airmon-ng in WSL2
set -euo pipefail

FW_DIR="/mnt/wsl/firmware"
BUSID=""
REG_DOMAIN=""
TXPOWER=""

while [ $# -gt 0 ]; do
    case "$1" in
        -b|--busid)   BUSID="${2:-}"; shift 2 ;;
        -r|--reg)     REG_DOMAIN="${2^^}"; shift 2 ;;
        -t|--txpower) TXPOWER="${2:-}"; shift 2 ;;
        -h|--help)
            echo "Usage: ./setup.sh [--busid <BUSID>] [--reg <CC>] [--txpower <dBm>]"
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

log_info() { printf '\033[1;36m[*]\033[0m %s\n' "$*"; }
log_ok()   { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
log_warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
log_err()  { printf '\033[1;31m[-]\033[0m %s\n' "$*" >&2; }

run_root() {
    if [ "${EUID:-$(id -u)}" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1. Install wireless tools + firmware
install_packages() {
    local missing=()
    command -v iw >/dev/null 2>&1 || missing+=(iw)
    command -v airmon-ng >/dev/null 2>&1 || missing+=(aircrack-ng)
    command -v lsusb >/dev/null 2>&1 || missing+=(usbutils)
    command -v lspci >/dev/null 2>&1 || missing+=(pciutils)

    local need_fw=0
    if [ ! -d /lib/firmware/rtlwifi ] && [ ! -d /lib/firmware/rtw88 ] && [ ! -d /lib/firmware/mediatek ]; then
        need_fw=1
    fi

    if [ ${#missing[@]} -eq 0 ] && [ "$need_fw" -eq 0 ]; then
        log_ok "Wireless tools and firmware already installed."
        return 0
    fi

    log_info "Installing wireless tools and firmware..."
    if command -v pacman >/dev/null 2>&1; then
        run_root pacman -Sy --noconfirm --needed iw aircrack-ng usbutils pciutils ethtool wireless-regdb zstd linux-firmware-realtek
    elif command -v apt-get >/dev/null 2>&1; then
        run_root env DEBIAN_FRONTEND=noninteractive apt-get update
        run_root env DEBIAN_FRONTEND=noninteractive apt-get install -y iw aircrack-ng usbutils pciutils ethtool wireless-regdb zstd firmware-realtek \
            || run_root env DEBIAN_FRONTEND=noninteractive apt-get install -y iw aircrack-ng usbutils pciutils ethtool wireless-regdb zstd linux-firmware
    elif command -v dnf >/dev/null 2>&1; then
        run_root dnf install -y iw aircrack-ng usbutils pciutils ethtool wireless-regdb zstd linux-firmware
    else
        log_warn "Unsupported package manager. Install iw, aircrack-ng, usbutils, zstd, and linux-firmware manually."
    fi
}

# 2. Install persistent WSL2 firmware loader script + systemd unit
install_firmware_hook() {
    log_info "Installing WSL2 firmware loader (/usr/local/sbin/airwsl-firmware)..."
    run_root tee /usr/local/sbin/airwsl-firmware >/dev/null <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

FW_DIR="/mnt/wsl/firmware"
mkdir -p "$FW_DIR"

for f in /lib/firmware/regulatory.db /lib/firmware/regulatory.db.p7s; do
    [ -f "$f" ] && cp -u "$f" "$FW_DIR/"
done

for sub in rtlwifi rtw88 mediatek ath9k_htc ath10k mt76; do
    if [ -d "/lib/firmware/$sub" ]; then
        mkdir -p "$FW_DIR/$sub"
        for f in "/lib/firmware/$sub"/*; do
            [ -f "$f" ] || continue
            base="$(basename "$f")"
            if [[ "$base" == *.zst ]]; then
                out="${FW_DIR}/${sub}/${base%.zst}"
                [ -f "$out" ] || zstd -d -q -f -c "$f" > "$out" 2>/dev/null || true
            else
                cp -u "$f" "$FW_DIR/$sub/" 2>/dev/null || true
            fi
        done
    fi
done

for pattern in "htc_*.fw*" "rt2870.bin*" "rt73.bin*" "carl9170*.fw*"; do
    for f in /lib/firmware/$pattern; do
        [ -f "$f" ] || continue
        base="$(basename "$f")"
        if [[ "$base" == *.zst ]]; then
            out="${FW_DIR}/${base%.zst}"
            [ -f "$out" ] || zstd -d -q -f -c "$f" > "$out" 2>/dev/null || true
        else
            cp -u "$f" "$FW_DIR/" 2>/dev/null || true
        fi
    done
done

    if [ -w /sys/module/firmware_class/parameters/path ]; then
        echo -n "$FW_DIR" > /sys/module/firmware_class/parameters/path
    fi

    if [ -f /etc/airwsl-reg ]; then
        CC="$(tr -d '[:space:]' < /etc/airwsl-reg)"
        [ -n "$CC" ] && command -v iw >/dev/null 2>&1 && iw reg set "$CC" 2>/dev/null || true
    fi
EOF
    run_root chmod 755 /usr/local/sbin/airwsl-firmware
    if [ -n "$REG_DOMAIN" ]; then
        echo "$REG_DOMAIN" | run_root tee /etc/airwsl-reg >/dev/null
        log_ok "Saved regulatory domain '$REG_DOMAIN' to /etc/airwsl-reg"
    fi
    run_root /usr/local/sbin/airwsl-firmware
    log_ok "Configured firmware_class.path -> $FW_DIR"

    if [ -d /run/systemd/system ]; then
        run_root tee /etc/systemd/system/airwsl-firmware.service >/dev/null <<'EOF'
[Unit]
Description=Stage decompressed Wi-Fi firmware for WSL2 kernel
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/airwsl-firmware
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
        run_root systemctl daemon-reload
        run_root systemctl enable airwsl-firmware.service >/dev/null 2>&1
        log_ok "Enabled airwsl-firmware.service (persists across WSL restarts)."
    else
        log_warn "systemd not detected; firmware will still be staged whenever you run 'airwsl-attach'."
    fi
}

# 3. Install tiny USB attach/detach helper
install_attach_helper() {
    run_root install -m 755 "$SCRIPT_DIR/airwsl-attach" /usr/local/bin/airwsl-attach
    log_ok "Installed /usr/local/bin/airwsl-attach"
}

install_packages
install_firmware_hook
install_attach_helper

echo ""
log_info "Attaching USB Wi-Fi adapter to WSL2..."
ATTACH_ARGS=()
[ -n "$BUSID" ] && ATTACH_ARGS+=(--busid "$BUSID")
[ -n "$REG_DOMAIN" ] && ATTACH_ARGS+=(--reg "$REG_DOMAIN")
[ -n "$TXPOWER" ] && ATTACH_ARGS+=(--txpower "$TXPOWER")
/usr/local/bin/airwsl-attach "${ATTACH_ARGS[@]}"
