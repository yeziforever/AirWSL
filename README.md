# AirWSL

Make USB Wi-Fi adapters work natively with `airmon-ng`, `airodump-ng`, and `aireplay-ng` in WSL2 without compiling a custom kernel or running a VM.

No custom wrappers to learn — run `./setup.sh` once, then use the standard Linux wireless tools you already know.

![AirWSL demo](assets/demo.gif)

## Why this is needed

Newer WSL2 kernels (6.18+) already ship `cfg80211`, `mac80211`, and common USB Wi-Fi drivers (`rtl8192cu`, `rtw88`, `ath9k_htc`, `mt76`, etc.), so you don't need a custom kernel anymore.

Adapters still fail with `Direct firmware load failed (-2)` because:
1. The kernel looks for firmware in WSL2's root mount namespace instead of your distro's `/lib/firmware`.
2. Distros like Arch ship `.bin.zst` firmware, while WSL2's kernel does not enable `CONFIG_FW_LOADER_COMPRESS_ZSTD`.

`./setup.sh` fixes this permanently:
- installs `iw`, `aircrack-ng`, `usbutils`, `wireless-regdb`, and firmware if missing (`pacman`, `apt`, or `dnf`)
- installs a systemd boot service (`airwsl-firmware.service`) that decompresses `.zst` firmware into `/mnt/wsl/firmware` and sets `/sys/module/firmware_class/parameters/path` on every WSL start
- attaches your USB Wi-Fi adapter via `usbipd.exe` so the wireless interface shows up in `iw dev`

Works across Arch, Kali, Ubuntu, Debian, and Fedora on WSL2.

## Requirements

- Windows 10/11 with WSL2 (`uname -r` should be 6.18+ for built-in drivers)
- [usbipd-win](https://github.com/dorssel/usbipd-win) (`setup.sh` can install it via `winget.exe` if missing)
- A USB Wi-Fi adapter that supports monitor mode

## Setup

Inside your WSL terminal (with the USB Wi-Fi adapter plugged in):

```bash
git clone https://github.com/yeziforever/AirWSL.git
cd AirWSL
chmod +x setup.sh airwsl-attach
./setup.sh
```

First time you use a new adapter, Windows requires an admin PowerShell once to bind it (`usbipd bind --busid <BUSID>`). After that, everything stays inside WSL.

## Usage

Once `./setup.sh` finishes, use standard Linux commands directly:

```bash
iw dev                        # see your interface (e.g. wlu1)
sudo airmon-ng start wlu1     # enable monitor mode
sudo airodump-ng wlu1         # scan
sudo aireplay-ng --test wlu1  # check packet injection
sudo airmon-ng stop wlu1      # back to managed mode
```

### After a Windows reboot or replug

When you reboot Windows or unplug the dongle, Windows takes the USB port back. Re-attach it to WSL from your Linux terminal with:

```bash
airwsl-attach                 # re-attach Wi-Fi adapter to WSL2
airwsl-attach --detach        # hand it back to Windows
airwsl-attach --list          # list USB devices
airwsl-attach --busid 2-1     # attach a specific bus ID
airwsl-attach --reg NP        # set regulatory domain (e.g. NP, DE, US)
airwsl-attach --spoof-mac     # randomize MAC address (requires macchanger)
```

You can also pass `--reg <COUNTRY_CODE>` to `./setup.sh` (e.g. `./setup.sh --reg NP`) to persist your regulatory domain across WSL restarts.

## Tested on

- Netis dual-antenna USB adapter (`0bda:8178`, Realtek RTL8192CU, `rtl8192cu`) on Windows 11 + WSL2 6.18.58.1 + Arch Linux

If you test it on another chipset (`rtl8812au`, `mt7612u`, `ar9271`, etc.), open a PR and add it here.

## Note

Only use this on networks you own or have permission to test. Setting a regulatory domain (`--reg`) or spoofing MAC addresses (`--spoof-mac`) is optional and entirely at your own responsibility—make sure your settings comply with local RF and telecom regulations. MIT licensed.
