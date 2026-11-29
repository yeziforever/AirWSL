# AirWSL

Use a USB Wi-Fi adapter in monitor mode (`airmon-ng`, `airodump-ng`, `aireplay-ng`) inside WSL2 without compiling a custom kernel or spinning up a VM. Everything runs directly from your WSL terminal.

![AirWSL demo](assets/demo.gif)

## What it does

Newer WSL2 kernels (6.18+) already include `cfg80211`, `mac80211`, and common USB Wi-Fi drivers (`rtl8192cu`, `rtw88`, `ath9k_htc`, `mt76`, etc.), so you don't need to build a custom kernel anymore.

The reason adapters still fail with `Direct firmware load failed (-2)` in WSL2 is simple:
1. The kernel looks for firmware in WSL2's root mount namespace, not your distro's `/lib/firmware`.
2. Distros like Arch ship `.bin.zst` firmware, and WSL2's kernel doesn't have `CONFIG_FW_LOADER_COMPRESS_ZSTD` enabled.

`airwsl` is a single bash script that handles the whole flow from inside WSL2:
- finds your USB Wi-Fi adapter via `usbipd.exe` (WSL interop) and attaches it
- installs `iw`, `aircrack-ng`, and firmware if missing (`pacman`, `apt`, or `dnf`)
- decompresses `.zst` firmware into `/mnt/wsl/firmware` and sets `/sys/module/firmware_class/parameters/path`
- reloads the driver if firmware failed to load and runs `airmon-ng start`

Works across Arch, Kali, Ubuntu, Debian, and Fedora on WSL2.

## Requirements

- Windows 10/11 with WSL2 (`uname -r` should be 6.18+ for built-in drivers)
- [usbipd-win](https://github.com/dorssel/usbipd-win) (the script can install it via `winget.exe` if you don't have it)
- A USB Wi-Fi adapter that supports monitor mode

## Install & Usage

Inside your WSL terminal:

```bash
git clone https://github.com/yeziforever/AirWSL.git
cd AirWSL
chmod +x airwsl

# optional: install globally to /usr/local/bin/airwsl
./airwsl install

# start monitor mode, scan, stop
airwsl start
airwsl scan
airwsl stop
```

First time you attach a new adapter, Windows requires an admin PowerShell once to bind it (`usbipd bind --busid <BUSID>`). After that, `airwsl start` works straight from your WSL terminal even after reboots.

### Commands

| Command | What it does |
| :--- | :--- |
| `airwsl list` | Show connected USB devices from `usbipd` |
| `airwsl start` | Attach adapter, load firmware, enable monitor mode |
| `airwsl start --no-monitor` | Attach and load firmware in managed mode |
| `airwsl start --busid 2-1` | Target a specific USB bus ID |
| `airwsl status` | Print `usbipd`, `airmon-ng`, and `iw dev` |
| `airwsl scan` | Run `airodump-ng` on the active interface |
| `airwsl stop` | Stop monitor mode and detach back to Windows |
| `airwsl stop --keep-attached` | Stop monitor mode without detaching from WSL2 |
| `airwsl install` | Install `airwsl` into `/usr/local/bin` |

## Tested on

- Netis dual-antenna USB adapter (`0bda:8178`, Realtek RTL8192CU, `rtl8192cu`) on Windows 11 + WSL2 6.18.58.1 + Arch Linux

If you test it on another chipset (`rtl8812au`, `mt7612u`, `ar9271`, etc.), feel free to open a PR and add it here.

## Note

Only use this on networks you own or have permission to test. MIT licensed.
