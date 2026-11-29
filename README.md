# wsl-wifi

**Zero-compile USB Wi-Fi + Monitor Mode (`airmon-ng`) for WSL2.**

Plug in a supported USB Wi-Fi adapter on Windows, run **one PowerShell command**, and get full Linux monitor mode (`airmon-ng`, `airodump-ng`, `aireplay-ng`, `tshark`) inside any WSL2 distro (Arch, Kali, Ubuntu, Debian, Fedora) — **without compiling a custom kernel or running a VM**.

---

## Why This Exists

Modern WSL2 kernels (`6.18+`) already ship `cfg80211`, `mac80211`, and major USB Wi-Fi drivers (`rtl8192cu`, `rtw88`, `ath9k_htc`, `mt76`, etc.) out of the box. However, USB Wi-Fi adapters still fail silently in WSL2 for three reasons:

1. **WSL2 Firmware Namespace Bug:** `request_firmware()` searches WSL2's root mount namespace rather than `/lib/firmware` inside your distro, causing `Direct firmware load failed with error -2`.
2. **`.zst` Firmware Compression Trap:** Distros like Arch ship `.bin.zst` firmware, while WSL2's kernel does not enable `CONFIG_FW_LOADER_COMPRESS_ZSTD`.
3. **Manual USB Passthrough Friction:** Repeatedly finding changing `usbipd` BUSIDs, reloading drivers, and toggling `airmon-ng`.

`wsl-wifi` automates all of it in a single Windows CLI:
- Auto-detects your USB Wi-Fi adapter via `usbipd-win`
- Attaches it to WSL2
- Decompresses `.zst` firmware (if needed) and stages it in `/mnt/wsl/firmware`
- Points `/sys/module/firmware_class/parameters/path` to `/mnt/wsl/firmware`
- Reloads the kernel module cleanly and enables monitor mode with `airmon-ng`

---

## Prerequisites

- **Windows 10 / 11** with **WSL2** (kernel `6.18+` recommended; check with `wsl uname -r`)
- Any WSL2 Linux distro (**Arch**, **Kali**, **Ubuntu**, **Debian**, **Fedora**)
- **[usbipd-win](https://github.com/dorssel/usbipd-win)** (the script can install it automatically via `winget`)
- A monitor-mode-capable USB Wi-Fi adapter (e.g., Realtek `RTL8192CU`, `RTL8812AU`, `RTL8821AU`, `RTL8822BU`, Atheros `AR9271`, MediaTek `MT7612U`)

---

## Quick Start

```powershell
git clone https://github.com/<your-username>/wsl-wifi.git
cd wsl-wifi

# 1. Start (auto-detects adapter, attaches to WSL2, fixes firmware, enables monitor mode)
.\wsl-wifi.ps1 start

# 2. Launch airodump-ng straight from PowerShell
.\wsl-wifi.ps1 scan

# 3. Stop monitor mode and return the adapter to Windows
.\wsl-wifi.ps1 stop
```

> **First-time bind:** The very first time you use a USB adapter with `usbipd`, Windows requires Administrator privileges once to run `usbipd bind --busid <BUSID>`. After that, `.\wsl-wifi.ps1 start` works from a normal PowerShell window even after reboots.

---

## Commands

| Command | Description |
| :--- | :--- |
| `.\wsl-wifi.ps1 list` | List connected USB devices via `usbipd` |
| `.\wsl-wifi.ps1 start` | Attach adapter, fix firmware, and enable monitor mode |
| `.\wsl-wifi.ps1 start -NoMonitor` | Attach adapter and load firmware in managed mode |
| `.\wsl-wifi.ps1 start -Distro kali-linux -BusId 2-1` | Target a specific WSL distro and/or USB Bus ID |
| `.\wsl-wifi.ps1 status` | Show `usbipd`, `lsusb`, `airmon-ng`, and `iw dev` status |
| `.\wsl-wifi.ps1 scan` | Run `airodump-ng` on the active WSL wireless interface |
| `.\wsl-wifi.ps1 stop` | Disable monitor mode and detach the adapter back to Windows |

---

## Tested Hardware

- **Netis USB Wi-Fi Adapter (Realtek RTL8192CU, `0bda:8178`)** on Windows 11 + WSL2 `6.18.58.1` + Arch Linux

*(PRs adding tested adapters and chipsets are welcome!)*

---

## Legal & Ethical Notice

This tool is intended strictly for **authorized security auditing, educational research, and testing on networks you own or have explicit permission to test**.

## License

MIT
